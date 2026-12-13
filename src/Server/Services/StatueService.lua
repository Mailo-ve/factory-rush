-- StatueService.lua
-- Owns: statue ownership and the equipped statue (saved data), and every
--       rule about buying and equipping them
-- Exposes: getDef, getOwned, getEquipped, sendState, buy, equip, attachShopPrompt,
--          lockForMatch, startReveals, stopReveals, getMultiplier,
--          getLockedMultiplier, getEquippedMultiplier, release, releaseAll, init
-- Saved data it uses: data.statues = { owned = {[id]: true}, equipped = id | false }
-- Does not: validate client payload shapes (StatueEventHandler does), or
--           build UI
--
-- Double-buy safety: ownership is checked and recorded in memory before the
-- save yields, and Roblox runs one server thread at a time, so a second BUY
-- arriving while the first is saving already sees the statue as owned.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local StatueConfig = require(ReplicatedStorage.Shared.Config.StatueConfig)
local StatueEvent  = ReplicatedStorage.Shared.RemoteEvents.StatueEvent

local PlayerDataService   = require(ServerScriptService.Server.Services.PlayerDataService)
local TitleService = require(ServerScriptService.Server.Services.TitleService)
local CurrencyService     = require(ServerScriptService.Server.Services.CurrencyService)
local ParticipantService  = require(ServerScriptService.Server.Services.ParticipantService)
local StatueSpawnService  = require(ServerScriptService.Server.Services.StatueSpawnService)
local NotificationService = require(ServerScriptService.Server.Services.NotificationService)
local AnalyticsLogger = require(ServerScriptService.Server.Services.AnalyticsLogger)

-- MachineService reads multipliers from this module, so requiring it at
-- the top would be circular
local function getMachineService()
    return require(ServerScriptService.Server.Services.MachineService)
end

local StatueService = {}

-- id -> catalog entry, built once from the ordered list in config
local defsById = {}
for _, def in ipairs(StatueConfig.STATUES) do
    defsById[def.id] = def
end

-- Per-match snapshot, keyed by UserId (bots included):
-- { statueId, participant, active }. active turns true at the reveal;
-- until then, and for anyone not in here, every multiplier is 1.
local locked = {}
local revealThread = nil

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

function StatueService.getDef(statueId : string)
    return defsById[statueId]
end

-- Returns the player's owned set ({[id]: true}), or nil if data is not loaded
function StatueService.getOwned(player : Player)
    local data = PlayerDataService.get(player)
    return data and data.statues.owned
end

-- Returns the equipped statue id, or false if none / data not loaded
function StatueService.getEquipped(player : Player) : string | false
    local data = PlayerDataService.get(player)
    return data and data.statues.equipped or false
end

-- Sends the player everything the shop needs to render.
-- openShop asks the client to open the shop (used by the vendor prompt).
function StatueService.sendState(player : Player, openShop : boolean?)
    local data = PlayerDataService.get(player)
    if not data then return end
    StatueEvent:FireClient(player, {
        action   = "STATE",
        owned    = data.statues.owned,
        equipped = data.statues.equipped,
        balance  = CurrencyService.getBalance(player, StatueConfig.CURRENCY_ID),
        openShop = openShop == true,
    })
end

-- Buys a statue with Scrap. Returns true on success, false plus a
-- player-facing reason otherwise. Nothing changes on failure.
function StatueService.buy(player : Player, statueId : string) : (boolean, string?)
    local data = PlayerDataService.get(player)
    if not data then return false, "Your data is still loading" end

    local def = defsById[statueId]
    if not def or def.purchasable == false then
        return false, "That statue is not for sale"
    end
    if data.statues.owned[statueId] then
        return false, "You already own " .. def.name
    end
    if not CurrencyService.spend(player, StatueConfig.CURRENCY_ID, def.cost) then
        return false, "Not enough Scrap"
    end

    data.statues.owned[statueId] = true
    PlayerDataService.save(player)
    AnalyticsLogger.scrapSpent(player, def.cost, statueId)
    TitleService.refresh(player)   -- may unlock Collector
    return true, nil
end

-- Equips an owned statue, or unequips with statueId = false.
-- Takes effect at the next match start (bonuses are locked per match).
function StatueService.equip(player : Player, statueId : string | false) : (boolean, string?)
    local data = PlayerDataService.get(player)
    if not data then return false, "Your data is still loading" end

    if statueId ~= false then
        if not defsById[statueId] or not data.statues.owned[statueId] then
            return false, "You do not own that statue"
        end
    end
    if data.statues.equipped == statueId then
        return true, nil
    end

    data.statues.equipped = statueId
    PlayerDataService.save(player)
    return true, nil
end

-- ─────────────────────────────────────────
-- MATCH: LOCK, REVEAL, BONUSES
-- ─────────────────────────────────────────

-- Snapshots each participant's statue at match start. Swapping statues
-- after this point only affects the next match. Bots get the bot statue.
function StatueService.lockForMatch(participants)
    table.clear(locked)
    for _, p in ipairs(participants) do
        local statueId
        if ParticipantService.isBot(p) then
            statueId = StatueConfig.BOT_STATUE_ID
        else
            statueId = StatueService.getEquipped(p)
        end
        if statueId and defsById[statueId] then
            locked[p.UserId] = { statueId = statueId, participant = p, active = false }
        end
    end
end

-- Product of every matching effect on one statue, clamped to the effect
-- type's cap. 1 when there is nothing to apply.
local function computeMultiplier(statueId, effectType : string, machineType : string?) : number
    local def = statueId and defsById[statueId]
    if not def then return 1 end

    local value = 1
    for _, effect in ipairs(def.effects) do
        if effect.type == effectType and (effect.machineType == nil or effect.machineType == machineType) then
            value *= effect.value
        end
    end

    local cap = StatueConfig.EFFECT_CAPS[effectType] or 0
    return math.clamp(value, 1 - cap, 1 + cap)
end

-- In-match bonuses: only from the statue locked for this match, and only
-- once it has been revealed
function StatueService.getMultiplier(participant, effectType : string, machineType : string?) : number
    local record = participant and locked[participant.UserId]
    if not (record and record.active) then return 1 end
    return computeMultiplier(record.statueId, effectType, machineType)
end

-- End-of-match rewards: the statue locked at match start counts even if
-- the match ended before the reveal, so a quick match is not penalized
function StatueService.getLockedMultiplier(participant, effectType : string) : number
    local record = participant and locked[participant.UserId]
    return computeMultiplier(record and record.statueId, effectType)
end

-- Lobby rewards (like the daily claim): whatever is equipped right now
function StatueService.getEquippedMultiplier(player : Player, effectType : string) : number
    return computeMultiplier(StatueService.getEquipped(player), effectType)
end

local function revealOne(record, plotModel : Model)
    local def = defsById[record.statueId]
    if not StatueSpawnService.spawn(plotModel, def) then return end

    record.active = true
    getMachineService().recalculateIncome(record.participant)  -- income bonus shows now

    local p = record.participant
    if not ParticipantService.isHuman(p) or #def.effects == 0 then return end

    NotificationService.notify(p, "Your " .. def.name .. " has awakened: " .. def.description, "info", 5)
    local style = StatueConfig.RARITY_STYLE[def.rarity]
    if style and style.announce then
        for _, other in pairs(locked) do
            if other.participant ~= p then
                NotificationService.notify(other.participant, p.DisplayName .. "'s " .. def.name .. " has awakened", "info", 4)
            end
        end
    end
end

-- Schedules the statue reveals. plotsByUserId: { [userId] = plotModel }.
-- Plots reveal one after another so the moments do not overlap.
function StatueService.startReveals(plotsByUserId)
    StatueService.stopReveals()
    revealThread = task.spawn(function()
        task.wait(StatueConfig.REVEAL_DELAY)
        for userId, record in pairs(locked) do
            local plotModel = plotsByUserId[userId]
            if plotModel and plotModel.Parent then
                revealOne(record, plotModel)
                task.wait(StatueConfig.REVEAL_STAGGER)
            end
        end
        revealThread = nil
    end)
end

function StatueService.stopReveals()
    if revealThread and coroutine.running() ~= revealThread then
        task.cancel(revealThread)
    end
    revealThread = nil
end

-- One participant left mid-match
function StatueService.release(participant)
    locked[participant.UserId] = nil
end

-- Match over: no more bonuses, no pending reveals. Models go away with
-- the plots.
function StatueService.releaseAll()
    StatueService.stopReveals()
    table.clear(locked)
end

-- ─────────────────────────────────────────
-- INIT
-- ─────────────────────────────────────────

-- Puts a prompt on host that opens the statue shop. Used by the lobby kiosk
-- and by the Statue Hall counter (StatueHallService); both go through
-- sendState, so buying still happens only through StatueEventHandler.
function StatueService.attachShopPrompt(host : BasePart, objectText : string) : ProximityPrompt
    local PlotConfig = require(ReplicatedStorage.Shared.Config.PlotConfig)
    local prompt                 = Instance.new("ProximityPrompt")
    prompt.Name                  = "StatueShopPrompt"
    prompt.ActionText            = "Browse"
    prompt.ObjectText            = objectText
    prompt.KeyboardKeyCode       = Enum.KeyCode.E
    prompt.MaxActivationDistance = PlotConfig.VENDOR_PROMPT_DISTANCE
    prompt.HoldDuration          = PlotConfig.PROMPT_HOLD_DURATION
    prompt.RequiresLineOfSight   = false
    prompt.Parent                = host

    prompt.Triggered:Connect(function(player : Player)
        StatueService.sendState(player, true)
    end)
    return prompt
end

-- Attaches the shop prompt to Lobby.StatueVendor
function StatueService.init()
    local lobby  = workspace:FindFirstChild("Lobby")
    local vendor = lobby and lobby:FindFirstChild(StatueConfig.VENDOR_PART)
    local host   = vendor and (vendor:IsA("Model") and vendor.PrimaryPart or vendor)
    if not (host and host:IsA("BasePart")) then
        warn("StatueService: no " .. StatueConfig.VENDOR_PART .. " in Lobby; the statue shop cannot be opened")
        return
    end
    StatueService.attachShopPrompt(host, "Statues")
end

return StatueService

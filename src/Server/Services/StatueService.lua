-- StatueService.lua
-- Owns: statue ownership and the equipped statue (saved data), and every
--       rule about buying and equipping them
-- Exposes: getDef, getOwned, getEquipped, sendState, buy, equip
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

local PlayerDataService = require(ServerScriptService.Server.Services.PlayerDataService)
local CurrencyService   = require(ServerScriptService.Server.Services.CurrencyService)

local StatueService = {}

-- id -> catalog entry, built once from the ordered list in config
local defsById = {}
for _, def in ipairs(StatueConfig.STATUES) do
    defsById[def.id] = def
end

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

-- Sends the player everything the shop needs to render
function StatueService.sendState(player : Player)
    local data = PlayerDataService.get(player)
    if not data then return end
    StatueEvent:FireClient(player, {
        action   = "STATE",
        owned    = data.statues.owned,
        equipped = data.statues.equipped,
        balance  = CurrencyService.getBalance(player, StatueConfig.CURRENCY_ID),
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

return StatueService

-- GuideService.lua
-- Owns: the first-match guide: which hint a new player sees, where its
--       arrow points, and the one-time welcome reward for finishing it
-- Exposes: init
-- Saved data it uses: data.guide = { completed : boolean, veteranChecked : boolean }
-- Does not: draw anything (GuideController does), or change gameplay
--
-- The guide moves forward on PlayerMilestones (queued, machine bought...),
-- and is done when the player finishes their first match. Leaving mid-match
-- means it shows again next visit. Skip only hides it for this visit; the
-- reward still comes with the first finished match.
--
-- Double-claim safety: completed is set BEFORE the Scrap is granted, and
-- both land in the same save, so the reward can never be given twice.

local Players             = game:GetService("Players")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local RunService          = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local GuideConfig       = require(ReplicatedStorage.Shared.Config.GuideConfig)
local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)  -- Scrap's saved id
local MachineConfig     = require(ReplicatedStorage.Shared.Config.MachineConfig)
local MatchConfig       = require(ReplicatedStorage.Shared.Config.MatchConfig)
local PlotConfig        = require(ReplicatedStorage.Shared.Config.PlotConfig)
local PadState          = require(ReplicatedStorage.Shared.State.PadState)
local GuideEvent        = ReplicatedStorage.Shared.RemoteEvents.GuideEvent

local PlayerMilestones   = require(ServerScriptService.Server.Services.PlayerMilestones)
local PlayerDataService  = require(ServerScriptService.Server.Services.PlayerDataService)
local ParticipantService = require(ServerScriptService.Server.Services.ParticipantService)
local CurrencyService    = require(ServerScriptService.Server.Services.CurrencyService)
local AnalyticsLogger    = require(ServerScriptService.Server.Services.AnalyticsLogger)

-- lazy: these load the match side of the game, which reaches back here
-- through PlayerMilestones listeners at runtime, not at require time
local function getPlotManager()
    return require(ServerScriptService.Server.Managers.PlotManager)
end
local function getPlotSetup()
    return require(ServerScriptService.Server.Services.PlotSetup)
end
local function getPadService()
    return require(ServerScriptService.Server.Services.PadService)
end
local function getNotificationService()
    return require(ServerScriptService.Server.Services.NotificationService)
end

local GuideService = {}

local TEST_MODE = GuideConfig.ALWAYS_SHOW_IN_STUDIO and RunService:IsStudio()

-- Only players currently being guided have an entry.
-- [userId] = { step : string, info : {}?, skipped : boolean, eventTipShown : boolean }
local guided = {}

-- ─────────────────────────────────────────
-- TEXT AND TARGETS
-- ─────────────────────────────────────────

-- The machine a new player can afford first; the BUY arrow points at its pad
local function getStarterMachineType() : string
    local cheapest, cheapestCost = nil, math.huge
    for machineType, config in pairs(MachineConfig) do
        if config.cost < cheapestCost then
            cheapest, cheapestCost = machineType, config.cost
        end
    end
    return cheapest
end

local STARTER_MACHINE = getStarterMachineType()

local function formatWinAmount(amount : number) : string
    if amount >= 1e6 then
        return "$" .. string.format("%g", amount / 1e6) .. "M"
    end
    return "$" .. tostring(amount)
end

local function fillText(text : string) : string
    return (text
        :gsub("{machine}", STARTER_MACHINE)
        :gsub("{win}", formatWinAmount(MatchConfig.WIN_CONDITION)))
end

local function getPosition(instance : Instance?) : Vector3?
    if not instance then return nil end
    if instance:IsA("BasePart") then return instance.Position end
    if instance:IsA("Model") then return instance:GetPivot().Position end
    return nil
end

local function getPlotModel(player : Player) : Model?
    local plotId = getPlotManager().getPlotForPlayer(player)
    return plotId and getPlotSetup().getPlotModel(plotId)
end

-- The empty starter-machine pad on the player's plot closest to them
local function findStarterPad(player : Player) : Vector3?
    local plotModel = getPlotModel(player)
    local pads = getPadService().getPlayerPads(player)
    if not plotModel or not pads then return nil end

    local character = player.Character
    local from = character and character:GetPivot().Position or plotModel:GetPivot().Position

    local best, bestDistance = nil, math.huge
    for padId, pad in pairs(pads) do
        if pad.state == PadState.EMPTY and padId:match(PlotConfig.PAD_NAME_PATTERN) == STARTER_MACHINE then
            local position = getPosition(plotModel:FindFirstChild(padId, true))
            if position and (position - from).Magnitude < bestDistance then
                best, bestDistance = position, (position - from).Magnitude
            end
        end
    end
    return best
end

-- Where the arrow points for each step (nil = no arrow)
local TARGETS = {
    LOBBY = function()
        local lobby = workspace:FindFirstChild("Lobby")
        return getPosition(lobby and lobby:FindFirstChild("QueueArea"))
    end,
    BUY = findStarterPad,
    UPGRADE = function(player, info)
        local plotModel = getPlotModel(player)
        return plotModel and info and getPosition(plotModel:FindFirstChild(info.padId, true))
    end,
}

-- ─────────────────────────────────────────
-- SENDING
-- ─────────────────────────────────────────

local function setStep(player : Player, step : string, info)
    local entry = guided[player.UserId]
    if not entry then return end
    entry.step = step
    entry.info = info   -- kept so a resend can find the same target
    if entry.skipped then return end

    local def = GuideConfig.STEPS[step]
    local targetFn = TARGETS[step]
    GuideEvent:FireClient(player, {
        action    = "SHOW",
        title     = fillText(def.title),
        body      = fillText(def.body),
        target    = targetFn and targetFn(player, info) or nil,
        hideAfter = def.hideAfter,
    })
end

-- Resends the current step (the client asks once it is ready to listen)
local function resend(player : Player)
    local entry = guided[player.UserId]
    if entry then
        setStep(player, entry.step, entry.info)
    end
end

-- Finishing the first match: save completion, then grant the reward
local function complete(player : Player)
    local entry = guided[player.UserId]
    if not entry then return end
    guided[player.UserId] = nil
    GuideEvent:FireClient(player, { action = "HIDE" })

    if TEST_MODE then
        print("GuideService: test mode, would grant " .. GuideConfig.REWARD_SCRAP .. " Scrap to " .. player.Name)
        return
    end

    local data = PlayerDataService.get(player)
    if not data or data.guide.completed then return end

    data.guide.completed = true   -- recorded first (see header)
    local amount = GuideConfig.REWARD_SCRAP
    CurrencyService.add(player, DailyRewardConfig.CURRENCY_ID, amount)
    AnalyticsLogger.scrapGained(player, amount, Enum.AnalyticsEconomyTransactionType.Onboarding.Name, "FirstMatchGuide")
    PlayerDataService.save(player)

    task.delay(GuideConfig.REWARD_NOTIFY_DELAY, function()
        if player.Parent then
            getNotificationService().notify(player,
                (GuideConfig.REWARD_TEXT:gsub("{amount}", tostring(amount))), "info", 6)
        end
    end)
end

-- ─────────────────────────────────────────
-- MILESTONES
-- ─────────────────────────────────────────

local MILESTONE_HANDLERS = {
    queued = function(player)
        local entry = guided[player.UserId]
        if entry.step == "LOBBY" then setStep(player, "QUEUED") end
    end,

    leftQueue = function(player)
        local entry = guided[player.UserId]
        if entry.step == "QUEUED" then setStep(player, "LOBBY") end
    end,

    matchStarted = function(player)
        setStep(player, "BUY")
    end,

    machineBought = function(player, info)
        local entry = guided[player.UserId]
        if entry.step == "BUY" then setStep(player, "UPGRADE", info) end
    end,

    machineUpgraded = function(player)
        local entry = guided[player.UserId]
        if entry.step == "UPGRADE" then setStep(player, "GOAL") end
    end,

    eventAnnounced = function(player)
        local entry = guided[player.UserId]
        if entry.eventTipShown or entry.skipped then return end
        entry.eventTipShown = true
        local tip = GuideConfig.EVENT_TIP
        GuideEvent:FireClient(player, {
            action  = "TIP",
            title   = tip.title,
            body    = tip.body,
            seconds = tip.seconds,
        })
    end,

    matchFinished = function(player)
        complete(player)
    end,
}

-- ─────────────────────────────────────────
-- PLAYER LIFECYCLE
-- ─────────────────────────────────────────

local function onPlayerAdded(player : Player)
    local data = PlayerDataService.waitForData(player, GuideConfig.DATA_WAIT_TIMEOUT)
    if not data then return end

    -- One-time check per save: saves from before the guide existed belong
    -- to players who already know the game. Checked once, so a brand-new
    -- player who earns XP (a daily claim) and leaves mid-match still gets
    -- the guide next visit.
    if not data.guide.veteranChecked then
        data.guide.veteranChecked = true
        if data.progression.xp > 0 or data.savedWins > 0 then
            data.guide.completed = true
        end
        PlayerDataService.save(player)
    end

    if data.guide.completed and not TEST_MODE then return end
    if guided[player.UserId] then return end

    guided[player.UserId] = { step = "LOBBY", skipped = false, eventTipShown = false }
    setStep(player, "LOBBY")
end

local function onClientEvent(player : Player, payload)
    if typeof(payload) ~= "table" then return end
    if payload.action == "READY" then
        resend(player)
    elseif payload.action == "SKIP" then
        local entry = guided[player.UserId]
        if entry then
            entry.skipped = true
            GuideEvent:FireClient(player, { action = "HIDE" })
        end
    end
end

function GuideService.init()
    PlayerMilestones.connect(function(name, player, info)
        local handler = MILESTONE_HANDLERS[name]
        if handler and ParticipantService.isHuman(player) and guided[player.UserId] then
            handler(player, info)
        end
    end)

    GuideEvent.OnServerEvent:Connect(onClientEvent)

    Players.PlayerAdded:Connect(onPlayerAdded)
    Players.PlayerRemoving:Connect(function(player)
        guided[player.UserId] = nil
    end)
    for _, player in ipairs(Players:GetPlayers()) do
        task.spawn(onPlayerAdded, player)
    end
end

return GuideService

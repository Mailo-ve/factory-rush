-- AnalyticsLogger.lua
-- Owns: every call to Roblox's AnalyticsService, so event names, step
--       numbers and currency names are defined once
-- Exposes: init, scrapGained, scrapSpent, itemGained, keyUsed
--          (progress steps come in through PlayerMilestones, not direct calls)
-- Does not: change gameplay or saved data. Callers log only after the
--           action actually succeeded (a failed purchase is not logged).
--
-- AnalyticsService sends nothing from Studio, only from the published game;
-- the charts show up in Creator Hub > Analytics about a day later. In Studio
-- this prints each event instead (PRINT_IN_STUDIO), so a playtest shows what
-- would be sent.
--
-- What gets tracked:
--   Onboarding funnel (each player once, ever): where new players stop.
--   "Match" funnel (every match): how far players get within one match.
--   Economy: where Scrap and Disaster Keys come from and where they go.
-- Joins, session length, D1/D7 retention and Robux revenue are already
-- tracked by Roblox's built-in dashboards, so they are not logged here.

local AnalyticsService = game:GetService("AnalyticsService")
local HttpService      = game:GetService("HttpService")
local Players          = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService       = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local ParticipantService = require(ServerScriptService.Server.Services.ParticipantService)
local PlayerMilestones   = require(ServerScriptService.Server.Services.PlayerMilestones)
local DailyRewardConfig  = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)  -- Scrap's saved id

local function getCurrencyService()
    return require(ServerScriptService.Server.Services.CurrencyService)
end
local function getInventoryService()
    return require(ServerScriptService.Server.Services.InventoryService)
end

local AnalyticsLogger = {}

local PRINT_IN_STUDIO = true
local IS_STUDIO = RunService:IsStudio()

-- Step numbers are permanent: the dashboard keeps history per number, so
-- new steps go at the end instead of renumbering.
local ONBOARDING = {
    JOINED         = { 1, "Joined" },
    QUEUED         = { 2, "Joined the queue" },
    MATCH_STARTED  = { 3, "First match started" },
    MACHINE_BOUGHT = { 4, "Bought a machine" },
    UPGRADED       = { 5, "Upgraded a machine" },
    FINISHED       = { 6, "Finished a match" },
    SECOND_MATCH   = { 7, "Started a second match" },
}

local MATCH_FUNNEL = "Match"
local MATCH = {
    STARTED        = { 1, "Started" },
    MACHINE_BOUGHT = { 2, "Bought a machine" },
    UPGRADED       = { 3, "Upgraded a machine" },
    FINISHED       = { 4, "Finished" },
    WON            = { 5, "Won" },
}

-- currency names in the Economy dashboard; renaming later splits the charts
local SCRAP = "Scrap"
local KEYS  = "DisasterKey"   -- also the item name in saved data

-- per player, this server session only. Funnels ignore repeats anyway;
-- these just avoid spending the rate limit on them.
local state = {}   -- [userId] = { onboarded = {[step]=true}, matchId, matchSteps = {[step]=true}, matchesStarted }

local function isRealPlayer(player) : boolean
    return typeof(player) == "Instance" and player:IsA("Player") and ParticipantService.isHuman(player)
end

local function stateOf(player : Player)
    local s = state[player.UserId]
    if not s then
        s = { onboarded = {}, matchId = nil, matchSteps = {}, matchesStarted = 0 }
        state[player.UserId] = s
    end
    return s
end

-- Analytics must never break gameplay, so every call is protected
local function send(description : string, fn)
    if IS_STUDIO then
        if PRINT_IN_STUDIO then print("[Analytics] " .. description) end
        return
    end
    local ok, err = pcall(fn)
    if not ok then
        warn("AnalyticsLogger: " .. description .. " failed: " .. tostring(err))
    end
end

local function onboardingStep(player : Player, step)
    local s = stateOf(player)
    if s.onboarded[step[1]] then return end
    s.onboarded[step[1]] = true
    send(player.Name .. " onboarding " .. step[1] .. " " .. step[2], function()
        AnalyticsService:LogOnboardingFunnelStepEvent(player, step[1], step[2])
    end)
end

local function matchStep(player : Player, step)
    local s = stateOf(player)
    if not s.matchId or s.matchSteps[step[1]] then return end
    s.matchSteps[step[1]] = true
    local sessionId = player.UserId .. ":" .. s.matchId
    send(player.Name .. " match " .. step[1] .. " " .. step[2], function()
        AnalyticsService:LogFunnelStepEvent(player, MATCH_FUNNEL, sessionId, step[1], step[2])
    end)
end

local function economy(player : Player, flow, currency : string, amount : number, balance : number, transactionType : string, sku : string?)
    if amount <= 0 then return end
    send(string.format("%s %s %s %d (now %d) %s %s", player.Name, flow.Name, currency, amount, balance,
        transactionType, sku or ""), function()
        AnalyticsService:LogEconomyEvent(player, flow, currency, amount, balance, transactionType, sku)
    end)
end

-- ─────────────────────────────────────────
-- PROGRESS EVENTS (one handler per PlayerMilestones name; see init)
-- ─────────────────────────────────────────

local MILESTONE_HANDLERS = {
    queued = function(player)
        onboardingStep(player, ONBOARDING.QUEUED)
    end,

    matchStarted = function(player)
        local s = stateOf(player)
        -- the funnel session id only has to be unique per player, so each
        -- player gets their own id for this match
        s.matchId = HttpService:GenerateGUID(false)
        s.matchSteps = {}
        s.matchesStarted += 1
        onboardingStep(player, ONBOARDING.MATCH_STARTED)
        if s.matchesStarted >= 2 then
            onboardingStep(player, ONBOARDING.SECOND_MATCH)
        end
        matchStep(player, MATCH.STARTED)
    end,

    machineBought = function(player)
        onboardingStep(player, ONBOARDING.MACHINE_BOUGHT)
        matchStep(player, MATCH.MACHINE_BOUGHT)
    end,

    machineUpgraded = function(player)
        onboardingStep(player, ONBOARDING.UPGRADED)
        matchStep(player, MATCH.UPGRADED)
    end,

    -- Only for players still in when the match ended (leavers just stop
    -- progressing, which is what the funnel shows)
    matchFinished = function(player, info)
        onboardingStep(player, ONBOARDING.FINISHED)
        matchStep(player, MATCH.FINISHED)
        if info.isWinner then
            matchStep(player, MATCH.WON)
        end
    end,
}

-- ─────────────────────────────────────────
-- ECONOMY EVENTS (call after the change is applied)
-- transactionType: an Enum.AnalyticsEconomyTransactionType name such as
-- "Gameplay", "TimedReward", "IAP" or "Shop"; sku names the specific source.
-- ─────────────────────────────────────────

function AnalyticsLogger.scrapGained(player : Player, amount : number, transactionType : string, sku : string?)
    if not isRealPlayer(player) then return end
    economy(player, Enum.AnalyticsEconomyFlowType.Source, SCRAP, amount,
        getCurrencyService().getBalance(player, DailyRewardConfig.CURRENCY_ID), transactionType, sku)
end

function AnalyticsLogger.scrapSpent(player : Player, amount : number, sku : string?)
    if not isRealPlayer(player) then return end
    economy(player, Enum.AnalyticsEconomyFlowType.Sink, SCRAP, amount,
        getCurrencyService().getBalance(player, DailyRewardConfig.CURRENCY_ID), Enum.AnalyticsEconomyTransactionType.Shop.Name, sku)
end

-- Any granted item can be passed; only Disaster Keys are tracked for now
function AnalyticsLogger.itemGained(player : Player, itemName : string, amount : number, transactionType : string, sku : string?)
    if itemName ~= KEYS or not isRealPlayer(player) then return end
    economy(player, Enum.AnalyticsEconomyFlowType.Source, KEYS, amount,
        getInventoryService().getItemCount(player, KEYS), transactionType, sku)
end

function AnalyticsLogger.keyUsed(player : Player, effectType : string)
    if not isRealPlayer(player) then return end
    economy(player, Enum.AnalyticsEconomyFlowType.Sink, KEYS, 1,
        getInventoryService().getItemCount(player, KEYS), Enum.AnalyticsEconomyTransactionType.Gameplay.Name, effectType)
end

-- ─────────────────────────────────────────
-- INIT
-- ─────────────────────────────────────────

function AnalyticsLogger.init()
    PlayerMilestones.connect(function(name, player, info)
        local handler = MILESTONE_HANDLERS[name]
        if handler and isRealPlayer(player) then
            handler(player, info)
        end
    end)

    local function onPlayerAdded(player : Player)
        onboardingStep(player, ONBOARDING.JOINED)
    end
    Players.PlayerAdded:Connect(onPlayerAdded)
    Players.PlayerRemoving:Connect(function(player)
        state[player.UserId] = nil
    end)
    for _, player in ipairs(Players:GetPlayers()) do
        onPlayerAdded(player)
    end
end

return AnalyticsLogger

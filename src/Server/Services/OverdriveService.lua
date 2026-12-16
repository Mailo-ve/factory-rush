-- OverdriveService.lua
-- Owns: each participant's Overdrive level for the current match, its
--       price, and the purchase rule
-- Exposes: getLevel, getNextCost, getMultiplier, purchase, sendState,
--          removePlayer, clearAll
-- Does not: validate client payloads (MachineEventHandler does), build UI,
--           or save anything (levels reset every match)
--
-- Overdrive is the late-game money sink: once every machine is bought,
-- players can keep investing in +income levels with rising prices.
-- The win is on money earned, so spending never sets anyone back: spare cash
-- is always worth putting here once there is no better machine or upgrade to buy.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local OverdriveConfig = require(ReplicatedStorage.Shared.Config.OverdriveConfig)
local MachineEvent    = ReplicatedStorage.Shared.RemoteEvents.MachineEvent

local ParticipantService = require(ServerScriptService.Server.Services.ParticipantService)

-- Lazy: MachineService reads getMultiplier from here, so top-level
-- requires of these would be circular
local function getEconomyService()
    return require(ServerScriptService.Server.Services.EconomyService)
end
local function getMachineService()
    return require(ServerScriptService.Server.Services.MachineService)
end
local function getMatchStatsService()
    return require(ServerScriptService.Server.Services.MatchStatsService)
end

local OverdriveService = {}

local levels = {}   -- [userId] = level bought this match (missing = 0)

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

function OverdriveService.getLevel(participant) : number
    return levels[participant.UserId] or 0
end

-- Price of the next level, or nil when already at MAX_LEVEL
function OverdriveService.getNextCost(participant) : number?
    local level = OverdriveService.getLevel(participant)
    if level >= OverdriveConfig.MAX_LEVEL then return nil end
    local raw = OverdriveConfig.BASE_COST * OverdriveConfig.COST_GROWTH ^ level
    local step = OverdriveConfig.COST_ROUNDING
    return math.floor(raw / step) * step
end

-- Multiplier on the participant's total income (1 at level 0)
function OverdriveService.getMultiplier(participant) : number
    return 1 + OverdriveConfig.INCOME_BONUS_PER_LEVEL * OverdriveService.getLevel(participant)
end

-- Tells a human player their current level and the next price
function OverdriveService.sendState(participant)
    ParticipantService.fireClient(MachineEvent, participant, {
        action   = "OVERDRIVE_STATE",
        level    = OverdriveService.getLevel(participant),
        nextCost = OverdriveService.getNextCost(participant),
    })
end

-- Buys one level. The caller must make sure the participant is in the
-- current match. Returns true on success, false plus a reason otherwise.
function OverdriveService.purchase(participant) : (boolean, string?)
    local cost = OverdriveService.getNextCost(participant)
    if not cost then
        return false, "Overdrive is at max level"
    end

    -- deductMoney checks the balance and changes nothing if it is short
    if not getEconomyService().deductMoney(participant, cost) then
        return false, "cannot afford Overdrive (costs " .. cost .. ")"
    end

    levels[participant.UserId] = OverdriveService.getLevel(participant) + 1
    getMatchStatsService().recordPurchase(participant, "overdrive", cost)
    getMachineService().recalculateIncome(participant)
    return true, nil
end

-- One participant left the match
function OverdriveService.removePlayer(participant)
    levels[participant.UserId] = nil
end

-- New match: everyone starts at level 0
function OverdriveService.clearAll()
    table.clear(levels)
end

return OverdriveService

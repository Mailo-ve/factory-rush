-- MatchStatsService.lua
-- Owns: pacing numbers for the current match (when people buy, how fast
--       money grows, how the match ended), printed as a summary at the end
-- Exposes: begin, recordPurchase, removeParticipant, finish
-- Does not: change gameplay, save anything, or run outside Studio
--           (it is a balancing tool; MatchConfig.LOG_MATCH_STATS turns it off)

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local RunService          = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local MatchConfig = require(ReplicatedStorage.Shared.Config.MatchConfig)

local ParticipantService = require(ServerScriptService.Server.Services.ParticipantService)

-- EconomyService is required lazily: MachineService reports purchases
-- here, and EconomyService sits in the same dependency chain
local function getEconomyService()
    return require(ServerScriptService.Server.Services.EconomyService)
end

local MatchStatsService = {}

local ENABLED = MatchConfig.LOG_MATCH_STATS and RunService:IsStudio()

local match = nil          -- nil when no match is being tracked
local sampleThread = nil

local function elapsed() : number
    return os.clock() - match.startedAt
end

local function formatTime(seconds : number?) : string
    if not seconds then return "-" end
    seconds = math.floor(seconds)
    return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function formatMoney(amount : number) : string
    if amount >= 1e6 then return string.format("%.2fM", amount / 1e6) end
    if amount >= 1e3 then return string.format("%.1fk", amount / 1e3) end
    return tostring(math.floor(amount))
end

local function stopSampling()
    if sampleThread and coroutine.running() ~= sampleThread then
        task.cancel(sampleThread)
    end
    sampleThread = nil
end

-- One money and income reading per participant still in the match
local function takeSample()
    local EconomyService = getEconomyService()
    for _, record in pairs(match.participants) do
        if record.active then
            table.insert(record.samples, {
                money  = EconomyService.getMoney(record.participant),
                income = EconomyService.getIncome(record.participant),
            })
        end
    end
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Starts tracking a match. Call after every participant's economy exists.
function MatchStatsService.begin(participants)
    if not ENABLED then return end
    stopSampling()

    match = { startedAt = os.clock(), participants = {} }
    for _, p in ipairs(participants) do
        match.participants[p.UserId] = {
            participant   = p,
            name          = p.DisplayName,
            isBot         = ParticipantService.isBot(p),
            active        = true,
            purchases     = 0,
            upgrades      = 0,
            spent         = 0,
            lastPurchaseAt = nil,
            lastUpgradeAt  = nil,
            overdrives    = 0,
            lastOverdriveAt = nil,
            samples       = {},             -- one per STATS_SAMPLE_INTERVAL
        }
    end

    sampleThread = task.spawn(function()
        while match do
            task.wait(MatchConfig.STATS_SAMPLE_INTERVAL)
            if match then takeSample() end
        end
    end)
end

-- kind: "machine", "upgrade" or "overdrive". Called by MachineService
-- and OverdriveService after a purchase succeeds.
function MatchStatsService.recordPurchase(participant, kind : string, cost : number)
    local record = match and match.participants[participant.UserId]
    if not record then return end

    record.spent += cost
    if kind == "upgrade" then
        record.upgrades += 1
        record.lastUpgradeAt = elapsed()
    elseif kind == "overdrive" then
        record.overdrives += 1
        record.lastOverdriveAt = elapsed()
    else
        record.purchases += 1
        record.lastPurchaseAt = elapsed()
    end
end

-- Prints the summary and stops tracking. winner is nil on a timeout.
-- Call before the participants' economy is cleaned up.
function MatchStatsService.finish(winner)
    if not match then return end
    stopSampling()

    local EconomyService = getEconomyService()
    local duration = elapsed()
    local lines = {
        string.format("==== MATCH STATS: %s after %s (cap %s, win at %s) ====",
            winner and ("won by " .. winner.DisplayName) or "time limit",
            formatTime(duration), formatTime(MatchConfig.MATCH_DURATION),
            formatMoney(MatchConfig.WIN_CONDITION)),
    }

    for _, r in pairs(match.participants) do
        local final  = r.active and EconomyService.getMoney(r.participant) or nil
        local income = r.active and EconomyService.getIncome(r.participant) or nil
        local earned = final and (final + r.spent - MatchConfig.STARTING_MONEY)

        table.insert(lines, string.format(
            "%s%s: final %s, income %s/s, earned %s, spent %s | machines %d (last %s), upgrades %d (last %s), overdrive Lv %d (last %s)%s",
            r.name, r.isBot and " [bot]" or "",
            final and formatMoney(final) or "-", income and formatMoney(income) or "-",
            earned and formatMoney(earned) or "-", formatMoney(r.spent),
            r.purchases, formatTime(r.lastPurchaseAt),
            r.upgrades, formatTime(r.lastUpgradeAt),
            r.overdrives, formatTime(r.lastOverdriveAt),
            r.active and "" or " (left early)"))

        local curve = {}
        for i, s in ipairs(r.samples) do
            table.insert(curve, string.format("%s %s (%s/s)",
                formatTime(i * MatchConfig.STATS_SAMPLE_INTERVAL), formatMoney(s.money), formatMoney(s.income)))
        end
        if #curve > 0 then
            table.insert(lines, "    " .. table.concat(curve, ", "))
        end
    end

    print(table.concat(lines, "\n"))
    match = nil
end

-- A participant left mid-match: keep what they did, stop sampling them
function MatchStatsService.removeParticipant(participant)
    local record = match and match.participants[participant.UserId]
    if record then record.active = false end
end

return MatchStatsService

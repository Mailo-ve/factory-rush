-- OverclockService.lua
-- Owns: Overclock for the current match. Which machine type each
--       participant has overclocked, its cooldown, and the wear it leaves.
-- Exposes: start, getMultiplier, getState, removePlayer, clearAll
-- Does not: build UI or validate client payloads (KeyMachineEventHandler
--           and KeyMachineService do), or draw anything (it tags models;
--           OverclockController draws, SprintController reads the speed)
--
-- MachineService.recalculateIncome multiplies the overclocked type by
-- getMultiplier. Numbers: OverclockConfig. Resets every match; nothing saved.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local OverclockConfig = require(ReplicatedStorage.Shared.Config.OverclockConfig)
local SabotageConfig  = require(ReplicatedStorage.Shared.Config.SabotageConfig)
local PadState        = require(ReplicatedStorage.Shared.State.PadState)

-- Lazy: MachineService reads getMultiplier from here (circular otherwise)
local function getMachineService()
    return require(ServerScriptService.Server.Services.MachineService)
end
local function getMachineSpawnService()
    return require(ServerScriptService.Server.Services.MachineSpawnService)
end
local function getPadService()
    return require(ServerScriptService.Server.Services.PadService)
end
local function getSabotageService()
    return require(ServerScriptService.Server.Services.SabotageService)
end
local function getNotificationService()
    return require(ServerScriptService.Server.Services.NotificationService)
end

local OverclockService = {}

-- the player attribute SprintController multiplies walk speed by
OverclockService.SPEED_ATTRIBUTE = "SpeedBoost"

local active        = {}   -- [userId] = { machineType, endsAt, thread }
local cooldownUntil = {}   -- [userId] = os.clock()

local function secondsLeft(untilTime : number?) : number
    return untilTime and math.max(0, untilTime - os.clock()) or 0
end

-- Only a real Player has a character speed to change (bots are tables)
local function setSpeed(participant, multiplier : number?)
    if typeof(participant) == "Instance" then
        participant:SetAttribute(OverclockService.SPEED_ATTRIBUTE, multiplier)
    end
end

local function runningCounts(participant) : {[string]: number}
    local counts = {}
    for _, record in pairs(getPadService().getPlayerPads(participant) or {}) do
        if record.state == PadState.ACTIVE and record.machineType then
            counts[record.machineType] = (counts[record.machineType] or 0) + 1
        end
    end
    return counts
end

-- Ends one Overclock: the boost stops and the machines pay for it
local function finish(participant)
    local entry = active[participant.UserId]
    if not entry then return end
    active[participant.UserId] = nil
    if entry.thread and coroutine.running() ~= entry.thread then
        task.cancel(entry.thread)
    end

    local machineType = entry.machineType
    setSpeed(participant, nil)
    getMachineSpawnService().setTypeTag(participant, machineType, OverclockConfig.TAG, false)

    local Pads, Spawn = getPadService(), getMachineSpawnService()
    local burnt = 0
    for _, result in ipairs(Pads.wearMachinesOfType(participant, machineType,
        OverclockConfig.WEAR, OverclockConfig.BURNOUT_CHANCE))
    do
        if result.burnt then burnt += 1 end
        Spawn.updateEfficiencyDisplay(participant, result.padId, Pads.getEfficiency(participant, result.padId))
    end
    getMachineService().recalculateIncome(participant)

    local text = "Overclock over. Your " .. machineType .. "s are worn"
    if burnt > 0 then
        text ..= " and " .. burnt .. " burnt out!"
    end
    getNotificationService().notify(participant, text, burnt > 0 and "error" or "info", 4)
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Income multiplier for one machine type (1 unless it is overclocked)
function OverclockService.getMultiplier(participant, machineType : string) : number
    local entry = active[participant.UserId]
    if entry and entry.machineType == machineType then
        return OverclockConfig.INCOME_MULTIPLIER
    end
    return 1
end

-- For the Chaos Console window
function OverclockService.getState(participant)
    local entry = active[participant.UserId]
    return {
        cooldown   = secondsLeft(cooldownUntil[participant.UserId]),
        activeType = entry and entry.machineType or false,
        activeLeft = entry and secondsLeft(entry.endsAt) or 0,
        machines   = runningCounts(participant),
    }
end

-- Overclocks one of the participant's own machine types.
-- Returns true, or false and a reason they can read.
function OverclockService.start(participant, machineType : string) : (boolean, string?)
    if not SabotageConfig.ENABLED then return false, "Overclock is off" end
    if not getPadService().getPlayerPads(participant) then return false, "You are not in a match" end
    if active[participant.UserId] then return false, "Already overclocking" end
    local cooldown = secondsLeft(cooldownUntil[participant.UserId])
    if cooldown > 0 then
        return false, "Overclock is cooling down (" .. math.ceil(cooldown) .. "s)"
    end
    if (runningCounts(participant)[machineType] or 0) == 0 then
        return false, "You have no " .. machineType .. "s running"
    end
    if getSabotageService().isFrozen(participant, machineType) then
        return false, "Thaw your " .. machineType .. "s first"
    end

    local now = os.clock()
    cooldownUntil[participant.UserId] = now + OverclockConfig.COOLDOWN
    active[participant.UserId] = {
        machineType = machineType,
        endsAt      = now + OverclockConfig.SECONDS,
        thread      = task.delay(OverclockConfig.SECONDS, function()
            finish(participant)
        end),
    }
    setSpeed(participant, OverclockConfig.SPEED_MULTIPLIER)
    getMachineSpawnService().setTypeTag(participant, machineType, OverclockConfig.TAG, true)
    getMachineService().recalculateIncome(participant)

    getNotificationService().notify(participant, machineType .. "s overclocked: +"
        .. math.floor((OverclockConfig.INCOME_MULTIPLIER - 1) * 100 + 0.5) .. "% income and faster legs for "
        .. OverclockConfig.SECONDS .. "s", "info")
    return true, nil
end

function OverclockService.removePlayer(participant)
    local entry = active[participant.UserId]
    if entry and entry.thread and coroutine.running() ~= entry.thread then
        task.cancel(entry.thread)
    end
    active[participant.UserId] = nil
    cooldownUntil[participant.UserId] = nil
    setSpeed(participant, nil)
end

-- Match over: no wear is applied, the plots are going away anyway
function OverclockService.clearAll()
    for userId, entry in pairs(active) do
        if entry.thread and coroutine.running() ~= entry.thread then
            task.cancel(entry.thread)
        end
        local player = game:GetService("Players"):GetPlayerByUserId(userId)
        if player then setSpeed(player, nil) end
    end
    active = {}
    cooldownUntil = {}
end

return OverclockService

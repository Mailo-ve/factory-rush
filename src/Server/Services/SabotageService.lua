-- SabotageService.lua
-- Owns: PvP for the current match. Who can hit whom (lock, shields, last
--       place, cooldowns), which machine types are frozen right now, and
--       what Freeze and Break do.
-- Exposes: beginMatch, removePlayer, clearAll, isFrozen, getFrozenTypes,
--          freeze, breakMachines, thaw, alarmOwner, checkMove,
--          getCooldownLeft, getLockLeft, getTargets
-- Does not: build UI, validate client payloads (KeyMachineEventHandler
--           does), draw anything (it tags models; FreezeController draws),
--           or decide what bots do (BotManager does)
--
-- Two moves (docs/PVP_SPEC.md):
--   Freeze  from your own Chaos Console. One machine type on the target plot
--           earns nothing for a few seconds (MachineService reads isFrozen),
--           and the target's character is held for a moment.
--   Break   hold E on a rival's machine at their plot. Every machine of that
--           type breaks down and has to be repaired as usual.
-- Everything resets every match; nothing is saved.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local SabotageConfig     = require(ReplicatedStorage.Shared.Config.SabotageConfig)
local PadState           = require(ReplicatedStorage.Shared.State.PadState)
local ParticipantService = require(ServerScriptService.Server.Services.ParticipantService)

-- Lazy: MachineService reads isFrozen from here, so top-level requires of
-- these would be circular
local function getMachineService()
    return require(ServerScriptService.Server.Services.MachineService)
end
local function getMachineSpawnService()
    return require(ServerScriptService.Server.Services.MachineSpawnService)
end
local function getPadService()
    return require(ServerScriptService.Server.Services.PadService)
end
local function getEconomyService()
    return require(ServerScriptService.Server.Services.EconomyService)
end
local function getEventManager()
    return require(ServerScriptService.Server.Managers.EventManager)
end
local function getBotAvatarService()
    return require(ServerScriptService.Server.Services.BotAvatarService)
end
local function getNotificationService()
    return require(ServerScriptService.Server.Services.NotificationService)
end

local SabotageService = {}

-- Each move's own cooldown, and its name in messages
local MOVES = {
    FREEZE = { cooldown = SabotageConfig.FREEZE_COOLDOWN, label = "Freeze" },
    BREAK  = { cooldown = SabotageConfig.BREAK_COOLDOWN,  label = "Break" },
}

-- ─────────────────────────────────────────
-- PRIVATE STATE
-- ─────────────────────────────────────────

local matchStartedAt = nil   -- os.clock() at beginMatch; nil outside a match
local participants   = {}    -- [userId] = participant (Player or bot table)
local frozen         = {}    -- [userId] = { [machineType] = thaw thread }
local shieldUntil    = {}    -- [userId] = os.clock() when their shield ends
local cooldownUntil  = {}    -- [move] = { [userId] = os.clock() when it is ready again }
local lastAlarm      = {}    -- [userId] = os.clock() of the last "someone is breaking" notice
local stuckRoots     = {}    -- [rootPart] = thread that lets the character go

-- ─────────────────────────────────────────
-- PRIVATE HELPERS
-- ─────────────────────────────────────────

local function secondsLeft(untilTime : number?) : number
    if not untilTime then return 0 end
    return math.max(0, untilTime - os.clock())
end

local function pluralName(machineType : string) : string
    return machineType .. "s"
end

local function cancel(thread)
    if thread and coroutine.running() ~= thread then
        task.cancel(thread)
    end
end

-- [machineType] = how many of that type are running on the plot
local function activeCounts(participant) : {[string]: number}
    local counts = {}
    local pads = getPadService().getPlayerPads(participant)
    if not pads then return counts end
    for _, record in pairs(pads) do
        if record.state == PadState.ACTIVE and record.machineType then
            counts[record.machineType] = (counts[record.machineType] or 0) + 1
        end
    end
    return counts
end

-- True when this participant has the least money earned in a match of 3+.
-- With two players, protecting last place would protect the only target.
local function isLastPlace(participant) : boolean
    if not SabotageConfig.PROTECT_LAST_PLACE then return false end
    local Economy = getEconomyService()
    local count, lowest = 0, math.huge
    for _, other in pairs(participants) do
        count += 1
        lowest = math.min(lowest, Economy.getEarned(other))
    end
    return count >= 3 and Economy.getEarned(participant) <= lowest
end

local function rootPartOf(participant) : BasePart?
    if ParticipantService.isBot(participant) then
        return getBotAvatarService().getRootPart(participant)
    end
    local character = participant.Character
    return character and character:FindFirstChild("HumanoidRootPart")
end

-- Anchors the target's character for a moment. Skipped while an event that
-- can kill is announced or running, so a freeze can never cause a death.
local function freezeCharacter(participant)
    if getEventManager().isHazardNear() then return end
    local root = rootPartOf(participant)
    if not root or stuckRoots[root] or root.Anchored then return end

    local character = root.Parent
    root.Anchored = true
    character:AddTag(SabotageConfig.FROZEN_TAG)

    -- a Roblox character's physics are run by its own player's device;
    -- Anchored is a property the server owns, so this still holds them
    stuckRoots[root] = task.delay(SabotageConfig.CHARACTER_FREEZE_SECONDS, function()
        stuckRoots[root] = nil
        if root.Parent then
            root.Anchored = false
        end
        if character.Parent then
            character:RemoveTag(SabotageConfig.FROZEN_TAG)
        end
    end)
end

local function releaseAllCharacters()
    for root, thread in pairs(stuckRoots) do
        cancel(thread)
        if root.Parent then
            root.Anchored = false
            root.Parent:RemoveTag(SabotageConfig.FROZEN_TAG)
        end
    end
    stuckRoots = {}
end

-- Ends one freeze: forgets it, untags the models, recounts income
local function endFreeze(participant, machineType : string)
    local byType = frozen[participant.UserId]
    local thread = byType and byType[machineType]
    if not thread then return end

    byType[machineType] = nil
    cancel(thread)
    getMachineSpawnService().setFrozen(participant, machineType, false)
    getMachineService().recalculateIncome(participant)
end

-- A move landed: start the attacker's cooldown and the target's shield
local function recordHit(attacker, targetUserId : number, move : string)
    local now = os.clock()
    cooldownUntil[move] = cooldownUntil[move] or {}
    cooldownUntil[move][attacker.UserId] = now + MOVES[move].cooldown
    shieldUntil[targetUserId] = now + SabotageConfig.SHIELD_SECONDS
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Called by MatchManager when a match starts, with everyone in it
function SabotageService.beginMatch(players : {any})
    SabotageService.clearAll()
    matchStartedAt = os.clock()
    for _, participant in ipairs(players) do
        participants[participant.UserId] = participant
    end
end

-- A participant leaving the match (or the match ending for them)
function SabotageService.removePlayer(participant)
    local userId = participant.UserId
    for _, thread in pairs(frozen[userId] or {}) do
        cancel(thread)
    end
    frozen[userId]       = nil
    participants[userId] = nil
    shieldUntil[userId]  = nil
    lastAlarm[userId]    = nil
    for _, byUser in pairs(cooldownUntil) do
        byUser[userId] = nil
    end
end

-- Match over: cancel every timer and let every character go
function SabotageService.clearAll()
    for _, byType in pairs(frozen) do
        for _, thread in pairs(byType) do
            cancel(thread)
        end
    end
    releaseAllCharacters()
    matchStartedAt = nil
    participants   = {}
    frozen         = {}
    shieldUntil    = {}
    cooldownUntil  = {}
    lastAlarm      = {}
end

function SabotageService.isFrozen(participant, machineType : string) : boolean
    local byType = frozen[participant.UserId]
    return byType ~= nil and byType[machineType] ~= nil
end

-- The machine types frozen on this participant's plot right now
function SabotageService.getFrozenTypes(participant) : {string}
    local list = {}
    for machineType in pairs(frozen[participant.UserId] or {}) do
        table.insert(list, machineType)
    end
    return list
end

-- move: "FREEZE" (default) or "BREAK"
function SabotageService.getCooldownLeft(participant, move : string?) : number
    local byUser = cooldownUntil[move or "FREEZE"]
    return secondsLeft(byUser and byUser[participant.UserId])
end

-- Seconds until PvP opens this match (0 once it is open)
function SabotageService.getLockLeft() : number
    if not matchStartedAt then return 0 end
    return secondsLeft(matchStartedAt + SabotageConfig.MATCH_LOCK_SECONDS)
end

-- Every rule both moves share. Returns the target, or nil and a reason the
-- attacker can read. Bots ask this too, before they walk anywhere.
function SabotageService.checkMove(attacker, targetUserId : number, machineType : string, move : string)
    if not SabotageConfig.ENABLED then return nil, "PvP is off" end
    if not matchStartedAt or not participants[attacker.UserId] then
        return nil, "You are not in a match"
    end
    local target = participants[targetUserId]
    if not target or targetUserId == attacker.UserId then
        return nil, "That player is not in this match"
    end
    if SabotageService.getLockLeft() > 0 then
        return nil, "PvP opens in " .. math.ceil(SabotageService.getLockLeft()) .. "s"
    end
    local cooldown = SabotageService.getCooldownLeft(attacker, move)
    if cooldown > 0 then
        return nil, MOVES[move].label .. " is recharging (" .. math.ceil(cooldown) .. "s)"
    end
    if secondsLeft(shieldUntil[targetUserId]) > 0 then
        return nil, target.DisplayName .. " is shielded"
    end
    if isLastPlace(target) then
        return nil, target.DisplayName .. " is in last place"
    end
    if (activeCounts(target)[machineType] or 0) == 0 then
        return nil, target.DisplayName .. " has no " .. pluralName(machineType) .. " running"
    end
    return target, nil
end

-- Everyone this attacker could aim at, for the Chaos Console window and bots:
-- { userId, name, earned, shield (seconds), lastPlace, machines = { [type] = count } }
function SabotageService.getTargets(attacker) : {any}
    local Economy = getEconomyService()
    local list = {}
    for userId, participant in pairs(participants) do
        if userId ~= attacker.UserId then
            table.insert(list, {
                userId    = userId,
                name      = participant.DisplayName,
                earned    = Economy.getEarned(participant),
                shield    = secondsLeft(shieldUntil[userId]),
                lastPlace = isLastPlace(participant),
                machines  = activeCounts(participant),
            })
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- Freezes every running machine of one type on the target's plot.
-- Returns true, or false and a reason the attacker can read.
function SabotageService.freeze(attacker, targetUserId : number, machineType : string) : (boolean, string?)
    local target, reason = SabotageService.checkMove(attacker, targetUserId, machineType, "FREEZE")
    if not target then return false, reason end
    recordHit(attacker, targetUserId, "FREEZE")

    frozen[targetUserId] = frozen[targetUserId] or {}
    frozen[targetUserId][machineType] = task.delay(SabotageConfig.FREEZE_SECONDS, function()
        endFreeze(target, machineType)
    end)
    getMachineSpawnService().setFrozen(target, machineType, true)
    getMachineService().recalculateIncome(target)
    freezeCharacter(target)

    getNotificationService().notify(target, attacker.DisplayName .. " froze your "
        .. pluralName(machineType) .. "! Hold E on one to thaw them.", "error", 5)
    getNotificationService().notify(attacker, "Froze " .. target.DisplayName .. "'s "
        .. pluralName(machineType) .. " for " .. SabotageConfig.FREEZE_SECONDS .. "s", "info")
    return true, nil
end

-- Breaks down every running machine of one type on the target's plot. They
-- stay broken until the owner repairs each one (the normal repair hold).
function SabotageService.breakMachines(attacker, targetUserId : number, machineType : string) : (boolean, string?)
    local target, reason = SabotageService.checkMove(attacker, targetUserId, machineType, "BREAK")
    if not target then return false, reason end
    recordHit(attacker, targetUserId, "BREAK")

    -- broken beats frozen: thaw first so the prompt reads "repair"
    endFreeze(target, machineType)
    local Pads  = getPadService()
    local Spawn = getMachineSpawnService()
    for _, padId in ipairs(Pads.breakMachinesOfType(target, machineType)) do
        Spawn.updateEfficiencyDisplay(target, padId, Pads.getEfficiency(target, padId))
    end
    getMachineService().recalculateIncome(target)

    getNotificationService().notify(target, attacker.DisplayName .. " broke your "
        .. pluralName(machineType) .. "! Hold E on each to repair it.", "error", 5)
    getNotificationService().notify(attacker, "Broke " .. target.DisplayName .. "'s "
        .. pluralName(machineType), "info")
    return true, nil
end

-- Someone started holding Break on this owner's machine. Warn the owner
-- (not more than every BREAK_ALARM_GAP seconds) so they can run over.
function SabotageService.alarmOwner(attacker, owner, machineType : string)
    if not SabotageService.checkMove(attacker, owner.UserId, machineType, "BREAK") then return end
    local now = os.clock()
    if lastAlarm[owner.UserId] and now - lastAlarm[owner.UserId] < SabotageConfig.BREAK_ALARM_GAP then
        return
    end
    lastAlarm[owner.UserId] = now
    getNotificationService().notify(owner, attacker.DisplayName .. " is breaking your "
        .. pluralName(machineType) .. "!", "error", 3)
end

-- The owner thaws a frozen machine type early (hold E on a frozen machine)
function SabotageService.thaw(owner, machineType : string) : boolean
    if not SabotageService.isFrozen(owner, machineType) then return false end
    endFreeze(owner, machineType)
    return true
end

return SabotageService

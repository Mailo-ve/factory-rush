-- SabotageService.lua
-- Owns: PvP for the current match. Who can hit whom (lock, shields, last
--       place, cooldowns) and which machine types are frozen right now.
-- Exposes: beginMatch, removePlayer, clearAll, isFrozen, freeze, thaw,
--          getCooldownLeft, getLockLeft, getTargets
-- Does not: build UI, validate client payloads (KeyMachineEventHandler
--           does), or draw anything (it tags models; FreezeController draws)
--
-- A frozen machine type earns nothing until it thaws: MachineService reads
-- isFrozen when it adds up income. Rules and numbers: docs/PVP_SPEC.md and
-- SabotageConfig. Everything resets every match; nothing is saved.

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

-- ─────────────────────────────────────────
-- PRIVATE STATE
-- ─────────────────────────────────────────

local matchStartedAt = nil   -- os.clock() at beginMatch; nil outside a match
local participants   = {}    -- [userId] = participant (Player or bot table)
local frozen         = {}    -- [userId] = { [machineType] = thaw thread }
local shieldUntil    = {}    -- [userId] = os.clock() when their shield ends
local cooldownUntil  = {}    -- [userId] = os.clock() when they can freeze again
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
        if coroutine.running() ~= thread then
            task.cancel(thread)
        end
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
    if coroutine.running() ~= thread then
        task.cancel(thread)
    end
    getMachineSpawnService().setFrozen(participant, machineType, false)
    getMachineService().recalculateIncome(participant)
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
    local byType = frozen[participant.UserId]
    if byType then
        for _, thread in pairs(byType) do
            if coroutine.running() ~= thread then
                task.cancel(thread)
            end
        end
    end
    frozen[participant.UserId]        = nil
    participants[participant.UserId]  = nil
    shieldUntil[participant.UserId]   = nil
    cooldownUntil[participant.UserId] = nil
end

-- Match over: cancel every timer and let every character go
function SabotageService.clearAll()
    for _, byType in pairs(frozen) do
        for _, thread in pairs(byType) do
            if coroutine.running() ~= thread then
                task.cancel(thread)
            end
        end
    end
    releaseAllCharacters()
    matchStartedAt = nil
    participants   = {}
    frozen         = {}
    shieldUntil    = {}
    cooldownUntil  = {}
end

function SabotageService.isFrozen(participant, machineType : string) : boolean
    local byType = frozen[participant.UserId]
    return byType ~= nil and byType[machineType] ~= nil
end

function SabotageService.getCooldownLeft(participant) : number
    return secondsLeft(cooldownUntil[participant.UserId])
end

-- Seconds until PvP opens this match (0 once it is open)
function SabotageService.getLockLeft() : number
    if not matchStartedAt then return 0 end
    return secondsLeft(matchStartedAt + SabotageConfig.MATCH_LOCK_SECONDS)
end

-- Everyone this attacker could aim at, for the Key Machine window:
-- { userId, name, shield (seconds), lastPlace, machines = { [type] = count } }
function SabotageService.getTargets(attacker) : {any}
    local list = {}
    for userId, participant in pairs(participants) do
        if userId ~= attacker.UserId then
            table.insert(list, {
                userId    = userId,
                name      = participant.DisplayName,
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
    if not SabotageConfig.ENABLED then return false, "PvP is off" end
    if not matchStartedAt or not participants[attacker.UserId] then
        return false, "You are not in a match"
    end
    local target = participants[targetUserId]
    if not target or targetUserId == attacker.UserId then
        return false, "That player is not in this match"
    end
    if SabotageService.getLockLeft() > 0 then
        return false, "PvP opens in " .. math.ceil(SabotageService.getLockLeft()) .. "s"
    end
    local cooldown = SabotageService.getCooldownLeft(attacker)
    if cooldown > 0 then
        return false, "Freeze is recharging (" .. math.ceil(cooldown) .. "s)"
    end
    if secondsLeft(shieldUntil[targetUserId]) > 0 then
        return false, target.DisplayName .. " is shielded"
    end
    if isLastPlace(target) then
        return false, target.DisplayName .. " is in last place"
    end
    if (activeCounts(target)[machineType] or 0) == 0 then
        return false, target.DisplayName .. " has no " .. pluralName(machineType) .. " running"
    end

    local now = os.clock()
    cooldownUntil[attacker.UserId] = now + SabotageConfig.FREEZE_COOLDOWN
    shieldUntil[targetUserId]      = now + SabotageConfig.SHIELD_SECONDS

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

-- The owner thaws a frozen machine type early (hold E on a frozen machine)
function SabotageService.thaw(owner, machineType : string) : boolean
    if not SabotageService.isFrozen(owner, machineType) then return false end
    endFreeze(owner, machineType)
    return true
end

return SabotageService

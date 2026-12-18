-- MachineSpawnService.lua
-- Owns: spawning and updating visual machine models in the world
-- Runs server-side so all players see changes simultaneously
-- Exposes: initPlayer, removePlayer, spawnMachine,
--          setMachineActive, updateUpgraded, updateEfficiencyDisplay,
--          setFrozen, setTypeTag, despawnMachine
-- Does not: calculate income, manage pad states, handle purchases,
--           know game rules, look up plot models itself
-- CHANGED: active machines are now cloned from real multi-part models
--          in ServerStorage.MachineModels instead of a single colored
--          Part. Each model needs a PrimaryPart, and optionally
--          children named DamageEffect/SparkEffect (Fire or
--          ParticleEmitter instances) that get toggled based on
--          efficiency — see updateEfficiencyDisplay.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage      = game:GetService("ServerStorage")

local PlotConfig        = require(ReplicatedStorage.Shared.Config.PlotConfig)
local MaintenanceConfig = require(ReplicatedStorage.Shared.Config.MaintenanceConfig)
local MachineConfig     = require(ReplicatedStorage.Shared.Config.MachineConfig)
local SoundConfig       = require(ReplicatedStorage.Shared.Config.SoundConfig)
local SoundPlayer       = require(ReplicatedStorage.Shared.Util.SoundPlayer)
local MachineLook       = require(ReplicatedStorage.Shared.Util.MachineLook)
local MachineAnimConfig = require(ReplicatedStorage.Shared.Config.MachineAnimConfig)
local SabotageConfig    = require(ReplicatedStorage.Shared.Config.SabotageConfig)
local OverclockConfig   = require(ReplicatedStorage.Shared.Config.OverclockConfig)

local MachineSpawnService = {}

-- ─────────────────────────────────────────
-- PRIVATE STATE
-- ─────────────────────────────────────────

-- Keyed by player.UserId
-- Each entry:
-- {
--     plotModel : Model,       the player's plot clone in workspace
--     parts     : {[padId] = Model}   the machine on each pad, from the
--         moment its construction starts
-- }
local playerData = {}

-- ─────────────────────────────────────────
-- PRIVATE HELPERS
-- ─────────────────────────────────────────

local function machineTier(machineType : string) : number
    local def = MachineConfig[machineType]
    return def and def.tier or 1
end

-- Tells every client when the owner is holding the repair prompt, so they can
-- draw the repair. Display only: the repair itself is still the SERVICE request.
local function watchRepairHold(owner : Player, model : Model, prompt : ProximityPrompt)
    prompt.PromptButtonHoldBegan:Connect(function(who)
        -- a frozen machine's hold is a thaw, not a repair
        if who == owner and model:GetAttribute(MachineAnimConfig.BROKEN_ATTRIBUTE)
            and not model:HasTag(SabotageConfig.FROZEN_TAG)
        then
            model:SetAttribute(MachineAnimConfig.REPAIRING_ATTRIBUTE, true)
        end
    end)
    prompt.PromptButtonHoldEnded:Connect(function(who)
        if who == owner then
            model:SetAttribute(MachineAnimConfig.REPAIRING_ATTRIBUTE, false)
        end
    end)
end

-- Lazy: SabotageService reaches back into this service
local function getSabotageService()
    return require(game:GetService("ServerScriptService").Server.Services.SabotageService)
end

-- PvP Break: a prompt for rivals (RivalPromptController hides it from the
-- owner, and hides the owner's prompts from rivals). Holding it warns the
-- owner; finishing it asks SabotageService, which checks every rule.
local function addBreakPrompt(owner, model : Model, machineType : string)
    local prompt                 = Instance.new("ProximityPrompt")
    prompt.Name                  = "BreakPrompt"
    prompt.ActionText            = "Break"
    prompt.ObjectText            = "Sabotage all " .. machineType .. "s"
    prompt.KeyboardKeyCode       = Enum.KeyCode.E
    prompt.MaxActivationDistance = SabotageConfig.BREAK_PROMPT_DISTANCE
    prompt.HoldDuration          = SabotageConfig.BREAK_HOLD_SECONDS
    prompt.RequiresLineOfSight   = false
    prompt.Parent                = model.PrimaryPart

    prompt.PromptButtonHoldBegan:Connect(function(who)
        if who.UserId ~= owner.UserId then
            getSabotageService().alarmOwner(who, owner, machineType)
        end
    end)
    prompt.Triggered:Connect(function(who)
        if who.UserId == owner.UserId then return end
        local ok, reason = getSabotageService().breakMachines(who, owner.UserId, machineType)
        if not ok then
            require(game:GetService("ServerScriptService").Server.Services.NotificationService)
                .notify(who, reason or "Can't break that right now", "error")
        end
    end)
end

local function getPadPart(userId : number, padId : string) : BasePart?
    local data = playerData[userId]
    if not data or not data.plotModel then return nil end
    return data.plotModel:FindFirstChild(padId)
end

-- A copy of the machine's template standing on the pad, or nil if the template
-- is missing or incomplete
local function createModel(machineType : string, pad : BasePart) : Model?
    local models   = ServerStorage:FindFirstChild("MachineModels")
    local template = models and models:FindFirstChild(machineType)
    if not template or not template.PrimaryPart then
        warn("MachineSpawnService: no model with a PrimaryPart for "
            .. machineType .. " in ServerStorage.MachineModels")
        return nil
    end

    local model = template:Clone()
    local partCount = 0
    for _, descendant in ipairs(model:GetDescendants()) do
        if descendant:IsA("Script") then
            -- toolbox scripts that spin gears; MachineGearController does it
            -- on each client instead, with no network traffic
            descendant:Destroy()
        elseif descendant:IsA("BasePart") then
            partCount += 1
        end
    end
    model:SetAttribute(MachineAnimConfig.PART_COUNT_ATTRIBUTE, partCount)
    model:PivotTo(CFrame.new(
        pad.Position.X,
        pad.Position.Y + (pad.Size.Y / 2) + (model.PrimaryPart.Size.Y / 2),
        pad.Position.Z
    ))
    -- damage effects stay off until updateEfficiencyDisplay needs them
    MachineLook.setEffectTierVisible(model, "Spark", false)
    MachineLook.setEffectTierVisible(model, "Damage", false)
    return model
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

function MachineSpawnService.initPlayer(player : Player, plotModel : Model)
    assert(
        not playerData[player.UserId],
        "MachineSpawnService.initPlayer: already initialized: " .. player.DisplayName
    )
    playerData[player.UserId] = {
        plotModel = plotModel,
        parts     = {},
    }
end

function MachineSpawnService.removePlayer(player : Player)
    playerData[player.UserId] = nil
end

-- Puts the machine on the pad, UNDER_CONSTRUCTION: no prompts yet. Clients see
-- BuildTime and draw its parts flying together over that many seconds.
function MachineSpawnService.spawnMachine(
    player      : Player,
    padId       : string,
    machineType : string,
    buildTime   : number
)
    local data = playerData[player.UserId]
    if not data then
        warn("MachineSpawnService.spawnMachine: player not initialized: "
            .. player.DisplayName)
        return
    end

    local pad = getPadPart(player.UserId, padId)
    if not pad then
        warn("MachineSpawnService.spawnMachine: pad not found: " .. padId
            .. " for " .. player.DisplayName)
        return
    end

    local padPrompt = pad:FindFirstChildOfClass("ProximityPrompt")
    if padPrompt then
        padPrompt.Enabled = false
    end

    local model = createModel(machineType, pad)
    if not model then return end
    model:SetAttribute(MachineAnimConfig.BUILD_TIME_ATTRIBUTE, buildTime)
    model:AddTag(MachineAnimConfig.TAG)
    model.Parent = pad
    if machineTier(machineType) >= SoundConfig.BUILD_SOUND_MIN_TIER then
        SoundPlayer.playAtMachine("build", machineType, pad)
    end

    data.parts[padId] = model
end

-- Construction is over: the machine gets its prompts and starts running
function MachineSpawnService.setMachineActive(
    player      : Player,
    padId       : string,
    machineType : string
)
    local data = playerData[player.UserId]
    if not data then return end

    local model = data.parts[padId]
    local pad   = getPadPart(player.UserId, padId)
    if not model or not pad then return end
    model:SetAttribute(MachineAnimConfig.BUILD_TIME_ATTRIBUTE, nil)
    -- finished while its type is frozen by PvP: it joins the freeze
    if getSabotageService().isFrozen(player, machineType) then
        model:AddTag(SabotageConfig.FROZEN_TAG)
    end
    -- and the same for an Overclock running on its type
    local OverclockService = require(game:GetService("ServerScriptService").Server.Services.OverclockService)
    if OverclockService.getMultiplier(player, machineType) ~= 1 then
        model:AddTag(OverclockConfig.TAG)
    end

    -- Service prompt (E) — quick, resets efficiency, no menu
    local servicePrompt                 = Instance.new("ProximityPrompt")
    servicePrompt.Name                  = "ServicePrompt"
    servicePrompt.ActionText            = "Service"
    servicePrompt.ObjectText            = "Efficiency: "
        .. MaintenanceConfig.STARTING_EFFICIENCY .. "%"
    servicePrompt.KeyboardKeyCode       = Enum.KeyCode.E
    servicePrompt.MaxActivationDistance = PlotConfig.PROMPT_DISTANCE
    servicePrompt.HoldDuration          = PlotConfig.PROMPT_HOLD_DURATION
    servicePrompt.Parent                = model.PrimaryPart
    servicePrompt.RequiresLineOfSight   = false
    servicePrompt.UIOffset              = Vector2.new(0, -40)
    watchRepairHold(player, model, servicePrompt)

    -- Upgrade/inspect prompt (F) — opens the StatsPanel
    local upgradePrompt                 = Instance.new("ProximityPrompt")
    upgradePrompt.Name                  = "UpgradePrompt"
    upgradePrompt.ActionText            = PlotConfig.BUILT_MACHINE_ACTION_TEXT
    upgradePrompt.ObjectText            = machineType
    upgradePrompt.KeyboardKeyCode       = Enum.KeyCode.F
    upgradePrompt.MaxActivationDistance = PlotConfig.PROMPT_DISTANCE
    upgradePrompt.HoldDuration          = PlotConfig.PROMPT_HOLD_DURATION
    upgradePrompt.Parent                = model.PrimaryPart
    upgradePrompt.RequiresLineOfSight   = false
    upgradePrompt.UIOffset              = Vector2.new(0, 40)

    if SabotageConfig.ENABLED then
        addBreakPrompt(player, model, machineType)
    end

    SoundPlayer.playAtMachine("machineReady", machineType, pad)
end

-- Updates machine appearance after an upgrade is applied
function MachineSpawnService.updateUpgraded(
    player      : Player,
    padId       : string,
    machineType : string,
    branch      : string
)
    local data = playerData[player.UserId]
    if not data then return end

    local model = data.parts[padId]
    if not model or not model:IsA("Model") then return end
    if machineTier(machineType) >= SoundConfig.UPGRADE_SOUND_MIN_TIER then
        SoundPlayer.playAtMachine("upgrade", machineType, model.PrimaryPart)
    end

    MachineLook.applyUpgrade(model, branch)
    model:SetAttribute(MachineAnimConfig.BRANCH_ATTRIBUTE, branch)

    local prompt = model.PrimaryPart and model.PrimaryPart:FindFirstChild("UpgradePrompt")
    if prompt then
        prompt.ObjectText = machineType .. " [" .. branch .. "]"
    end

    for otherPadId, otherModel in pairs(data.parts) do
        if otherPadId ~= padId
            and otherPadId:sub(1, #machineType) == machineType
            and otherModel:IsA("Model")
            and otherModel.PrimaryPart
        then
            local otherPrompt = otherModel.PrimaryPart:FindFirstChild("UpgradePrompt")
            if otherPrompt and not otherPrompt.ObjectText:find("%[") then
                otherPrompt.ObjectText = machineType .. " (Locked: " .. branch .. ")"
            end
        end
    end
end

-- Updates the ServicePrompt's displayed efficiency, its hold
-- duration, and toggles the model's damage effects based on how
-- unhealthy the machine currently is:
--   100% down to the warning threshold: no effects
--   below the warning threshold: SparkEffect on
--   fully broken down (0%): both SparkEffect and DamageEffect on
function MachineSpawnService.updateEfficiencyDisplay(
    player      : Player,
    padId       : string,
    efficiency  : number
)
    local data = playerData[player.UserId]
    if not data then return end

    local model = data.parts[padId]
    if not model or not model:IsA("Model") or not model.PrimaryPart then return end

    local prompt = model.PrimaryPart:FindFirstChild("ServicePrompt")
    if prompt then
        local rounded = math.floor(efficiency + 0.5)
        prompt.ActionText = "Service"

        if model:HasTag(SabotageConfig.FROZEN_TAG) then
            -- PvP freeze: the same hold thaws it (MachineService.serviceMachine)
            prompt.ActionText   = "Thaw"
            prompt.ObjectText   = "Frozen — hold to thaw"
            prompt.HoldDuration = SabotageConfig.THAW_HOLD_SECONDS
        elseif efficiency <= MaintenanceConfig.BREAKDOWN_EFFICIENCY then
            prompt.ObjectText   = "Broken down — hold to repair"
            prompt.HoldDuration = MaintenanceConfig.BROKEN_HOLD_DURATION
        elseif efficiency < MaintenanceConfig.WARNING_THRESHOLD then
            prompt.ObjectText   = "Low efficiency: " .. rounded .. "% — needs service"
            prompt.HoldDuration = PlotConfig.PROMPT_HOLD_DURATION
        else
            prompt.ObjectText   = "Efficiency: " .. rounded .. "%"
            prompt.HoldDuration = PlotConfig.PROMPT_HOLD_DURATION
        end
    end

    local isBroken   = efficiency <= MaintenanceConfig.BREAKDOWN_EFFICIENCY
    local isDecaying = efficiency < MaintenanceConfig.WARNING_THRESHOLD

    MachineLook.setEffectTierVisible(model, "Spark", isDecaying)
    MachineLook.setEffectTierVisible(model, "Damage", isBroken)

    -- Only when the state flips; this runs on every efficiency tick. Clients
    -- answer the attribute with the animation and its sounds
    -- (MachineAnimationController).
    local brokenAttribute = MachineAnimConfig.BROKEN_ATTRIBUTE
    local wasBroken = model:GetAttribute(brokenAttribute) == true
    if isBroken ~= wasBroken then
        model:SetAttribute(brokenAttribute, isBroken)
    end
    -- an unchanged attribute is not sent again, so this is cheap every tick
    model:SetAttribute(MachineAnimConfig.EFFICIENCY_ATTRIBUTE, math.floor(efficiency + 0.5))
end

-- Tags (or untags) every built machine of one type as frozen. Clients draw
-- the ice on the tag; the Service prompt turns into Thaw while it is on.
function MachineSpawnService.setFrozen(player, machineType : string, isFrozen : boolean)
    local data = playerData[player.UserId]
    if not data then return end

    for padId, model in pairs(data.parts) do
        if padId:match(PlotConfig.PAD_NAME_PATTERN) == machineType
            and model:IsA("Model")
            and model:GetAttribute(MachineAnimConfig.BUILD_TIME_ATTRIBUTE) == nil   -- still being built
        then
            if isFrozen then
                model:AddTag(SabotageConfig.FROZEN_TAG)
                model:SetAttribute(MachineAnimConfig.REPAIRING_ATTRIBUTE, false)
            else
                model:RemoveTag(SabotageConfig.FROZEN_TAG)
            end
            local efficiency = model:GetAttribute(MachineAnimConfig.EFFICIENCY_ATTRIBUTE)
                or MaintenanceConfig.STARTING_EFFICIENCY
            MachineSpawnService.updateEfficiencyDisplay(player, padId, efficiency)
        end
    end
end

-- Adds or removes a CollectionService tag on every built machine of one type
-- (Overclock uses it; clients draw on the tag)
function MachineSpawnService.setTypeTag(player, machineType : string, tag : string, on : boolean)
    local data = playerData[player.UserId]
    if not data then return end
    for padId, model in pairs(data.parts) do
        if padId:match(PlotConfig.PAD_NAME_PATTERN) == machineType and model:IsA("Model")
            and model:GetAttribute(MachineAnimConfig.BUILD_TIME_ATTRIBUTE) == nil
        then
            if on then model:AddTag(tag) else model:RemoveTag(tag) end
        end
    end
end

-- Destroys a machine model and re-enables the pad's ProximityPrompt
function MachineSpawnService.despawnMachine(player : Player, padId : string)
    local data = playerData[player.UserId]
    if not data then return end

    local part = data.parts[padId]
    if part then
        part:Destroy()
        data.parts[padId] = nil
    end

    local pad = getPadPart(player.UserId, padId)
    if pad then
        local padPrompt = pad:FindFirstChildOfClass("ProximityPrompt")
        if padPrompt then
            padPrompt.Enabled = true
        end
    end
end

return MachineSpawnService
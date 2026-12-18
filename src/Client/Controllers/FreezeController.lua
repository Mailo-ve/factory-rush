-- FreezeController.lua
-- Owns: the ice look on anything PvP froze (machine models and characters)
-- Exposes: init
-- Does not: freeze anything or stop gears (MachineGearController skips
--           frozen machines). SabotageService tags frozen things with
--           SabotageConfig.FROZEN_TAG; this draws ice while the tag is on.
--
-- CollectionService tags replicate like any property, and the added/removed
-- signals also fire when a tagged model streams in or out, so this works with
-- StreamingEnabled and for players who join mid-freeze.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SabotageConfig    = require(ReplicatedStorage.Shared.Config.SabotageConfig)
local MachineAnimConfig = require(ReplicatedStorage.Shared.Config.MachineAnimConfig)

local FreezeController = {}

local looks = {}   -- [model] = { the instances made for it }

local function frostEmitter(parent : BasePart, rate : number) : ParticleEmitter
    local emitter = Instance.new("ParticleEmitter")
    emitter.Name = "Frost"
    emitter.Color = ColorSequence.new(SabotageConfig.ICE_OUTLINE, SabotageConfig.ICE_COLOR)
    emitter.LightEmission = 0.4
    emitter.Size = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.35),
        NumberSequenceKeypoint.new(1, 0),
    })
    emitter.Transparency = NumberSequence.new(0.2, 1)
    emitter.Lifetime = NumberRange.new(0.8, 1.4)
    emitter.Speed = NumberRange.new(1, 3)
    emitter.SpreadAngle = Vector2.new(180, 180)
    emitter.Acceleration = Vector3.new(0, -2, 0)
    emitter.Rate = rate
    emitter.Parent = parent
    return emitter
end

local function addLook(model : Instance)
    if looks[model] or not model:IsA("Model") then return end

    local highlight = Instance.new("Highlight")
    highlight.Name = "FrozenLook"
    highlight.FillColor = SabotageConfig.ICE_COLOR
    highlight.OutlineColor = SabotageConfig.ICE_OUTLINE
    highlight.FillTransparency = SabotageConfig.ICE_FILL
    highlight.DepthMode = Enum.HighlightDepthMode.Occluded
    highlight.Adornee = model
    highlight.Parent = model

    local made = { highlight }
    local isMachine = model:HasTag(MachineAnimConfig.TAG)
    local core = isMachine and model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
    if core then
        -- a character gets fewer flakes; it is small and moves the camera
        table.insert(made, frostEmitter(core, isMachine and SabotageConfig.FROST_RATE or SabotageConfig.FROST_RATE / 2))
    end
    looks[model] = made
end

local function removeLook(model : Instance)
    local made = looks[model]
    if not made then return end
    looks[model] = nil
    for _, instance in ipairs(made) do
        instance:Destroy()
    end
end

function FreezeController.init()
    if not SabotageConfig.ENABLED then return end
    local tag = SabotageConfig.FROZEN_TAG
    CollectionService:GetInstanceAddedSignal(tag):Connect(addLook)
    CollectionService:GetInstanceRemovedSignal(tag):Connect(removeLook)
    for _, model in ipairs(CollectionService:GetTagged(tag)) do
        addLook(model)
    end
end

return FreezeController

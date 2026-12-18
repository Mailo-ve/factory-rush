-- OverclockController.lua
-- Owns: the look of an overclocked machine (hot orange glow and sparks)
-- Exposes: init
-- Does not: overclock anything or speed up gears. OverclockService tags the
--           models with OverclockConfig.TAG; MachineGearController spins
--           tagged gears faster. Like FreezeController, this follows the tag,
--           so streaming and late joiners just work.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local OverclockConfig = require(ReplicatedStorage.Shared.Config.OverclockConfig)
local SabotageConfig  = require(ReplicatedStorage.Shared.Config.SabotageConfig)

local OverclockController = {}

local looks = {}   -- [model] = { instances made for it }

local function addLook(model : Instance)
    if looks[model] or not model:IsA("Model") then return end

    local highlight = Instance.new("Highlight")
    highlight.Name = "OverclockLook"
    highlight.FillColor = OverclockConfig.COLOR
    highlight.OutlineColor = OverclockConfig.OUTLINE
    highlight.FillTransparency = 0.7
    highlight.DepthMode = Enum.HighlightDepthMode.Occluded
    highlight.Adornee = model
    highlight.Parent = model
    local made = { highlight }

    local core = model.PrimaryPart
    if core then
        local sparks = Instance.new("ParticleEmitter")
        sparks.Name = "OverclockSparks"
        sparks.Color = ColorSequence.new(OverclockConfig.OUTLINE, OverclockConfig.COLOR)
        sparks.LightEmission = 1
        sparks.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.25),
            NumberSequenceKeypoint.new(1, 0),
        })
        sparks.Lifetime = NumberRange.new(0.3, 0.6)
        sparks.Speed = NumberRange.new(8, 14)
        sparks.SpreadAngle = Vector2.new(60, 60)
        sparks.Acceleration = Vector3.new(0, -30, 0)
        sparks.EmissionDirection = Enum.NormalId.Top
        sparks.Rate = 25
        sparks.Parent = core
        table.insert(made, sparks)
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

function OverclockController.init()
    if not SabotageConfig.ENABLED then return end
    CollectionService:GetInstanceAddedSignal(OverclockConfig.TAG):Connect(addLook)
    CollectionService:GetInstanceRemovedSignal(OverclockConfig.TAG):Connect(removeLook)
    for _, model in ipairs(CollectionService:GetTagged(OverclockConfig.TAG)) do
        addLook(model)
    end
end

return OverclockController

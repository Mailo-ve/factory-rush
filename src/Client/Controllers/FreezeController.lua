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
local TweenService      = game:GetService("TweenService")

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

-- Ice crystals that grow up around the model: tall thin blocks leaning out
-- from its base, like it is locked inside a cluster of ice. Client-only
-- parts (no collision, no clicks), so they cost the server nothing.
local function growShards(model : Model, count : number) : {BasePart}
    local cframe, size = model:GetBoundingBox()
    local base = cframe.Position - Vector3.new(0, size.Y / 2, 0)
    local radius = math.max(size.X, size.Z) / 2
    local shards = {}
    for i = 1, count do
        local angle = (i / count) * math.pi * 2 + math.random() * 0.5
        local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
        local height = size.Y * (0.6 + math.random() * 0.6)
        local width = math.max(0.6, radius * (0.25 + math.random() * 0.2))

        local shard = Instance.new("Part")
        shard.Name = "IceShard"
        shard.Anchored, shard.CanCollide, shard.CanQuery, shard.CanTouch = true, false, false, false
        shard.CastShadow = false
        shard.Material = Enum.Material.Glass
        shard.Color = SabotageConfig.ICE_COLOR
        shard.Transparency = 0.35
        -- stand at the model's edge and lean outward, a little twisted
        local foot = base + out * radius * (0.75 + math.random() * 0.3)
        local lean = CFrame.fromAxisAngle(out:Cross(Vector3.yAxis), -math.rad(15 + math.random() * 20))
        local final = CFrame.new(foot) * lean * CFrame.Angles(0, math.random() * math.pi, 0)
        shard.Size = Vector3.new(width, 0.2, width)
        shard.CFrame = final
        shard.Parent = workspace
        -- grows up out of the ground
        TweenService:Create(shard, TweenInfo.new(0.25 + math.random() * 0.2, Enum.EasingStyle.Back), {
            Size = Vector3.new(width, height, width),
            CFrame = final * CFrame.new(0, height / 2, 0),
        }):Play()
        table.insert(shards, shard)
    end
    return shards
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
    for _, shard in ipairs(growShards(model, isMachine and SabotageConfig.SHARDS_MACHINE or SabotageConfig.SHARDS_CHARACTER)) do
        table.insert(made, shard)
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

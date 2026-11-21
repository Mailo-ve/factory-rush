-- StatueSpawnService.lua
-- Owns: the physical statue on a plot's pedestal and its reveal animation
-- Exposes: spawn
-- Does not: decide who has which statue or when bonuses apply
--           (StatueService does), or clean up: the statue is parented to
--           the plot model, so despawning the plot destroys it too
--
-- The animation runs on the server so every player (and spectators outside
-- the fence) sees the same thing. Parts are anchored and moved with PivotTo
-- each frame; that replicates fine for a handful of parts.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage     = game:GetService("ServerStorage")
local RunService        = game:GetService("RunService")
local TweenService      = game:GetService("TweenService")
local Debris            = game:GetService("Debris")

local StatueConfig = require(ReplicatedStorage.Shared.Config.StatueConfig)

local StatueSpawnService = {}

-- Built-in particle textures, no uploaded assets needed
local SMOKE_TEXTURE   = "rbxasset://textures/particles/smoke_main.dds"
local SPARKLE_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"

local LIGHTNING_COLOR  = Color3.fromRGB(150, 210, 255)
local LIGHTNING_HEIGHT = 70     -- studs above the statue the bolts start
local BOLT_SEGMENTS    = 7

-- ─────────────────────────────────────────
-- MODEL
-- ─────────────────────────────────────────

-- A simple obelisk with a head, colored by rarity. Used until a real model
-- exists in ServerStorage.StatueModels.
local function buildPlaceholder(def, style) : Model
    local model = Instance.new("Model")
    local size  = StatueConfig.PLACEHOLDER_SIZE

    local body        = Instance.new("Part")
    body.Name         = "Body"
    body.Size         = size
    body.Color        = style.color
    body.Material     = Enum.Material.Metal
    body.Parent       = model

    local head        = Instance.new("Part")
    head.Name         = "Head"
    head.Shape        = Enum.PartType.Ball
    head.Size         = Vector3.new(size.X, size.X, size.X)
    head.Color        = style.color
    head.Material     = style.glow and Enum.Material.Neon or Enum.Material.Metal
    head.CFrame       = body.CFrame * CFrame.new(0, size.Y / 2 + size.X / 2 - 0.5, 0)
    head.Parent       = model

    model.PrimaryPart = body
    return model
end

local function getModel(def, style) : Model
    local folder   = ServerStorage:FindFirstChild(StatueConfig.MODELS_FOLDER)
    local template = folder and folder:FindFirstChild(def.model)
    if template and template:IsA("Model") and template.PrimaryPart then
        return template:Clone()
    end
    return buildPlaceholder(def, style)
end

-- Name tag that reads from a distance, so spectators can tell statues apart
local function addLabel(model : Model, def, style)
    local gui           = Instance.new("BillboardGui")
    gui.Name            = "StatueLabel"
    gui.Size            = UDim2.fromOffset(200, 40)
    gui.StudsOffsetWorldSpace = Vector3.new(0, model:GetExtentsSize().Y / 2 + 2, 0)
    gui.AlwaysOnTop     = false
    gui.MaxDistance     = 250
    gui.Adornee         = model.PrimaryPart
    gui.Parent          = model.PrimaryPart

    local text                  = Instance.new("TextLabel")
    text.Size                   = UDim2.fromScale(1, 1)
    text.BackgroundTransparency = 1
    text.Font                   = Enum.Font.GothamBold
    text.TextScaled             = true
    text.TextColor3             = style.color
    text.TextStrokeTransparency = 0.3
    text.Text                   = def.name
    text.Parent                 = gui
end

-- ─────────────────────────────────────────
-- EFFECTS
-- ─────────────────────────────────────────

local function makeEmitter(parent : Instance, texture : string, color : Color3, speed : number) : ParticleEmitter
    local e         = Instance.new("ParticleEmitter")
    e.Texture       = texture
    e.Color         = ColorSequence.new(color)
    e.Rate          = 0
    e.Lifetime      = NumberRange.new(0.6, 1.4)
    e.Speed         = NumberRange.new(speed * 0.5, speed)
    e.SpreadAngle   = Vector2.new(80, 80)
    e.Size          = NumberSequence.new(1.2, 0)
    e.Transparency  = NumberSequence.new(0.2, 1)
    e.Parent        = parent
    return e
end

-- One jagged bolt from the sky down to the target point
local function strikeLightning(container : Instance, target : Vector3)
    local top    = target + Vector3.new(math.random(-12, 12), LIGHTNING_HEIGHT, math.random(-12, 12))
    local prev   = top
    for i = 1, BOLT_SEGMENTS do
        local alpha = i / BOLT_SEGMENTS
        local point = top:Lerp(target, alpha)
        if i < BOLT_SEGMENTS then
            point += Vector3.new(math.random(-3, 3), 0, math.random(-3, 3))
        end
        local length    = (point - prev).Magnitude
        local seg       = Instance.new("Part")
        seg.Anchored    = true
        seg.CanCollide  = false
        seg.CanQuery    = false
        seg.CastShadow  = false
        seg.Material    = Enum.Material.Neon
        seg.Color       = LIGHTNING_COLOR
        seg.Size        = Vector3.new(0.4, 0.4, length)
        seg.CFrame      = CFrame.lookAt((prev + point) / 2, point)
        seg.Parent      = container
        Debris:AddItem(seg, 0.25)
        prev = point
    end
end

local function flash(parent : BasePart, color : Color3)
    local light      = Instance.new("PointLight")
    light.Color      = color
    light.Range      = 30
    light.Brightness = 8
    light.Parent     = parent
    TweenService:Create(light, TweenInfo.new(0.6), { Brightness = 0 }):Play()
    Debris:AddItem(light, 0.7)
end

-- ─────────────────────────────────────────
-- ANIMATION
-- ─────────────────────────────────────────

local function playReveal(model : Model, pedestal : BasePart, finalPivot : CFrame, height : number, style)
    -- emitters sit on the pedestal top so the burst comes out of the ground
    local emitAt  = Instance.new("Attachment")
    emitAt.Name   = "StatueFx"
    emitAt.Position = Vector3.new(0, pedestal.Size.Y / 2, 0)
    emitAt.Parent = pedestal
    Debris:AddItem(emitAt, StatueConfig.RISE_DURATION + 3)

    local dust   = makeEmitter(emitAt, SMOKE_TEXTURE, Color3.fromRGB(120, 110, 100), 8)
    local sparks = style.sparks and makeEmitter(emitAt, SPARKLE_TEXTURE, style.color, 20)

    -- rise from inside the pedestal, easing out so it settles gently
    local startPivot = finalPivot - Vector3.new(0, height, 0)
    model:PivotTo(startPivot)
    model.Parent = pedestal.Parent

    local elapsed = 0
    while elapsed < StatueConfig.RISE_DURATION and model.Parent do
        elapsed += RunService.Heartbeat:Wait()
        local alpha = TweenService:GetValue(
            math.min(elapsed / StatueConfig.RISE_DURATION, 1),
            Enum.EasingStyle.Quad, Enum.EasingDirection.Out
        )
        model:PivotTo(startPivot:Lerp(finalPivot, alpha))
        dust:Emit(1)
        if sparks and math.random() < 0.4 then sparks:Emit(2) end
    end
    if not model.Parent then return end  -- match ended mid-animation
    model:PivotTo(finalPivot)

    for _, part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") then part.CanCollide = true end
    end

    -- big finish: lightning for rare ones, a burst for everyone
    local topPoint = finalPivot.Position + Vector3.new(0, height / 2, 0)
    for _ = 1, style.lightning do
        if not model.Parent then return end
        strikeLightning(model, topPoint)
        flash(model.PrimaryPart, LIGHTNING_COLOR)
        task.wait(0.15)
    end
    dust:Emit(25)
    if sparks then sparks:Emit(40) end
    flash(model.PrimaryPart, style.color)

    if style.glow and model.PrimaryPart then
        local glow      = Instance.new("PointLight")
        glow.Color      = style.color
        glow.Range      = 14
        glow.Brightness = 2
        glow.Parent     = model.PrimaryPart
    end
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Places the statue on the plot's pedestal and plays its reveal.
-- Returns immediately; the animation runs on its own thread.
-- Returns the model, or nil if the plot has no pedestal.
function StatueSpawnService.spawn(plotModel : Model, def) : Model?
    local pedestal = plotModel:FindFirstChild(StatueConfig.PEDESTAL_PART)
    if not (pedestal and pedestal:IsA("BasePart")) then
        warn("StatueSpawnService.spawn: no " .. StatueConfig.PEDESTAL_PART .. " in " .. plotModel.Name)
        return nil
    end

    local style = StatueConfig.RARITY_STYLE[def.rarity] or StatueConfig.RARITY_STYLE.Common
    local model = getModel(def, style)
    model.Name  = "Statue"

    for _, part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") then
            part.Anchored   = true
            part.CanCollide = false   -- re-enabled once it has finished rising
        end
    end

    -- Final position: the bounding box sits on the pedestal top, facing the
    -- pedestal's front (-Z, toward the plot's spawn). The box can be offset
    -- from the model's pivot, so convert box placement into a pivot.
    local boxCFrame, boxSize = model:GetBoundingBox()
    local pivotFromBox = boxCFrame:ToObjectSpace(model:GetPivot())
    local targetBox    = pedestal.CFrame * CFrame.new(0, pedestal.Size.Y / 2 + boxSize.Y / 2, 0)
    local finalPivot   = targetBox * pivotFromBox

    addLabel(model, def, style)
    task.spawn(playReveal, model, pedestal, finalPivot, boxSize.Y, style)
    return model
end

return StatueSpawnService

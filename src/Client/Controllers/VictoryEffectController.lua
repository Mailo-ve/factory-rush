-- VictoryEffectController.lua
-- Owns: drawing the winner's victory effect, plus the camera and the "X WINS"
--       banner while it plays
-- Exposes: init
-- Does not: pick the effect or decide who won. The server sends
--           showcase = { effectId, winnerName, position, seconds } with the ENDING state.
--
-- Drawn on each client instead of the server, so the server never has to
-- replicate hundreds of short-lived parts. Everything goes in one folder
-- that is destroyed at the end, and the parts cannot be touched or hit.

local Debris            = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")

local UITheme             = require(script.Parent.Parent.UITheme)
local GameState           = require(ReplicatedStorage.Shared.State.GameState)
local VictoryEffectConfig = require(ReplicatedStorage.Shared.Config.VictoryEffectConfig)
local SoundPlayer         = require(ReplicatedStorage.Shared.Util.SoundPlayer)

local MatchEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("MatchEvent")
local playerGui  = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")

local VictoryEffectController = {}

-- Cosmetic sizes and timing only, so they live here, not in Config
local SMOKE_TEXTURE   = "rbxasset://textures/particles/smoke_main.dds"
local SPARKLE_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local CAMERA_DISTANCE = 48
local CAMERA_HEIGHT   = 14
local ROOT_HEIGHT     = 3      -- a HumanoidRootPart sits about this far above the ground
local FIREWORK_COLORS = {
    Color3.fromRGB(255, 96, 150), Color3.fromRGB(255, 200, 70), Color3.fromRGB(90, 190, 255),
    Color3.fromRGB(140, 255, 120), Color3.fromRGB(200, 130, 255),
}

local rng = Random.new()
local folder = nil          -- the effect playing now
local savedCameraType = nil -- set while this controller holds the camera
local banner = nil          -- { gui, label }: who won, while the effect plays

-- ─────────────────────────────────────────
-- SMALL BUILDERS
-- ─────────────────────────────────────────

local function newPart(parent : Instance, size : Vector3, cframe : CFrame, color : Color3) : Part
    local part = Instance.new("Part")
    part.Anchored   = true
    part.CanCollide = false
    part.CanTouch   = false
    part.CanQuery   = false
    part.CastShadow = false
    part.Material   = Enum.Material.Neon
    part.Color      = color
    part.Size       = size
    part.CFrame     = cframe
    part.Parent     = parent
    return part
end

-- An invisible part to hang particles and lights on
local function newAnchor(parent : Instance, position : Vector3) : Part
    local part = newPart(parent, Vector3.one, CFrame.new(position), Color3.new())
    part.Transparency = 1
    return part
end

local function newEmitter(parent : Instance, props) : ParticleEmitter
    local emitter = Instance.new("ParticleEmitter")
    emitter.Enabled = false
    for key, value in pairs(props) do
        emitter[key] = value
    end
    emitter.Parent = parent
    return emitter
end

local function fadeLight(parent : BasePart, color : Color3, range : number, seconds : number)
    local light = Instance.new("PointLight")
    light.Color      = color
    light.Range      = range
    light.Brightness = 6
    light.Parent     = parent
    TweenService:Create(light, TweenInfo.new(seconds), { Brightness = 0 }):Play()
end

-- ─────────────────────────────────────────
-- EFFECTS: function(parent, ground, color). Each runs in its own thread and
-- may wait; parent is destroyed when the showcase ends, so loops check it.
-- ─────────────────────────────────────────

local EFFECTS = {}

function EFFECTS.Sparks(parent, ground, color)
    local anchor = newAnchor(parent, ground)
    local sparks = newEmitter(anchor, {
        Texture = SPARKLE_TEXTURE, Color = ColorSequence.new(color), LightEmission = 1,
        Lifetime = NumberRange.new(1, 1.8), Speed = NumberRange.new(28, 48),
        SpreadAngle = Vector2.new(28, 28), Acceleration = Vector3.new(0, -45, 0),
        Size = NumberSequence.new(1.6, 0), EmissionDirection = Enum.NormalId.Top,
    })
    while parent.Parent do
        sparks:Emit(35)
        fadeLight(anchor, color, 30, 0.7)
        task.wait(0.9)
    end
end

function EFFECTS.FactoryHorn(parent, ground, color)
    SoundPlayer.play("victoryHorn")
    for i = 1, 4 do
        local angle = math.rad(45 + i * 90)
        local base = ground + Vector3.new(math.cos(angle) * 10, 0, math.sin(angle) * 10)
        local steam = newEmitter(newAnchor(parent, base), {
            Texture = SMOKE_TEXTURE, Color = ColorSequence.new(color), LightEmission = 0.3,
            Lifetime = NumberRange.new(1.2, 1.8), Speed = NumberRange.new(26, 34),
            SpreadAngle = Vector2.new(5, 5), Rate = 28, Drag = 0.6,
            Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-40, 40),
            Size = NumberSequence.new(3, 11), EmissionDirection = Enum.NormalId.Top,
            Transparency = NumberSequence.new(0.35, 1),
        })
        steam.Enabled = true
        task.delay(2.6, function()
            steam.Enabled = false
        end)
    end
end

local function strike(parent : Instance, target : Vector3, color : Color3)
    local top = target + Vector3.new(rng:NextNumber(-14, 14), 75, rng:NextNumber(-14, 14))
    local previous = top
    local segments = 8
    for i = 1, segments do
        local point = top:Lerp(target, i / segments)
        if i < segments then
            point += Vector3.new(rng:NextNumber(-4, 4), 0, rng:NextNumber(-4, 4))
        end
        local bolt = newPart(parent, Vector3.new(0.7, 0.7, (point - previous).Magnitude),
            CFrame.lookAt((previous + point) / 2, point), color)
        TweenService:Create(bolt, TweenInfo.new(0.35), { Transparency = 1 }):Play()
        Debris:AddItem(bolt, 0.4)
        previous = point
    end
    fadeLight(newAnchor(parent, target + Vector3.new(0, 4, 0)), color, 40, 0.5)
end

function EFFECTS.LightningStorm(parent, ground, color)
    SoundPlayer.play("thunder")
    -- just over two bolts a second: below the rate that can trouble people
    -- who are sensitive to flashing
    for i = 1, 8 do
        if not parent.Parent then return end
        local angle = rng:NextNumber(0, math.pi * 2)
        local distance = rng:NextNumber(7, 18)
        strike(parent, ground + Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance), color)
        task.wait(0.45)
    end
end

local function launchRocket(parent : Instance, ground : Vector3, color : Color3)
    local start  = ground + Vector3.new(rng:NextNumber(-16, 16), 0, rng:NextNumber(-16, 16))
    local finish = start + Vector3.new(rng:NextNumber(-8, 8), rng:NextNumber(24, 36), rng:NextNumber(-8, 8))
    local rocket = newPart(parent, Vector3.new(0.6, 2.5, 0.6), CFrame.new(start), color)
    TweenService:Create(rocket, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { Position = finish }):Play()
    task.delay(0.6, function()
        if not parent.Parent then return end
        rocket.Transparency = 1
        newEmitter(rocket, {
            Texture = SPARKLE_TEXTURE, Color = ColorSequence.new(color), LightEmission = 0.35, Brightness = 2,
            Lifetime = NumberRange.new(1.1, 1.6), Speed = NumberRange.new(30, 40), Drag = 2,
            SpreadAngle = Vector2.new(180, 180), Acceleration = Vector3.new(0, -9, 0),
            Size = NumberSequence.new(3.2, 0.4),
        }):Emit(70)
        fadeLight(rocket, color, 45, 0.8)
        SoundPlayer.play("fireworkBurst")
    end)
end

function EFFECTS.Fireworks(parent, ground)
    for i = 1, 8 do
        if not parent.Parent then return end
        launchRocket(parent, ground, FIREWORK_COLORS[(i - 1) % #FIREWORK_COLORS + 1])
        task.wait(0.36)
    end
end

function EFFECTS.CoreMeltdown(parent, ground, color)
    SoundPlayer.play("victoryMeltdown")

    -- a Cylinder's length runs along X, so it is turned to stand upright
    local upright = CFrame.Angles(0, 0, math.rad(90))
    local height = 180
    local beam = newPart(parent, Vector3.new(height, 0.5, 0.5), CFrame.new(ground + Vector3.new(0, height / 2, 0)) * upright, color)
    beam.Shape = Enum.PartType.Cylinder
    beam.Transparency = 0.25
    TweenService:Create(beam, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
        { Size = Vector3.new(height, 8, 8) }):Play()
    task.delay(2.9, function()
        TweenService:Create(beam, TweenInfo.new(0.8), { Size = Vector3.new(height, 0.2, 0.2), Transparency = 1 }):Play()
    end)

    newEmitter(newAnchor(parent, ground), {
        Texture = SPARKLE_TEXTURE, Color = ColorSequence.new(color), LightEmission = 1,
        Lifetime = NumberRange.new(1, 2), Speed = NumberRange.new(20, 40), Rate = 45,
        SpreadAngle = Vector2.new(35, 35), Size = NumberSequence.new(1.5, 0),
        EmissionDirection = Enum.NormalId.Top, Enabled = true,
    })

    for _ = 1, 3 do
        if not parent.Parent then return end
        local ring = newPart(parent, Vector3.new(0.4, 6, 6), CFrame.new(ground + Vector3.new(0, 0.6, 0)) * upright, color)
        ring.Shape = Enum.PartType.Cylinder
        ring.Transparency = 0.35
        TweenService:Create(ring, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            { Size = Vector3.new(0.4, 110, 110), Transparency = 1 }):Play()
        Debris:AddItem(ring, 1.2)
        fadeLight(newAnchor(parent, ground + Vector3.new(0, 5, 0)), color, 60, 1)
        task.wait(1)
    end
end

-- ─────────────────────────────────────────
-- SHOWCASE
-- ─────────────────────────────────────────

-- Gives the camera back and removes the effect. Safe to call at any time.
local function stop()
    banner.gui.Enabled = false
    if folder then
        folder:Destroy()
        folder = nil
    end
    if savedCameraType then
        workspace.CurrentCamera.CameraType = savedCameraType
        savedCameraType = nil
    end
end

local function buildBanner()
    local gui = UITheme.screenGui(playerGui, "VictoryBanner", UITheme.LAYER.ending, false)
    local panel = UITheme.panel(gui, "Panel", UDim2.new(0.5, 0, 0, 12), UDim2.new(0, 520, 0, 64))
    panel.AnchorPoint = Vector2.new(0.5, 0)
    UITheme.autoScale(panel, 600, 400)
    local label = UITheme.label(panel, "Winner", "", UITheme.FONTS.header, 34, UITheme.COLORS.amber)
    label.Size = UDim2.new(1, -24, 1, 0)
    label.Position = UDim2.new(0, 12, 0, 0)
    label.TextTruncate = Enum.TextTruncate.AtEnd
    banner = { gui = gui, label = label }
end

-- Points everyone's camera at the winner, from the side they were already
-- looking from, so a player on the far side of the field sees it too
local function aimCamera(target : Vector3)
    local camera = workspace.CurrentCamera
    local away = (camera.CFrame.Position - target) * Vector3.new(1, 0, 1)
    away = if away.Magnitude > 1 then away.Unit else Vector3.zAxis

    savedCameraType = camera.CameraType
    camera.CameraType = Enum.CameraType.Scriptable
    TweenService:Create(camera, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
        CFrame = CFrame.lookAt(target + away * CAMERA_DISTANCE + Vector3.new(0, CAMERA_HEIGHT, 0),
            target + Vector3.new(0, 12, 0)),
    }):Play()
end

local function play(showcase)
    stop()
    local def
    for _, effect in ipairs(VictoryEffectConfig.EFFECTS) do
        if effect.id == showcase.effectId then def = effect end
    end
    local draw = def and EFFECTS[def.id]
    if not draw then
        warn("VictoryEffectController: nothing draws " .. tostring(showcase.effectId))
        return
    end

    folder = Instance.new("Folder")
    folder.Name = "VictoryEffect"
    folder.Parent = workspace

    local mine = folder
    banner.label.Text = string.upper(showcase.winnerName) .. " WINS"
    banner.gui.Enabled = true
    aimCamera(showcase.position)
    task.delay(showcase.seconds, function()
        if folder == mine then stop() end
    end)
    -- last, in its own thread: an error in an effect cannot stop the cleanup
    task.spawn(draw, mine, showcase.position - Vector3.new(0, ROOT_HEIGHT, 0), def.color)
end

function VictoryEffectController.init()
    buildBanner()
    MatchEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" or payload.action ~= "STATE_CHANGED" then return end
        if payload.newState == GameState.ENDING and type(payload.showcase) == "table" then
            play(payload.showcase)
        else
            stop()
        end
    end)
end

return VictoryEffectController

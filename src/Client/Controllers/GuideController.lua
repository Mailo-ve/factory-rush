-- GuideController.lua
-- Owns: drawing the first-match guide: the hint card under the level
--       badge and the arrow beam from the player to the target
-- Does not: decide the steps. GuideService sends finished text and a
--           target position; this only shows them, and asks to skip.
--
-- The beam and its marker are created on this client only, so nobody
-- else sees another player's arrow.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")

local UITheme    = require(script.Parent.Parent.UITheme)
local GuideEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("GuideEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local COLORS, FONTS, LAYER = UITheme.COLORS, UITheme.FONTS, UITheme.LAYER

local GuideController = {}

-- Level badge geometry (ProgressionController): top 8, height 64
local BADGE_TOP, BADGE_HEIGHT, GAP = 8, 64, 8
local CARD_WIDTH = 280

local card, titleLabel, bodyLabel
local marker, beam, playerAttachment
local current = nil      -- the last SHOW payload, restored after a tip
local showToken = 0      -- bumps on every change, so old timers do nothing

-- ─────────────────────────────────────────
-- CARD
-- ─────────────────────────────────────────

local function buildCard()
    local gui = UITheme.screenGui(playerGui, "GuideCard", LAYER.hud, true)

    card = UITheme.panel(gui, "Card", UDim2.new(0, UITheme.MARGIN, 0, BADGE_TOP + BADGE_HEIGHT + GAP), UDim2.new(0, CARD_WIDTH, 0, 0))
    card.AutomaticSize = Enum.AutomaticSize.Y
    card.Visible = false
    UITheme.padding(card, 10)
    UITheme.list(card, Enum.FillDirection.Vertical, 4)

    -- shrinks with the badge on small screens; the gap under the badge
    -- has to shrink with it or the card floats too low
    local scale = UITheme.autoScale(card, UITheme.HUD_DESIGN_WIDTH, UITheme.HUD_DESIGN_HEIGHT)
    local function place()
        card.Position = UDim2.new(0, UITheme.MARGIN, 0, BADGE_TOP + (BADGE_HEIGHT + GAP) * scale.Scale)
    end
    scale:GetPropertyChangedSignal("Scale"):Connect(place)
    place()

    local header = UITheme.group(card, "Header", UDim2.new(), UDim2.new(1, 0, 0, 24))
    header.LayoutOrder = 1

    titleLabel = UITheme.label(header, "Title", "", FONTS.header, 20, COLORS.amber)
    titleLabel.Size = UDim2.new(1, -58, 1, 0)
    titleLabel.TextXAlignment = Enum.TextXAlignment.Left
    titleLabel.TextTruncate = Enum.TextTruncate.AtEnd

    local skip = UITheme.button(header, "Skip", "SKIP", "secondary", UDim2.new(0, 52, 0, 24))
    skip.AnchorPoint = Vector2.new(1, 0)
    skip.Position = UDim2.new(1, 0, 0, 0)
    skip.TextSize = 14
    skip.Activated:Connect(function()
        GuideEvent:FireServer({ action = "SKIP" })
    end)

    bodyLabel = UITheme.label(card, "Body", "", FONTS.body, 15, COLORS.text)
    bodyLabel.LayoutOrder = 2
    bodyLabel.Size = UDim2.new(1, 0, 0, 0)
    bodyLabel.AutomaticSize = Enum.AutomaticSize.Y
    bodyLabel.TextWrapped = true
    bodyLabel.TextXAlignment = Enum.TextXAlignment.Left
end

-- ─────────────────────────────────────────
-- ARROW (beam from the player to a marker at the target)
-- ─────────────────────────────────────────

local function buildMarker()
    marker = Instance.new("Part")
    marker.Name = "GuideMarker"
    marker.Anchored = true
    marker.CanCollide = false
    marker.CanQuery = false
    marker.CanTouch = false
    marker.Transparency = 1
    marker.Size = Vector3.new(1, 1, 1)

    local targetAttachment = Instance.new("Attachment")
    targetAttachment.Name = "Target"
    targetAttachment.Parent = marker

    beam = Instance.new("Beam")
    beam.Attachment1 = targetAttachment
    beam.Color = ColorSequence.new(COLORS.amber)
    beam.LightEmission = 1
    beam.FaceCamera = true
    beam.Width0 = 0.5
    beam.Width1 = 0.5
    beam.Segments = 1
    beam.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.85),   -- faint at the player, solid at the target
        NumberSequenceKeypoint.new(1, 0.15),
    })
    beam.Parent = marker

    -- a bobbing label above the target, visible through walls
    local billboard = Instance.new("BillboardGui")
    billboard.Size = UDim2.new(0, 90, 0, 32)
    billboard.StudsOffset = Vector3.new(0, 5, 0)
    billboard.AlwaysOnTop = true
    billboard.Parent = marker
    local here = UITheme.label(billboard, "Here", "HERE", FONTS.header, 26, COLORS.amber)
    here.Size = UDim2.new(1, 0, 1, 0)
    here.TextStrokeTransparency = 0.3
    TweenService:Create(billboard, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
        { StudsOffset = Vector3.new(0, 6, 0) }):Play()
end

-- The beam's player end lives in the character, so it is rebuilt on respawn
local function attachToCharacter(character : Model)
    local root = character:WaitForChild("HumanoidRootPart", 10)
    if not root then return end
    playerAttachment = Instance.new("Attachment")
    playerAttachment.Name = "GuideBeamStart"
    playerAttachment.Parent = root
    beam.Attachment0 = playerAttachment
end

local function pointAt(target : Vector3?)
    if target then
        marker.Position = target
        marker.Parent = workspace
    else
        marker.Parent = nil
    end
end

-- ─────────────────────────────────────────
-- SHOWING
-- ─────────────────────────────────────────

local function hide()
    showToken += 1
    card.Visible = false
    pointAt(nil)
end

local function show(title : string, body : string, target : Vector3?)
    titleLabel.Text = title
    bodyLabel.Text = body
    card.Visible = true
    pointAt(target)
end

-- Hides after a delay, unless something else was shown in the meantime
local function hideLater(seconds : number, after : (() -> ())?)
    local token = showToken
    task.delay(seconds, function()
        if showToken ~= token then return end
        if after then after() else hide() end
    end)
end

local function onServerEvent(payload)
    if payload.action == "SHOW" then
        showToken += 1
        current = payload
        show(payload.title, payload.body, payload.target)
        if payload.hideAfter then
            hideLater(payload.hideAfter, function()
                current = nil
                hide()
            end)
        end

    elseif payload.action == "TIP" then
        -- shown over the current step, then the step comes back
        showToken += 1
        show(payload.title, payload.body, current and current.target)
        hideLater(payload.seconds, function()
            if current then
                onServerEvent(current)
            else
                hide()
            end
        end)

    elseif payload.action == "HIDE" then
        current = nil
        hide()
    end
end

function GuideController.init()
    buildCard()
    buildMarker()

    player.CharacterAdded:Connect(attachToCharacter)
    if player.Character then
        task.spawn(attachToCharacter, player.Character)
    end

    GuideEvent.OnClientEvent:Connect(onServerEvent)
    -- the server may have sent the first step before this listened
    GuideEvent:FireServer({ action = "READY" })
end

return GuideController

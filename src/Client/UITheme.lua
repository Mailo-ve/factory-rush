-- UITheme.lua
-- The shared look for screen UI: colors, fonts, and small builders for
-- the panel style (dark iron with a brass edge, amber and Tesla-blue
-- accents, matching the lobby's art direction).
-- New UI uses this; older UIBuilder pieces move over to it in the HUD pass.

local UITheme = {}

UITheme.COLORS = {
    panel      = Color3.fromRGB(22, 24, 28),
    panelLight = Color3.fromRGB(38, 40, 46),
    edge       = Color3.fromRGB(150, 112, 64),    -- brass outline
    text       = Color3.fromRGB(238, 232, 220),
    subtext    = Color3.fromRGB(160, 158, 152),
    amber      = Color3.fromRGB(255, 176, 64),    -- money, rewards, highlights
    tesla      = Color3.fromRGB(96, 190, 255),    -- XP and levels
    teslaDark  = Color3.fromRGB(28, 70, 110),
    track      = Color3.fromRGB(12, 13, 16),      -- empty part of a bar
}

UITheme.FONTS = {
    header = Enum.Font.Oswald,        -- condensed, industrial signage feel
    body   = Enum.Font.GothamMedium,
    number = Enum.Font.GothamBold,
}

-- Panel transparency: a little see-through so the world stays visible
UITheme.PANEL_TRANSPARENCY = 0.12

function UITheme.corner(parent : GuiObject, radius : number?)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius or 8)
    corner.Parent = parent
    return corner
end

-- UIStroke draws an outline around a frame (or around text, when the
-- parent is a TextLabel)
function UITheme.stroke(parent : GuiObject, color : Color3?, thickness : number?)
    local stroke = Instance.new("UIStroke")
    stroke.Color = color or UITheme.COLORS.edge
    stroke.Thickness = thickness or 1.5
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Parent = parent
    return stroke
end

function UITheme.padding(parent : GuiObject, pixels : number)
    local pad = Instance.new("UIPadding")
    pad.PaddingTop    = UDim.new(0, pixels)
    pad.PaddingBottom = UDim.new(0, pixels)
    pad.PaddingLeft   = UDim.new(0, pixels)
    pad.PaddingRight  = UDim.new(0, pixels)
    pad.Parent = parent
    return pad
end

-- A themed panel: dark fill, rounded corners, brass edge
function UITheme.panel(parent : Instance, name : string, position : UDim2, size : UDim2) : Frame
    local frame = Instance.new("Frame")
    frame.Name = name
    frame.Position = position
    frame.Size = size
    frame.BackgroundColor3 = UITheme.COLORS.panel
    frame.BackgroundTransparency = UITheme.PANEL_TRANSPARENCY
    frame.BorderSizePixel = 0
    frame.Parent = parent
    UITheme.corner(frame, 10)
    UITheme.stroke(frame)
    return frame
end

function UITheme.label(parent : Instance, name : string, text : string, font : Enum.Font?, size : number?, color : Color3?) : TextLabel
    local label = Instance.new("TextLabel")
    label.Name = name
    label.Text = text
    label.BackgroundTransparency = 1
    label.Font = font or UITheme.FONTS.body
    label.TextSize = size or 16
    label.TextColor3 = color or UITheme.COLORS.text
    label.Size = UDim2.new(1, 0, 0, (size or 16) + 6)
    label.Parent = parent
    return label
end

-- A horizontal progress bar. Returns the track and the fill; set the
-- fill's Size.X.Scale (0 to 1) to show progress.
function UITheme.bar(parent : Instance, name : string, position : UDim2, size : UDim2, fillColor : Color3?) : (Frame, Frame)
    local track = Instance.new("Frame")
    track.Name = name
    track.Position = position
    track.Size = size
    track.BackgroundColor3 = UITheme.COLORS.track
    track.BorderSizePixel = 0
    track.ClipsDescendants = true
    track.Parent = parent
    UITheme.corner(track, 6)
    UITheme.stroke(track, UITheme.COLORS.teslaDark, 1)

    local fill = Instance.new("Frame")
    fill.Name = "Fill"
    fill.Size = UDim2.new(0, 0, 1, 0)
    fill.BackgroundColor3 = fillColor or UITheme.COLORS.tesla
    fill.BorderSizePixel = 0
    fill.Parent = track
    UITheme.corner(fill, 6)

    -- a soft vertical shine so the fill reads as glowing, not flat
    local gradient = Instance.new("UIGradient")
    gradient.Rotation = 90
    gradient.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0),
        NumberSequenceKeypoint.new(1, 0.35),
    })
    gradient.Parent = fill

    return track, fill
end

return UITheme

-- UITheme.lua
-- The one look for all screen UI: colors, fonts, screen layering, and
-- builders for the shared pieces (panels, buttons, bars, popup windows).
-- Style: dark iron panels with a brass edge, amber for money and rewards,
-- Tesla blue for XP and levels, matching the lobby's art direction.
--
-- Screen zones (so nothing overlaps):
--   top left      level badge, settings button, first-match guide card
--   top center    lobby status (lobby) / money, Overdrive, event banner (match)
--   top right     match leaderboard (match; the Roblox player list is hidden then)
--   center        one popup window at a time (ScreenManager), or the end screen
--   bottom center notifications

local Workspace    = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")

local UITheme = {}

UITheme.COLORS = {
    panel      = Color3.fromRGB(22, 24, 28),
    panelLight = Color3.fromRGB(38, 40, 46),
    edge       = Color3.fromRGB(150, 112, 64),    -- brass outline
    text       = Color3.fromRGB(238, 232, 220),
    subtext    = Color3.fromRGB(160, 158, 152),
    dark       = Color3.fromRGB(22, 24, 28),      -- text on bright buttons
    amber      = Color3.fromRGB(255, 176, 64),    -- money, rewards, highlights
    amberDark  = Color3.fromRGB(110, 72, 24),
    tesla      = Color3.fromRGB(96, 190, 255),    -- XP and levels
    teslaDark  = Color3.fromRGB(28, 70, 110),
    success    = Color3.fromRGB(110, 210, 130),
    danger     = Color3.fromRGB(235, 90, 70),
    dangerDark = Color3.fromRGB(110, 32, 26),
    disabled   = Color3.fromRGB(56, 58, 64),
    track      = Color3.fromRGB(12, 13, 16),      -- empty part of a bar
    overlay    = Color3.fromRGB(0, 0, 0),
}

UITheme.FONTS = {
    header = Enum.Font.Oswald,        -- condensed, industrial signage feel
    body   = Enum.Font.GothamMedium,
    number = Enum.Font.GothamBold,
}

-- ScreenGui.DisplayOrder: higher draws on top. One list, so layering is
-- decided in one place instead of guessed per screen.
UITheme.LAYER = {
    hud         = 2,    -- money, leaderboard, lobby status
    badge       = 3,
    ending      = 8,    -- end-of-match screen
    modal       = 10,   -- popup windows (one at a time)
    toast       = 11,   -- notifications answer what you just did, so above windows
    celebration = 12,   -- level-up
}

UITheme.MARGIN = 12            -- gap from screen edges
-- Top-left stack, top to bottom: level badge, settings button, guide card.
-- One place for the sizes, so each piece can sit right below the one above.
-- buttonWidth: the SETTINGS / TITLES / COSMETICS row under the 280-wide badge (3 x 88 + 2 gaps)
UITheme.LEFT_STACK = { top = 8, badgeHeight = 64, gap = 8, settingsHeight = 26, buttonWidth = 88 }
UITheme.PANEL_TRANSPARENCY = 0.04   -- near solid: bright world signs must not show through text

local COLORS = UITheme.COLORS

-- ─────────────────────────────────────────
-- SMALL BUILDERS
-- ─────────────────────────────────────────

function UITheme.corner(parent : GuiObject, radius : number?)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius or 8)
    corner.Parent = parent
    return corner
end

-- UIStroke draws an outline around a frame. Only one is drawn per frame,
-- so recolor the existing one instead of adding a second.
function UITheme.stroke(parent : GuiObject, color : Color3?, thickness : number?)
    local stroke = Instance.new("UIStroke")
    stroke.Color = color or COLORS.edge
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

function UITheme.list(parent : GuiObject, direction : Enum.FillDirection?, gap : number?)
    local layout = Instance.new("UIListLayout")
    layout.FillDirection = direction or Enum.FillDirection.Vertical
    layout.Padding = UDim.new(0, gap or 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = parent
    return layout
end

function UITheme.screenGui(parent : Instance, name : string, layer : number, enabled : boolean?) : ScreenGui
    local gui = Instance.new("ScreenGui")
    gui.Name = name
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = false   -- keep clear of the Roblox top bar
    gui.DisplayOrder = layer
    gui.Enabled = enabled ~= false
    gui.Parent = parent
    return gui
end

-- A themed panel: dark fill, rounded corners, brass edge
function UITheme.panel(parent : Instance, name : string, position : UDim2, size : UDim2) : Frame
    local frame = Instance.new("Frame")
    frame.Name = name
    frame.Position = position
    frame.Size = size
    frame.BackgroundColor3 = COLORS.panel
    frame.BackgroundTransparency = UITheme.PANEL_TRANSPARENCY
    frame.BorderSizePixel = 0
    frame.Parent = parent
    UITheme.corner(frame, 10)
    UITheme.stroke(frame)
    return frame
end

-- An invisible frame that only groups or positions children
function UITheme.group(parent : Instance, name : string, position : UDim2, size : UDim2) : Frame
    local frame = Instance.new("Frame")
    frame.Name = name
    frame.Position = position
    frame.Size = size
    frame.BackgroundTransparency = 1
    frame.BorderSizePixel = 0
    frame.Parent = parent
    return frame
end

function UITheme.label(parent : Instance, name : string, text : string, font : Enum.Font?, size : number?, color : Color3?) : TextLabel
    local label = Instance.new("TextLabel")
    label.Name = name
    label.Text = text
    label.BackgroundTransparency = 1
    label.Font = font or UITheme.FONTS.body
    label.TextSize = size or 16
    label.TextColor3 = color or COLORS.text
    label.Size = UDim2.new(1, 0, 0, (size or 16) + 6)
    label.Parent = parent
    return label
end

-- ─────────────────────────────────────────
-- BUTTONS
-- ─────────────────────────────────────────

-- Button looks. Controllers switch between them with setButtonStyle as
-- state changes (affordable or not, owned or not), so every button in
-- the game means the same thing by the same color.
local BUTTON_STYLES = {
    primary   = { bg = COLORS.amber,      text = COLORS.dark,    edge = COLORS.amber },     -- the main action
    secondary = { bg = COLORS.panelLight, text = COLORS.text,    edge = COLORS.edge },
    tesla     = { bg = COLORS.teslaDark,  text = COLORS.text,    edge = COLORS.tesla },     -- equip, select
    danger    = { bg = COLORS.dangerDark, text = COLORS.text,    edge = COLORS.danger },
    disabled  = { bg = COLORS.disabled,   text = COLORS.subtext, edge = COLORS.disabled },
}

function UITheme.setButtonStyle(button : GuiButton, styleName : string)
    local style = BUTTON_STYLES[styleName] or BUTTON_STYLES.secondary
    button.BackgroundColor3 = style.bg
    if button:IsA("TextButton") then
        button.TextColor3 = style.text
    end
    local stroke = button:FindFirstChildOfClass("UIStroke")
    if stroke then stroke.Color = style.edge end
    button.AutoButtonColor = styleName ~= "disabled"
end

function UITheme.button(parent : Instance, name : string, text : string, styleName : string?, size : UDim2?) : TextButton
    local button = Instance.new("TextButton")
    button.Name = name
    button.Text = text
    button.Font = UITheme.FONTS.header
    button.TextSize = 18
    button.Size = size or UDim2.new(1, 0, 0, 40)
    button.BorderSizePixel = 0
    button.Parent = parent
    UITheme.corner(button, 8)
    UITheme.stroke(button, nil, 1.5)
    UITheme.setButtonStyle(button, styleName or "secondary")
    return button
end

-- The square X in a window's top-right corner
function UITheme.closeButton(parent : Instance) : TextButton
    local close = UITheme.button(parent, "CloseButton", "X", "secondary", UDim2.new(0, 36, 0, 36))
    close.AnchorPoint = Vector2.new(1, 0)
    close.Position = UDim2.new(1, 0, 0, 0)
    close.TextSize = 20
    close.ZIndex = 5
    return close
end

-- ─────────────────────────────────────────
-- BARS
-- ─────────────────────────────────────────

-- A horizontal progress bar. Returns the track and the fill; set the
-- fill's Size.X.Scale (0 to 1) to show progress.
function UITheme.bar(parent : Instance, name : string, position : UDim2, size : UDim2, fillColor : Color3?) : (Frame, Frame)
    local track = Instance.new("Frame")
    track.Name = name
    track.Position = position
    track.Size = size
    track.BackgroundColor3 = COLORS.track
    track.BorderSizePixel = 0
    track.ClipsDescendants = true
    track.Parent = parent
    UITheme.corner(track, 6)
    UITheme.stroke(track, COLORS.panelLight, 1)

    local fill = Instance.new("Frame")
    fill.Name = "Fill"
    fill.Size = UDim2.new(0, 0, 1, 0)
    fill.BackgroundColor3 = fillColor or COLORS.tesla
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

-- ─────────────────────────────────────────
-- FITTING SMALL SCREENS
-- ─────────────────────────────────────────

-- Shrinks a frame (and everything in it) on screens smaller than the
-- size it was designed for, so a phone shows the same layout, smaller,
-- instead of pieces running into each other. UIScale scales around the
-- frame's AnchorPoint, so anchor each frame at the corner it hugs.
-- Never grows past 1, and never below MIN_SCALE so text stays readable.
local MIN_SCALE = 0.62

function UITheme.autoScale(frame : GuiObject, designWidth : number, designHeight : number) : UIScale
    local scale = Instance.new("UIScale")
    scale.Name = "FitScale"
    scale.Parent = frame

    local function update()
        local camera = Workspace.CurrentCamera
        if not camera then return end
        local viewport = camera.ViewportSize
        local fit = math.min(viewport.X / designWidth, viewport.Y / designHeight, 1)
        scale.Scale = math.max(fit, MIN_SCALE)
    end

    update()
    local camera = Workspace.CurrentCamera
    if camera then
        camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
    end
    return scale
end

-- Design size every top-of-screen HUD piece is laid out for. Below this
-- width the three top zones would touch, so they all shrink together.
UITheme.HUD_DESIGN_WIDTH  = 1000
UITheme.HUD_DESIGN_HEIGHT = 560

-- ─────────────────────────────────────────
-- POPUP WINDOWS
-- ─────────────────────────────────────────

-- Builds a popup window: a dim overlay, a centered card of a fixed design
-- size (scaled down on small screens), a title, and a close button.
-- Register the returned gui with ScreenManager, which opens and closes it.
-- Returns { gui, card, title, close, body } where body is the area under
-- the title for the window's content.
function UITheme.window(parent : Instance, name : string, titleText : string, width : number, height : number)
    local gui = UITheme.screenGui(parent, name, UITheme.LAYER.modal, false)
    gui.IgnoreGuiInset = true   -- the overlay covers the whole screen

    local overlay = Instance.new("Frame")
    overlay.Name = "Overlay"
    overlay.Size = UDim2.new(1, 0, 1, 0)
    overlay.BackgroundColor3 = COLORS.overlay
    overlay.BackgroundTransparency = 0.45
    overlay.BorderSizePixel = 0
    overlay.Active = true   -- swallows clicks so the world behind is not clicked
    overlay.Parent = gui

    local card = UITheme.panel(overlay, "Card", UDim2.new(0.5, 0, 0.5, 0), UDim2.new(0, width, 0, height))
    card.AnchorPoint = Vector2.new(0.5, 0.5)
    card.BackgroundTransparency = 0.03
    UITheme.padding(card, 16)
    -- design size plus room for the top bar and a margin
    UITheme.autoScale(card, width + 32, height + 90)
    local pop = Instance.new("UIScale")   -- ScreenManager tweens this to pop the window in
    pop.Name = "PopScale"
    pop.Parent = card

    local title = UITheme.label(card, "Title", titleText, UITheme.FONTS.header, 30, COLORS.amber)
    title.Size = UDim2.new(1, -44, 0, 36)
    title.TextXAlignment = Enum.TextXAlignment.Left

    local close = UITheme.closeButton(card)

    local body = UITheme.group(card, "Body", UDim2.new(0, 0, 0, 44), UDim2.new(1, 0, 1, -44))

    return { gui = gui, card = card, title = title, close = close, body = body }
end

-- The pop-in used by every window and popup
function UITheme.popIn(scale : UIScale)
    scale.Scale = 0.88
    TweenService:Create(scale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

return UITheme

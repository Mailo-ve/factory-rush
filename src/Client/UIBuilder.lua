-- UIBuilder.lua
-- Creates all UI elements programmatically
-- All element names must match UIService.collectUIReferences() exactly
-- Called once from Main.client.lua before UIService.init()
-- World-first design: ShopPanel removed, StatsPanel added
-- Gameplay interactions happen through world ProximityPrompts, not HUD buttons

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

local MachineConfig = require(ReplicatedStorage.Shared.Config.MachineConfig)
local UpgradeConfig = require(ReplicatedStorage.Shared.Config.UpgradeConfig)
local UIConfig      = require(ReplicatedStorage.Shared.Config.UIConfig)
local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)
local ItemConfig        = require(ReplicatedStorage.Shared.Config.ItemConfig)
local StatueConfig      = require(ReplicatedStorage.Shared.Config.StatueConfig)
local StatueModel       = require(ReplicatedStorage.Shared.Util.StatueModel)

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local UIBuilder = {}

-- ─────────────────────────────────────────
-- COLORS AND FONTS
-- ─────────────────────────────────────────

local COLORS = {
    background      = Color3.fromRGB(30, 30, 40),
    panel           = Color3.fromRGB(45, 45, 60),
    button          = Color3.fromRGB(60, 120, 200),
    buttonBranch    = Color3.fromRGB(180, 100, 50),
    text            = Color3.fromRGB(255, 255, 255),
    subtext         = Color3.fromRGB(180, 180, 200),
    accent          = Color3.fromRGB(100, 220, 130),
    accentDark      = Color3.fromRGB(46, 150, 80),
    gold            = Color3.fromRGB(255, 206, 90),
    danger          = Color3.fromRGB(220, 80, 80),
    transparent     = Color3.fromRGB(0, 0, 0),
}

local FONTS = {
    header  = Enum.Font.GothamBold,
    body    = Enum.Font.Gotham,
    mono    = Enum.Font.RobotoMono,
}

-- ─────────────────────────────────────────
-- PRIVATE HELPERS
-- ─────────────────────────────────────────

local function makeScreenGui(name, enabled)
    local gui               = Instance.new("ScreenGui")
    gui.Name                = name
    gui.ResetOnSpawn        = false
    gui.IgnoreGuiInset      = true
    gui.Enabled             = enabled
    gui.Parent              = playerGui
    return gui
end

local function makeFrame(parent, name, position, size, color, transparency)
    local frame                     = Instance.new("Frame")
    frame.Name                      = name
    frame.Position                  = position
    frame.Size                      = size
    frame.BackgroundColor3          = color or COLORS.panel
    frame.BackgroundTransparency    = transparency or 0
    frame.BorderSizePixel           = 0
    frame.Parent                    = parent
    return frame
end

local function makeLabel(parent, name, text, position, size, fontSize, color, font)
    local label                     = Instance.new("TextLabel")
    label.Name                      = name
    label.Text                      = text
    label.Position                  = position
    label.Size                      = size
    label.BackgroundTransparency    = 1
    label.TextColor3                = color or COLORS.text
    label.Font                      = font or FONTS.body
    label.TextSize                  = fontSize or 16
    label.TextXAlignment            = Enum.TextXAlignment.Left
    label.TextYAlignment            = Enum.TextYAlignment.Center
    label.Parent                    = parent
    return label
end

local function makeButton(parent, name, text, position, size, color)
    local button                    = Instance.new("TextButton")
    button.Name                     = name
    button.Text                     = text
    button.Position                 = position
    button.Size                     = size
    button.BackgroundColor3         = color or COLORS.button
    button.TextColor3               = COLORS.text
    button.Font                     = FONTS.header
    button.TextSize                 = 15
    button.BorderSizePixel          = 0
    button.AutoButtonColor          = true
    button.Parent                   = parent

    local corner        = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent       = button

    return button
end

local function addCorner(frame, radius)
    local corner        = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius or 12)
    corner.Parent       = frame
end

local function addPadding(frame, padding)
    local pad           = Instance.new("UIPadding")
    pad.PaddingTop      = UDim.new(0, padding)
    pad.PaddingBottom   = UDim.new(0, padding)
    pad.PaddingLeft     = UDim.new(0, padding)
    pad.PaddingRight    = UDim.new(0, padding)
    pad.Parent          = frame
end

local function addListLayout(frame, direction, padding)
    local layout                = Instance.new("UIListLayout")
    layout.FillDirection        = direction or Enum.FillDirection.Vertical
    layout.Padding              = UDim.new(0, padding or 8)
    layout.SortOrder            = Enum.SortOrder.LayoutOrder
    layout.Parent               = frame
end

local function buildNoticeToast()
    local gui = makeScreenGui("NoticeToast", false)
    gui.IgnoreGuiInset = false

    local card = makeFrame(gui, "Card",
        UDim2.new(0.5, -170, 0.78, 0),
        UDim2.new(0, 340, 0, 46),
        Color3.fromRGB(235, 225, 225), 0)
    addCorner(card, 12)

    local label = makeLabel(card, "Label", "",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 1, 0),
        18, Color3.fromRGB(150, 20, 20), FONTS.header)
    label.TextXAlignment = Enum.TextXAlignment.Center
end

-- ─────────────────────────────────────────
-- WAITING SCREEN
-- ─────────────────────────────────────────

local function buildWaitingScreen()
    local gui = makeScreenGui("WaitingScreen", false)
    gui.IgnoreGuiInset = false

    local card = makeFrame(gui, "Card",
        UDim2.new(0.5, -150, 0, 16),
        UDim2.new(0, 300, 0, 90),
        COLORS.panel, 0)
    addCorner(card, 16)
    addPadding(card, 16)

    local title = makeLabel(card, "Title", "Waiting for Players",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0.45, 0),
        18, COLORS.text, FONTS.header)
    title.TextXAlignment = Enum.TextXAlignment.Center

    local sub = makeLabel(card, "Subtitle",
        "Match starts when enough players join",
        UDim2.new(0, 0, 0.5, 0),
        UDim2.new(1, 0, 0.4, 0),
        13, COLORS.subtext, FONTS.body)
    sub.TextXAlignment = Enum.TextXAlignment.Center
end

-- ─────────────────────────────────────────
-- COUNTDOWN SCREEN
-- ─────────────────────────────────────────

local function buildCountdownScreen()
    local gui = makeScreenGui("CountdownScreen", false)

    local overlay = makeFrame(gui, "Overlay",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 1, 0),
        COLORS.background, 0.4)

    local card = makeFrame(overlay, "Card",
        UDim2.new(0.5, -160, 0.5, -140),
        UDim2.new(0, 320, 0, 280),
        COLORS.panel, 0)
    addCorner(card, 16)

    local title = makeLabel(card, "Title", "Match Starting",
        UDim2.new(0, 0, 0.04, 0),
        UDim2.new(1, 0, 0.18, 0),
        18, COLORS.subtext, FONTS.header)
    title.TextXAlignment = Enum.TextXAlignment.Center

    local countLabel = makeLabel(card, "CountdownLabel", "10",
        UDim2.new(0, 0, 0.22, 0),
        UDim2.new(1, 0, 0.5, 0),
        80, COLORS.accent, FONTS.header)
    countLabel.TextXAlignment = Enum.TextXAlignment.Center

    local modifierLabel = makeLabel(card, "ModifierLabel", "",
        UDim2.new(0, 12, 0.74, 0),
        UDim2.new(1, -24, 0.24, 0),
        14, COLORS.subtext, FONTS.body)
    modifierLabel.TextXAlignment = Enum.TextXAlignment.Center
    modifierLabel.TextWrapped     = true
end

-- ─────────────────────────────────────────
-- WIN SCREEN
-- ─────────────────────────────────────────

local function buildWinScreen()
    local gui = makeScreenGui("WinScreen", false)

    local overlay = makeFrame(gui, "Overlay",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 1, 0),
        COLORS.background, 0.3)

    local card = makeFrame(overlay, "Card",
        UDim2.new(0.5, -200, 0, 20),
        UDim2.new(0, 400, 0, 420),
        COLORS.panel, 0)
    addCorner(card, 16)
    addPadding(card, 28)

    local winLabel = makeLabel(card, "WinLabel", "",
        UDim2.new(0, 0, 0.05, 0),
        UDim2.new(1, 0, 0.18, 0),
        20, COLORS.text, FONTS.header)
    winLabel.TextXAlignment = Enum.TextXAlignment.Center
    winLabel.TextWrapped    = true

    local standingsList = Instance.new("Frame")
    standingsList.Name                   = "StandingsList"
    standingsList.BackgroundTransparency = 1
    standingsList.Position                = UDim2.new(0, 0, 0.26, 0)
    standingsList.Size                     = UDim2.new(1, 0, 0.58, 0)
    standingsList.Parent                   = card

    local listLayout = Instance.new("UIListLayout")
    listLayout.SortOrder = Enum.SortOrder.LayoutOrder
    listLayout.Padding    = UDim.new(0, 4)
    listLayout.Parent     = standingsList

    for i = 1, 8 do
        local row = Instance.new("TextLabel")
        row.Name                    = "Row" .. i
        row.Size                      = UDim2.new(1, 0, 0, 22)
        row.BackgroundTransparency   = 1
        row.Font                       = FONTS.body
        row.TextSize                    = 14
        row.TextColor3                   = COLORS.text
        row.TextXAlignment                = Enum.TextXAlignment.Left
        row.Text                           = ""
        row.Visible                         = false
        row.LayoutOrder                      = i
        row.Parent                            = standingsList
    end

    local sub = makeLabel(card, "SubLabel", "Next match starting soon...",
        UDim2.new(0, 0, 0.88, 0),
        UDim2.new(1, 0, 0.1, 0),
        14, COLORS.subtext, FONTS.body)
    sub.TextXAlignment = Enum.TextXAlignment.Center
end

local function buildEventBanner()
    local gui = makeScreenGui("EventBanner", false)
    gui.IgnoreGuiInset = false

    local card = makeFrame(gui, "Card",
        UDim2.new(0.5, -220, 0, 16),
        UDim2.new(0, 440, 0, 70),
        Color3.fromRGB(120, 40, 40), 0)
    addCorner(card, 16)
    addPadding(card, 12)

    local title = makeLabel(card, "Title", "",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0.5, 0),
        18, COLORS.text, FONTS.header)
    title.TextXAlignment = Enum.TextXAlignment.Center

    local subtitle = makeLabel(card, "Subtitle", "",
        UDim2.new(0, 0, 0.5, 0),
        UDim2.new(1, 0, 0.5, 0),
        13, COLORS.subtext, FONTS.body)
    subtitle.TextXAlignment = Enum.TextXAlignment.Center
end


-- ─────────────────────────────────────────
-- HUD COMPONENTS
-- ─────────────────────────────────────────

local function buildMoneyDisplay(hud)
    local moneyFrame = makeFrame(hud, "MoneyDisplay",
        UDim2.new(0.5, -100, 0, 20),
        UDim2.new(0, 200, 0, 72),
        COLORS.panel, 0)
    addCorner(moneyFrame, 10)
    addPadding(moneyFrame, 10)

    makeLabel(moneyFrame, "MoneyLabel", "$0",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0.55, 0),
        26, COLORS.accent, FONTS.header)

    makeLabel(moneyFrame, "IncomeLabel", "$0 per tick",
        UDim2.new(0, 0, 0.55, 0),
        UDim2.new(1, 0, 0.4, 0),
        13, COLORS.subtext, FONTS.body)
end

-- Overdrive: repeatable +income purchase, right under the money display.
-- OverdriveController fills in the level and price.
local function buildOverdriveButton(hud)
    local button = makeButton(hud, "OverdriveButton", "",
        UDim2.new(0.5, -100, 0, 98),
        UDim2.new(0, 200, 0, 46),
        COLORS.buttonBranch)

    local stroke     = Instance.new("UIStroke")
    stroke.Name      = "Stroke"
    stroke.Color     = COLORS.gold
    stroke.Thickness = 2
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Parent    = button

    local title = makeLabel(button, "TitleLabel", "OVERDRIVE  Lv 0",
        UDim2.new(0, 0, 0, 4),
        UDim2.new(1, 0, 0, 20),
        15, COLORS.text, FONTS.header)
    title.TextXAlignment = Enum.TextXAlignment.Center

    local detail = makeLabel(button, "DetailLabel", "",
        UDim2.new(0, 0, 0, 24),
        UDim2.new(1, 0, 0, 18),
        12, COLORS.text, FONTS.body)
    detail.TextXAlignment = Enum.TextXAlignment.Center
end

local function buildLeaderboard(hud)
    local frame = makeFrame(hud, "Leaderboard",
        UDim2.new(1, -216, 0, 12),
        UDim2.new(0, 200, 0, 0),
        COLORS.panel, 0)
    frame.AutomaticSize = Enum.AutomaticSize.Y
    addCorner(frame, 10)
    addPadding(frame, 10)
    addListLayout(frame, Enum.FillDirection.Vertical, 4)

    local title = makeLabel(frame, "Title", "LEADERBOARD",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0, 20),
        12, COLORS.subtext, FONTS.header)
    title.TextXAlignment = Enum.TextXAlignment.Center

    -- Template entry cloned by UIService for each player
    local template = makeLabel(frame, "EntryTemplate", "1. Player  $0",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0, 22),
        13, COLORS.text, FONTS.mono)
    template.Visible = false
end

-- StatsPanel: shown when player presses E on a built machine
-- Contains machine type label, upgrade branch buttons, status label
-- ShopPanel has been removed — buying now happens through world ProximityPrompts
local function buildStatsPanel(hud)
    local panel = makeFrame(hud, "StatsPanel",
        UDim2.new(0.5, -180, 0.5, -220),
        UDim2.new(0, 360, 0, 440),
        COLORS.panel, 0)
    panel.Visible = false
    addCorner(panel, 14)
    addPadding(panel, 16)
    addListLayout(panel, Enum.FillDirection.Vertical, 10)

    makeLabel(panel, "Title", "⚙️  Machine Info",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0, 32),
        18, COLORS.text, FONTS.header)

    -- Shows the machine type name, populated by UIService.showStatsPanel()
    makeLabel(panel, "MachineTypeLabel", "",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0, 24),
        15, COLORS.subtext, FONTS.body)

    makeLabel(panel, "UpgradeTitle", "Choose Upgrade Path",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0, 22),
        13, COLORS.subtext, FONTS.header)

    -- Branch A button — text populated by UIService from UpgradeConfig
    local btnA = makeButton(panel, "UpgradeBranchA", "Branch A",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0, 70),
        COLORS.buttonBranch)
    btnA.TextWrapped = true

    -- Branch B button — text populated by UIService from UpgradeConfig
    local btnB = makeButton(panel, "UpgradeBranchB", "Branch B",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0, 70),
        COLORS.buttonBranch)
    btnB.TextWrapped = true

    -- Shown instead of branch buttons when machine is already upgraded
    local statusLabel = makeLabel(panel, "UpgradeStatusLabel", "",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0, 28),
        14, COLORS.accent, FONTS.body)
    statusLabel.Visible         = false
    statusLabel.TextXAlignment  = Enum.TextXAlignment.Center

    makeButton(panel, "CloseStats", "✕  Close",
        UDim2.new(0, 0, 0, 0),
        UDim2.new(1, 0, 0, 40),
        COLORS.danger)
end

-- ─────────────────────────────────────────
-- DAILY REWARD POPUP
-- Layout only. DailyRewardController fills in the state and handles input.
-- Sized in Scale with a max size, so it fits phones and desktops alike.
-- ─────────────────────────────────────────

local function buildDailyRewardPopup()
    local gui = makeScreenGui("DailyRewardPopup", false)
    gui.DisplayOrder = 10   -- above the HUD and lobby screens

    local overlay = makeFrame(gui, "Overlay", UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 1, 0), COLORS.transparent, 0.45)

    local card = makeFrame(overlay, "Card", UDim2.new(0.5, 0, 0.5, 0), UDim2.new(0.92, 0, 0, 330), COLORS.background)
    card.AnchorPoint = Vector2.new(0.5, 0.5)
    addCorner(card, 16)
    local sizeLimit = Instance.new("UISizeConstraint")
    sizeLimit.MaxSize = Vector2.new(640, 330)
    sizeLimit.Parent = card
    local stroke = Instance.new("UIStroke")
    stroke.Color = COLORS.gold
    stroke.Thickness = 2
    stroke.Parent = card
    -- the controller tweens this for the pop-in animation
    local scale = Instance.new("UIScale")
    scale.Name = "PopScale"
    scale.Parent = card

    local title = makeLabel(card, "Title", "DAILY REWARD", UDim2.new(0, 0, 0, 14), UDim2.new(1, 0, 0, 36), 28, COLORS.gold, FONTS.header)
    title.TextXAlignment = Enum.TextXAlignment.Center
    local streak = makeLabel(card, "StreakLabel", "", UDim2.new(0, 16, 0, 52), UDim2.new(1, -32, 0, 24), 16, COLORS.subtext, FONTS.body)
    streak.TextXAlignment = Enum.TextXAlignment.Center

    -- seven day tiles in a row; each is 1/7 wide minus its share of the gaps
    local days = makeFrame(card, "Days", UDim2.new(0, 16, 0, 90), UDim2.new(1, -32, 0, 124), COLORS.transparent, 1)
    addListLayout(days, Enum.FillDirection.Horizontal, 7)
    for i, reward in ipairs(DailyRewardConfig.REWARDS) do
        local tile = makeFrame(days, "Day" .. i, UDim2.new(0, 0, 0, 0), UDim2.new(1 / 7, -6, 1, 0), COLORS.panel)
        tile.LayoutOrder = i
        addCorner(tile, 10)
        local tileStroke = Instance.new("UIStroke")
        tileStroke.Name = "Highlight"
        tileStroke.Color = COLORS.gold
        tileStroke.Thickness = 2
        tileStroke.Enabled = false
        tileStroke.Parent = tile

        local dayLabel = makeLabel(tile, "DayLabel", "DAY " .. i, UDim2.new(0, 0, 0, 6), UDim2.new(1, 0, 0, 18), 13, COLORS.subtext, FONTS.header)
        dayLabel.TextXAlignment = Enum.TextXAlignment.Center

        local text = reward.scrap .. "\n" .. DailyRewardConfig.CURRENCY_NAME
        if reward.item and ItemConfig[reward.item] then
            text = text .. "\n+" .. (reward.itemAmount or 1) .. " " .. ItemConfig[reward.item].name
        end
        local rewardLabel = makeLabel(tile, "RewardLabel", text, UDim2.new(0, 4, 0, 26), UDim2.new(1, -8, 1, -52), 16, COLORS.text, FONTS.header)
        rewardLabel.TextXAlignment = Enum.TextXAlignment.Center
        rewardLabel.TextScaled = true
        rewardLabel.TextWrapped = true

        local stateLabel = makeLabel(tile, "StateLabel", "", UDim2.new(0, 0, 1, -22), UDim2.new(1, 0, 0, 18), 11, COLORS.accent, FONTS.header)
        stateLabel.TextXAlignment = Enum.TextXAlignment.Center
    end

    local balance = makeLabel(card, "BalanceLabel", "", UDim2.new(0, 16, 0, 222), UDim2.new(1, -32, 0, 22), 15, COLORS.subtext, FONTS.body)
    balance.TextXAlignment = Enum.TextXAlignment.Center

    local claim = makeButton(card, "ClaimButton", "CLAIM", UDim2.new(0.5, -110, 1, -66), UDim2.new(0, 220, 0, 48), COLORS.accentDark)
    claim.TextSize = 20

    makeButton(card, "CloseButton", "X", UDim2.new(1, -46, 0, 10), UDim2.new(0, 36, 0, 36), COLORS.panel)
end

-- ─────────────────────────────────────────
-- STATUE SHOP
-- Opened from the lobby StatueVendor. One card per statue for sale, each
-- with a 3D preview (a ViewportFrame renders models placed inside it with
-- its own camera, separate from the world).
-- StatueController fills in the per-player parts (balance, buttons).
-- ─────────────────────────────────────────

local function buildStatuePreview(card, def)
    local viewport = Instance.new("ViewportFrame")
    viewport.Name                   = "Preview"
    viewport.Position               = UDim2.new(0, 8, 0, 8)
    viewport.Size                   = UDim2.new(1, -16, 0, 112)
    viewport.BackgroundColor3       = COLORS.background
    viewport.Ambient                = Color3.fromRGB(150, 150, 160)
    viewport.LightColor             = Color3.fromRGB(255, 240, 220)
    viewport.LightDirection         = Vector3.new(-1, -1, 1)
    viewport.Parent                 = card
    addCorner(viewport, 8)

    local model = StatueModel.create(def)
    model.Parent = viewport

    -- frame the model from its front (-Z), slightly to the side and above
    local center, size = model:GetBoundingBox()
    local distance = math.max(size.X, size.Y, size.Z) * 1.5
    local camera = Instance.new("Camera")
    camera.FieldOfView = 40
    camera.CFrame = CFrame.lookAt(
        (center * CFrame.new(distance * 0.45, size.Y * 0.1, -distance)).Position,
        center.Position
    )
    camera.Parent = viewport
    viewport.CurrentCamera = camera
end

local function buildStatueShop()
    local gui = makeScreenGui("StatueShop", false)
    gui.DisplayOrder = 10

    local overlay = makeFrame(gui, "Overlay", UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 1, 0), COLORS.transparent, 0.45)

    local card = makeFrame(overlay, "Card", UDim2.new(0.5, 0, 0.5, 0), UDim2.new(0.94, 0, 0.86, 0), COLORS.background)
    card.AnchorPoint = Vector2.new(0.5, 0.5)
    addCorner(card, 16)
    local sizeLimit = Instance.new("UISizeConstraint")
    sizeLimit.MaxSize = Vector2.new(780, 540)
    sizeLimit.Parent = card
    local stroke = Instance.new("UIStroke")
    stroke.Color = COLORS.gold
    stroke.Thickness = 2
    stroke.Parent = card
    local scale = Instance.new("UIScale")
    scale.Name = "PopScale"
    scale.Parent = card

    local title = makeLabel(card, "Title", "STATUES", UDim2.new(0, 0, 0, 12), UDim2.new(1, 0, 0, 34), 28, COLORS.gold, FONTS.header)
    title.TextXAlignment = Enum.TextXAlignment.Center
    local subtitle = makeLabel(card, "Subtitle", "One statue stands on your plot each match. It awakens a minute in.",
        UDim2.new(0, 16, 0, 46), UDim2.new(1, -32, 0, 20), 14, COLORS.subtext, FONTS.body)
    subtitle.TextXAlignment = Enum.TextXAlignment.Center
    local balance = makeLabel(card, "BalanceLabel", "", UDim2.new(0, 16, 0, 68), UDim2.new(1, -32, 0, 22), 16, COLORS.text, FONTS.header)
    balance.TextXAlignment = Enum.TextXAlignment.Center

    makeButton(card, "CloseButton", "X", UDim2.new(1, -46, 0, 10), UDim2.new(0, 36, 0, 36), COLORS.panel)

    local grid = Instance.new("ScrollingFrame")
    grid.Name                   = "Grid"
    grid.Position               = UDim2.new(0, 16, 0, 100)
    grid.Size                   = UDim2.new(1, -32, 1, -116)
    grid.BackgroundTransparency = 1
    grid.BorderSizePixel        = 0
    grid.ScrollBarThickness     = 6
    grid.CanvasSize             = UDim2.new(0, 0, 0, 0)
    grid.AutomaticCanvasSize    = Enum.AutomaticSize.Y
    grid.Parent                 = card
    local layout = Instance.new("UIGridLayout")
    layout.CellSize             = UDim2.new(0, 168, 0, 262)
    layout.CellPadding          = UDim2.new(0, 10, 0, 10)
    layout.HorizontalAlignment  = Enum.HorizontalAlignment.Center
    layout.SortOrder            = Enum.SortOrder.LayoutOrder
    layout.Parent               = grid
    addPadding(grid, 4)

    local order = 0
    for _, def in ipairs(StatueConfig.STATUES) do
        if def.purchasable == false then continue end
        order += 1
        local style = StatueModel.getStyle(def)

        local item = makeFrame(grid, "Card_" .. def.id, UDim2.new(0, 0, 0, 0), UDim2.new(0, 0, 0, 0), COLORS.panel)
        item.LayoutOrder = order
        addCorner(item, 10)
        local itemStroke = Instance.new("UIStroke")
        itemStroke.Name = "RarityStroke"
        itemStroke.Color = style.color
        itemStroke.Thickness = 2
        itemStroke.Parent = item

        buildStatuePreview(item, def)

        local name = makeLabel(item, "NameLabel", def.name, UDim2.new(0, 8, 0, 124), UDim2.new(1, -16, 0, 20), 15, COLORS.text, FONTS.header)
        name.TextXAlignment = Enum.TextXAlignment.Center
        name.TextScaled = true
        local rarity = makeLabel(item, "RarityLabel", string.upper(def.rarity), UDim2.new(0, 8, 0, 144), UDim2.new(1, -16, 0, 16), 12, style.color, FONTS.header)
        rarity.TextXAlignment = Enum.TextXAlignment.Center
        local bonus = makeLabel(item, "BonusLabel", def.description, UDim2.new(0, 8, 0, 162), UDim2.new(1, -16, 0, 44), 13, COLORS.subtext, FONTS.body)
        bonus.TextXAlignment = Enum.TextXAlignment.Center
        bonus.TextYAlignment = Enum.TextYAlignment.Top
        bonus.TextWrapped = true

        local button = makeButton(item, "ActionButton", "", UDim2.new(0, 8, 1, -46), UDim2.new(1, -16, 0, 38), COLORS.accentDark)
        button.TextSize = 15
    end
end

-- ─────────────────────────────────────────
-- HUD ROOT
-- ─────────────────────────────────────────

local function buildHUD()
    local gui = makeScreenGui("HUD", false)
    gui.IgnoreGuiInset = true 

    buildMoneyDisplay(gui)
    buildOverdriveButton(gui)
    buildLeaderboard(gui)
    buildStatsPanel(gui)
    -- ShopPanel intentionally omitted:
    -- machine purchases happen through world ProximityPrompts on pads
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Builds the entire UI tree
-- Must be called from Main.client.lua before UIService.init()
-- UIService.collectUIReferences() will fail if called before this
function UIBuilder.build()
    buildWaitingScreen()
    buildCountdownScreen()
    buildWinScreen()
    buildHUD()
    buildEventBanner()
    buildNoticeToast()
    buildDailyRewardPopup()
    buildStatueShop()
    print("UIBuilder: all UI elements created")
end

return UIBuilder
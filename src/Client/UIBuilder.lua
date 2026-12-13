-- UIBuilder.lua
-- Creates the screen UI layouts programmatically, all in the UITheme style.
-- Layout only: UIService and the controllers fill in text and state.
-- Element names must match what UIService and the controllers look up.
-- Called once from Main.client.lua before UIService.init().
--
-- Screen zones are described at the top of UITheme.lua. Pieces that
-- share a zone sit in one container with a list layout, so they stack
-- instead of overlapping, and the container shrinks as a whole on small
-- screens (UITheme.autoScale).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)
local ItemConfig        = require(ReplicatedStorage.Shared.Config.ItemConfig)
local StatueConfig      = require(ReplicatedStorage.Shared.Config.StatueConfig)
local StatueModel       = require(ReplicatedStorage.Shared.Util.StatueModel)
local UITheme           = require(script.Parent.UITheme)

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local COLORS, FONTS, LAYER = UITheme.COLORS, UITheme.FONTS, UITheme.LAYER
local MARGIN = UITheme.MARGIN

local UIBuilder = {}

-- Widths of the top-center stack and the top-right leaderboard
local TOP_WIDTH         = 320
local LEADERBOARD_WIDTH = 230

local function hudScale(frame : GuiObject)
    UITheme.autoScale(frame, UITheme.HUD_DESIGN_WIDTH, UITheme.HUD_DESIGN_HEIGHT)
end

local function leftLabel(label : TextLabel) : TextLabel
    label.TextXAlignment = Enum.TextXAlignment.Left
    return label
end

local function rightLabel(label : TextLabel) : TextLabel
    label.TextXAlignment = Enum.TextXAlignment.Right
    return label
end

-- ─────────────────────────────────────────
-- LOBBY STATUS (top center, lobby only)
-- Queue state and the pre-match countdown, in one compact card.
-- ─────────────────────────────────────────

local function buildLobbyStatus()
    local gui = UITheme.screenGui(playerGui, "LobbyStatus", LAYER.hud, true)

    local card = UITheme.panel(gui, "Card", UDim2.new(0.5, 0, 0, 8), UDim2.new(0, 360, 0, 62))
    card.AnchorPoint = Vector2.new(0.5, 0)
    UITheme.padding(card, 8)
    hudScale(card)

    local title = UITheme.label(card, "Title", "", FONTS.header, 22, COLORS.text)
    title.Size = UDim2.new(1, 0, 0, 26)

    local subtitle = UITheme.label(card, "Subtitle", "", FONTS.body, 14, COLORS.subtext)
    subtitle.Position = UDim2.new(0, 0, 0, 26)
    subtitle.Size = UDim2.new(1, 0, 0, 20)
    subtitle.TextWrapped = true

    -- live event strip under the card (LiveEventController fills and shows it).
    -- A child of the card, so it scales and hides with it.
    local banner = UITheme.panel(card, "EventBanner", UDim2.new(0.5, 0, 1, 14), UDim2.new(1, 16, 0, 28))
    banner.AnchorPoint = Vector2.new(0.5, 0)
    banner.BackgroundColor3 = COLORS.amber
    banner.Visible = false
    local bannerText = UITheme.label(banner, "Label", "", FONTS.header, 16, COLORS.panel)
    bannerText.Size = UDim2.new(1, 0, 1, 0)
end

-- ─────────────────────────────────────────
-- MATCH HUD
-- ─────────────────────────────────────────

-- Money, race-to-the-goal bar, income and the match timer
local function buildMoneyCard(stack)
    local card = UITheme.panel(stack, "MoneyCard", UDim2.new(), UDim2.new(1, 0, 0, 92))
    card.LayoutOrder = 1
    UITheme.padding(card, 10)

    leftLabel(UITheme.label(card, "MoneyLabel", "$0", FONTS.number, 28, COLORS.amber)).Size = UDim2.new(0.7, 0, 0, 30)

    local timer = rightLabel(UITheme.label(card, "TimerLabel", "", FONTS.header, 24, COLORS.text))
    timer.Size = UDim2.new(0.3, 0, 0, 30)
    timer.Position = UDim2.new(0.7, 0, 0, 0)

    UITheme.bar(card, "GoalBar", UDim2.new(0, 0, 0, 36), UDim2.new(1, 0, 0, 10), COLORS.amber)

    local income = leftLabel(UITheme.label(card, "IncomeLabel", "", FONTS.body, 14, COLORS.subtext))
    income.Position = UDim2.new(0, 0, 0, 50)
    income.Size = UDim2.new(0.6, 0, 0, 20)

    local goal = rightLabel(UITheme.label(card, "GoalLabel", "", FONTS.body, 14, COLORS.subtext))
    goal.Position = UDim2.new(0.6, 0, 0, 50)
    goal.Size = UDim2.new(0.4, 0, 0, 20)
end

-- Overdrive: repeatable +income purchase, under the money card.
-- OverdriveController fills in the level and price.
local function buildOverdriveButton(stack)
    local button = UITheme.button(stack, "OverdriveButton", "", "disabled", UDim2.new(1, 0, 0, 48))
    button.LayoutOrder = 2

    local title = UITheme.label(button, "TitleLabel", "OVERDRIVE", FONTS.header, 18)
    title.Position = UDim2.new(0, 0, 0, 3)
    title.Size = UDim2.new(1, 0, 0, 22)
    local detail = UITheme.label(button, "DetailLabel", "", FONTS.body, 13)
    detail.Position = UDim2.new(0, 0, 0, 25)
    detail.Size = UDim2.new(1, 0, 0, 18)
end

-- Mid-match event messages, under Overdrive so it never covers money.
-- Hidden (Visible = false) when no event is running.
local function buildEventBanner(stack)
    local card = UITheme.panel(stack, "EventBanner", UDim2.new(), UDim2.new(1, 0, 0, 0))
    card.LayoutOrder = 3
    card.AutomaticSize = Enum.AutomaticSize.Y
    card.Visible = false
    UITheme.padding(card, 10)
    UITheme.list(card, Enum.FillDirection.Vertical, 2)

    local title = UITheme.label(card, "Title", "", FONTS.header, 22, COLORS.danger)
    title.LayoutOrder = 1
    local subtitle = UITheme.label(card, "Subtitle", "", FONTS.body, 14, COLORS.text)
    subtitle.LayoutOrder = 2
    subtitle.TextWrapped = true
    subtitle.AutomaticSize = Enum.AutomaticSize.Y
    subtitle.Size = UDim2.new(1, 0, 0, 18)
end

local function buildLeaderboard(gui)
    local frame = UITheme.panel(gui, "Leaderboard", UDim2.new(1, -MARGIN, 0, 8), UDim2.new(0, LEADERBOARD_WIDTH, 0, 0))
    frame.AnchorPoint = Vector2.new(1, 0)
    frame.AutomaticSize = Enum.AutomaticSize.Y
    UITheme.padding(frame, 10)
    UITheme.list(frame, Enum.FillDirection.Vertical, 3)
    hudScale(frame)

    local title = leftLabel(UITheme.label(frame, "Title", "STANDINGS", FONTS.header, 18, COLORS.amber))
    title.LayoutOrder = 0

    -- template row cloned by UIService for each participant
    local row = UITheme.group(frame, "EntryTemplate", UDim2.new(), UDim2.new(1, 0, 0, 22))
    row.BackgroundColor3 = COLORS.teslaDark
    row.Visible = false
    UITheme.corner(row, 4)
    local rank = leftLabel(UITheme.label(row, "Rank", "1", FONTS.header, 16, COLORS.subtext))
    rank.Size = UDim2.new(0, 22, 1, 0)
    local name = leftLabel(UITheme.label(row, "NameLabel", "", FONTS.body, 14, COLORS.text))
    name.Position = UDim2.new(0, 24, 0, 0)
    name.Size = UDim2.new(1, -100, 1, 0)
    name.TextTruncate = Enum.TextTruncate.AtEnd
    local money = rightLabel(UITheme.label(row, "Money", "", FONTS.number, 14, COLORS.amber))
    money.Position = UDim2.new(1, -76, 0, 0)
    money.Size = UDim2.new(0, 72, 1, 0)
end

local function buildHUD()
    local gui = UITheme.screenGui(playerGui, "HUD", LAYER.hud, false)

    local stack = UITheme.group(gui, "TopCenter", UDim2.new(0.5, 0, 0, 8), UDim2.new(0, TOP_WIDTH, 0, 0))
    stack.AnchorPoint = Vector2.new(0.5, 0)
    stack.AutomaticSize = Enum.AutomaticSize.Y
    UITheme.list(stack, Enum.FillDirection.Vertical, 6)
    hudScale(stack)

    buildMoneyCard(stack)
    buildOverdriveButton(stack)
    buildEventBanner(stack)
    buildLeaderboard(gui)
end

-- ─────────────────────────────────────────
-- MACHINE PANEL (popup window)
-- Shown when the player opens a built machine: its type and upgrade paths.
-- ─────────────────────────────────────────

local function buildMachinePanel()
    local window = UITheme.window(playerGui, "MachinePanel", "MACHINE", 380, 330)
    local body = window.body
    UITheme.list(body, Enum.FillDirection.Vertical, 8)

    local machineType = leftLabel(UITheme.label(body, "MachineTypeLabel", "", FONTS.header, 22, COLORS.text))
    machineType.LayoutOrder = 1

    local upgradeTitle = leftLabel(UITheme.label(body, "UpgradeTitle", "CHOOSE AN UPGRADE PATH", FONTS.header, 15, COLORS.subtext))
    upgradeTitle.LayoutOrder = 2

    for i, branch in ipairs({ "A", "B" }) do
        local button = UITheme.button(body, "UpgradeBranch" .. branch, "", "primary", UDim2.new(1, 0, 0, 76))
        button.LayoutOrder = 2 + i
        button.TextWrapped = true
        button.TextSize = 16
        button.Font = FONTS.body
    end

    local status = UITheme.label(body, "UpgradeStatusLabel", "", FONTS.header, 18, COLORS.success)
    status.LayoutOrder = 5
    status.Visible = false
end

-- ─────────────────────────────────────────
-- END-OF-MATCH SCREEN
-- Winner and standings on the left; ProgressionController fills the XP
-- column (XPSlot) on the right, so both live in one card.
-- ─────────────────────────────────────────

local function buildWinScreen()
    local gui = UITheme.screenGui(playerGui, "WinScreen", LAYER.ending, false)
    gui.IgnoreGuiInset = true

    local overlay = UITheme.group(gui, "Overlay", UDim2.new(), UDim2.new(1, 0, 1, 0))
    overlay.BackgroundColor3 = COLORS.overlay
    overlay.BackgroundTransparency = 0.4

    local width, height = 760, 420
    local card = UITheme.panel(overlay, "Card", UDim2.new(0.5, 0, 0.5, 0), UDim2.new(0, width, 0, height))
    card.AnchorPoint = Vector2.new(0.5, 0.5)
    card.BackgroundTransparency = 0.03
    UITheme.padding(card, 18)
    UITheme.autoScale(card, width + 32, height + 100)

    local winLabel = UITheme.label(card, "WinLabel", "", FONTS.header, 34, COLORS.amber)
    winLabel.Size = UDim2.new(1, 0, 0, 40)
    winLabel.TextTruncate = Enum.TextTruncate.AtEnd
    local subLabel = UITheme.label(card, "WinDetail", "", FONTS.body, 16, COLORS.subtext)
    subLabel.Position = UDim2.new(0, 0, 0, 40)
    subLabel.Size = UDim2.new(1, 0, 0, 22)

    -- left column: standings
    local standings = UITheme.group(card, "StandingsList", UDim2.new(0, 0, 0, 78), UDim2.new(0.48, 0, 1, -110))
    UITheme.list(standings, Enum.FillDirection.Vertical, 3)
    local header = leftLabel(UITheme.label(standings, "Header", "FINAL STANDINGS", FONTS.header, 18, COLORS.tesla))
    header.LayoutOrder = 0
    for i = 1, 8 do
        local row = leftLabel(UITheme.label(standings, "Row" .. i, "", FONTS.body, 16, COLORS.text))
        row.LayoutOrder = i
        row.Size = UDim2.new(1, 0, 0, 24)
        row.Visible = false
        row.TextTruncate = Enum.TextTruncate.AtEnd
    end

    -- divider between the columns
    local divider = UITheme.group(card, "Divider", UDim2.new(0.5, -1, 0, 82), UDim2.new(0, 2, 1, -118))
    divider.BackgroundTransparency = 0
    divider.BackgroundColor3 = COLORS.panelLight

    -- right column: filled by ProgressionController
    UITheme.group(card, "XPSlot", UDim2.new(0.52, 0, 0, 78), UDim2.new(0.48, 0, 1, -110))

    local footer = UITheme.label(card, "Footer", "Back to the lobby in a moment...", FONTS.body, 14, COLORS.subtext)
    footer.AnchorPoint = Vector2.new(0, 1)
    footer.Position = UDim2.new(0, 0, 1, 0)
    footer.Size = UDim2.new(0.6, 0, 0, 20)

    -- shown by SocialPromptController when this player can send invites
    local invite = UITheme.button(card, "InviteButton", "INVITE FRIENDS", "tesla", UDim2.new(0, 200, 0, 34))
    invite.AnchorPoint = Vector2.new(1, 1)
    invite.Position = UDim2.new(1, 0, 1, 4)
    invite.Visible = false
end

-- ─────────────────────────────────────────
-- NOTIFICATIONS (bottom center)
-- ─────────────────────────────────────────

local function buildNoticeToast()
    local gui = UITheme.screenGui(playerGui, "NoticeToast", LAYER.toast, false)

    local card = UITheme.panel(gui, "Card", UDim2.new(0.5, 0, 1, -16), UDim2.new(0, 440, 0, 0))
    card.AnchorPoint = Vector2.new(0.5, 1)
    card.AutomaticSize = Enum.AutomaticSize.Y
    card.BackgroundTransparency = 0.05
    UITheme.padding(card, 12)
    hudScale(card)

    local label = UITheme.label(card, "Label", "", FONTS.header, 19, COLORS.text)
    label.TextWrapped = true
    label.AutomaticSize = Enum.AutomaticSize.Y
end

-- ─────────────────────────────────────────
-- DAILY REWARD (popup window)
-- Layout only. DailyRewardController fills in the state and handles input.
-- ─────────────────────────────────────────

local function buildDailyRewardPopup()
    local window = UITheme.window(playerGui, "DailyRewardPopup", "DAILY REWARD", 640, 330)
    local body = window.body

    local streak = leftLabel(UITheme.label(body, "StreakLabel", "", FONTS.body, 16, COLORS.subtext))
    streak.Size = UDim2.new(1, 0, 0, 22)

    -- seven day tiles in a row; each is 1/7 wide minus its share of the gaps
    local days = UITheme.group(body, "Days", UDim2.new(0, 0, 0, 32), UDim2.new(1, 0, 0, 128))
    UITheme.list(days, Enum.FillDirection.Horizontal, 7)
    for i, reward in ipairs(DailyRewardConfig.REWARDS) do
        local tile = UITheme.group(days, "Day" .. i, UDim2.new(), UDim2.new(1 / 7, -6, 1, 0))
        tile.LayoutOrder = i
        tile.BackgroundTransparency = 0
        tile.BackgroundColor3 = COLORS.panelLight
        UITheme.corner(tile, 8)
        -- one stroke per tile: the controller recolors it to mark today
        local highlight = UITheme.stroke(tile, COLORS.edge, 1)
        highlight.Name = "Highlight"

        local dayLabel = UITheme.label(tile, "DayLabel", "DAY " .. i, FONTS.header, 15, COLORS.subtext)
        dayLabel.Position = UDim2.new(0, 0, 0, 6)
        dayLabel.Size = UDim2.new(1, 0, 0, 18)

        local text = reward.scrap .. "\n" .. DailyRewardConfig.CURRENCY_NAME
        if reward.item and ItemConfig[reward.item] then
            text = text .. "\n+" .. (reward.itemAmount or 1) .. " " .. ItemConfig[reward.item].name
        end
        local rewardLabel = UITheme.label(tile, "RewardLabel", text, FONTS.header, 18, COLORS.text)
        rewardLabel.Position = UDim2.new(0, 4, 0, 28)
        rewardLabel.Size = UDim2.new(1, -8, 1, -54)
        rewardLabel.TextScaled = true
        rewardLabel.TextWrapped = true
        local sizeCap = Instance.new("UITextSizeConstraint")   -- TextScaled, but never huge
        sizeCap.MaxTextSize = 20
        sizeCap.Parent = rewardLabel

        local stateLabel = UITheme.label(tile, "StateLabel", "", FONTS.header, 13, COLORS.success)
        stateLabel.Position = UDim2.new(0, 0, 1, -22)
        stateLabel.Size = UDim2.new(1, 0, 0, 18)
    end

    local balance = UITheme.label(body, "BalanceLabel", "", FONTS.body, 15, COLORS.subtext)
    balance.Position = UDim2.new(0, 0, 0, 168)
    balance.Size = UDim2.new(1, 0, 0, 20)

    local claim = UITheme.button(body, "ClaimButton", "CLAIM", "primary", UDim2.new(0, 260, 0, 48))
    claim.AnchorPoint = Vector2.new(0.5, 1)
    claim.Position = UDim2.new(0.5, 0, 1, 0)
    claim.TextSize = 22
end

-- ─────────────────────────────────────────
-- STATUE SHOP (popup window)
-- One card per statue for sale, each with a 3D preview (a ViewportFrame
-- renders models placed inside it with its own camera, separate from
-- the world). StatueController fills in balance and buttons.
-- ─────────────────────────────────────────

local function buildStatuePreview(card, def)
    local viewport = Instance.new("ViewportFrame")
    viewport.Name             = "Preview"
    viewport.Position         = UDim2.new(0, 8, 0, 8)
    viewport.Size             = UDim2.new(1, -16, 0, 112)
    viewport.BackgroundColor3 = COLORS.track
    viewport.Ambient          = Color3.fromRGB(150, 150, 160)
    viewport.LightColor       = Color3.fromRGB(255, 240, 220)
    viewport.LightDirection   = Vector3.new(-1, -1, 1)
    viewport.Parent           = card
    UITheme.corner(viewport, 6)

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
    local window = UITheme.window(playerGui, "StatueShop", "STATUES", 780, 520)
    local body = window.body

    local subtitle = leftLabel(UITheme.label(body, "Subtitle",
        "One statue stands on your plot each match. It awakens a minute in.", FONTS.body, 15, COLORS.subtext))
    subtitle.Size = UDim2.new(0.68, 0, 0, 20)
    subtitle.TextTruncate = Enum.TextTruncate.AtEnd
    local balance = rightLabel(UITheme.label(body, "BalanceLabel", "", FONTS.header, 18, COLORS.amber))
    balance.Position = UDim2.new(0.68, 0, 0, 0)
    balance.Size = UDim2.new(0.32, 0, 0, 20)

    local grid = Instance.new("ScrollingFrame")
    grid.Name                   = "Grid"
    grid.Position               = UDim2.new(0, 0, 0, 30)
    grid.Size                   = UDim2.new(1, 0, 1, -30)
    grid.BackgroundTransparency = 1
    grid.BorderSizePixel        = 0
    grid.ScrollBarThickness     = 6
    grid.ScrollBarImageColor3   = COLORS.edge
    grid.CanvasSize             = UDim2.new(0, 0, 0, 0)
    grid.AutomaticCanvasSize    = Enum.AutomaticSize.Y
    grid.Parent                 = body
    local layout = Instance.new("UIGridLayout")
    layout.CellSize            = UDim2.new(0, 170, 0, 262)
    layout.CellPadding         = UDim2.new(0, 10, 0, 10)
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.SortOrder           = Enum.SortOrder.LayoutOrder
    layout.Parent              = grid
    UITheme.padding(grid, 4)

    local order = 0
    for _, def in ipairs(StatueConfig.STATUES) do
        if def.purchasable == false then continue end
        order += 1
        local style = StatueModel.getStyle(def)

        local item = UITheme.group(grid, "Card_" .. def.id, UDim2.new(), UDim2.new())
        item.LayoutOrder = order
        item.BackgroundTransparency = 0
        item.BackgroundColor3 = COLORS.panelLight
        UITheme.corner(item, 8)
        local rarityStroke = UITheme.stroke(item, style.color, 2)
        rarityStroke.Name = "RarityStroke"

        buildStatuePreview(item, def)

        local name = UITheme.label(item, "NameLabel", def.name, FONTS.header, 18, COLORS.text)
        name.Position = UDim2.new(0, 8, 0, 124)
        name.Size = UDim2.new(1, -16, 0, 20)
        name.TextTruncate = Enum.TextTruncate.AtEnd
        local rarity = UITheme.label(item, "RarityLabel", string.upper(def.rarity), FONTS.header, 13, style.color)
        rarity.Position = UDim2.new(0, 8, 0, 144)
        rarity.Size = UDim2.new(1, -16, 0, 16)
        local bonus = UITheme.label(item, "BonusLabel", def.description, FONTS.body, 13, COLORS.subtext)
        bonus.Position = UDim2.new(0, 8, 0, 162)
        bonus.Size = UDim2.new(1, -16, 0, 46)
        bonus.TextYAlignment = Enum.TextYAlignment.Top
        bonus.TextWrapped = true

        local button = UITheme.button(item, "ActionButton", "", "primary", UDim2.new(1, -16, 0, 38))
        button.Position = UDim2.new(0, 8, 1, -46)
        button.TextSize = 16
    end
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Builds every screen. Must run before UIService.init(), which looks the
-- pieces up by name.
function UIBuilder.build()
    buildLobbyStatus()
    buildHUD()
    buildMachinePanel()
    buildWinScreen()
    buildNoticeToast()
    buildDailyRewardPopup()
    buildStatueShop()
end


return UIBuilder

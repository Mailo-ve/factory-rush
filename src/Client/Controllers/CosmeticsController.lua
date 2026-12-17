-- CosmeticsController.lua
-- Owns: the COSMETICS button (third in the SETTINGS / TITLES row) and its
--       window, with one tab per kind of cosmetic (floors, victory effects)
-- Exposes: init
-- Does not: decide ownership, prices or what is equipped. Each kind has a
--           server service that sends the state and checks every request.
--
-- Every kind speaks the same messages on its own RemoteEvent (READY, BUY,
-- EQUIP, STATE), so one tab builder works for all of them. To add a kind,
-- add an entry to TABS.

local MarketplaceService = game:GetService("MarketplaceService")
local Players            = game:GetService("Players")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")

local UITheme             = require(script.Parent.Parent.UITheme)
local ScreenManager       = require(script.Parent.Parent.Services.ScreenManager)
local FloorConfig         = require(ReplicatedStorage.Shared.Config.FloorConfig)
local VictoryEffectConfig = require(ReplicatedStorage.Shared.Config.VictoryEffectConfig)

local RemoteEvents = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local COLORS    = UITheme.COLORS
local FONTS     = UITheme.FONTS

local CosmeticsController = {}

local WINDOW      = "CosmeticsWindow"
local ROW_HEIGHT  = 64
local SWATCH_SIZE = 48
local TAB_HEIGHT  = 32
local ROW_INDEX   = 2   -- position in the button row: SETTINGS 0, TITLES 1, COSMETICS 2

local TABS = {
    {
        label        = "FLOORS",
        note         = "Your floor shows on your plot every match.",
        items        = FloorConfig.FLOORS,
        remote       = RemoteEvents:WaitForChild("FloorEvent"),
        equippedText = "ON YOUR PLOT",
    },
}
if VictoryEffectConfig.ENABLED then
    table.insert(TABS, {
        label        = "VICTORY EFFECTS",
        note         = "Plays for everyone in the match when you win.",
        items        = VictoryEffectConfig.EFFECTS,
        remote       = RemoteEvents:WaitForChild("VictoryEffectEvent"),
        equippedText = "EQUIPPED",
    })
end

local passPrices = {}   -- gamePassId -> Robux price, looked up once
local balanceLabel, noteLabel
local activeTab

-- The default floor has no color of its own: show the plot template's look
local function templateColor() : Color3
    local template = workspace:FindFirstChild("PlotTemplate")
    local platform = template and template:FindFirstChild("Platform")
    return platform and platform:IsA("BasePart") and platform.Color or COLORS.panelLight
end

local function priceText(item) : string?
    if item.cost then
        return "BUY  " .. item.cost .. " SCRAP"
    end
    if item.gamePassId and item.gamePassId ~= 0 then
        local price = passPrices[item.gamePassId]
        return price and ("BUY  R$ " .. price) or "BUY  ROBUX"
    end
    return nil
end

local function refresh(tab)
    local state = tab.state
    if tab == activeTab then
        balanceLabel.Text = "Scrap: " .. state.balance
    end
    for _, item in ipairs(tab.items) do
        local button = tab.buttons[item.id]
        if state.equipped == item.id then
            button.Text = tab.equippedText
            UITheme.setButtonStyle(button, "disabled")
        elseif state.owned[item.id] then
            button.Text = "EQUIP"
            UITheme.setButtonStyle(button, "tesla")
        else
            local text = priceText(item)
            button.Text = text or "COMING SOON"
            local affordable = item.cost == nil or state.balance >= item.cost
            UITheme.setButtonStyle(button, (text and affordable) and "primary" or "disabled")
        end
    end
end

-- Robux prices come from Roblox, so a price change on the Creator Hub
-- shows here without a code change
local function loadPassPrices(tab)
    for _, item in ipairs(tab.items) do
        if item.gamePassId and item.gamePassId ~= 0 then
            task.spawn(function()
                local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, item.gamePassId, Enum.InfoType.GamePass)
                if ok and info and info.PriceInRobux then
                    passPrices[item.gamePassId] = info.PriceInRobux
                    refresh(tab)
                end
            end)
        end
    end
end

local function selectTab(tab)
    activeTab = tab
    noteLabel.Text = tab.note
    for _, other in ipairs(TABS) do
        other.list.Visible = other == tab
        if other.tabButton then
            UITheme.setButtonStyle(other.tabButton, other == tab and "tesla" or "secondary")
        end
    end
    refresh(tab)
    tab.remote:FireServer({ action = "READY" })   -- fresh balance
end

-- ─────────────────────────────────────────
-- UI
-- ─────────────────────────────────────────

local function buildButton()
    local STACK = UITheme.LEFT_STACK
    local gui = UITheme.screenGui(playerGui, "CosmeticsButton", UITheme.LAYER.badge, true)

    local button = UITheme.button(gui, "Open", "COSMETICS", "secondary", UDim2.new(0, STACK.buttonWidth, 0, STACK.settingsHeight))
    button.TextSize = 14

    local scale = UITheme.autoScale(button, UITheme.HUD_DESIGN_WIDTH, UITheme.HUD_DESIGN_HEIGHT)
    local function place()
        local s = scale.Scale
        button.Position = UDim2.new(0, UITheme.MARGIN + (STACK.buttonWidth + STACK.gap) * ROW_INDEX * s,
            0, STACK.top + (STACK.badgeHeight + STACK.gap) * s)
    end
    scale:GetPropertyChangedSignal("Scale"):Connect(place)
    place()

    button.Activated:Connect(function()
        if ScreenManager.isOpen(WINDOW) then
            ScreenManager.close(WINDOW)
        else
            selectTab(activeTab)
            ScreenManager.open(WINDOW)
        end
    end)
end

local function buildRow(tab, item, order : number)
    local row = UITheme.panel(tab.list, item.id, UDim2.new(), UDim2.new(1, 0, 0, ROW_HEIGHT))
    row.LayoutOrder = order
    row.BackgroundColor3 = COLORS.panelLight
    UITheme.padding(row, 8)

    local swatch = Instance.new("Frame")
    swatch.Name = "Swatch"
    swatch.Size = UDim2.new(0, SWATCH_SIZE, 0, SWATCH_SIZE)
    swatch.BackgroundColor3 = item.color or templateColor()
    swatch.BorderSizePixel = 0
    swatch.Parent = row
    UITheme.corner(swatch, 6)
    if item.grid then
        UITheme.stroke(swatch, item.grid.color, 2)
    end

    local name = UITheme.label(row, "Name", string.upper(item.name), FONTS.header, 18, COLORS.text)
    name.Position = UDim2.new(0, SWATCH_SIZE + 10, 0, 2)
    name.Size = UDim2.new(1, -(SWATCH_SIZE + 10 + 150), 0, 22)
    name.TextXAlignment = Enum.TextXAlignment.Left

    local hint = UITheme.label(row, "Hint", item.hint, FONTS.body, 13, COLORS.subtext)
    hint.Position = UDim2.new(0, SWATCH_SIZE + 10, 0, 26)
    hint.Size = UDim2.new(1, -(SWATCH_SIZE + 10 + 150), 0, 18)
    hint.TextXAlignment = Enum.TextXAlignment.Left
    hint.TextTruncate = Enum.TextTruncate.AtEnd

    local button = UITheme.button(row, "Action", "", "disabled", UDim2.new(0, 140, 1, 0))
    button.AnchorPoint = Vector2.new(1, 0)
    button.Position = UDim2.new(1, 0, 0, 0)
    button.TextSize = 14
    button.Activated:Connect(function()
        if tab.state.equipped == item.id then return end
        local action = tab.state.owned[item.id] and "EQUIP" or "BUY"
        tab.remote:FireServer({ action = action, id = item.id })
    end)
    tab.buttons[item.id] = button
end

local function buildWindow()
    local window = UITheme.window(playerGui, WINDOW, "COSMETICS", 560, 420)

    -- with a single kind there is nothing to switch between
    local top = 0
    if #TABS > 1 then
        local bar = UITheme.group(window.body, "Tabs", UDim2.new(), UDim2.new(1, 0, 0, TAB_HEIGHT))
        UITheme.list(bar, Enum.FillDirection.Horizontal, 8)
        for i, tab in ipairs(TABS) do
            local button = UITheme.button(bar, "Tab" .. i, tab.label, "secondary", UDim2.new(1 / #TABS, -8, 1, 0))
            button.LayoutOrder = i
            button.TextSize = 15
            button.Activated:Connect(function()
                selectTab(tab)
            end)
            tab.tabButton = button
        end
        top = TAB_HEIGHT + 8
    end

    noteLabel = UITheme.label(window.body, "Note", "", FONTS.body, 14, COLORS.subtext)
    noteLabel.Position = UDim2.new(0, 0, 0, top)
    noteLabel.Size = UDim2.new(0.7, 0, 0, 20)
    noteLabel.TextXAlignment = Enum.TextXAlignment.Left

    balanceLabel = UITheme.label(window.body, "Balance", "Scrap: 0", FONTS.header, 16, COLORS.amber)
    balanceLabel.AnchorPoint = Vector2.new(1, 0)
    balanceLabel.Position = UDim2.new(1, 0, 0, top)
    balanceLabel.Size = UDim2.new(0.3, 0, 0, 20)
    balanceLabel.TextXAlignment = Enum.TextXAlignment.Right

    for i, tab in ipairs(TABS) do
        tab.state   = { owned = {}, equipped = false, balance = 0 }
        tab.buttons = {}

        local list = Instance.new("ScrollingFrame")
        list.Name = "List" .. i
        list.Position = UDim2.new(0, 0, 0, top + 28)
        list.Size = UDim2.new(1, 0, 1, -(top + 28))
        list.BackgroundTransparency = 1
        list.BorderSizePixel = 0
        list.ScrollBarThickness = 6
        list.AutomaticCanvasSize = Enum.AutomaticSize.Y
        list.CanvasSize = UDim2.new()
        list.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
        list.Visible = false
        list.Parent = window.body
        UITheme.list(list, Enum.FillDirection.Vertical, 6)
        UITheme.padding(list, 4)   -- room for the row outlines (a ScrollingFrame clips)
        tab.list = list

        for order, item in ipairs(tab.items) do
            buildRow(tab, item, order)
        end
    end

    ScreenManager.register(WINDOW, window.gui)
    window.close.Activated:Connect(function()
        ScreenManager.close(WINDOW)
    end)
end

function CosmeticsController.init()
    buildWindow()
    buildButton()

    for _, tab in ipairs(TABS) do
        tab.remote.OnClientEvent:Connect(function(payload)
            if type(payload) ~= "table" or payload.action ~= "STATE" then return end
            tab.state.owned    = type(payload.owned) == "table" and payload.owned or {}
            tab.state.equipped = payload.equipped or false
            tab.state.balance  = type(payload.balance) == "number" and payload.balance or 0
            refresh(tab)
        end)
        loadPassPrices(tab)
        tab.remote:FireServer({ action = "READY" })
    end
    selectTab(TABS[1])
end

return CosmeticsController

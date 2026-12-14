-- FloorController.lua
-- Owns: the FLOORS button (third in the SETTINGS / TITLES row) and the
--       plot floor shop window
-- Exposes: init
-- Does not: decide ownership, prices or what is on the plot. FloorService
--           sends the state and checks every buy and equip request.

local MarketplaceService = game:GetService("MarketplaceService")
local Players            = game:GetService("Players")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")

local UITheme       = require(script.Parent.Parent.UITheme)
local ScreenManager = require(script.Parent.Parent.Services.ScreenManager)
local FloorConfig   = require(ReplicatedStorage.Shared.Config.FloorConfig)

local FloorEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("FloorEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local COLORS    = UITheme.COLORS
local FONTS     = UITheme.FONTS

local FloorController = {}

local WINDOW      = "FloorsWindow"
local ROW_HEIGHT  = 64
local SWATCH_SIZE = 48
local ROW_INDEX   = 2   -- position in the button row: SETTINGS 0, TITLES 1, FLOORS 2

local state = { owned = {}, equipped = false, balance = 0 }
local rows = {}         -- id -> { button }
local passPrices = {}   -- gamePassId -> Robux price, looked up once
local balanceLabel

-- The default floor's swatch shows the plot template's real look
local function templateColor() : Color3
    local template = workspace:FindFirstChild("PlotTemplate")
    local platform = template and template:FindFirstChild("Platform")
    return platform and platform:IsA("BasePart") and platform.Color or COLORS.panelLight
end

local function priceText(def) : string?
    if def.cost then
        return "BUY  " .. def.cost .. " SCRAP"
    end
    if def.gamePassId then
        if def.gamePassId == 0 then return nil end
        local price = passPrices[def.gamePassId]
        return price and ("BUY  R$ " .. price) or "BUY  ROBUX"
    end
    return nil
end

local function refresh()
    if balanceLabel then
        balanceLabel.Text = "Scrap: " .. state.balance
    end
    for _, def in ipairs(FloorConfig.FLOORS) do
        local row = rows[def.id]
        if row then
            local button = row.button
            if state.equipped == def.id then
                button.Text = "ON YOUR PLOT"
                UITheme.setButtonStyle(button, "disabled")
            elseif state.owned[def.id] then
                button.Text = "EQUIP"
                UITheme.setButtonStyle(button, "tesla")
            else
                local text = priceText(def)
                button.Text = text or "COMING SOON"
                local affordable = def.cost == nil or state.balance >= def.cost
                UITheme.setButtonStyle(button, (text and affordable) and "primary" or "disabled")
            end
        end
    end
end

-- Robux prices come from Roblox, so a price change on the Creator Hub
-- shows here without a code change
local function loadPassPrices()
    for _, def in ipairs(FloorConfig.FLOORS) do
        if def.gamePassId and def.gamePassId ~= 0 then
            task.spawn(function()
                local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, def.gamePassId, Enum.InfoType.GamePass)
                if ok and info and info.PriceInRobux then
                    passPrices[def.gamePassId] = info.PriceInRobux
                    refresh()
                end
            end)
        end
    end
end

-- ─────────────────────────────────────────
-- UI
-- ─────────────────────────────────────────

local function buildButton()
    local STACK = UITheme.LEFT_STACK
    local gui = UITheme.screenGui(playerGui, "FloorsButton", UITheme.LAYER.badge, true)

    local button = UITheme.button(gui, "Open", "FLOORS", "secondary", UDim2.new(0, STACK.buttonWidth, 0, STACK.settingsHeight))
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
            FloorEvent:FireServer({ action = "READY" })   -- fresh balance on open
            ScreenManager.open(WINDOW)
        end
    end)
end

local function buildWindow()
    local window = UITheme.window(playerGui, WINDOW, "PLOT FLOORS", 560, 400)

    local note = UITheme.label(window.body, "Note", "Your floor shows on your plot every match.",
        FONTS.body, 14, COLORS.subtext)
    note.Size = UDim2.new(0.65, 0, 0, 20)
    note.TextXAlignment = Enum.TextXAlignment.Left

    balanceLabel = UITheme.label(window.body, "Balance", "Scrap: 0", FONTS.header, 16, COLORS.amber)
    balanceLabel.AnchorPoint = Vector2.new(1, 0)
    balanceLabel.Position = UDim2.new(1, 0, 0, 0)
    balanceLabel.Size = UDim2.new(0.35, 0, 0, 20)
    balanceLabel.TextXAlignment = Enum.TextXAlignment.Right

    local list = Instance.new("ScrollingFrame")
    list.Name = "List"
    list.Position = UDim2.new(0, 0, 0, 28)
    list.Size = UDim2.new(1, 0, 1, -28)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollBarThickness = 6
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.CanvasSize = UDim2.new()
    list.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
    list.Parent = window.body
    UITheme.list(list, Enum.FillDirection.Vertical, 6)
    UITheme.padding(list, 4)   -- room for the row outlines (a ScrollingFrame clips)

    for i, def in ipairs(FloorConfig.FLOORS) do
        local row = UITheme.panel(list, def.id, UDim2.new(), UDim2.new(1, 0, 0, ROW_HEIGHT))
        row.LayoutOrder = i
        row.BackgroundColor3 = COLORS.panelLight
        UITheme.padding(row, 8)

        local swatch = Instance.new("Frame")
        swatch.Name = "Swatch"
        swatch.Size = UDim2.new(0, SWATCH_SIZE, 0, SWATCH_SIZE)
        swatch.BackgroundColor3 = def.color or templateColor()
        swatch.BorderSizePixel = 0
        swatch.Parent = row
        UITheme.corner(swatch, 6)
        if def.grid then
            UITheme.stroke(swatch, def.grid.color, 2)
        end

        local name = UITheme.label(row, "Name", string.upper(def.name), FONTS.header, 18, COLORS.text)
        name.Position = UDim2.new(0, SWATCH_SIZE + 10, 0, 2)
        name.Size = UDim2.new(1, -(SWATCH_SIZE + 10 + 150), 0, 22)
        name.TextXAlignment = Enum.TextXAlignment.Left

        local hint = UITheme.label(row, "Hint", def.hint, FONTS.body, 13, COLORS.subtext)
        hint.Position = UDim2.new(0, SWATCH_SIZE + 10, 0, 26)
        hint.Size = UDim2.new(1, -(SWATCH_SIZE + 10 + 150), 0, 18)
        hint.TextXAlignment = Enum.TextXAlignment.Left
        hint.TextTruncate = Enum.TextTruncate.AtEnd

        local button = UITheme.button(row, "Action", "", "disabled", UDim2.new(0, 140, 1, 0))
        button.AnchorPoint = Vector2.new(1, 0)
        button.Position = UDim2.new(1, 0, 0, 0)
        button.TextSize = 14
        button.Activated:Connect(function()
            if state.equipped == def.id then return end
            if state.owned[def.id] then
                FloorEvent:FireServer({ action = "EQUIP", id = def.id })
            else
                FloorEvent:FireServer({ action = "BUY", id = def.id })
            end
        end)

        rows[def.id] = { button = button }
    end

    ScreenManager.register(WINDOW, window.gui)
    window.close.Activated:Connect(function()
        ScreenManager.close(WINDOW)
    end)
end

function FloorController.init()
    buildButton()
    buildWindow()
    loadPassPrices()

    FloorEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" or payload.action ~= "STATE" then return end
        state.owned    = type(payload.owned) == "table" and payload.owned or {}
        state.equipped = payload.equipped or false
        state.balance  = type(payload.balance) == "number" and payload.balance or 0
        refresh()
    end)
    FloorEvent:FireServer({ action = "READY" })
end

return FloorController

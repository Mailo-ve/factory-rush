-- KeyShopController.lua
-- Owns: the key stall's window (what a Disaster Key does, the odds of every
--       event it can start, and the BUY button)
-- Exposes: init
-- Does not: sell anything. A BUY asks ShopService, which checks the player
--           may buy paid random items and opens Roblox's purchase prompt.
--
-- Roblox policy: an item bought with Robux that has a random result must show
-- every outcome with its chance BEFORE the purchase. The rows are built from
-- EventConfig, the same list the server picks from, so they cannot drift apart.

local MarketplaceService = game:GetService("MarketplaceService")
local Players            = game:GetService("Players")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")

local UITheme       = require(script.Parent.Parent.UITheme)
local ScreenManager = require(script.Parent.Parent.Services.ScreenManager)
local EventConfig   = require(ReplicatedStorage.Shared.Config.EventConfig)

local ShopEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("ShopEvent")

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local COLORS    = UITheme.COLORS
local FONTS     = UITheme.FONTS

local KeyShopController = {}

local WINDOW     = "KeyShopWindow"
local ROW_HEIGHT = 28
local ODDS_TOP   = 66

local gui          = nil   -- { button, note }
local shownProduct = nil   -- product id the window is showing

-- "20%", or "33.3333%" when the events do not divide evenly
local function oddsText() : string
    local chance = 100 / #EventConfig
    if chance % 1 == 0 then return string.format("%d%%", chance) end
    return string.format("%.4f%%", chance)
end

local function leftLabel(parent, name, text, font, size, color, y, height)
    local label = UITheme.label(parent, name, text, font, size, color)
    label.Position = UDim2.new(0, 0, 0, y)
    label.Size = UDim2.new(1, 0, 0, height)
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextWrapped = true
    return label
end

local function buildWindow()
    local oddsHeight = #EventConfig * ROW_HEIGHT
    local window = UITheme.window(playerGui, WINDOW, "DISASTER KEY", 440, ODDS_TOP + oddsHeight + 180)
    local body = window.body

    leftLabel(body, "About",
        "Use it at the key machine on your plot during a match. It starts one random event for everyone.",
        FONTS.body, 14, COLORS.subtext, 0, 36)
    leftLabel(body, "OddsTitle", "CHANCE OF EACH EVENT", FONTS.header, 16, COLORS.text, 42, 20)

    for i, event in ipairs(EventConfig) do
        local y = ODDS_TOP + (i - 1) * ROW_HEIGHT
        leftLabel(body, "Event" .. i, event.name, FONTS.body, 16, COLORS.text, y, ROW_HEIGHT)
        local odds = leftLabel(body, "Odds" .. i, oddsText(), FONTS.number, 16, COLORS.amber, y, ROW_HEIGHT)
        odds.TextXAlignment = Enum.TextXAlignment.Right
    end

    local note = leftLabel(body, "Note", "", FONTS.body, 13, COLORS.subtext, ODDS_TOP + oddsHeight + 4, 34)

    local button = UITheme.button(body, "Buy", "BUY", "primary", UDim2.new(1, 0, 0, 40))
    button.AnchorPoint = Vector2.new(0, 1)
    button.Position = UDim2.new(0, 0, 1, 0)
    button.TextSize = 16
    button.Activated:Connect(function()
        if shownProduct then
            ShopEvent:FireServer({ action = "BUY", productId = shownProduct })
        end
    end)

    gui = { button = button, note = note }
    ScreenManager.register(WINDOW, window.gui)
    window.close.Activated:Connect(function()
        ScreenManager.close(WINDOW)
    end)
end

local function open(payload)
    local freeKeys = "You also earn keys for free by winning matches, leveling up and daily rewards."
    if payload.allowed then
        shownProduct = payload.productId
        UITheme.setButtonStyle(gui.button, "primary")
        gui.button.Text = "BUY"
        gui.note.Text = freeKeys
        task.spawn(function()
            local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService,
                payload.productId, Enum.InfoType.Product)
            if ok and info and info.PriceInRobux and shownProduct == payload.productId then
                gui.button.Text = "BUY  R$ " .. info.PriceInRobux
            end
        end)
    else
        shownProduct = nil
        UITheme.setButtonStyle(gui.button, "disabled")
        gui.button.Text = "NOT AVAILABLE"
        gui.note.Text = "Buying this item is not available for your account or region. "
            .. freeKeys:gsub("You also", "You still")
    end
    ScreenManager.open(WINDOW)
end

function KeyShopController.init()
    buildWindow()
    ShopEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.action == "OPEN" then
            open(payload)
        end
    end)
end

return KeyShopController

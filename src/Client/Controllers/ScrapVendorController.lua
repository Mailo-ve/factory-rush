-- ScrapVendorController.lua
-- Owns: the scrap dealer's window (Scrap bundles for Robux)
-- Exposes: init
-- Does not: sell or grant anything. A BUY asks the server, which checks
--           the product and opens Roblox's purchase prompt; PurchaseService
--           grants the Scrap after Roblox confirms the payment.

local MarketplaceService = game:GetService("MarketplaceService")
local Players            = game:GetService("Players")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")

local UITheme       = require(script.Parent.Parent.UITheme)
local ScreenManager = require(script.Parent.Parent.Services.ScreenManager)
local ProductConfig = require(ReplicatedStorage.Shared.Config.ProductConfig)

local VendorEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("VendorEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local COLORS    = UITheme.COLORS
local FONTS     = UITheme.FONTS

local ScrapVendorController = {}

local WINDOW     = "ScrapVendorWindow"
local SHOP_ID    = "ScrapVendor"
local CARD_WIDTH = 160

local function bundles()
    local list = {}
    for _, product in ipairs(ProductConfig) do
        if product.shop == SHOP_ID then
            table.insert(list, product)
        end
    end
    return list
end

local function buildWindow()
    local items = bundles()
    local width = #items * (CARD_WIDTH + 12) + 28
    local window = UITheme.window(playerGui, WINDOW, "RUSTY'S SCRAP STASH", width, 300)

    local note = UITheme.label(window.body, "Note",
        "\"Found it, cleaned it, priced it fair.\"  Spend Scrap on statues and floors.",
        FONTS.body, 14, COLORS.subtext)
    note.Size = UDim2.new(1, 0, 0, 20)
    note.TextXAlignment = Enum.TextXAlignment.Left

    local row = UITheme.group(window.body, "Bundles", UDim2.new(0, 0, 0, 30), UDim2.new(1, 0, 1, -30))
    UITheme.list(row, Enum.FillDirection.Horizontal, 12)
    UITheme.padding(row, 4)

    for i, product in ipairs(items) do
        local card = UITheme.panel(row, "Bundle" .. i, UDim2.new(), UDim2.new(0, CARD_WIDTH, 1, 0))
        card.LayoutOrder = i
        card.BackgroundColor3 = COLORS.panelLight
        UITheme.padding(card, 10)

        local amount = UITheme.label(card, "Amount", tostring(product.grantAmount), FONTS.number, 40, COLORS.amber)
        amount.Size = UDim2.new(1, 0, 0, 46)

        local unit = UITheme.label(card, "Unit", "SCRAP", FONTS.header, 16, COLORS.text)
        unit.Position = UDim2.new(0, 0, 0, 46)
        unit.Size = UDim2.new(1, 0, 0, 20)

        local name = UITheme.label(card, "Name", product.name, FONTS.body, 14, COLORS.subtext)
        name.Position = UDim2.new(0, 0, 0, 72)
        name.Size = UDim2.new(1, 0, 0, 36)
        name.TextWrapped = true

        local ready = product.productId ~= 0
        local button = UITheme.button(card, "Buy", ready and "BUY" or "SOON", ready and "primary" or "disabled",
            UDim2.new(1, 0, 0, 38))
        button.AnchorPoint = Vector2.new(0, 1)
        button.Position = UDim2.new(0, 0, 1, 0)
        button.TextSize = 16

        if ready then
            -- the Robux price comes from Roblox, so a price change on the
            -- Creator Hub shows here without a code change
            task.spawn(function()
                local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService,
                    product.productId, Enum.InfoType.Product)
                if ok and info and info.PriceInRobux then
                    button.Text = "R$ " .. info.PriceInRobux
                end
            end)
            button.Activated:Connect(function()
                VendorEvent:FireServer({ action = "BUY", productId = product.productId })
            end)
        end
    end

    ScreenManager.register(WINDOW, window.gui)
    window.close.Activated:Connect(function()
        ScreenManager.close(WINDOW)
    end)
end

function ScrapVendorController.init()
    buildWindow()
    VendorEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.action == "OPEN" then
            ScreenManager.open(WINDOW)
        end
    end)
end

return ScrapVendorController

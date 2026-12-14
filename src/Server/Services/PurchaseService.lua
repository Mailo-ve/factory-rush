-- PurchaseService.lua
-- Owns: the game-wide ProcessReceipt callback and dispatching each
--       purchased product to whatever it grants
-- Exposes: init
-- CRITICAL: ProcessReceipt must be set exactly once, in one script,
--           for the whole game — init() must only ever be called once

local MarketplaceService  = game:GetService("MarketplaceService")
local ReplicatedStorage    = game:GetService("ReplicatedStorage")
local ServerScriptService  = game:GetService("ServerScriptService")
local Players                = game:GetService("Players")

local ProductConfig = require(ReplicatedStorage.Shared.Config.ProductConfig)
local AnalyticsLogger = require(ServerScriptService.Server.Services.AnalyticsLogger)

local function getPlayerDataService()
    return require(ServerScriptService.Server.Services.PlayerDataService)
end
local function getInventoryService()
    return require(ServerScriptService.Server.Services.InventoryService)
end

local function getNotificationService()
    return require(ServerScriptService.Server.Services.NotificationService)
end
local function getCurrencyService()
    return require(ServerScriptService.Server.Services.CurrencyService)
end

-- Scrap bundles add to the same balance the daily reward and statues use
local SCRAP_ID = require(ReplicatedStorage.Shared.Config.DailyRewardConfig).CURRENCY_ID

local PurchaseService = {}

-- Seconds a receipt waits for its save before giving up; Roblox then
-- retries the receipt later, and the retry finds it already granted
local RECEIPT_SAVE_TIMEOUT = 15

local function findProduct(productId : number)
    for _, product in ipairs(ProductConfig) do
        if product.productId == productId then
            return product
        end
    end
    return nil
end

local function processReceipt(receiptInfo)
    local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
    if not player then
        -- Player isn't in the server right now. Roblox will retry later.
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    local data = getPlayerDataService().get(player)
    if not data then
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    local purchaseId = receiptInfo.PurchaseId

    -- Only tell Roblox "granted" once the save that holds this purchase is
    -- on the DataStore. If the server crashed before that, Roblox retries
    -- the receipt on the next server, where the item was never saved.
    local function confirmSaved()
        local saved = getPlayerDataService().saveAndConfirm(player, function(lastSaved)
            return lastSaved.grantedPurchaseIds[purchaseId] == true
        end, RECEIPT_SAVE_TIMEOUT)
        if saved then
            return Enum.ProductPurchaseDecision.PurchaseGranted
        end
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    -- Already granted (a retried receipt, or a grant still saving):
    -- never grant twice, just make sure it is saved
    if data.grantedPurchaseIds[purchaseId] then
        return confirmSaved()
    end

    local product = findProduct(receiptInfo.ProductId)
    if not product then
        warn("PurchaseService: unknown productId: " .. tostring(receiptInfo.ProductId))
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    if product.grantType ~= "item" and product.grantType ~= "scrap" then
        warn("PurchaseService: unknown grantType: " .. tostring(product.grantType))
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    -- Record the purchase BEFORE granting, so any save that has the item
    -- also has the purchase id. A crash can then never leave "granted but
    -- not recorded" (a double-grant on retry).
    data.grantedPurchaseIds[purchaseId] = true

    if product.grantType == "item" then
        getInventoryService().grantItem(player, product.grantValue, product.grantAmount)
        AnalyticsLogger.itemGained(player, product.grantValue, product.grantAmount or 1,
            Enum.AnalyticsEconomyTransactionType.IAP.Name, product.name)
        getNotificationService().notify(player, product.name .. " added to your inventory!", "info")
    else
        getCurrencyService().add(player, SCRAP_ID, product.grantAmount)
        AnalyticsLogger.scrapGained(player, product.grantAmount,
            Enum.AnalyticsEconomyTransactionType.IAP.Name, product.name)
        getNotificationService().notify(player, "+" .. product.grantAmount .. " Scrap. Thanks for the support!", "info", 5)
    end

    return confirmSaved()
end

function PurchaseService.init()
    MarketplaceService.ProcessReceipt = processReceipt
end

return PurchaseService
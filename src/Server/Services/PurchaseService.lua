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

local function getPlayerDataService()
    return require(ServerScriptService.Server.Services.PlayerDataService)
end
local function getInventoryService()
    return require(ServerScriptService.Server.Services.InventoryService)
end

local PurchaseService = {}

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
        -- Player isn't in the server right now — tell Roblox to retry later
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    local PlayerDataService = getPlayerDataService()
    local data                 = PlayerDataService.get(player)
    if not data then
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    -- Already granted this exact purchase before (a retried receipt) —
    -- confirm again without granting a second time
    if data.grantedPurchaseIds[receiptInfo.PurchaseId] then
        return Enum.ProductPurchaseDecision.PurchaseGranted
    end

    local product = findProduct(receiptInfo.ProductId)
    if not product then
        warn("PurchaseService: unknown productId: " .. tostring(receiptInfo.ProductId))
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    if product.grantType == "item" then
        getInventoryService().grantItem(player, product.grantValue, product.grantAmount)
    else
        warn("PurchaseService: unknown grantType: " .. tostring(product.grantType))
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    data.grantedPurchaseIds[receiptInfo.PurchaseId] = true
    PlayerDataService.save(player)

    return Enum.ProductPurchaseDecision.PurchaseGranted
end

function PurchaseService.init()
    MarketplaceService.ProcessReceipt = processReceipt
end

return PurchaseService
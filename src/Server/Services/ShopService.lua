-- ShopService.lua
-- Owns: in-world vendor prompts that start a Developer Product purchase
-- Exposes: init
-- Any ProductConfig entry with a vendorPart gets a prompt on that Part
-- inside workspace.Lobby. This only asks Roblox to show the purchase
-- dialog. Fulfilment is PurchaseService's job.
--
-- Products marked paidRandom (Robux for a random result) follow Roblox's paid
-- random items policy: the prompt opens a window with the odds first
-- (KeyShopController), and players PolicyService restricts cannot buy them.

local MarketplaceService = game:GetService("MarketplaceService")
local Players             = game:GetService("Players")
local PolicyService       = game:GetService("PolicyService")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ProductConfig = require(ReplicatedStorage.Shared.Config.ProductConfig)
local PlotConfig     = require(ReplicatedStorage.Shared.Config.PlotConfig)
local NotificationService = require(ServerScriptService.Server.Services.NotificationService)

local ShopEvent = ReplicatedStorage.Shared.RemoteEvents.ShopEvent

local ShopService = {}

-- [userId] = true when the player may buy paid random items, false when not.
-- Only successful answers are kept, so a failed lookup is tried again.
local randomItemsAllowed = {}

-- Asks Roblox whether this player may buy paid random items (it depends on
-- country and age). Yields. Returns nil when Roblox did not answer; callers
-- must treat that as "no", because selling without knowing breaks the policy.
local function canBuyRandomItems(player : Player) : boolean?
    local known = randomItemsAllowed[player.UserId]
    if known ~= nil then return known end

    local ok, info = pcall(PolicyService.GetPolicyInfoForPlayerAsync, PolicyService, player)
    if not ok or type(info) ~= "table" then
        warn("ShopService: policy lookup failed: " .. tostring(info))
        return nil
    end
    local allowed = info.ArePaidRandomItemsRestricted == false
    if player.Parent then
        randomItemsAllowed[player.UserId] = allowed
    end
    return allowed
end

local function notifyLookupFailed(player : Player)
    NotificationService.notify(player, "The shop is not responding. Try again in a moment.", "error")
end

-- Opens the odds window. The client only displays; BUY comes back through
-- onBuyRequest, which checks everything again.
local function openOddsWindow(player : Player, product)
    local allowed = canBuyRandomItems(player)
    if allowed == nil then
        notifyLookupFailed(player)
        return
    end
    ShopEvent:FireClient(player, { action = "OPEN", productId = product.productId, allowed = allowed })
end

local function onBuyRequest(player : Player, payload)
    if type(payload) ~= "table" or payload.action ~= "BUY" then return end
    for _, product in ipairs(ProductConfig) do
        if product.paidRandom and product.productId ~= 0 and product.productId == payload.productId then
            local allowed = canBuyRandomItems(player)
            if allowed then
                MarketplaceService:PromptProductPurchase(player, product.productId)
            elseif allowed == nil then
                notifyLookupFailed(player)
            end
            return
        end
    end
end

-- The price is read from Roblox so it only ever lives in one place
-- (the website). Falls back to no price text if the lookup fails.
local function getPriceText(productId : number) : string
    local ok, info = pcall(function()
        return MarketplaceService:GetProductInfo(productId, Enum.InfoType.Product)
    end)
    if ok and info and info.PriceInRobux then
        return " — " .. info.PriceInRobux .. " Robux"
    end
    return ""
end

function ShopService.init()
    ShopEvent.OnServerEvent:Connect(onBuyRequest)
    Players.PlayerRemoving:Connect(function(player : Player)
        randomItemsAllowed[player.UserId] = nil
    end)

    local lobby = workspace:FindFirstChild("Lobby")
    if not lobby then
        warn("ShopService.init: no Lobby found in workspace")
        return
    end

    for _, product in ipairs(ProductConfig) do
        if product.vendorPart then
            if product.productId == 0 then
                warn("ShopService: " .. product.name .. " has no productId yet, skipping")
            else
                local part = lobby:FindFirstChild(product.vendorPart)
                local host = part and (part:IsA("Model") and part.PrimaryPart or part)

                if not host then
                    warn("ShopService: no usable " .. product.vendorPart .. " found in Lobby")
                else
                    local prompt                 = Instance.new("ProximityPrompt")
                    prompt.Name                   = "VendorPrompt"
                    prompt.ActionText              = "Buy"
                    prompt.ObjectText               = product.name .. getPriceText(product.productId)
                    prompt.KeyboardKeyCode           = Enum.KeyCode.E
                    prompt.MaxActivationDistance      = PlotConfig.VENDOR_PROMPT_DISTANCE
                    prompt.HoldDuration                = PlotConfig.PROMPT_HOLD_DURATION
                    prompt.RequiresLineOfSight          = false
                    prompt.Parent                         = host

                    prompt.Triggered:Connect(function(player : Player)
                        if product.paidRandom then
                            openOddsWindow(player, product)
                        else
                            MarketplaceService:PromptProductPurchase(player, product.productId)
                        end
                    end)
                end
            end
        end
    end
end

return ShopService
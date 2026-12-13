-- ShopService.lua
-- Owns: in-world vendor prompts that start a Developer Product purchase
-- Exposes: init
-- Any ProductConfig entry with a vendorPart gets a prompt on that Part
-- inside workspace.Lobby. This only asks Roblox to show the purchase
-- dialog. Fulfilment is PurchaseService's job.

local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")

local ProductConfig = require(ReplicatedStorage.Shared.Config.ProductConfig)
local PlotConfig     = require(ReplicatedStorage.Shared.Config.PlotConfig)

local ShopService = {}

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
                        MarketplaceService:PromptProductPurchase(player, product.productId)
                    end)
                end
            end
        end
    end
end

return ShopService
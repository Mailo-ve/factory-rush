-- InventoryService.lua
-- Owns: per-player item counts. Source-agnostic — doesn't know or
--       care whether an item came from a purchase, a win milestone,
--       or anything else added later
-- Exposes: initPlayer, removePlayer, grantItem, consumeItem, getItemCount

local ServerScriptService = game:GetService("ServerScriptService")

local function getPlayerDataService()
    return require(ServerScriptService.Server.Services.PlayerDataService)
end

local InventoryService = {}

function InventoryService.getItemCount(player : Player, itemName : string) : number
    local data = getPlayerDataService().get(player)
    if not data then return 0 end
    return data.items[itemName] or 0
end

function InventoryService.grantItem(player : Player, itemName : string, amount : number?)
    local PlayerDataService = getPlayerDataService()
    local data                = PlayerDataService.get(player)
    if not data then return end

    data.items[itemName] = (data.items[itemName] or 0) + (amount or 1)
    PlayerDataService.save(player)
end

-- Returns true if an item was consumed, false if the player had none
function InventoryService.consumeItem(player : Player, itemName : string) : boolean
    local PlayerDataService = getPlayerDataService()
    local data                = PlayerDataService.get(player)
    if not data or (data.items[itemName] or 0) <= 0 then
        return false
    end

    data.items[itemName] -= 1
    PlayerDataService.save(player)
    return true
end

return InventoryService
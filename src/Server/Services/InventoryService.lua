-- InventoryService.lua
-- Owns: per-player item counts. Source-agnostic — doesn't know or
--       care whether an item came from a purchase, a win milestone,
--       or anything else added later
-- Exposes: onChanged, grantItem, consumeItem, getItemCount

local ServerScriptService = game:GetService("ServerScriptService")

local function getPlayerDataService()
    return require(ServerScriptService.Server.Services.PlayerDataService)
end

local InventoryService = {}

local changeListeners = {}

local function notifyChanged(player : Player, itemName : string)
    for _, listener in ipairs(changeListeners) do
        task.spawn(listener, player, itemName)
    end
end

-- listener(player, itemName) is called after any grant or consume
function InventoryService.onChanged(listener : (Player, string) -> ())
    table.insert(changeListeners, listener)
end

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
    notifyChanged(player, itemName)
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
    notifyChanged(player, itemName)
    return true
end

return InventoryService
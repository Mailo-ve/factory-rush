-- ProductConfig.lua
-- Owns: the mapping from a Roblox Developer Product ID to what it
-- grants. Pure data — a second product is just a second entry here,
-- no new PurchaseService code required

return {
    {
        productId    = 3728418720,  -- paste the Asset ID from the Creator Hub
        name          = "Disaster Key",
        grantType      = "item",
        grantValue      = "DisasterKey",
        grantAmount      = 1,
        vendorPart        = "KeyVendor",  -- a Part inside workspace.Lobby
    },
}
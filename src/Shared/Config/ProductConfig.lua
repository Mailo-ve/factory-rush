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
        -- the result of using a key is random, so Roblox requires showing the
        -- odds first and blocking restricted players (ShopService does both)
        paidRandom        = true,
    },

    -- Scrap bundles, sold by the scrap dealer outside the lobby
    -- (ScrapVendorService opens the window; shop = "ScrapVendor" lists
    -- them there). productId 0 = not created yet: shown as "soon", never sold.
    -- Bought Scrap is never doubled by a live event boost.
    {
        productId   = 3746660279,
        name        = "Handful of Scrap",
        grantType   = "scrap",
        grantAmount = 100,
        shop        = "ScrapVendor",
    },
    {
        productId   = 3746660604,
        name        = "Sack of Scrap",
        grantType   = "scrap",
        grantAmount = 550,
        shop        = "ScrapVendor",
    },
    {
        productId   = 3746660747,
        name        = "Cart of Scrap",
        grantType   = "scrap",
        grantAmount = 1500,
        shop        = "ScrapVendor",
    },
}
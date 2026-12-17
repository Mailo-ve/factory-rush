-- FloorConfig.lua
-- Owns: the plot floor styles players can buy and equip
-- FloorService grants and applies them; FloorController shows the shop.
--
-- Each floor is bought one of two ways:
--   cost       = Scrap price (saved in floors.owned when bought)
--   gamePassId = a Roblox Game Pass. Roblox records who owns it, so it is
--                never saved here. 0 = not created yet; the shop shows it
--                as "coming soon" and nobody can equip it.
-- A floor with neither is free for everyone (the default).
--
-- Only the Platform part's Material and Color change (never its name or
-- size: Floor Is Lava finds the floor by name). An optional grid adds thin
-- glowing lines on top that cannot be touched, collided with or hit by a
-- raycast, so they never count as "standing on the floor" or as cover.

return {
    CURRENCY_ID = "Scrap",

    FLOORS = {
        {
            id       = "Concrete",
            name     = "Concrete",
            hint     = "The standard factory floor.",
            material = false,   -- false = keep the plot template's own look
        },
        {
            id       = "DiamondPlate",
            name     = "Diamond Plate",
            hint     = "Steel tread plate. Built to be walked on.",
            material = Enum.Material.DiamondPlate,
            color    = Color3.fromRGB(128, 132, 138),
            cost     = 500,
        },
        {
            id       = "RustedSteel",
            name     = "Rusted Steel",
            hint     = "Corroded sheet metal from the old foundry.",
            material = Enum.Material.CorrodedMetal,
            color    = Color3.fromRGB(150, 88, 52),
            cost     = 1200,
        },
        {
            id         = "NeonGrid",
            name       = "Tesla Grid",
            hint       = "Dark glass laced with live blue current.",
            material   = Enum.Material.Glass,
            color      = Color3.fromRGB(18, 26, 40),
            gamePassId = 2126338725,
            grid       = { spacing = 10, width = 0.25, color = Color3.fromRGB(60, 180, 255) },
        },
        {
            id         = "ReactorCore",
            name       = "Reactor Core",
            hint       = "Green power lines, straight from the core.",
            material   = Enum.Material.DiamondPlate,
            color      = Color3.fromRGB(30, 80, 24),
            gamePassId = 2127662352,
            grid       = { spacing = 16, width = 0.9, color = Color3.fromRGB(70, 230, 0) },
        },
        {
            id         = "GoldVault",
            name       = "Gold Vault",
            hint       = "Solid gold plates. Subtle was never the plan.",
            material   = Enum.Material.SmoothPlastic,
            color      = Color3.fromRGB(255, 185, 30),
            gamePassId = 2128312252,
            grid       = { spacing = 16, width = 0.5, color = Color3.fromRGB(255, 130, 0) },
        },
    },
}

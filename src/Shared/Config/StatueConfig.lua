-- StatueConfig.lua
-- Owns: the statue catalog, bonus caps, and statue tunables
-- One statue is displayed on a player's plot (the VictoryMachine spot) and
-- grants its effects. Same pattern as ModifierConfig: to add a statue, add
-- an entry to STATUES. No code changes needed unless it introduces a
-- genuinely new effect type.
--
-- Effect types (value is a multiplier, 1 = no change):
--   incomeMultiplier       (needs machineType) match
--   maintenanceMultiplier  decay rate          match
--   upgradeCostMultiplier  upgrade price       match
--   resourceMultiplier     cache payout        match
--   scrapMatchMultiplier   Scrap from matches  meta
--   scrapDailyMultiplier   Scrap from daily    meta
--   xpMultiplier           reserved for a future XP system

return {
    CURRENCY_ID = "Scrap",

    -- Hard cap per effect type: how far a multiplier may move away from 1.
    -- StatueService clamps every value to [1 - cap, 1 + cap], so a typo in
    -- the catalog can never exceed these. Match effects stay small so a
    -- statue never decides a match on its own; meta effects only change
    -- progression, so they can be larger.
    EFFECT_CAPS = {
        incomeMultiplier      = 0.05,
        maintenanceMultiplier = 0.05,
        upgradeCostMultiplier = 0.05,
        resourceMultiplier    = 0.10,
        scrapMatchMultiplier  = 0.25,
        scrapDailyMultiplier  = 0.50,
        xpMultiplier          = 0.25,
    },

    -- Shown on bot plots. Cosmetic only, never sold or owned by players.
    BOT_STATUE_ID = "ScrapBot",

    RARITY_ORDER = { "Common", "Uncommon", "Rare", "Legendary" },

    -- Display order in the shop follows this list
    STATUES = {
        {
            id          = "RivetRob",
            name        = "Rivet Rob",
            description = "+5% Scrap from matches",
            rarity      = "Common",
            cost        = 150,
            model       = "RivetRob",
            effects     = {
                { type = "scrapMatchMultiplier", value = 1.05 },
            },
        },
        {
            id          = "ChimneyGargoyle",
            name        = "Chimney Gargoyle",
            description = "Machines wear down 5% slower",
            rarity      = "Common",
            cost        = 200,
            model       = "ChimneyGargoyle",
            effects     = {
                { type = "maintenanceMultiplier", value = 0.95 },
            },
        },
        {
            id          = "HarvesterIdol",
            name        = "Harvester Idol",
            description = "+5% Harvester income",
            rarity      = "Uncommon",
            cost        = 400,
            model       = "HarvesterIdol",
            effects     = {
                { type = "incomeMultiplier", machineType = "Harvester", value = 1.05 },
            },
        },
        {
            id          = "AssemblerIdol",
            name        = "Assembler Idol",
            description = "+5% Assembler income",
            rarity      = "Uncommon",
            cost        = 500,
            model       = "AssemblerIdol",
            effects     = {
                { type = "incomeMultiplier", machineType = "Assembler", value = 1.05 },
            },
        },
        {
            id          = "FabricatorIdol",
            name        = "Fabricator Idol",
            description = "+5% Fabricator income",
            rarity      = "Uncommon",
            cost        = 600,
            model       = "FabricatorIdol",
            effects     = {
                { type = "incomeMultiplier", machineType = "Fabricator", value = 1.05 },
            },
        },
        {
            id          = "FoundryForeman",
            name        = "Foundry Foreman",
            description = "Upgrades cost 5% less",
            rarity      = "Uncommon",
            cost        = 700,
            model       = "FoundryForeman",
            effects     = {
                { type = "upgradeCostMultiplier", value = 0.95 },
            },
        },
        {
            id          = "LuckyCog",
            name        = "Lucky Cog",
            description = "+10% resource cache payout",
            rarity      = "Rare",
            cost        = 1200,
            model       = "LuckyCog",
            effects     = {
                { type = "resourceMultiplier", value = 1.10 },
            },
        },
        {
            id          = "TeslaSentinel",
            name        = "Tesla Sentinel",
            description = "+15% Scrap from matches, +10% Scrap from the daily reward",
            rarity      = "Rare",
            cost        = 1500,
            model       = "TeslaSentinel",
            effects     = {
                { type = "scrapMatchMultiplier", value = 1.15 },
                { type = "scrapDailyMultiplier", value = 1.10 },
            },
        },
        {
            id          = "GildedGearIdol",
            name        = "Gilded Gear Idol",
            description = "+50% Scrap from the daily reward",
            rarity      = "Legendary",
            cost        = 4000,
            model       = "GildedGearIdol",
            effects     = {
                { type = "scrapDailyMultiplier", value = 1.50 },
            },
        },
        {
            id          = "ScrapBot",
            name        = "Scrap Bot",
            description = "The mark of a factory run by machines",
            rarity      = "Common",
            cost        = 0,
            model       = "ScrapBot",
            purchasable = false,
            effects     = {},
        },
    },
}

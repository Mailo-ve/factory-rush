-- StatueConfig.lua
-- Owns: the statue catalog, bonus caps, and statue tunables
-- One statue is displayed on a player's plot (the VictoryMachine spot) and
-- grants its effects. Same pattern as ModifierConfig: to add a statue, add
-- an entry to STATUES. No code changes needed unless it introduces a
-- genuinely new effect type.
--
-- Effect types (value is a multiplier, 1 = no change):
--   incomeMultiplier       (needs machineType) match
--   maintenanceMultiplier  wear (decay) rate   match
--   breakdownMultiplier    breakdown chance    match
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
        breakdownMultiplier   = 0.05,
        resourceMultiplier    = 0.10,
        scrapMatchMultiplier  = 0.25,
        scrapDailyMultiplier  = 0.50,
        xpMultiplier          = 0.25,
    },

    -- Shown on bot plots. Cosmetic only, never sold or owned by players.
    BOT_STATUE_ID = "ScrapBot",

    RARITY_ORDER = { "Common", "Uncommon", "Rare", "Legendary" },

    -- Folder of statue models (each needs a PrimaryPart). In ReplicatedStorage
    -- because the shop previews them on the client.
    MODELS_FOLDER = "StatueModels",
    VENDOR_PART   = "StatueVendor",            -- in workspace.Lobby
    PEDESTAL_PART = "VictoryMachine",          -- in each plot

    -- Statues (and their bonuses) appear this long after the match starts,
    -- so the reveal is a moment everyone notices. Bonuses are still locked
    -- at match start; they switch on at the reveal.
    REVEAL_DELAY   = 60,     -- seconds after match start
    REVEAL_STAGGER = 1.2,    -- seconds between plots, so reveals do not overlap
    RISE_DURATION  = 2.5,    -- seconds the statue takes to rise out of the pedestal

    -- Name tag above each statue, sized in studs so it shrinks with distance
    -- instead of covering the statue when seen from far away
    LABEL_SIZE_STUDS = Vector2.new(7, 1.4),  -- width, height
    LABEL_GAP        = 2.5,                  -- studs between the statue's top and the tag

    -- Per-rarity look of the reveal. Used for the placeholder too.
    --   sparks: spark burst   lightning: bolts from the sky
    --   announce: tell everyone in the match, not just the owner
    RARITY_STYLE = {
        Common    = { color = Color3.fromRGB(150, 150, 150), glow = false, sparks = false, lightning = 0, announce = false },
        Uncommon  = { color = Color3.fromRGB(90, 190, 110),  glow = false, sparks = true,  lightning = 0, announce = false },
        Rare      = { color = Color3.fromRGB(80, 150, 255),  glow = true,  sparks = true,  lightning = 2, announce = true },
        Legendary = { color = Color3.fromRGB(255, 196, 60),  glow = true,  sparks = true,  lightning = 5, announce = true },
    },

    -- Used when ServerStorage.StatueModels has no model for a statue yet
    PLACEHOLDER_SIZE = Vector3.new(4, 7, 4),

    -- Statues on plots are scaled up by this much (models are about 5 wide
    -- and 8 tall; the pedestal is 10 wide, so 1.8 still fits on it).
    -- The shop preview frames itself, so it is not affected.
    PLOT_SCALE = 1.8,

    -- Statue Hall (tools/generators/BuildStatueHall.lua, StatueHallService):
    -- every statue players can buy, on pedestals 6 wide, so a bit smaller
    -- than on plots. The rarest statues stand on the raised dais.
    HALL_SCALE = 1.4,
    HALL_SHOP_TEXT = "Statue Shop",   -- prompt ObjectText on the hall counter

    -- Display order in the shop follows this list
    STATUES = {
        {
            id          = "RivetRob",
            name        = "Rivet Rob",
            description = "+5% Scrap from matches",
            rarity      = "Common",
            cost        = 400,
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
            cost        = 500,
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
            cost        = 1000,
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
            cost        = 1250,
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
            cost        = 1500,
            model       = "FabricatorIdol",
            effects     = {
                { type = "incomeMultiplier", machineType = "Fabricator", value = 1.05 },
            },
        },
        {
            id          = "FoundryForeman",
            name        = "Foundry Foreman",
            description = "Machines break down 5% less often",
            rarity      = "Uncommon",
            cost        = 1750,
            model       = "FoundryForeman",
            effects     = {
                { type = "breakdownMultiplier", value = 0.95 },
            },
        },
        {
            id          = "LuckyCog",
            name        = "Lucky Cog",
            description = "+10% resource cache payout",
            rarity      = "Rare",
            cost        = 3000,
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
            cost        = 3750,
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
            cost        = 10000,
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

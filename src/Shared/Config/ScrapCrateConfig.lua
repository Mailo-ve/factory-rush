-- ScrapCrateConfig.lua
-- Owns: the numbers for the Scrap crates found around the map (ScrapCrateService)

return {
    CURRENCY_ID     = "Scrap",
    ACTIVE_CRATES   = 4,     -- crates out in the world at once
    RESPAWN_SECONDS = 180,   -- after one is opened, a new one appears this long later
    SCRAP_MIN       = 15,    -- each crate gives a random amount in this range
    SCRAP_MAX       = 30,
    DAILY_CAP       = 150,   -- most Scrap one player can get from crates per UTC day
    DAY_LENGTH      = 86400,

    -- Spot markers made by tools/generators/BuildStreetProps.lua
    SPOTS_PATH      = { "StreetPropsScenery", "CrateSpots" },

    PROMPT_TEXT     = "Scrap Crate",
    PROMPT_HOLD     = 1,     -- seconds; a short hold feels like prying a lid
    PROMPT_DISTANCE = 8,
    OPEN_SOUND      = "reward",
    GLOW_COLOR      = Color3.fromRGB(255, 170, 70),

    GRANT_TEXT      = "+{amount} Scrap ({today}/{cap} from crates today)",
    CAPPED_TEXT     = "You have emptied all the crates you can today. More tomorrow.",
}

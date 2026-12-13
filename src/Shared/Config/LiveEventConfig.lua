-- LiveEventConfig.lua
-- Owns: time-limited events that change rewards (read through Shared/Util/ScrapBoost)
-- Times are Unix seconds in UTC (os.time() on Roblox servers is UTC).

return {
    -- Launch week: more Scrap from matches, the daily reward and crates.
    -- Level-up Scrap is left alone so the level road shows true numbers.
    SCRAP_BOOST = {
        enabled    = true,
        multiplier = 2,
        startsAt   = 1797120000,   -- 13 Dec 2026 00:00 UTC
        endsAt     = 1797811200,   -- 21 Dec 2026 00:00 UTC
        title      = "LAUNCH WEEK: DOUBLE SCRAP",
    },
}

-- MatchConfig.lua
-- Owns: all match-level constants
-- Do not put machine or upgrade values here

return {
    STARTING_MONEY          = 100,
    -- First to EARN this much in a match wins. Earned = money gained (income,
    -- pickups, event rewards); spending does not lower it and the starting
    -- money does not count, so buying is never a step back in the race.
    WIN_CONDITION           = 1000000,
    MATCH_DURATION          = 600,      -- hard cap in seconds
    RESULTS_DURATION        = 10,       -- seconds the results stay up before everyone returns to the lobby
    COUNTDOWN_DURATION      = 15,       -- seconds before match starts (begins as soon as one player queues)
    MIN_PLAYERS             = 2,        -- match won't start below this
    MAX_PLAYERS             = 8,
    ECONOMY_TICK_RATE       = 1,        -- seconds between income ticks
    LEADERBOARD_TICK_RATE   = 1,        -- seconds between leaderboard updates
    ACCELERATOR_START       = 440,      -- seconds at which economy accelerates
    ACCELERATOR_MULTIPLIER  = 2.0,      -- income multiplier after accelerator
    EVENT_INTERVAL = 105,  -- seconds between mid-match events (3 in a 6-minute match)
    EVENT_WARNING_DURATION = 5,  -- seconds between announcement and an event actually starting
    -- Scrap (persistent soft currency) for humans who are still in the match
    -- when it ends, bots-only matches included. Leaving early earns nothing.
    -- A statue's scrapMatchMultiplier scales these.
    SCRAP_FOR_FINISHING = 15,
    SCRAP_FOR_WINNING   = 40,   -- given instead of the finishing amount
    -- Pacing summary printed to the Output at match end (Studio only)
    LOG_MATCH_STATS       = true,
    STATS_SAMPLE_INTERVAL = 60,   -- seconds between money/income readings
    PLOT_IDS = { "Plot1", "Plot2", "Plot3", "Plot4", "Plot5", "Plot6", "Plot7", "Plot8" },
}
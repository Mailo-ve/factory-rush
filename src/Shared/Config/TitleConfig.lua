-- TitleConfig.lua
-- Owns: every title a player can earn and equip (TitleService unlocks them,
--       TitleController lists them)
--
-- Unlocks are worked out from stats the save already has (wins, lifetime
-- earnings, level, statues) plus data.stats (first join, best win streak),
-- so there is no separate "unlocked" list that could drift out of sync.
--
-- rule.kind:
--   wins            lifetime wins >= amount
--   winStreak       best win streak >= amount (bots count as opponents)
--   lifetimeEarned  match money earned across all matches >= amount
--   level           level >= amount
--   allStatues      owns every statue that is for sale
--   joinedBefore    first played before time (Unix seconds, UTC)
-- tier picks the color; hint is shown on locked titles.
-- With nothing equipped, a player shows their best "wins" title.

return {
    TIER_COLORS = {
        common    = Color3.fromRGB(200, 200, 196),
        rare      = Color3.fromRGB(90, 190, 255),
        epic      = Color3.fromRGB(255, 176, 60),
        legendary = Color3.fromRGB(255, 96, 70),
    },

    TITLES = {
        -- the win ladder (must stay sorted by wins)
        { id = "Scrapper",      text = "Scrapper",      tier = "common",    rule = { kind = "wins", amount = 0 },   hint = "Everyone starts here" },
        { id = "Mechanic",      text = "Mechanic",      tier = "common",    rule = { kind = "wins", amount = 1 },   hint = "Win a match" },
        { id = "ShiftBoss",     text = "Shift Boss",    tier = "common",    rule = { kind = "wins", amount = 10 },  hint = "Win 10 matches" },
        { id = "Engineer",      text = "Engineer",      tier = "rare",      rule = { kind = "wins", amount = 25 },  hint = "Win 25 matches" },
        { id = "Industrialist", text = "Industrialist", tier = "rare",      rule = { kind = "wins", amount = 50 },  hint = "Win 50 matches" },
        { id = "Tycoon",        text = "Tycoon",        tier = "epic",      rule = { kind = "wins", amount = 100 }, hint = "Win 100 matches" },
        { id = "Magnate",       text = "Magnate",       tier = "legendary", rule = { kind = "wins", amount = 250 }, hint = "Win 250 matches" },

        -- early players
        { id = "LaunchCrew", text = "Launch Crew", tier = "epic",      rule = { kind = "joinedBefore", time = 1797811200 }, hint = "Played in launch week" },
        { id = "Founder",    text = "Founder",     tier = "legendary", rule = { kind = "joinedBefore", time = 1799798400 }, hint = "Played in the first month" },

        -- streaks
        { id = "HotStreak",   text = "Hot Streak",  tier = "rare",      rule = { kind = "winStreak", amount = 3 },  hint = "Win 3 matches in a row" },
        { id = "Unstoppable", text = "Unstoppable", tier = "legendary", rule = { kind = "winStreak", amount = 10 }, hint = "Win 10 matches in a row" },

        -- money and progress
        { id = "TenMillionClub", text = "Ten Million Club", tier = "epic",      rule = { kind = "lifetimeEarned", amount = 10000000 },  hint = "Earn $10M across all matches" },
        { id = "MagnateSupreme", text = "Magnate Supreme",  tier = "legendary", rule = { kind = "lifetimeEarned", amount = 100000000 }, hint = "Earn $100M across all matches" },
        { id = "Veteran",        text = "Veteran",          tier = "rare",      rule = { kind = "level", amount = 25 },                 hint = "Reach level 25" },
        { id = "Collector",      text = "Collector",        tier = "epic",      rule = { kind = "allStatues" },                         hint = "Own every statue" },
    },

    UNLOCK_TEXT = "New title unlocked: {title}. Equip it from TITLES.",
}

-- ProgressionConfig.lua
-- Owns: XP amounts, the level curve, level-up rewards, and win titles
-- ProgressionService grants from this; Shared/Util/Progression does the math.
-- Nothing here is code.

return {
    -- ── Level curve ─────────────────────────────
    -- XP needed to go from level L to L + 1 is
    --   XP_BASE + XP_GROWTH * (L - 1)
    -- so early levels come fast (the first match usually levels you up)
    -- and later ones take longer. There is no level cap.
    XP_BASE   = 100,
    XP_GROWTH = 25,

    -- ── XP for a match (humans only; bots never earn XP) ──
    -- Only for players still in when the match ends, and only if they
    -- bought at least one machine, so idling in a bot match earns nothing.
    XP_FOR_FINISHING = 40,
    XP_FOR_WINNING   = 60,    -- added on top of the finishing XP
    XP_PER_MINUTE    = 6,     -- whole minutes spent in the match
    -- Extra XP by final rank (1st, 2nd, 3rd). Last place gets none, so a
    -- two-player match does not pay a placement bonus for losing.
    XP_FOR_PLACEMENT = { 30, 20, 10 },
    -- First finished match of each UTC day (same day rule as daily rewards)
    XP_FIRST_MATCH_OF_DAY = 100,

    -- ── XP outside matches ──────────────────────
    XP_FOR_DAILY_CLAIM = 50,

    -- ── Level-up rewards ────────────────────────
    SCRAP_PER_LEVEL      = 25,
    KEY_EVERY_LEVELS     = 10,          -- a Disaster Key at level 10, 20, 30...
    KEY_ITEM             = "DisasterKey",

    -- Scrap bundle on levels 5, 15, 25... (between the key levels), so
    -- something bigger is always at most 5 levels away. Grows each time:
    -- 100 at 5, 150 at 15, 200 at 25, ...
    BUNDLE_EVERY_LEVELS = 10,
    BUNDLE_FIRST_LEVEL  = 5,
    BUNDLE_BASE         = 100,
    BUNDLE_GROWTH       = 50,

    -- Extra rewards on top of the above for specific levels, shown on the
    -- level road. [level] = { reward, ... }. Supported kinds today:
    --   { kind = "scrap", amount = 100 }
    --   { kind = "item", item = "DisasterKey", amount = 1 }
    -- Cosmetic kinds (decor, victory effect, title) get added here once
    -- those systems exist; ProgressionService must learn to grant a kind
    -- before any level uses it.
    MILESTONES = {},

    -- ── Win titles ──────────────────────────────
    -- Shown on the nameplate. Based on lifetime wins (savedWins), so they
    -- need no saved field of their own. Must be sorted by wins, ascending.
    TITLES = {
        { wins = 0,   title = "Scrapper" },
        { wins = 1,   title = "Mechanic" },
        { wins = 10,  title = "Shift Boss" },
        { wins = 25,  title = "Engineer" },
        { wins = 50,  title = "Industrialist" },
        { wins = 100, title = "Tycoon" },
        { wins = 250, title = "Magnate" },
    },
}

-- OverdriveConfig.lua
-- Owns: every tunable value for Overdrive, the repeatable late-game
--       purchase on the HUD (each level boosts total income)
-- OverdriveService and OverdriveController read this; nothing here is code

return {
    BASE_COST              = 20000, -- price of level 1
    COST_GROWTH            = 1.6,   -- each level costs this much more than the last
    COST_ROUNDING          = 100,   -- prices are rounded down to a multiple of this
    INCOME_BONUS_PER_LEVEL = 0.10,  -- +10% total income per level (additive: Lv 3 = +30%)
    MAX_LEVEL              = 20,    -- safety cap; the price makes this unreachable in practice

    -- Bots buy a level only while it gets them to the win amount sooner:
    -- cost < (WIN_CONDITION - money) * relative income gain * this.
    -- Lower = more cautious, higher = buys more levels.
    BOT_EAGERNESS          = 1.0,
}

-- BadgeConfig.lua
-- Owns: every Roblox badge and how it is earned (BadgeAwardService awards them)
--
-- badgeId: from Creator Hub (Engagement > Badges > Copy Asset ID).
--          false = not created yet, so the badge is skipped.
--
-- rule.kind:
--   joined     joined the game
--   wins       lifetime wins >= amount
--   winStreak  best win streak >= amount
--   level      level >= amount
--   milestone  a PlayerMilestones moment called name happened. Optional
--              machineType: only counts for that machine.
-- All but milestone are read from the save, so players who already qualify
-- get the badge the next time they join. A milestone must happen again.

return {
    BADGES = {
        { id = "Welcome",       badgeId = false, rule = { kind = "joined" } },
        { id = "FirstShift",    badgeId = false, rule = { kind = "milestone", name = "matchFinished" } },
        { id = "FirstVictory",  badgeId = false, rule = { kind = "wins", amount = 1 } },
        { id = "HeavyIndustry", badgeId = false, rule = { kind = "milestone", name = "machineBought", machineType = "Fabricator" } },
        { id = "HotStreak",     badgeId = false, rule = { kind = "winStreak", amount = 3 } },
        { id = "ChaosEngineer", badgeId = false, rule = { kind = "milestone", name = "keyUsed" } },
        { id = "ShiftBoss",     badgeId = false, rule = { kind = "wins", amount = 10 } },
        { id = "Veteran",       badgeId = false, rule = { kind = "level", amount = 25 } },
    },

    -- Roblox calls can fail for a moment, so each award is tried a few times
    AWARD_ATTEMPTS = 3,
    RETRY_DELAY    = 5,   -- seconds between tries
}

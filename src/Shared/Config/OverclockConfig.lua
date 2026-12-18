-- OverclockConfig.lua
-- Owns: every Overclock number. Overclock pushes one of YOUR OWN machine
-- types past its limits for a few seconds: more income and a faster
-- character, paid for afterwards in wear (and the odd burnt-out machine).
-- Used from the Chaos Console, so it is on whenever PvP is
-- (SabotageConfig.ENABLED). OverclockService applies it.

return {
    SECONDS           = 15,    -- how long one Overclock lasts
    COOLDOWN          = 60,    -- seconds from the start of one to the next
    INCOME_MULTIPLIER = 1.5,   -- the chosen machine type earns this much more
    SPEED_MULTIPLIER  = 1.3,   -- the owner walks and sprints this much faster meanwhile

    -- the price, when it ends: each machine of that type loses this much
    -- efficiency, and each has this chance to burn out (break down)
    WEAR           = 20,
    BURNOUT_CHANCE = 0.25,

    -- tag on overclocked machine models; clients draw the glow and spin gears faster
    TAG        = "Overclocked",
    GEAR_SPEED = 2.5,          -- gears turn this many times faster
    COLOR      = Color3.fromRGB(255, 150, 40),
    OUTLINE    = Color3.fromRGB(255, 230, 150),
}

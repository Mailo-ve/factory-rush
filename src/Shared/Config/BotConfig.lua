-- BotConfig.lua
-- Owns: every tunable value for AI bots (when they join, how they play)
-- BotManager reads this; nothing here is code

return {
    ENABLED             = true,

    -- ── When bots join ────────────────────────────────────────────────────
    FILL_WAIT           = 0,    -- seconds a queue below MIN_PLAYERS waits before the countdown starts (bots fill it at the end)
    TARGET_MATCH_SIZE   = 4,    -- bots top a match up to this many participants (humans + bots)

    -- ── Identity ──────────────────────────────────────────────────────────
    -- Bots are always clearly labeled so players are never misled
    NAME_PREFIX = "[BOT] ",
    NAMES = { "Rivet", "Cogsworth", "Sparky", "Ironclad", "Boltz", "Gearhart", "Fuse", "Piston" },

    -- Body colours, picked per bot so they are easy to tell apart
    BODY_COLORS = {
        Color3.fromRGB(196, 120, 72),  Color3.fromRGB(120, 150, 190), Color3.fromRGB(150, 170, 110),
        Color3.fromRGB(190, 160, 110), Color3.fromRGB(160, 120, 170), Color3.fromRGB(110, 160, 160),
    },

    -- ── Movement ──────────────────────────────────────────────────────────
    LOOP_INTERVAL           = 0.25, -- seconds between BotManager loop passes
    WALK_TIMEOUT            = 6,    -- give up walking after this and act anyway
    STAND_OFF_DISTANCE      = 5,    -- how far from a pad's centre the bot stops
    NO_AVATAR_ACTION_DELAY  = 1.5,  -- delay before acting when the bot has no body
    RESPAWN_DELAY           = 3,    -- seconds before a fallen bot body respawns
    HAZARD_REACTION         = { 0.4, 1.5 }, -- {min, max} seconds before a bot reacts to an event announcement
    COVER_WALK_TIMEOUT      = 8,    -- Floor Is Lava: give up reaching cover after this
    COVER_JUMP_RANGE        = 6,    -- studs from a machine where the bot starts jumping onto it
    COVER_JUMP_INTERVAL     = 0.5,  -- seconds between jump attempts
    SAFE_ZONE_MARGIN        = 3,    -- studs a bot keeps from the safe zone's edges

    -- Roblox's default R15 animations. NPC rigs have no Animate script (that
    -- is a LocalScript real characters get), so BotAvatarService plays these
    -- itself. walkSpeed is the Humanoid speed the walk animation was made for.
    ANIMATIONS = {
        idle  = "rbxassetid://507766388",
        walk  = "rbxassetid://507777826",
        jump  = "rbxassetid://507765000",
        fall  = "rbxassetid://507767968",
        walkSpeed = 16,
    },

    -- Strategies are handed out in this order, so a 3-bot match gets one of each
    STRATEGY_ROTATION = { "Builder", "Rusher", "Mechanic" },

    -- ── Strategies ────────────────────────────────────────────────────────
    -- thinkInterval : {min, max} seconds between decisions (lower = stronger)
    -- repairBelow   : services a machine once its efficiency drops below this
    --                 (a full breakdown is always repaired first)
    -- branches      : which upgrade branch the bot picks per machine type
    -- buildOrder    : steps in order, { action, machineType, times }.
    --                 The bot saves up for the next step; impossible steps
    --                 are skipped. After the list it buys whatever it can afford.
    STRATEGIES = {
        -- Expands steadily and takes cheap upgrades early
        Builder = {
            thinkInterval = { 2.0, 3.5 },
            repairBelow   = 70,
            branches      = { Harvester = "A", Assembler = "A", Fabricator = "A" },
            buildOrder    = {
                { "BUILD",   "Harvester",  3 },
                { "UPGRADE", "Harvester",  3 },
                { "BUILD",   "Harvester",  2 },
                { "UPGRADE", "Harvester",  2 },
                { "BUILD",   "Assembler",  2 },
                { "UPGRADE", "Assembler",  2 },
                { "BUILD",   "Fabricator", 1 },
                { "BUILD",   "Assembler",  2 },
                { "UPGRADE", "Assembler",  2 },
                { "BUILD",   "Fabricator", 2 },
                { "UPGRADE", "Fabricator", 3 },
            },
        },
        -- Saves for big machines early, upgrades late, barely repairs
        Rusher = {
            thinkInterval = { 2.5, 4.0 },
            repairBelow   = 52,
            branches      = { Harvester = "B", Assembler = "B", Fabricator = "B" },
            buildOrder    = {
                { "BUILD",   "Harvester",  2 },
                { "BUILD",   "Assembler",  1 },
                { "BUILD",   "Harvester",  3 },
                { "BUILD",   "Assembler",  1 },
                { "BUILD",   "Fabricator", 1 },
                { "BUILD",   "Assembler",  2 },
                { "BUILD",   "Fabricator", 2 },
                { "UPGRADE", "Assembler",  4 },
                { "UPGRADE", "Fabricator", 3 },
                { "UPGRADE", "Harvester",  5 },
            },
        },
        -- Expands one tier at a time but keeps every machine near full efficiency
        Mechanic = {
            thinkInterval = { 1.5, 2.5 },
            repairBelow   = 88,
            branches      = { Harvester = "B", Assembler = "A", Fabricator = "B" },
            buildOrder    = {
                { "BUILD",   "Harvester",  5 },
                { "UPGRADE", "Harvester",  5 },
                { "BUILD",   "Assembler",  4 },
                { "UPGRADE", "Assembler",  4 },
                { "BUILD",   "Fabricator", 3 },
                { "UPGRADE", "Fabricator", 3 },
            },
        },
    },
}

-- MachineAnimConfig.lua
-- Owns: how machines break and get repaired on screen (visual only: nothing
--       here changes income, repair time or any other rule)
-- MachineAnimationController (client) draws it. MachineSpawnService (server)
-- sets the tag and the two attributes that drive it.

return {
    -- false: machines go back to only showing their smoke and fire
    ENABLED = true,

    -- ── How the server tells clients what to draw ───────────────────────
    TAG                 = "AnimatedMachine",
    BROKEN_ATTRIBUTE    = "Broken",      -- true while the machine is broken down
    REPAIRING_ATTRIBUTE = "Repairing",   -- true while the owner holds the repair prompt

    -- ── Limits, so "All Machines Break" stays smooth on a phone ─────────
    MAX_DISTANCE      = 110,   -- studs from the camera; farther machines just switch pose
    MAX_ANIMATED      = 14,    -- machines moving at the same time on one screen
    MAX_STAGGER       = 0.35,  -- seconds; random start delay so a mass breakdown ripples
    SOUND_WINDOW      = 0.4,   -- at most SOUNDS_PER_WINDOW breakdown sounds per window
    SOUNDS_PER_WINDOW = 3,

    -- ── Timing (seconds) ────────────────────────────────────────────────
    OVERLOAD_TIME      = 0.6,   -- shaking harder and harder before the bang
    FLIGHT_TIME        = 0.85,  -- pieces in the air
    BOUNCE_TIME        = 0.35,  -- their one bounce on the floor
    QUICK_REPAIR_TIME  = 0.9,   -- a repair nobody held a prompt for (bots)
    FINISH_TIME        = 0.7,   -- the bounce when it comes back to life
    GEAR_RESTART_DELAY = 1.8,   -- server: when a repaired machine's own gear scripts resume
                                -- (longer than QUICK_REPAIR_TIME + FINISH_TIME)
    COUGH_EVERY        = NumberRange.new(2.5, 5),   -- a broken machine jolts and spits smoke

    -- ── Per machine ─────────────────────────────────────────────────────
    -- pieces: parts of the model that fly off and come back. copies and scale
    --         make extra loose bits from a part that stays on the machine.
    -- Parts thicker than MAX_PIECE_THICKNESS never fly (they are whole
    -- assemblies, not gears). A type missing here uses Default.
    MAX_PIECE_THICKNESS = 2,
    MACHINES = {
        -- yellow sci-fi casing: its inner gears pop out, with oily smoke
        Harvester = {
            pieces = {
                { name = "gear2" }, { name = "gear3" }, { name = "gear4" },
                { name = "gear4", copies = 2, scale = 0.8 },
            },
            spark = Color3.fromRGB(255, 214, 90),
            smoke = Color3.fromRGB(45, 42, 36),
            glow  = Color3.fromRGB(255, 200, 80),
        },
        -- rusty gears and plasma tanks: cyan plasma leaks out
        Assembler = {
            pieces = { { name = "Union" } },
            spark = Color3.fromRGB(70, 240, 255),
            smoke = Color3.fromRGB(70, 110, 115),
            glow  = Color3.fromRGB(40, 225, 240),
        },
        -- rust-red clockwork with violet neon
        Fabricator = {
            pieces = {
                { name = "Union" },
                { name = "UnionBase", copies = 2, scale = 0.3 },
            },
            spark = Color3.fromRGB(185, 140, 255),
            smoke = Color3.fromRGB(70, 45, 45),
            glow  = Color3.fromRGB(160, 110, 255),
        },
        Default = {
            pieces = {},
            spark = Color3.fromRGB(255, 190, 90),
            smoke = Color3.fromRGB(60, 60, 60),
            glow  = Color3.fromRGB(255, 170, 70),
        },
    },
}

-- MachineAnimConfig.lua
-- Owns: how machines look while they are built, run, upgraded, broken and
--       repaired (visual only: nothing here changes income, build time,
--       repair time or any other rule)
-- MachineAnimationController and MachineGearController (client) draw it.
-- MachineSpawnService (server) sets the tag and the attributes that drive it.

return {
    -- false: machines stand still and only show their smoke and fire
    ENABLED = true,

    -- ── How the server tells clients what to draw ───────────────────────
    TAG                 = "AnimatedMachine",
    BROKEN_ATTRIBUTE    = "Broken",      -- true while the machine is broken down
    REPAIRING_ATTRIBUTE = "Repairing",   -- true while the owner holds the repair prompt
    BUILD_TIME_ATTRIBUTE = "BuildTime",  -- seconds of construction; gone once it is running
    PART_COUNT_ATTRIBUTE = "PartCount",  -- so a client knows the whole model has arrived
    BRANCH_ATTRIBUTE     = "Branch",     -- "A" or "B" once upgraded
    EFFICIENCY_ATTRIBUTE = "Efficiency", -- whole percent

    -- ── Limits, so "All Machines Break" stays smooth on a phone ─────────
    MAX_DISTANCE      = 110,   -- studs from the camera; farther machines just switch pose
    MAX_ANIMATED      = 14,    -- machines moving at the same time on one screen
    GEAR_DISTANCE     = 90,    -- gears farther than this from the camera stand still
    MAX_STAGGER       = 0.35,  -- seconds; random start delay so a mass breakdown ripples
    SOUND_WINDOW      = 0.4,   -- at most SOUNDS_PER_WINDOW breakdown sounds per window
    SOUNDS_PER_WINDOW = 3,

    -- ── Timing (seconds) ────────────────────────────────────────────────
    OVERLOAD_TIME      = 0.6,   -- shaking harder and harder before the bang
    FLIGHT_TIME        = 0.85,  -- pieces in the air
    BOUNCE_TIME        = 0.35,  -- their one bounce on the floor
    QUICK_REPAIR_TIME  = 0.9,   -- a repair nobody held a prompt for (bots)
    FINISH_TIME        = 0.7,   -- the bounce when it comes back to life
    UPGRADE_TIME       = 0.8,   -- the frame of light scanning up the machine
    PART_FLIGHT        = 0.32,  -- share of the build time one part spends flying in
    COUGH_EVERY        = NumberRange.new(2.5, 5),   -- a broken machine jolts and spits smoke

    -- Gear speed at 0% efficiency, as a share of full speed
    WORN_GEAR_SPEED = 0.3,

    -- ── Per machine ─────────────────────────────────────────────────────
    -- pieces: parts of the model that fly off and come back. copies and scale
    --         make extra loose bits from a part that stays on the machine.
    -- gears:  parts that turn while it runs, in radians a second (negative =
    --         the other way). minSize (studs) tells apart parts that share a
    --         name; the first match counts.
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
            gears = {
                { name = "gear1", speed = 5.9 }, { name = "gear2", speed = 5.9 },
                { name = "gear3", speed = 5.9 }, { name = "gear4", speed = 5.9 },
            },
            spark = Color3.fromRGB(255, 214, 90),
            smoke = Color3.fromRGB(45, 42, 36),
            glow  = Color3.fromRGB(255, 200, 80),
        },
        -- rusty gears and plasma tanks: cyan plasma leaks out
        Assembler = {
            pieces = { { name = "Union" } },
            -- big and small gears mesh, so they turn opposite ways
            gears = { { name = "Union", minSize = 2, speed = 2.5 }, { name = "Union", speed = -4 } },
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
            -- only the big spoked wheel; the other Unions are fixed rings and arcs
            gears = { { name = "Union", minSize = 4, speed = 1.6 } },
            spark = Color3.fromRGB(185, 140, 255),
            smoke = Color3.fromRGB(70, 45, 45),
            glow  = Color3.fromRGB(160, 110, 255),
        },
        Default = {
            pieces = {},
            gears = {},
            spark = Color3.fromRGB(255, 190, 90),
            smoke = Color3.fromRGB(60, 60, 60),
            glow  = Color3.fromRGB(255, 170, 70),
        },
    },
}

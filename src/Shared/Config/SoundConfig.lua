-- SoundConfig.lua
-- Owns: every sound and music id in the game, with its volume
-- SoundPlayer (sound effects) and SoundController (music, ambience) read this
--
-- All ids are free Creator Store audio from licensed uploaders (Pro Sound
-- Effects, APM Music, DistroKid), which Roblox clears for use in any
-- experience. To swap a sound, change its id here; nothing else changes.
-- An id of 0 means "silent", so a slot can be left empty.

return {
    -- ── Music (one track at a time, 2D, the player can mute it) ─────────
    MUSIC_FADE_SECONDS = 2,
    MUSIC_WATCHDOG_SECONDS = 3,   -- how often to check the track is still playing
    MUSIC_LOAD_TIMEOUT     = 15,  -- skip a track that has not loaded after this long
    MUSIC = {
        -- dark, slow: the ruined city between matches
        lobby = {
            128842959533941,   -- The Iron Marrow
            109797252740065,   -- Oxidized Resonance
            91721909639681,    -- Only the machines walk these streets at night
            98526324679135,    -- Abyss
            122854651432465,   -- Keep Them Out
        },
        -- light, steady grooves that can loop for a whole 10-minute match
        -- without sounding like a chase scene
        match = {
            1842261042,        -- Distant Images: organ over a mechanical beat (APM)
            1842186007,        -- Entertainment News: funky groove (APM)
            1839849877,        -- Run With It: funky nu jazz (APM)
            1839850432,        -- Positiva: positive dance groove (APM)
        },
        -- the final stretch: someone is close to winning (FINAL_STRETCH)
        final = {
            1846301837,        -- Aufruhr ("turmoil") (APM)
            1839685931,        -- Above Limits (APM)
        },
    },
    -- The match music switches to the final playlist once the leader has
    -- this share of MatchConfig.WIN_CONDITION
    FINAL_STRETCH = 0.8,

    -- Volume of each SoundGroup. The settings menu mutes a group by
    -- setting its volume to 0 on that player's screen only.
    --   Music: the playlists   SFX: every effect   Ambience: wind, fire, hum
    GROUP_VOLUMES = { Music = 0.35, SFX = 1, Ambience = 1 },

    -- ── Ambience (looping under the music, always on, 2D) ───────────────
    AMBIENT = {
        { id = 9112791315, volume = 0.25 },   -- industrial night: machines, rumbling wind
        { id = 9114057128, volume = 0.12 },   -- whistling wind gusts
    },

    -- ── Sound effects ────────────────────────────────────────────────────
    -- 3D ones (world = true) play at a part, so nearby players hear them
    -- and they fade with distance. The rest play on your screen only.
    SFX = {
        build        = { id = 9118047507,  volume = 0.7, world = true },   -- ratchet: construction starts
        machineReady = { id = 9116277954,  volume = 0.5, world = true },   -- electric burst: machine online
        upgrade      = { id = 9116279561,  volume = 0.7, world = true },   -- bigger electric burst
        eventSiren   = { id = 9111662419,  volume = 0.4 },                 -- short air raid siren: world event incoming
        matchStart   = { id = 9119663427,  volume = 0.6 },                 -- single klaxon: match begins
        win          = { id = 1836473422,  volume = 0.7 },                 -- Victory Fanfare Sting (APM)
        lose         = { id = 88029440173245, volume = 0.6 },              -- Spring Thaw stinger (APM)
        levelUp      = { id = 9048764753,  volume = 0.6 },                 -- bright orchestral hit (APM)
        reward       = { id = 9113728042,  volume = 0.6 },                 -- cash register: Scrap or rewards
        click        = { id = 88442833509532, volume = 0.35 },             -- every UI button
        cashPickup   = { id = 137298617974043, volume = 0.6, world = true }, -- short rising reward chime (RBLXEssentials): a resource cache is collected
        countdownTick = { id = 9125540218, volume = 0.5 },                 -- short electronic beep: last seconds before a match
        denied       = { id = 9118805665,  volume = 0.25 },                -- one buzzy klaxon note: a purchase was refused
        breakdown    = { id = 9116654531,  volume = 0.6, world = true },   -- metal hits and rattles: a machine broke down
        -- repairs loop while the work goes on and stop the moment it ends
        repair           = { id = 9119992790, volume = 0.45, world = true, looped = true }, -- stuttering arcs, like welding
        repairHarvester  = { id = 9118048125, volume = 0.7, world = true, looped = true },  -- ratchet wrench clicking
        repairFabricator = { id = 9117695343, volume = 0.6, world = true, looped = true },  -- pneumatic drill
        -- the statue rising out of its pedestal; cut to the rise animation
        statueRise   = { id = 9113807632,  volume = 0.7, world = true, maxSeconds = 3 },
        thunder      = { id = 9120016256,  volume = 0.8, world = true },   -- thunder crack: Rare and Legendary reveals
        -- victory effects
        victoryHorn      = { id = 9114819734, volume = 0.9, playbackSpeed = 0.6, maxSeconds = 4 }, -- horn blow, slowed so it sounds huge
        fireworkBurst    = { id = 9114361763, volume = 0.45, playbackSpeed = 1.4, maxSeconds = 2 }, -- mortar-style blast, sped up into a pop
        victoryMeltdown  = { id = 1837830597, volume = 0.9 },              -- deep synthetic boom (APM)

        -- World events: the siren warns, these play when the event hits (EVENT_SOUNDS)
        eventMalfunction = { id = 9116278351, volume = 0.7 },              -- electrical bursts
        eventSurge       = { id = 9120984896, volume = 0.6 },              -- rising zap whoosh
        powerDown        = { id = 9117873165, volume = 0.8 },              -- motors winding down
        powerRestored    = { id = 9116279561, volume = 0.7 },              -- electric burst: lights back on
        -- gurgling water played slow so it sounds thick, like lava
        eventLava        = { id = 9125410138, volume = 0.6, playbackSpeed = 0.55, maxSeconds = 8 },
        eventEvacuation  = { id = 9118805558, volume = 0.5 },              -- rhythmic sci-fi klaxon
    },

    -- Repair sound per machine type; a type not listed here uses "repair"
    REPAIR_SOUNDS = {
        Harvester  = "repairHarvester",
        Fabricator = "repairFabricator",
    },

    -- Which sound plays when each event (EventConfig id) actually starts
    EVENT_SOUNDS = {
        AllMachinesBreak  = "eventMalfunction",
        ResourceSurge     = "eventSurge",
        Blackout          = "powerDown",
        FloorIsLava       = "eventLava",
        FactoryEvacuation = "eventEvacuation",
    },

    -- How many beeps before the match starts (one per second)
    COUNTDOWN_BEEPS = 3,

    -- ── Sounds that live in the world (3D loops, the Ambience group) ────
    -- Started on each player's screen at join. They fade with distance,
    -- so they only cost anything near you.
    WORLD_LOOPS = {
        -- the lobby's Tesla coil (LobbyScenery.TeslaCoil.Tower)
        tesla = { id = 9112823813, volume = 0.5, distance = 60 },
        -- every part with a Fire in it (barrels, braziers)
        fire  = { id = 118955143678559, volume = 0.45, distance = 30 },
    },
    -- Cap on fire loops, so a map full of barrels never stacks up sounds
    FIRE_LOOP_MAX = 40,
    -- Only lit fires in these scenery folders crackle. Machines carry
    -- hidden damage fires (plots, museum exhibits) that must stay silent.
    FIRE_LOOP_FOLDERS = { "LobbyScenery", "FieldScenery", "BoundsScenery", "MuseumScenery", "StatueHallScenery" },

    -- How far (studs) 3D sounds carry before going silent
    WORLD_SOUND_MAX_DISTANCE = 120,

    -- Everyone builds their cheap machines in the same first minute, so
    -- those sounds only carry across your own plot (plots are 80 studs
    -- apart). Machines of LOUD_MACHINE_TIER or higher are rare and
    -- expensive, so the whole field hears them.
    NEAR_SOUND_MAX_DISTANCE = 45,
    LOUD_MACHINE_TIER = 3,

    -- Machines below this tier make no build sound at all (Harvesters are
    -- bought five at a time in the first seconds). Their "ready" sound
    -- still plays.
    BUILD_SOUND_MIN_TIER = 2,
    -- Same idea for upgrades: Harvesters get upgraded constantly, so only
    -- machines of this tier or higher play the upgrade burst
    UPGRADE_SOUND_MIN_TIER = 2,
}

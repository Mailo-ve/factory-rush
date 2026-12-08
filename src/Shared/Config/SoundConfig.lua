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
    MUSIC_VOLUME = 0.35,
    MUSIC_FADE_SECONDS = 2,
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
    },

    -- ── Ambience (looping under the music, always on) ───────────────────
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
        cashPickup   = { id = 9113849583,  volume = 0.6, world = true },   -- coins landing on concrete: a resource cache is collected
    },

    -- How far (studs) 3D sounds carry before going silent
    WORLD_SOUND_MAX_DISTANCE = 120,

    -- Everyone builds their cheap machines in the same first minute, so
    -- those sounds only carry across your own plot (plots are 80 studs
    -- apart). Machines of LOUD_MACHINE_TIER or higher are rare and
    -- expensive, so the whole field hears them.
    NEAR_SOUND_MAX_DISTANCE = 45,
    LOUD_MACHINE_TIER = 3,

    -- Machines below this tier make no build sound at all (Harvesters are
    -- bought five at a time in the first seconds). Their "ready" and
    -- upgrade sounds still play.
    BUILD_SOUND_MIN_TIER = 2,
}

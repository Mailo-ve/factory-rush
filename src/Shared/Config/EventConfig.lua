-- EventConfig.lua
-- Owns: the pool of possible mid-match world events
-- One is picked at random roughly every EVENT_INTERVAL seconds
-- Pure metadata here — EventManager owns what each id actually does

-- Factory Evacuation phases (seconds), named so its duration can be derived
local EVACUATE_TIME = 5
local LOCKDOWN_TIME = 5

return {
    {
        id          = "AllMachinesBreak",
        name        = "Factory Malfunction",
        description = "Every machine just broke down at once — get repairing!",
        duration    = 0,
    },
    {
        id          = "ResourceSurge",
        name        = "Resource Surge",
        description = "Resource caches have appeared everywhere on the map",
        duration    = 20,
    },
    {
        id                    = "Blackout",
        name                  = "Power Outage",
        description           = "The grid has failed! Restore power at both generators before it's too late.",
        duration              = 30,
        generatorReward       = 25000,
        generatorHoldDuration = 3,
        -- neon outline on each unfixed generator, visible through walls
        generatorGlowColor    = Color3.fromRGB(60, 180, 255),
    },
    {
        id           = "FloorIsLava",
        name         = "Floor Is Lava",
        description  = "The factory floor is electrified! Get to a pad or machine immediately.",
        duration     = 30,
        respawnGrace = 4,
        hazard       = true,   -- can kill: PvP skips freezing characters around it
    },
    {
        id          = "FactoryEvacuation",
        name        = "Factory Evacuation",
        description = "Alarms are sounding! Evacuate to the marked safe zone immediately.",
        -- Two phases: evacuateTime to reach the zone, then lockdownTime
        -- during which anyone outside it is killed. duration is their sum.
        evacuateTime   = EVACUATE_TIME,
        lockdownTime   = LOCKDOWN_TIME,
        duration       = EVACUATE_TIME + LOCKDOWN_TIME,
        respawnGrace   = 4,    -- seconds after respawning before you can be killed again
        hazard         = true, -- can kill: PvP skips freezing characters around it
        safeZoneHeight = 30,   -- how far above/below the part still counts as inside (jumping)
        blinkInterval  = 0.4,  -- seconds between green/red flashes of the zone outline
    },
}
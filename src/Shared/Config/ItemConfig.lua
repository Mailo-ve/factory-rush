-- ItemConfig.lua
-- Owns: what each ownable item actually does when consumed
-- Pure data — adding a new item (e.g. a specific "Blackout Key"
-- later) never needs new code, just a new entry here

return {
    DisasterKey = {
        name   = "Disaster Key",
        effect = { type = "triggerRandomEvent" },
    },
}
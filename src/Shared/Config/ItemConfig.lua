-- ItemConfig.lua
-- Owns: what each ownable item is and what it does when used
-- Pure data. A new item is just a new entry; a new kind of effect
-- needs one new entry in KeyMachineService's EFFECT_HANDLERS

return {
    DisasterKey = {
        name      = "Disaster Key",
        usedAt    = "KeyMachine",
        sortOrder = 1,
        effect    = { type = "triggerRandomEvent" },
    },

    -- Later, a pricier key that triggers one specific event:
    -- BlackoutKey = {
    --     name      = "Blackout Key",
    --     usedAt    = "KeyMachine",
    --     sortOrder = 2,
    --     effect    = { type = "triggerEvent", eventId = "Blackout" },
    -- },
}
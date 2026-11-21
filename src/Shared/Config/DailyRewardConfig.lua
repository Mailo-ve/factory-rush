-- DailyRewardConfig.lua
-- Owns: daily reward timing, the 7-day reward table, and the soft currency name
-- DailyRewardService reads this; nothing here is code

return {
    -- The soft currency daily rewards give. Spent later at the cosmetics shop.
    CURRENCY_ID   = "Scrap",   -- key in saved data; never rename once players have it
    CURRENCY_NAME = "Scrap",   -- what players see; safe to change

    -- A "day" is a UTC calendar day: os.time() // DAY_LENGTH.
    -- Claim once per day. Claiming the day after your last claim grows the
    -- streak; missing a whole day resets it to day 1.
    DAY_LENGTH = 86400,

    -- Reward for each streak day. After day 7 the table repeats from day 1
    -- (the streak count itself keeps growing for display).
    REWARDS = {
        { scrap = 50 },
        { scrap = 75 },
        { scrap = 100 },
        { scrap = 125 },
        { scrap = 150 },
        { scrap = 200 },
        { scrap = 250, item = "DisasterKey", itemAmount = 1 },
    },

    -- Part inside workspace.Lobby that gets the "Daily Reward" prompt
    BOOTH_PART = "DailyRewardBooth",

    -- Seconds after joining before the popup opens on its own (if a reward is ready)
    POPUP_DELAY = 3,

    -- Seconds the server waits for a just-joined player's data to load
    DATA_WAIT_TIMEOUT = 15,
}

-- GuideConfig.lua
-- Owns: the first-match guide's hint texts, timings and welcome reward
-- GuideService reads this and sends finished text to the client; nothing here is code
--
-- Text placeholders, filled in by GuideService:
--   {machine}  the cheapest machine's name (the one the arrow points at)
--   {win}      the money needed to win, formatted like $1M

return {
    -- Scrap given once, when a guided player finishes their first match
    REWARD_SCRAP = 100,

    -- One step per stage of a new player's first visit, in order
    STEPS = {
        LOBBY = {
            title = "WELCOME TO FACTORY RUSH",
            body  = "Follow the arrow to the PLAY gate and press E to join a match. Tip: the Machine Museum, up the road on the north side of the field, shows what every upgrade does.",
        },
        QUEUED = {
            title = "YOU'RE IN",
            body  = "The match starts when the countdown ends. Get ready to build.",
        },
        BUY = {
            title = "BUILD YOUR FIRST MACHINE",
            body  = "Follow the arrow to a pad and press E to build a {machine}.",
        },
        UPGRADE = {
            title = "UPGRADE IT",
            body  = "Your machine earns money every second. When you can afford it, press F on the machine to Inspect it and pick an upgrade.",
        },
        GOAL = {
            title = "RACE TO {win}",
            body  = "First to {win} wins. Build more machines and keep upgrading.",
            hideAfter = 12,   -- seconds; the last step clears itself
        },
    },

    -- Shown once, over the current step, the first time an event is announced
    EVENT_TIP = {
        title = "WORLD EVENT",
        body  = "Events shake up the match. Read the banner at the top and do what it says.",
        seconds = 8,
    },

    REWARD_TEXT = "+{amount} Scrap welcome bonus for finishing your first match",
    REWARD_NOTIFY_DELAY = 3,   -- seconds, so it does not land on top of the match payout toast

    -- Seconds the server waits for a just-joined player's data to load
    DATA_WAIT_TIMEOUT = 15,

    -- Studio only: show the guide even on a save that already finished it.
    -- Completion is then not saved and no reward is given, so testing never
    -- touches real data. Leave false outside a test session.
    ALWAYS_SHOW_IN_STUDIO = false,
}

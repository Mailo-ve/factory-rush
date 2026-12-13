-- SocialConfig.lua
-- Owns: the invite and favorite prompts (SocialPromptController)

return {
    -- "Invite friends" button on the end-of-match screen
    INVITE_BUTTON_TEXT = "INVITE FRIENDS",

    -- Asks a player once per session to favorite the game, right after they
    -- win a match. Roblox's favorite prompt is documented for avatar items;
    -- passing the place id works for games but is not officially supported,
    -- so it can be switched off here if Roblox ever changes it.
    FAVORITE_PROMPT_ENABLED = true,
    FAVORITE_PROMPT_DELAY   = 4,   -- seconds after the win, so the win screen is seen first
}

-- SabotageConfig.lua
-- Owns: the PvP switch and every PvP number (Freeze, Break, bots)
-- SabotageService applies the rules; ChaosConsoleController, FreezeController
-- and RivalPromptController show them. Design and reasons: docs/PVP_SPEC.md

local RunService = game:GetService("RunService")

return {
    -- Master switch. On in Studio for testing, off in the live game.
    -- Off also keeps the Key Machine working the old way (Insert Key).
    ENABLED = RunService:IsStudio(),

    -- What players see. The Studio part stays named KeyMachine.
    CONSOLE_NAME = "Chaos Console",

    -- ── Freeze (from your own Chaos Console) ──────────────────────────────
    FREEZE_SECONDS           = 8,     -- how long one machine type stays frozen
    FREEZE_COOLDOWN          = 40,    -- seconds before the same attacker can freeze again
    CHARACTER_FREEZE_SECONDS = 2.5,   -- the target's character is stuck this long
    THAW_HOLD_SECONDS        = 1.5,   -- the owner holds E this long on a frozen machine

    -- ── Break (hold E on a rival's machine, at their plot) ────────────────
    BREAK_HOLD_SECONDS    = 2.5,      -- long enough for the owner to notice and run over
    BREAK_COOLDOWN        = 90,
    BREAK_PROMPT_DISTANCE = 8,        -- studs, same reach as the owner's own prompts
    -- the owner gets "X is breaking your ...!" when a hold starts, at most this often
    BREAK_ALARM_GAP       = 4,

    -- ── Rules for every PvP move ──────────────────────────────────────────
    MATCH_LOCK_SECONDS = 90,          -- nobody can be hit this early in a match
    SHIELD_SECONDS     = 45,          -- after being hit, nobody can hit you for this long
    PROTECT_LAST_PLACE = true,        -- the player with the least money earned can't be hit (3+ players)
    -- the attacker must be this close to their own console (studs, from its
    -- middle); a bit more than the prompt reach so lag never refuses a fair use
    KEY_MACHINE_RANGE  = 16,

    -- ── Bots ──────────────────────────────────────────────────────────────
    -- Only these BotConfig difficulties attack. Hard bots only play against
    -- humans with 10+ wins, so new players are never targeted.
    BOT_ATTACK_DIFFICULTIES = { Hard = true },
    BOT_ATTACK_INTERVAL     = { 35, 60 },  -- {min, max} seconds between one bot's attacks
    BOT_BREAK_SHARE         = 0.35,        -- chance an attack is a Break (walk over) instead of a Freeze
    BOT_THAW_DELAY          = { 1.5, 3.5 },-- {min, max} seconds before a bot thaws its own machines
    BOT_BREAK_REACH         = 14,          -- a bot that could not get this close to the machine gives up
    BOT_BREAK_WALK_TIMEOUT  = 14,          -- seconds a bot walks toward a rival's plot before it gives up

    -- tag on frozen machine models and characters; clients draw ice on it
    FROZEN_TAG = "SabotageFrozen",

    -- ── Look ──────────────────────────────────────────────────────────────
    ICE_COLOR     = Color3.fromRGB(150, 220, 255),
    ICE_OUTLINE   = Color3.fromRGB(235, 250, 255),
    ICE_FILL      = 0.55,             -- Highlight fill transparency (0 solid, 1 none)
    FROST_RATE    = 14,               -- frost particles a second on a frozen machine
    SHARDS_MACHINE   = 9,         -- ice crystals around a frozen machine (client-only parts)
    SHARDS_CHARACTER = 5,
}

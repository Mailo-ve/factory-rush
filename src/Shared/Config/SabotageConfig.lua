-- SabotageConfig.lua
-- Owns: the PvP switch and every PvP number (Freeze now, Break later)
-- SabotageService applies the rules; KeyMachineController and FreezeController
-- show them. Design and reasons: docs/PVP_SPEC.md

local RunService = game:GetService("RunService")

return {
    -- Master switch. On in Studio for testing, off in the live game.
    -- Off also keeps the Key Machine working the old way (Insert Key).
    ENABLED = RunService:IsStudio(),

    -- ── Freeze ────────────────────────────────────────────────────────────
    FREEZE_SECONDS           = 8,     -- how long one machine type stays frozen
    FREEZE_COOLDOWN          = 40,    -- seconds before the same attacker can freeze again
    CHARACTER_FREEZE_SECONDS = 2.5,   -- the target's character is stuck this long
    THAW_HOLD_SECONDS        = 1.5,   -- the owner holds E this long on a frozen machine

    -- ── Rules for every PvP move ──────────────────────────────────────────
    MATCH_LOCK_SECONDS = 90,          -- nobody can be hit this early in a match
    SHIELD_SECONDS     = 45,          -- after being hit, nobody can hit you for this long
    PROTECT_LAST_PLACE = true,        -- the player with the least money earned can't be hit
    -- the attacker must be this close to their own Key Machine (studs, from its
    -- middle); a bit more than the prompt reach so lag never refuses a fair use
    KEY_MACHINE_RANGE  = 16,

    -- tag on frozen machine models and characters; clients draw ice on it
    FROZEN_TAG = "SabotageFrozen",

    -- ── Look ──────────────────────────────────────────────────────────────
    ICE_COLOR     = Color3.fromRGB(150, 220, 255),
    ICE_OUTLINE   = Color3.fromRGB(235, 250, 255),
    ICE_FILL      = 0.55,             -- Highlight fill transparency (0 solid, 1 none)
    FROST_RATE    = 14,               -- frost particles a second on a frozen machine
}

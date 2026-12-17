-- VictoryEffectConfig.lua
-- Owns: the victory effects players can buy and equip, and when they play
-- VictoryEffectService sells and picks them; VictoryEffectController draws them.
--
-- Bought one of two ways, the same as FloorConfig:
--   cost       = Scrap price (saved in victoryEffects.owned when bought)
--   gamePassId = a Roblox Game Pass (Roblox records who owns it).
--                0 = not created yet; the shop shows "coming soon".
-- The first effect is free: everyone starts with it and bots always use it.
-- color is the shop swatch and the effect's main color.

local RunService = game:GetService("RunService")

return {
    -- Master switch. On in Studio for testing, off in the live game.
    -- Change to true to release victory effects.
    ENABLED = RunService:IsStudio(),

    -- Seconds the effect has the screen before the results open. The end of
    -- the match gets this much longer, so nobody loses time on the results.
    SHOWCASE_SECONDS = 4,

    CURRENCY_ID = "Scrap",

    EFFECTS = {
        {
            id    = "Sparks",
            name  = "Sparks",
            hint  = "A shower of sparks. Everyone starts with it.",
            color = Color3.fromRGB(255, 190, 90),
        },
        {
            id    = "FactoryHorn",
            name  = "Factory Horn",
            hint  = "A deep horn and four columns of steam.",
            color = Color3.fromRGB(205, 210, 215),
            cost  = 800,
        },
        {
            id    = "LightningStorm",
            name  = "Lightning Storm",
            hint  = "Bolts strike the ground all around you.",
            color = Color3.fromRGB(150, 210, 255),
            cost  = 2000,
        },
        {
            id         = "Fireworks",
            name       = "Fireworks",
            hint       = "Colorful rockets over the field.",
            color      = Color3.fromRGB(255, 96, 150),
            gamePassId = 2127434427,
        },
        {
            id         = "CoreMeltdown",
            name       = "Core Meltdown",
            hint       = "A green beam to the sky and a shockwave.",
            color      = Color3.fromRGB(70, 230, 0),
            gamePassId = 2127494424,
        },
    },
}

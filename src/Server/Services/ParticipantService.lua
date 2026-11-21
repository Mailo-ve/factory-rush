-- ParticipantService.lua
-- Owns: the lookup from a UserId to a match participant (a real Player or a bot)
-- Exposes: registerBot, unregisterBot, getByUserId, isBot, isHuman, fireClient
-- Does not: create bots, decide anything about them, or touch match state
--
-- A bot is a plain table that looks enough like a Player for the match
-- services, which only ever read .UserId and .DisplayName:
--   { UserId = -1, DisplayName = "[BOT] Rivet", Name = "Rivet", IsBot = true, ... }
-- Bot UserIds are negative, so they can never collide with a real
-- Roblox account (real UserIds are always positive).
-- The only thing a bot cannot do is receive a RemoteEvent, so every
-- per-player FireClient in the match code goes through fireClient here.

local Players = game:GetService("Players")

local ParticipantService = {}

-- { [userId] = bot } for bots currently in a match
local bots = {}

function ParticipantService.registerBot(bot)
    bots[bot.UserId] = bot
end

function ParticipantService.unregisterBot(bot)
    bots[bot.UserId] = nil
end

-- Returns the Player or bot with this UserId, or nil
function ParticipantService.getByUserId(userId : number)
    return Players:GetPlayerByUserId(userId) or bots[userId]
end

-- typeof() returns "Instance" for Roblox objects and "table" for plain
-- Luau tables, so this cannot be fooled by a table that has an IsA field
function ParticipantService.isHuman(participant) : boolean
    return typeof(participant) == "Instance" and participant:IsA("Player")
end

function ParticipantService.isBot(participant) : boolean
    return type(participant) == "table" and participant.IsBot == true
end

-- FireClient that silently skips bots (they have no client to send to)
function ParticipantService.fireClient(remote : RemoteEvent, participant, payload)
    if ParticipantService.isHuman(participant) then
        remote:FireClient(participant, payload)
    end
end

return ParticipantService

-- VictoryEffectService.lua
-- Owns: which victory effect plays when a match is won, and where
-- Exposes: init, getShowcase
-- Saved data it uses: data.victoryEffects = { owned, equipped } (CosmeticStore)
-- Does not: draw anything. MatchManager sends the showcase with the ENDING
--           state and VictoryEffectController draws it on each client.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local VictoryEffectConfig = require(ReplicatedStorage.Shared.Config.VictoryEffectConfig)
local VictoryEffectEvent  = ReplicatedStorage.Shared.RemoteEvents.VictoryEffectEvent

local BotAvatarService   = require(ServerScriptService.Server.Services.BotAvatarService)
local CosmeticStore      = require(ServerScriptService.Server.Util.CosmeticStore)
local ParticipantService = require(ServerScriptService.Server.Services.ParticipantService)

local VictoryEffectService = {}

local store = CosmeticStore.new({
    items         = VictoryEffectConfig.EFFECTS,
    savedField    = "victoryEffects",
    remote        = VictoryEffectEvent,
    currencyId    = VictoryEffectConfig.CURRENCY_ID,
    analyticsName = "VictoryEffect",
})

local function getRootPart(participant) : BasePart?
    if ParticipantService.isHuman(participant) then
        local character = participant.Character
        return character and character:FindFirstChild("HumanoidRootPart")
    end
    return BotAvatarService.getRootPart(participant)
end

-- What to play for this winner: { effectId, winnerName, position, seconds }. nil when
-- there is nothing to show (time ran out, effects are off, or the winner has
-- no body right now), and then the results simply open right away.
-- Call before bots and plots are cleaned up.
function VictoryEffectService.getShowcase(winner)
    if not VictoryEffectConfig.ENABLED or not winner then return nil end
    local root = getRootPart(winner)
    if not root then return nil end

    local effect = VictoryEffectConfig.EFFECTS[1]
    if ParticipantService.isHuman(winner) then
        effect = store:getEquipped(winner)
    end
    return {
        effectId   = effect.id,
        winnerName = winner.DisplayName,
        position   = root.Position,
        seconds    = VictoryEffectConfig.SHOWCASE_SECONDS,
    }
end

function VictoryEffectService.init()
    if VictoryEffectConfig.ENABLED then
        store:init()
    end
end

return VictoryEffectService

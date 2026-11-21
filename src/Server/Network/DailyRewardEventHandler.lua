-- DailyRewardEventHandler.lua
-- Validates DailyRewardEvent requests from clients and routes them to
-- DailyRewardService. The client can only ASK; the service decides.
-- Actions: STATUS (what can I claim?), CLAIM (claim today's reward)

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local DailyRewardEvent   = ReplicatedStorage.Shared.RemoteEvents.DailyRewardEvent
local DailyRewardService = require(ServerScriptService.Server.Services.DailyRewardService)

local DailyRewardEventHandler = {}

local actionHandlers = {
    STATUS = function(player)
        DailyRewardService.sendStatus(player, false)
    end,
    CLAIM = function(player)
        local ok, reason = DailyRewardService.claim(player)
        if not ok then
            -- not an error worth a warn for "already claimed"; resend the
            -- status so the client's popup corrects itself
            DailyRewardService.sendStatus(player, false)
            if reason ~= "already claimed today" then
                warn("DailyRewardEventHandler.CLAIM: failed for " .. player.DisplayName .. ": " .. tostring(reason))
            end
        end
    end,
}

function DailyRewardEventHandler.init()
    DailyRewardEvent.OnServerEvent:Connect(function(player, payload)
        if type(payload) ~= "table" or type(payload.action) ~= "string" then
            return
        end
        local handler = actionHandlers[payload.action]
        if handler then
            handler(player)
        end
    end)
end

return DailyRewardEventHandler

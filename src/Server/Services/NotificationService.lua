-- NotificationService.lua
-- Owns: sending short on-screen notices to a single player
-- Exposes: notify
-- kind: "error" or "info" (styles live in UIService)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local NotifyEvent         = ReplicatedStorage.Shared.RemoteEvents.NotifyEvent
local ParticipantService  = require(game:GetService("ServerScriptService").Server.Services.ParticipantService)

local NotificationService = {}

function NotificationService.notify(player : Player, text : string, kind : string?, duration : number?)
    ParticipantService.fireClient(NotifyEvent, player, {
        text     = text,
        kind     = kind or "info",
        duration = duration,
    })
end

return NotificationService
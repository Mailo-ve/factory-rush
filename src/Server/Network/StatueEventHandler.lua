-- StatueEventHandler.lua
-- Validates StatueEvent requests from clients and routes them to
-- StatueService. The client only sends a statue id; the price, ownership
-- and balance are always read on the server.
-- Actions: REQUEST_STATE, BUY { statueId }, EQUIP { statueId | false }

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local StatueEvent         = ReplicatedStorage.Shared.RemoteEvents.StatueEvent
local StatueService       = require(ServerScriptService.Server.Services.StatueService)
local NotificationService = require(ServerScriptService.Server.Services.NotificationService)

local StatueEventHandler = {}

local function report(player : Player, ok : boolean, reason : string?, successText : string?)
    if ok then
        if successText then NotificationService.notify(player, successText, "info") end
    else
        NotificationService.notify(player, reason or "Something went wrong", "error")
    end
    -- always resend state so the shop corrects itself either way
    StatueService.sendState(player)
end

local actionHandlers = {
    REQUEST_STATE = function(player)
        StatueService.sendState(player)
    end,

    BUY = function(player, payload)
        if type(payload.statueId) ~= "string" then return end
        local ok, reason = StatueService.buy(player, payload.statueId)
        local def = StatueService.getDef(payload.statueId)
        report(player, ok, reason, def and ("Bought " .. def.name))
    end,

    EQUIP = function(player, payload)
        local id = payload.statueId
        if id ~= false and type(id) ~= "string" then return end
        local ok, reason = StatueService.equip(player, id)
        local def = id and StatueService.getDef(id)
        report(player, ok, reason, def and (def.name .. " will stand on your plot next match") or "Statue unequipped")
    end,
}

function StatueEventHandler.init()
    StatueEvent.OnServerEvent:Connect(function(player, payload)
        if type(payload) ~= "table" or type(payload.action) ~= "string" then
            return
        end
        local handler = actionHandlers[payload.action]
        if handler then
            handler(player, payload)
        end
    end)
end

return StatueEventHandler

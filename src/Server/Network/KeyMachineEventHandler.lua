-- KeyMachineEventHandler.lua
-- Validates KeyMachineEvent requests from the Key Machine window and routes
-- them to KeyMachineService. The client only names a key, or a target and a
-- machine type; every rule (keys owned, cooldown, shields, distance to the
-- machine) is checked on the server.
-- Actions: REQUEST_STATE, USE_KEY { itemName }, FREEZE { targetUserId, machineType },
--          OVERCLOCK { machineType }

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ItemConfig      = require(ReplicatedStorage.Shared.Config.ItemConfig)
local MachineConfig   = require(ReplicatedStorage.Shared.Config.MachineConfig)
local GameState       = require(ReplicatedStorage.Shared.State.GameState)
local KeyMachineEvent = ReplicatedStorage.Shared.RemoteEvents.KeyMachineEvent
local KeyMachineService = require(ServerScriptService.Server.Services.KeyMachineService)

local function getMatchManager()
    return require(ServerScriptService.Server.Managers.MatchManager)
end

local KeyMachineEventHandler = {}

-- A key or a freeze is never worth more than a few requests a second; this
-- drops spam before it reaches any rule
local MIN_GAP  = 0.25
local lastSeen = {}   -- [player] = os.clock() of their last request

local actionHandlers = {
    REQUEST_STATE = function(player)
        KeyMachineService.sendState(player)
    end,

    USE_KEY = function(player, payload)
        local item = type(payload.itemName) == "string" and ItemConfig[payload.itemName]
        if not item or item.usedAt ~= "KeyMachine" then return end
        KeyMachineService.useKeyFromWindow(player, payload.itemName)
    end,

    FREEZE = function(player, payload)
        if type(payload.targetUserId) ~= "number" then return end
        if type(payload.machineType) ~= "string" or not MachineConfig[payload.machineType] then return end
        KeyMachineService.freeze(player, payload.targetUserId, payload.machineType)
    end,

    OVERCLOCK = function(player, payload)
        if type(payload.machineType) ~= "string" or not MachineConfig[payload.machineType] then return end
        KeyMachineService.overclock(player, payload.machineType)
    end,
}

function KeyMachineEventHandler.init()
    KeyMachineEvent.OnServerEvent:Connect(function(player, payload)
        if type(payload) ~= "table" or type(payload.action) ~= "string" then return end
        local handler = actionHandlers[payload.action]
        if not handler then return end

        local now = os.clock()
        if lastSeen[player] and now - lastSeen[player] < MIN_GAP then return end
        lastSeen[player] = now

        local MatchManager = getMatchManager()
        if MatchManager.getCurrentState() ~= GameState.PLAYING
            or not MatchManager.isPlayerInMatch(player)
        then
            return
        end
        handler(player, payload)
    end)

    game:GetService("Players").PlayerRemoving:Connect(function(player)
        lastSeen[player] = nil
    end)
end

return KeyMachineEventHandler

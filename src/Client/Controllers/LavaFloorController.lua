-- LavaFloorController.lua
-- Owns: the lava look of the plot floors during Floor Is Lava
-- Exposes: init
-- Does not: decide who touches the floor or dies (EventManager does)
--
-- Only parts named "Platform" are deadly in this event, so exactly those
-- turn to lava. The change is made on this client only: it is a visual,
-- and every client gets the same START and END events, so everyone sees it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameState  = require(ReplicatedStorage.Shared.State.GameState)
local MatchEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("MatchEvent")

local LavaFloorController = {}

local PLATFORM_NAME = "Platform"
local LAVA_MATERIAL = Enum.Material.CrackedLava
local LAVA_COLOR    = Color3.fromRGB(255, 95, 25)

-- part -> { material, color } as it was before the event, to put back after
local original = {}

local function restore()
    for part, look in pairs(original) do
        if part.Parent then
            part.Material = look.material
            part.Color    = look.color
        end
    end
    table.clear(original)
end

local function toLava()
    restore()   -- never stack two events' saved looks
    local plots = workspace:FindFirstChild("Plots")
    if not plots then return end

    for _, part in ipairs(plots:GetDescendants()) do
        if part:IsA("BasePart") and part.Name == PLATFORM_NAME then
            original[part] = { material = part.Material, color = part.Color }
            part.Material = LAVA_MATERIAL
            part.Color    = LAVA_COLOR
        end
    end
end

function LavaFloorController.init()
    MatchEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" then return end

        if payload.action == "FLOOR_IS_LAVA_START" then
            toLava()
        elseif payload.action == "FLOOR_IS_LAVA_END" then
            restore()
        elseif payload.action == "STATE_CHANGED" and payload.newState ~= GameState.PLAYING then
            -- safety net: a match that ends mid-event never leaves lava behind
            restore()
        end
    end)
end

return LavaFloorController

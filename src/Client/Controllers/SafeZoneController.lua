-- SafeZoneController.lua
-- Owns: the blinking outline on workspace.SafeZone during Factory Evacuation
-- Exposes: init
-- Does not: decide who is inside the zone or who dies (the server does)
--
-- A Highlight draws an outline around its Adornee. DepthMode AlwaysOnTop
-- makes it visible through walls and machines, so players can find the
-- zone from anywhere on the field.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MatchEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("MatchEvent")

local SafeZoneController = {}

-- Blinks between a dark red and nearly invisible, so the zone pulses
-- red instead of flipping colors
local RED = Color3.fromRGB(170, 20, 20)
local FILL_ON, FILL_OFF       = 0.6, 1
local OUTLINE_ON, OUTLINE_OFF = 0, 0.85

local highlight   = nil
local blinkThread = nil

local function stopBlinking()
    if blinkThread then
        task.cancel(blinkThread)
        blinkThread = nil
    end
    if highlight then
        highlight:Destroy()
        highlight = nil
    end
end

local function startBlinking(interval : number)
    stopBlinking()

    -- FindFirstChild, not WaitForChild: if the zone has not streamed in,
    -- skip the outline instead of yielding forever
    local safeZone = workspace:FindFirstChild("SafeZone")
    if not safeZone then return end

    highlight = Instance.new("Highlight")
    highlight.Name                = "SafeZoneOutline"
    highlight.Adornee             = safeZone
    highlight.DepthMode           = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.OutlineColor        = RED
    highlight.FillColor           = RED
    highlight.Parent              = safeZone

    blinkThread = task.spawn(function()
        local on = true
        while true do
            highlight.FillTransparency    = on and FILL_ON or FILL_OFF
            highlight.OutlineTransparency = on and OUTLINE_ON or OUTLINE_OFF
            on = not on
            task.wait(interval)
        end
    end)
end

function SafeZoneController.init()
    MatchEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" then return end

        if payload.action == "EVACUATION_START" then
            startBlinking(payload.blinkInterval)
        elseif payload.action == "EVACUATION_END" then
            stopBlinking()
        end
    end)
end

return SafeZoneController

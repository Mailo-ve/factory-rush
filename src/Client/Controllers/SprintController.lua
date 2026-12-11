-- SprintController.lua
-- Owns: the local character's walk speed (sprint key, and the ring road boost)
-- Movement runs on the client: Roblox gives each player physics ownership of
-- their own character, so WalkSpeed set here is what actually moves them.
-- It grants nothing of value, so it does not need the server.

local ContextActionService = game:GetService("ContextActionService")
local Players               = game:GetService("Players")
local ReplicatedStorage     = game:GetService("ReplicatedStorage")

local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)

local SprintController = {}

local player    = Players.LocalPlayer
local sprinting = false
local onRoad    = false

local function getHumanoid()
    local character = player.Character
    return character and character:FindFirstChildOfClass("Humanoid")
end

-- One place decides the speed, so sprint and the road boost stack instead of
-- overwriting each other
local function applySpeed()
    local humanoid = getHumanoid()
    if not humanoid then return end
    local base = if sprinting then WorldConfig.SPRINT_SPEED else WorldConfig.WALK_SPEED
    humanoid.WalkSpeed = base * (if onRoad then WorldConfig.ROAD_SPEED_MULTIPLIER else 1)
end

local function isOnRoad(position : Vector3) : boolean
    if position.Y > WorldConfig.ROAD_MAX_HEIGHT then return false end
    for _, road in ipairs(WorldConfig.ROADS) do
        if position.X >= road.min.X and position.X <= road.max.X
            and position.Z >= road.min.Y and position.Z <= road.max.Y
        then
            return true
        end
    end
    return false
end

local function handleSprint(actionName, inputState)
    if inputState == Enum.UserInputState.Begin then
        sprinting = true
        applySpeed()
    elseif inputState == Enum.UserInputState.End then
        sprinting = false
        applySpeed()
    end
    return Enum.ContextActionResult.Pass
end

-- A few checks a second is plenty for a walking-speed change, and far
-- cheaper than testing every frame
local function watchRoad()
    while true do
        task.wait(WorldConfig.ROAD_CHECK_INTERVAL)
        local character = player.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        local nowOnRoad = root ~= nil and isOnRoad(root.Position)
        if nowOnRoad ~= onRoad then
            onRoad = nowOnRoad
            applySpeed()
        end
    end
end

function SprintController.init()
    ContextActionService:BindAction(
        "Sprint",
        handleSprint,
        true,  -- createTouchButton
        Enum.KeyCode.LeftShift,
        Enum.KeyCode.LeftControl
    )
    ContextActionService:SetTitle("Sprint", "Sprint")

    -- a new character starts at the default speed; re-apply ours
    player.CharacterAdded:Connect(function(character)
        onRoad = false
        character:WaitForChild("Humanoid")
        applySpeed()
    end)
    task.spawn(watchRoad)
end

return SprintController

-- BotAvatarService.lua
-- Owns: the visible NPC body of each bot (spawning, walking, respawning)
-- Exposes: spawnAvatar, walkTo, removeAvatar, removeAll
-- Does not: decide what a bot does, touch money, machines or pads
-- A bot works without a body; if the rig fails to load, actions still
-- happen after a short delay. The body is purely so the field looks alive.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.Config.BotConfig)

local BotAvatarService = {}

-- { [userId] = { model : Model?, humanoid : Humanoid?, plotModel : Model, color : Color3 } }
local avatars = {}

local function getBotsFolder() : Folder
    local folder = workspace:FindFirstChild("Bots")
    if not folder then
        folder = Instance.new("Folder")
        folder.Name = "Bots"
        folder.Parent = workspace
    end
    return folder
end

local function getSpawnCFrame(plotModel : Model) : CFrame
    local spawnPart = plotModel:FindFirstChild("PlayerSpawn")
    if spawnPart then
        return spawnPart.CFrame + Vector3.new(0, 3, 0)
    end
    return plotModel:GetPivot() + Vector3.new(0, 5, 0)
end

-- Builds the rig and places it on the bot's plot. Yields while Roblox loads
-- the default body parts, so callers run it inside task.spawn.
local function buildRig(bot, entry)
    local description = Instance.new("HumanoidDescription")
    description.HeadColor     = entry.color
    description.TorsoColor    = entry.color
    description.LeftArmColor  = entry.color
    description.RightArmColor = entry.color
    description.LeftLegColor  = entry.color
    description.RightLegColor = entry.color

    -- CreateHumanoidModelFromDescription is the server-side way to build a
    -- full R15 character without a real player. It can fail (asset load),
    -- so it is wrapped in pcall and the bot simply plays without a body.
    local ok, model = pcall(function()
        return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
    end)
    if not ok or not model then
        warn("BotAvatarService: could not build a rig for " .. bot.DisplayName .. ": " .. tostring(model))
        return
    end
    if avatars[bot.UserId] ~= entry then
        model:Destroy() -- the bot was removed while the rig was loading
        return
    end

    model.Name = bot.DisplayName
    local humanoid = model:FindFirstChildOfClass("Humanoid")
    humanoid.DisplayName         = bot.DisplayName
    humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer

    model:PivotTo(getSpawnCFrame(entry.plotModel))
    model.Parent = getBotsFolder()

    -- Keep physics on the server. Otherwise Roblox may hand an unanchored
    -- NPC to a nearby player's client, which makes it jitter for others.
    local root = model:FindFirstChild("HumanoidRootPart")
    if root then
        root:SetNetworkOwner(nil)
    end

    entry.model    = model
    entry.humanoid = humanoid

    humanoid.Died:Connect(function()
        task.delay(BotConfig.RESPAWN_DELAY, function()
            if avatars[bot.UserId] ~= entry then return end
            if entry.model then entry.model:Destroy() end
            entry.model, entry.humanoid = nil, nil
            buildRig(bot, entry)
        end)
    end)
end

function BotAvatarService.spawnAvatar(bot, plotModel : Model, color : Color3)
    local entry = { model = nil, humanoid = nil, plotModel = plotModel, color = color }
    avatars[bot.UserId] = entry
    task.spawn(buildRig, bot, entry)
end

-- Walks the bot to stand next to a pad, then calls onArrive exactly once,
-- whether it got there, got stuck (timeout), or has no body at all.
function BotAvatarService.walkTo(bot, pad : BasePart, onArrive : () -> ())
    local entry    = avatars[bot.UserId]
    local humanoid = entry and entry.humanoid
    local root     = entry and entry.model and entry.model:FindFirstChild("HumanoidRootPart")

    if not (humanoid and root and humanoid.Health > 0) then
        task.delay(BotConfig.NO_AVATAR_ACTION_DELAY, onArrive)
        return
    end

    -- stop short of the pad on the side the bot is coming from, so it does
    -- not try to walk into the machine standing on it
    local offset = root.Position - pad.Position
    offset = Vector3.new(offset.X, 0, offset.Z)
    local dir = (offset.Magnitude > 0.1) and offset.Unit or Vector3.new(0, 0, 1)
    local target = pad.Position + dir * BotConfig.STAND_OFF_DISTANCE

    local finished = false
    local connection
    local function finish()
        if finished then return end
        finished = true
        if connection then connection:Disconnect() end
        onArrive()
    end

    connection = humanoid.MoveToFinished:Connect(finish)
    humanoid:MoveTo(target)
    task.delay(BotConfig.WALK_TIMEOUT, finish)
end

function BotAvatarService.removeAvatar(bot)
    local entry = avatars[bot.UserId]
    avatars[bot.UserId] = nil
    if entry and entry.model then
        entry.model:Destroy()
    end
end

function BotAvatarService.removeAll()
    for _, entry in pairs(avatars) do
        if entry.model then entry.model:Destroy() end
    end
    avatars = {}
end

return BotAvatarService

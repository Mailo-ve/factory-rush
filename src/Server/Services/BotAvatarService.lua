-- BotAvatarService.lua
-- Owns: the visible NPC body of each bot (spawning, walking, animation, respawning)
-- Exposes: spawnAvatar, walkTo, walkToPosition, getRootPart, kill,
--          removeAvatar, removeAll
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

-- Plays idle / walk / jump / fall on the rig. Animations played on the
-- server through the Humanoid's Animator replicate to every client, so
-- everyone sees the bot walk. Connections die with the model.
local function setupAnimations(humanoid : Humanoid)
    local animator = humanoid:FindFirstChildOfClass("Animator")
    if not animator then
        animator = Instance.new("Animator")
        animator.Parent = humanoid
    end

    local config = BotConfig.ANIMATIONS
    local tracks = {}
    for _, name in ipairs({ "idle", "walk", "jump", "fall" }) do
        local animation = Instance.new("Animation")
        animation.AnimationId = config[name]
        -- LoadAnimation can fail if the asset does not load; the bot then
        -- just slides for that one animation instead of erroring
        local ok, track = pcall(function()
            return animator:LoadAnimation(animation)
        end)
        if ok and track then
            track.Looped = (name == "idle" or name == "walk")
            tracks[name] = track
        end
    end

    local current = nil
    local function play(name : string, speed : number?)
        local track = tracks[name]
        if not track then return end
        if current ~= track then
            if current then current:Stop(0.2) end
            track:Play(0.2)
            current = track
        end
        if speed then track:AdjustSpeed(speed) end
    end

    -- Running fires with the current ground speed whenever it changes
    humanoid.Running:Connect(function(speed : number)
        if speed > 0.5 then
            play("walk", speed / config.walkSpeed)
        else
            play("idle")
        end
    end)
    humanoid.StateChanged:Connect(function(_, newState)
        if newState == Enum.HumanoidStateType.Jumping then
            play("jump")
        elseif newState == Enum.HumanoidStateType.Freefall then
            play("fall")
        end
    end)

    play("idle")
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
    humanoid.WalkSpeed           = BotConfig.MOVE_SPEED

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
    setupAnimations(humanoid)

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

local function getLiveRoot(entry) : BasePart?
    local humanoid = entry and entry.humanoid
    local root     = entry and entry.model and entry.model:FindFirstChild("HumanoidRootPart")
    if humanoid and root and humanoid.Health > 0 then
        return root
    end
    return nil
end

-- Walks the body to a point and calls onArrive exactly once: on arrival,
-- on timeout, when a newer walk replaces this one, or (after a short delay)
-- when there is no body. Humanoid:MoveTo gives up by itself after about
-- 8 seconds, so an unfinished walk is re-issued until the timeout.
-- jump = true makes the bot hop when it gets close, to climb onto a
-- machine. It uses the normal Humanoid jump, the same one players have.
local function walkToPoint(bot, target : Vector3, timeout : number, onArrive : () -> (), jump : boolean?)
    local entry = avatars[bot.UserId]
    if not getLiveRoot(entry) then
        task.delay(BotConfig.NO_AVATAR_ACTION_DELAY, onArrive)
        return
    end

    -- a new walk always wins; the old one still reports back so the
    -- caller that started it is never left waiting
    if entry.cancelWalk then entry.cancelWalk() end

    local humanoid = entry.humanoid
    local deadline = os.clock() + timeout
    local finished = false
    local connection

    local function finish()
        if finished then return end
        finished = true
        if connection then connection:Disconnect() end
        if entry.cancelWalk == finish then entry.cancelWalk = nil end
        onArrive()
    end
    entry.cancelWalk = finish

    connection = humanoid.MoveToFinished:Connect(function(reached : boolean)
        if reached or os.clock() >= deadline then
            finish()
        else
            humanoid:MoveTo(target)
        end
    end)
    humanoid:MoveTo(target)
    task.delay(timeout, finish)

    if jump then
        task.spawn(function()
            while not finished do
                local root = getLiveRoot(entry)
                if not root then break end
                local flat = Vector3.new(target.X - root.Position.X, 0, target.Z - root.Position.Z)
                if flat.Magnitude <= BotConfig.COVER_JUMP_RANGE and root.Position.Y < target.Y + 3 then
                    humanoid.Jump = true
                end
                task.wait(BotConfig.COVER_JUMP_INTERVAL)
            end
        end)
    end
end

-- Ends a walk early when the bot stops making progress. Bots walk in a
-- straight line, so they often bump into a machine on the way; without this
-- they push against it until WALK_TIMEOUT, which cost them half the match.
local function finishWhenStuck(bot)
    local entry = avatars[bot.UserId]
    local walk  = entry and entry.cancelWalk   -- identifies this walk; a newer one replaces it
    local root  = getLiveRoot(entry)
    if not walk or not root then return end

    task.spawn(function()
        local lastPosition = root.Position
        while true do
            task.wait(BotConfig.STUCK_CHECK_INTERVAL)
            if entry.cancelWalk ~= walk then return end
            if (root.Position - lastPosition).Magnitude < BotConfig.STUCK_DISTANCE then
                walk()
                return
            end
            lastPosition = root.Position
        end
    end)
end

-- Walks the bot to stand next to a pad, then calls onArrive exactly once,
-- whether it got there, got stuck (timeout), or has no body at all.
function BotAvatarService.walkTo(bot, pad : BasePart, onArrive : () -> ())
    local root = getLiveRoot(avatars[bot.UserId])
    if not root then
        task.delay(BotConfig.NO_AVATAR_ACTION_DELAY, onArrive)
        return
    end

    -- stop short of the pad on the side the bot is coming from, so it does
    -- not try to walk into the machine standing on it
    local offset = root.Position - pad.Position
    offset = Vector3.new(offset.X, 0, offset.Z)
    local dir = (offset.Magnitude > 0.1) and offset.Unit or Vector3.new(0, 0, 1)
    local target = pad.Position + dir * BotConfig.STAND_OFF_DISTANCE

    walkToPoint(bot, target, BotConfig.WALK_TIMEOUT, onArrive)
    finishWhenStuck(bot)
end

-- Walks to any point in the world (safe zone, Floor Is Lava cover).
-- jump: hop when close, to get on top of a machine.
function BotAvatarService.walkToPosition(bot, target : Vector3, timeout : number, onArrive : () -> (), jump : boolean?)
    walkToPoint(bot, target, timeout, onArrive, jump)
end

-- The body's HumanoidRootPart while it is alive, or nil
function BotAvatarService.getRootPart(bot) : BasePart?
    return getLiveRoot(avatars[bot.UserId])
end

-- Kills the body; the Died handler respawns it on the bot's plot
function BotAvatarService.kill(bot)
    local entry = avatars[bot.UserId]
    if getLiveRoot(entry) then
        entry.humanoid.Health = 0
    end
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

-- QueueManager.lua
-- Owns: the pre-match queue roster (players waiting to be matched)
-- Exposes: init, joinQueue, leaveQueue, getQueueSnapshot, removePlayers, isPlayerQueued
-- Coordinates: MatchManager — requests a match, never touches GameState itself
-- Does not: spawn plots, touch GameState, calculate economy

local Players             = game:GetService("Players")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local MatchConfig = require(ReplicatedStorage.Shared.Config.MatchConfig)
local PlotConfig   = require(ReplicatedStorage.Shared.Config.PlotConfig)
local BotConfig    = require(ReplicatedStorage.Shared.Config.BotConfig)
local QueueEvent   = ReplicatedStorage.Shared.RemoteEvents.QueueEvent

local MatchManager -- assigned lazily in init() to avoid a circular require
local PlayerMilestones = require(ServerScriptService.Server.Services.PlayerMilestones)

local QueueManager = {}

-- ─────────────────────────────────────────
-- PRIVATE STATE
-- ─────────────────────────────────────────

local queuedPlayers = {}   -- { [userId] = player }
local queuePrompt    = nil  -- the physical prompt in the Lobby
local fillToken      = 0    -- bumped on every new bot-fill wait; older waits see a mismatch and do nothing

-- ─────────────────────────────────────────
-- PRIVATE HELPERS
-- ─────────────────────────────────────────

local function getQueueCount() : number
    local count = 0
    for _ in pairs(queuedPlayers) do
        count = count + 1
    end
    return count
end

local function getQueueSnapshot() : {Player}
    local snapshot = {}
    for _, player in pairs(queuedPlayers) do
        table.insert(snapshot, player)
    end
    return snapshot
end

-- Updates the world-visible prompt text and every queued player's HUD
local function broadcastQueueStatus()
    local count = getQueueCount()

    if queuePrompt then
        queuePrompt.ObjectText = "Waiting for players — "
            .. count .. "/" .. MatchConfig.MAX_PLAYERS
    end

    for _, player in pairs(queuedPlayers) do
        QueueEvent:FireClient(player, {
            action = "QUEUE_UPDATE",
            count  = count,
            needed = MatchConfig.MIN_PLAYERS,
            max    = MatchConfig.MAX_PLAYERS,
        })
    end
end

-- Too few humans queued: wait BotConfig.FILL_WAIT seconds, then start the
-- countdown anyway. MatchManager tops the match up with bots when it starts.
-- task.delay cannot be cancelled cleanly once it is waiting, so instead each
-- wait remembers the token it was started with and gives up if a newer wait
-- has replaced it.
local function scheduleBotFill()
    if not BotConfig.ENABLED then return end
    fillToken += 1
    local token = fillToken
    task.delay(BotConfig.FILL_WAIT, function()
        if token ~= fillToken then return end
        if getQueueCount() >= 1 then
            MatchManager.beginCountdown() -- no-op unless the state is WAITING
        end
    end)
end

-- Starts a countdown now if enough humans are queued, otherwise waits for bots
local function tryStartMatch()
    local count = getQueueCount()
    if count >= MatchConfig.MIN_PLAYERS then
        MatchManager.beginCountdown()
    elseif count >= 1 then
        scheduleBotFill()
    end
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Called by MatchManager whenever the game returns to WAITING, so players
-- who queued while a match was running are not left waiting forever
function QueueManager.onWaiting()
    tryStartMatch()
end

function QueueManager.isPlayerQueued(player : Player) : boolean
    return queuedPlayers[player.UserId] ~= nil
end

function QueueManager.getQueueSnapshot() : {Player}
    return getQueueSnapshot()
end

-- Adds a player to the queue. Rejects: already queued, already in a
-- match, or queue full — matches the doc's "no duplicate entries" rule
function QueueManager.joinQueue(player : Player)
    if queuedPlayers[player.UserId] then return end

    if MatchManager.isPlayerInMatch(player) then
        warn("QueueManager.joinQueue: " .. player.DisplayName .. " is already in a match")
        return
    end

    if getQueueCount() >= MatchConfig.MAX_PLAYERS then
        warn("QueueManager.joinQueue: queue is full")
        return
    end

    queuedPlayers[player.UserId] = player
    PlayerMilestones.fire("queued", player)

    broadcastQueueStatus()

    if MatchManager.isCountingDown() then
        MatchManager.notifyLateJoiner(player)
    else
        QueueEvent:FireClient(player, { action = "QUEUE_JOINED" })
    end

    tryStartMatch()
end

-- Voluntary leave (pressed the prompt again) or disconnect
function QueueManager.leaveQueue(player : Player)
    if not queuedPlayers[player.UserId] then return end

    queuedPlayers[player.UserId] = nil
    QueueEvent:FireClient(player, { action = "QUEUE_LEFT" })
    PlayerMilestones.fire("leftQueue", player)
    broadcastQueueStatus()
end

-- Called by MatchManager once it actually starts a match with these
-- players. Silent — no QUEUE_LEFT, since STATE_CHANGED already
-- drives their UI into the countdown screen instead.
function QueueManager.removePlayers(players : {Player})
    for _, player in ipairs(players) do
        queuedPlayers[player.UserId] = nil
    end
    broadcastQueueStatus()
end

function QueueManager.init()
    MatchManager = require(ServerScriptService.Server.Managers.MatchManager)

    local lobby = workspace:FindFirstChild("Lobby")
    if not lobby then
        warn("QueueManager.init: no Lobby found in workspace")
        return
    end

    local queueArea = lobby:FindFirstChild("QueueArea")
    if not queueArea then
        warn("QueueManager.init: no QueueArea found inside Lobby")
        return
    end

    queuePrompt = Instance.new("ProximityPrompt")
    queuePrompt.ActionText            = "Join Queue"
    queuePrompt.ObjectText            = "Waiting for players — 0/" .. MatchConfig.MAX_PLAYERS
    queuePrompt.KeyboardKeyCode       = Enum.KeyCode.E
    queuePrompt.MaxActivationDistance = PlotConfig.PROMPT_DISTANCE
    queuePrompt.HoldDuration          = PlotConfig.PROMPT_HOLD_DURATION
    queuePrompt.Parent                = queueArea

    -- The prompt is the only way in or out: E on keyboard, a tap on
    -- mobile, the face button on gamepad (ProximityPrompt handles all
    -- three). It toggles: joining when out, leaving when queued. Each
    -- client relabels it locally (UIService), so the server stays the
    -- only one deciding.
    queuePrompt.Triggered:Connect(function(player : Player)
        if QueueManager.isPlayerQueued(player) then
            QueueManager.leaveQueue(player)
        else
            QueueManager.joinQueue(player)
        end
    end)

    Players.PlayerRemoving:Connect(function(player : Player)
        QueueManager.leaveQueue(player)
    end)
end

return QueueManager
-- SoundController.lua
-- Owns: this player's music (lobby, match or final-stretch playlist), the
--       ambience (wind loops and the 3D loops in the world: Tesla coil,
--       fires), and the 2D sound effects that answer what the server tells
--       this player (countdown, match start, events, win, level up, refusals)
-- Exposes: init, applySettings (SettingsController calls it)
-- Does not: decide anything, or own the settings UI. 3D machine and statue
--           sounds are played by the server.
--
-- SoundGroups (made by the server, see SoundPlayer): Music, SFX and
-- Ambience. Muting one is a single local volume change on the group.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService      = game:GetService("SoundService")
local TweenService      = game:GetService("TweenService")

local SoundConfig = require(ReplicatedStorage.Shared.Config.SoundConfig)
local MatchConfig = require(ReplicatedStorage.Shared.Config.MatchConfig)
local GameState   = require(ReplicatedStorage.Shared.State.GameState)
local SoundPlayer = require(ReplicatedStorage.Shared.Util.SoundPlayer)

local remotes          = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents")
local MatchEvent       = remotes:WaitForChild("MatchEvent")
local ProgressionEvent = remotes:WaitForChild("ProgressionEvent")
local DailyRewardEvent = remotes:WaitForChild("DailyRewardEvent")
local LeaderboardEvent = remotes:WaitForChild("LeaderboardEvent")
local NotifyEvent      = remotes:WaitForChild("NotifyEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local SoundController = {}

local groups = {}   -- name -> SoundGroup
local currentTrack : Sound? = nil
local trackStartedAt = 0   -- os.clock() when currentTrack began, for the watchdog
local currentPlaylist : string? = nil
local trackIndex = 0
local inMatch = false
local finalStretch = false
local countdownThread : thread? = nil

-- ─────────────────────────────────────────
-- SETTINGS
-- ─────────────────────────────────────────

-- settings = { musicMuted, sfxMuted, ambienceMuted }
function SoundController.applySettings(settings)
    local muted = {
        Music    = settings.musicMuted == true,
        SFX      = settings.sfxMuted == true,
        Ambience = settings.ambienceMuted == true,
    }
    for name, group in pairs(groups) do
        group.Volume = muted[name] and 0 or SoundConfig.GROUP_VOLUMES[name]
    end
end

-- ─────────────────────────────────────────
-- AMBIENCE
-- ─────────────────────────────────────────

local function startAmbience()
    for i, def in ipairs(SoundConfig.AMBIENT) do
        if def.id ~= 0 then
            local sound = Instance.new("Sound")
            sound.Name = "Ambience" .. i
            sound.SoundId = "rbxassetid://" .. def.id
            sound.Volume = def.volume
            sound.Looped = true
            sound.SoundGroup = groups.Ambience
            sound.Parent = SoundService
            sound:Play()
        end
    end
end

-- A looping 3D sound on a part, made on this client only
local function worldLoop(part : BasePart, def)
    if def.id == 0 then return end
    local sound = Instance.new("Sound")
    sound.Name = "WorldLoop"
    sound.SoundId = "rbxassetid://" .. def.id
    sound.Volume = def.volume
    sound.Looped = true
    sound.RollOffMode = Enum.RollOffMode.InverseTapered
    sound.RollOffMaxDistance = def.distance
    sound.SoundGroup = groups.Ambience
    sound.Parent = part
    -- start each loop at a random point so identical fires do not pulse together
    sound.TimePosition = math.random() * 5
    sound:Play()
end

-- The scenery folder an instance sits in, or nil (plots, characters...)
local function sceneryFolder(instance : Instance) : string?
    local top = instance
    while top.Parent and top.Parent ~= workspace do
        top = top.Parent
    end
    return if table.find(SoundConfig.FIRE_LOOP_FOLDERS, top.Name) then top.Name else nil
end

local fireLoops = 0
local function addFireLoop(fire : Fire)
    if fireLoops >= SoundConfig.FIRE_LOOP_MAX or not fire.Enabled then return end
    local part = fire.Parent
    if not (part and part:IsA("BasePart")) or part:FindFirstChild("WorldLoop") then return end
    -- museum exhibits are machines; their damage fires are only for matches
    if not sceneryFolder(part) or part:FindFirstAncestor("Exhibits") then return end
    fireLoops += 1
    -- a part that streams out takes its sound with it; give the slot back
    part.AncestryChanged:Connect(function(_, parent)
        if parent == nil then fireLoops -= 1 end
    end)
    worldLoop(part, SoundConfig.WORLD_LOOPS.fire)
end

local function isTeslaTower(instance : Instance) : boolean
    return instance:IsA("BasePart") and instance.Name == "Tower"
        and instance.Parent ~= nil and instance.Parent.Name == "TeslaCoil"
end

local function considerForLoop(d : Instance)
    if d:IsA("Fire") then
        addFireLoop(d)
    elseif isTeslaTower(d) and not d:FindFirstChild("WorldLoop") then
        worldLoop(d, SoundConfig.WORLD_LOOPS.tesla)
    end
end

-- Parts can arrive after this runs (replication, streaming), so loops are
-- attached both to what is here now and to whatever loads in later
local function startWorldLoops()
    for _, d in ipairs(workspace:GetDescendants()) do
        considerForLoop(d)
    end
    workspace.DescendantAdded:Connect(considerForLoop)
end

-- ─────────────────────────────────────────
-- MUSIC
-- ─────────────────────────────────────────

local function fadeOutAndDestroy(sound : Sound)
    local tween = TweenService:Create(sound, TweenInfo.new(SoundConfig.MUSIC_FADE_SECONDS), { Volume = 0 })
    tween.Completed:Connect(function()
        sound:Destroy()
    end)
    tween:Play()
end

local playNextTrack   -- defined below; a track ending calls it

local function startTrack(id : number)
    local sound = Instance.new("Sound")
    sound.Name = "Music"
    sound.SoundId = "rbxassetid://" .. id
    sound.Volume = 0
    sound.SoundGroup = groups.Music
    sound.Parent = SoundService

    -- the next track starts when this one ends, so a playlist keeps going
    sound.Ended:Connect(function()
        if currentTrack == sound then
            playNextTrack()
        end
    end)

    sound:Play()
    TweenService:Create(sound, TweenInfo.new(SoundConfig.MUSIC_FADE_SECONDS), { Volume = 1 }):Play()
    currentTrack = sound
    trackStartedAt = os.clock()
end

function playNextTrack()
    local playlist = currentPlaylist and SoundConfig.MUSIC[currentPlaylist]
    if not playlist or #playlist == 0 then return end
    if currentTrack then
        fadeOutAndDestroy(currentTrack)
        currentTrack = nil
    end
    trackIndex = trackIndex % #playlist + 1
    startTrack(playlist[trackIndex])
end

-- Switches playlists. Starting at a random track keeps repeat visits from
-- always opening with the same song.
local function setPlaylist(name : string)
    if currentPlaylist == name then return end
    currentPlaylist = name
    local playlist = SoundConfig.MUSIC[name]
    trackIndex = math.random(1, #playlist) - 1
    playNextTrack()
end

-- Backup for Ended: it does not always fire (a track that never loads never
-- "ends", and a dropped event would leave the playlist silent for the rest
-- of the match). Every few seconds, if the current track has stopped or has
-- not started within MUSIC_LOAD_TIMEOUT, move on to the next one.
local function startMusicWatchdog()
    task.spawn(function()
        while true do
            task.wait(SoundConfig.MUSIC_WATCHDOG_SECONDS)
            local track = currentTrack
            if currentPlaylist and track then
                local age = os.clock() - trackStartedAt
                local finished = track.IsLoaded and not track.IsPlaying
                local stuck = not track.IsLoaded and age > SoundConfig.MUSIC_LOAD_TIMEOUT
                if (finished or stuck) and age > SoundConfig.MUSIC_FADE_SECONDS then
                    playNextTrack()
                end
            end
        end
    end)
end

local function stopMusic()
    if currentTrack then
        fadeOutAndDestroy(currentTrack)
        currentTrack = nil
    end
    currentPlaylist = nil
end

-- The leaderboard arrives sorted or not; only the top balance matters
local function onLeaderboard(payload)
    if not inMatch or finalStretch or type(payload.players) ~= "table" then return end
    local top = 0
    for _, entry in ipairs(payload.players) do
        if type(entry) == "table" and type(entry.earned) == "number" and entry.earned > top then
            top = entry.earned
        end
    end
    if top >= MatchConfig.WIN_CONDITION * SoundConfig.FINAL_STRETCH then
        finalStretch = true
        setPlaylist("final")
    end
end

-- ─────────────────────────────────────────
-- REACTING TO THE SERVER
-- ─────────────────────────────────────────

local function stopCountdown()
    -- never cancel the running thread itself (task.cancel would error)
    if countdownThread and coroutine.running() ~= countdownThread then
        task.cancel(countdownThread)
    end
    countdownThread = nil
end

-- One beep a second for the last COUNTDOWN_BEEPS seconds; the match start
-- klaxon is the final "go"
local function startCountdown(secondsLeft : number?)
    stopCountdown()
    countdownThread = task.spawn(function()
        local total = if type(secondsLeft) == "number" then secondsLeft else MatchConfig.COUNTDOWN_DURATION
        task.wait(math.max(total - SoundConfig.COUNTDOWN_BEEPS, 0))
        for _ = 1, SoundConfig.COUNTDOWN_BEEPS do
            SoundPlayer.play("countdownTick")
            task.wait(1)
        end
        countdownThread = nil
    end)
end

local function onMatchEvent(payload)
    if type(payload) ~= "table" then return end

    if payload.action == "STATE_CHANGED" then
        if payload.newState == GameState.COUNTDOWN then
            startCountdown(payload.secondsLeft)
            return
        end
        stopCountdown()
        if payload.newState == GameState.PLAYING then
            inMatch = true
            finalStretch = false
            SoundPlayer.play("matchStart")
            setPlaylist("match")
        elseif payload.newState == GameState.WAITING then
            inMatch = false
            finalStretch = false
            setPlaylist("lobby")
        elseif payload.newState == GameState.ENDING then
            -- quiet down so the win or lose sting is heard
            stopMusic()
        end

    elseif payload.action == "GAME_WON" then
        SoundPlayer.play(payload.winnerName == player.DisplayName and "win" or "lose")

    elseif payload.action == "EVENT_ANNOUNCE" and inMatch then
        SoundPlayer.play("eventSiren")

    elseif payload.action == "EVENT_STARTED" and inMatch then
        local name = SoundConfig.EVENT_SOUNDS[payload.eventId]
        if name then SoundPlayer.play(name) end

    elseif payload.action == "BLACKOUT_END" and inMatch then
        SoundPlayer.play("powerRestored")
    end
end

-- Every button in the game clicks, including ones built later
local function hookButton(instance : Instance)
    if instance:IsA("GuiButton") then
        instance.Activated:Connect(function()
            SoundPlayer.play("click")
        end)
    end
end

function SoundController.init()
    for name in pairs(SoundConfig.GROUP_VOLUMES) do
        groups[name] = SoundPlayer.getGroup(name)
    end

    startAmbience()
    startWorldLoops()
    setPlaylist("lobby")
    startMusicWatchdog()

    MatchEvent.OnClientEvent:Connect(onMatchEvent)

    LeaderboardEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.action == "UPDATED" then
            onLeaderboard(payload)
        end
    end)

    -- any refusal the server reports gets the buzz
    NotifyEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.kind == "error" then
            SoundPlayer.play("denied")
        end
    end)

    ProgressionEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.action == "XP_GAINED"
            and type(payload.levelUps) == "table" and #payload.levelUps > 0 then
            SoundPlayer.play("levelUp")
        end
    end)

    DailyRewardEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.action == "CLAIMED" then
            SoundPlayer.play("reward")
        end
    end)

    for _, descendant in ipairs(playerGui:GetDescendants()) do
        hookButton(descendant)
    end
    playerGui.DescendantAdded:Connect(hookButton)
end

return SoundController

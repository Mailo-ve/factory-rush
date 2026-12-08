-- SoundController.lua
-- Owns: this player's music (lobby or match playlist), the ambience loop,
--       the music toggle button, and the 2D sound effects that answer
--       what the server tells this player (match start, events, win, level up)
-- Does not: decide anything. It only reacts to events the client already
--           receives. 3D machine sounds are played by the server.
--
-- SoundGroups: every music track plays through the "Music" group and every
-- 2D effect through "SFX", so muting music is one volume change on the
-- group instead of tracking each Sound.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService      = game:GetService("SoundService")
local TweenService      = game:GetService("TweenService")

local SoundConfig = require(ReplicatedStorage.Shared.Config.SoundConfig)
local GameState   = require(ReplicatedStorage.Shared.State.GameState)
local SoundPlayer = require(ReplicatedStorage.Shared.Util.SoundPlayer)
local UITheme     = require(script.Parent.Parent.UITheme)

local remotes          = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents")
local MatchEvent       = remotes:WaitForChild("MatchEvent")
local ProgressionEvent = remotes:WaitForChild("ProgressionEvent")
local DailyRewardEvent = remotes:WaitForChild("DailyRewardEvent")
local SettingsEvent    = remotes:WaitForChild("SettingsEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local SoundController = {}

local musicGroup, sfxGroup
local currentTrack : Sound? = nil
local currentPlaylist : string? = nil
local trackIndex = 0
local musicMuted = false
local inMatch = false
local toggleButton : TextButton

-- ─────────────────────────────────────────
-- SETUP
-- ─────────────────────────────────────────

local function makeGroup(name : string, volume : number) : SoundGroup
    local group = SoundService:FindFirstChild(name) or Instance.new("SoundGroup")
    group.Name = name
    group.Volume = volume
    group.Parent = SoundService
    return group
end

local function startAmbience()
    for i, def in ipairs(SoundConfig.AMBIENT) do
        if def.id ~= 0 then
            local sound = Instance.new("Sound")
            sound.Name = "Ambience" .. i
            sound.SoundId = "rbxassetid://" .. def.id
            sound.Volume = def.volume
            sound.Looped = true
            sound.SoundGroup = sfxGroup
            sound.Parent = SoundService
            sound:Play()
        end
    end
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
    sound.SoundGroup = musicGroup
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

-- Switches playlists (lobby or match). Starting at a random track keeps
-- repeat visits from always opening with the same song.
local function setPlaylist(name : string)
    if currentPlaylist == name then return end
    currentPlaylist = name
    local playlist = SoundConfig.MUSIC[name]
    trackIndex = math.random(1, #playlist) - 1
    playNextTrack()
end

local function applyMute()
    musicGroup.Volume = musicMuted and 0 or SoundConfig.MUSIC_VOLUME
    toggleButton.Text = musicMuted and "MUSIC: OFF" or "MUSIC: ON"
    UITheme.setButtonStyle(toggleButton, musicMuted and "disabled" or "secondary")
    toggleButton.AutoButtonColor = true   -- still clickable when off
end

-- ─────────────────────────────────────────
-- MUSIC TOGGLE (under the level badge)
-- ─────────────────────────────────────────

local function buildToggle()
    local STACK = UITheme.LEFT_STACK
    local gui = UITheme.screenGui(playerGui, "MusicToggle", UITheme.LAYER.badge, true)

    toggleButton = UITheme.button(gui, "Toggle", "MUSIC: ON", "secondary", UDim2.new(0, 110, 0, STACK.musicHeight))
    toggleButton.TextSize = 14

    -- shrinks with the badge on small screens, and stays right under it
    local scale = UITheme.autoScale(toggleButton, UITheme.HUD_DESIGN_WIDTH, UITheme.HUD_DESIGN_HEIGHT)
    local function place()
        toggleButton.Position = UDim2.new(0, UITheme.MARGIN, 0, STACK.top + (STACK.badgeHeight + STACK.gap) * scale.Scale)
    end
    scale:GetPropertyChangedSignal("Scale"):Connect(place)
    place()

    toggleButton.Activated:Connect(function()
        musicMuted = not musicMuted
        applyMute()
        SettingsEvent:FireServer({ action = "SET", key = "musicMuted", value = musicMuted })
    end)
end

-- ─────────────────────────────────────────
-- REACTING TO THE SERVER
-- ─────────────────────────────────────────

local function onMatchEvent(payload)
    if type(payload) ~= "table" then return end

    if payload.action == "STATE_CHANGED" then
        if payload.newState == GameState.PLAYING then
            inMatch = true
            SoundPlayer.play("matchStart")
            setPlaylist("match")
        elseif payload.newState == GameState.WAITING then
            inMatch = false
            setPlaylist("lobby")
        elseif payload.newState == GameState.ENDING and currentTrack then
            -- quiet down so the win or lose sting is heard
            fadeOutAndDestroy(currentTrack)
            currentTrack = nil
            currentPlaylist = nil
        end

    elseif payload.action == "GAME_WON" then
        SoundPlayer.play(payload.winnerName == player.DisplayName and "win" or "lose")

    elseif payload.action == "EVENT_ANNOUNCE" and inMatch then
        SoundPlayer.play("eventSiren")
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
    musicGroup = makeGroup("Music", SoundConfig.MUSIC_VOLUME)
    sfxGroup   = makeGroup("SFX", 1)

    buildToggle()
    applyMute()
    startAmbience()
    setPlaylist("lobby")

    MatchEvent.OnClientEvent:Connect(onMatchEvent)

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

    SettingsEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.action == "SETTINGS" and type(payload.settings) == "table" then
            musicMuted = payload.settings.musicMuted == true
            applyMute()
        end
    end)
    SettingsEvent:FireServer({ action = "READY" })

    for _, descendant in ipairs(playerGui:GetDescendants()) do
        hookButton(descendant)
    end
    playerGui.DescendantAdded:Connect(hookButton)
end

return SoundController

-- SoundPlayer.lua
-- Owns: playing one-shot sound effects by name from SoundConfig.SFX, and
--       the SoundGroups every sound plays through
-- Exposes: ensureGroups (server, at start), getGroup, playAt (3D, at a
--          part), playAtMachine (3D, range depends on the machine),
--          play (2D, on this screen)
-- Used by the server (machines, statues: heard by everyone nearby) and by
-- the client (UI and personal sounds)
--
-- A Sound played on the server replicates, so every client near the part
-- hears it. A Sound played by a client is heard by that player only.
--
-- SoundGroups: the server makes them once in SoundService, so they
-- replicate and server-made sounds can point at them. A client mutes a
-- group by changing its Volume locally; that change stays on that client.

local Debris       = game:GetService("Debris")
local RunService   = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local SoundConfig   = require(script.Parent.Parent.Config.SoundConfig)
local MachineConfig = require(script.Parent.Parent.Config.MachineConfig)

local SoundPlayer = {}

-- Seconds a one-shot sound is kept before cleanup, if it never reports ended
local CLEANUP_AFTER = 15
-- How long a client waits for the server's groups before making its own
local GROUP_WAIT = 5

-- Server: makes the Music, SFX and Ambience groups. Called once from Main.
function SoundPlayer.ensureGroups()
    for name, volume in pairs(SoundConfig.GROUP_VOLUMES) do
        if not SoundService:FindFirstChild(name) then
            local group = Instance.new("SoundGroup")
            group.Name = name
            group.Volume = volume
            group.Parent = SoundService
        end
    end
end

-- The named group. On the client this can yield briefly while the
-- server's groups replicate; if they never arrive (a Studio test without
-- the server), it makes a local one so sounds still play.
function SoundPlayer.getGroup(name : string) : SoundGroup?
    local group = SoundService:FindFirstChild(name)
    if group then return group end
    if RunService:IsServer() then return nil end
    group = SoundService:WaitForChild(name, GROUP_WAIT)
    if group then return group end
    group = Instance.new("SoundGroup")
    group.Name = name
    group.Volume = SoundConfig.GROUP_VOLUMES[name] or 1
    group.Parent = SoundService
    return group
end

local function makeSound(name : string) : (Sound?, any)
    local def = SoundConfig.SFX[name]
    if not def then
        warn("SoundPlayer: no sound named " .. tostring(name))
        return nil, nil
    end
    if def.id == 0 then return nil, nil end

    local sound = Instance.new("Sound")
    sound.Name = "SFX_" .. name
    sound.SoundId = "rbxassetid://" .. def.id
    sound.Volume = def.volume
    sound.PlaybackSpeed = def.playbackSpeed or 1
    sound.Looped = def.looped == true
    -- FindFirstChild, not getGroup: a one-shot must never wait
    sound.SoundGroup = SoundService:FindFirstChild("SFX")
    return sound, def
end

local function playAndClean(sound : Sound, def)
    sound.Ended:Connect(function()
        sound:Destroy()
    end)
    -- maxSeconds cuts a long recording short (the clip just stops)
    Debris:AddItem(sound, def.maxSeconds or CLEANUP_AFTER)
    sound:Play()
end

-- 3D: the sound comes from the part and fades with distance.
-- maxDistance (optional) is how far it carries; the default is the
-- full WORLD_SOUND_MAX_DISTANCE. Returns the sound, so a looped one can be
-- stopped early by destroying it.
function SoundPlayer.playAt(name : string, part : BasePart?, maxDistance : number?) : Sound?
    if not part then return nil end
    local sound, def = makeSound(name)
    if not sound then return nil end
    sound.RollOffMode = Enum.RollOffMode.InverseTapered
    sound.RollOffMaxDistance = maxDistance or SoundConfig.WORLD_SOUND_MAX_DISTANCE
    sound.Parent = part
    playAndClean(sound, def)
    return sound
end

-- Cheap machines are heard on their own plot only, expensive ones across
-- the field, so the opening minute of building does not drown everything
function SoundPlayer.playAtMachine(name : string, machineType : string, part : BasePart?) : Sound?
    local def = MachineConfig[machineType]
    local loud = def ~= nil and def.tier >= SoundConfig.LOUD_MACHINE_TIER
    return SoundPlayer.playAt(name, part,
        if loud then SoundConfig.WORLD_SOUND_MAX_DISTANCE else SoundConfig.NEAR_SOUND_MAX_DISTANCE)
end

-- 2D: same volume wherever the player is. Client only; on the server
-- it would play for everyone, which is never what a 2D sound means here.
function SoundPlayer.play(name : string)
    if RunService:IsServer() then
        warn("SoundPlayer.play is client only; use playAt on the server")
        return
    end
    local sound, def = makeSound(name)
    if not sound then return end
    sound.Parent = SoundService
    playAndClean(sound, def)
end

return SoundPlayer

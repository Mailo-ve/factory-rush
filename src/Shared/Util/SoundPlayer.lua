-- SoundPlayer.lua
-- Owns: playing one-shot sound effects by name from SoundConfig.SFX
-- Exposes: playAt (3D, at a part), play (2D, on this screen)
-- Used by the server (machines being built, heard by everyone nearby)
-- and by the client (UI and personal sounds)
--
-- A Sound played on the server replicates, so every client near the part
-- hears it. A Sound played by a client is heard by that player only.

local Debris     = game:GetService("Debris")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local SoundConfig = require(script.Parent.Parent.Config.SoundConfig)

local SoundPlayer = {}

-- Seconds a one-shot sound is kept before cleanup, if it never reports ended
local CLEANUP_AFTER = 15

local function makeSound(name : string) : Sound?
    local def = SoundConfig.SFX[name]
    if not def then
        warn("SoundPlayer: no sound named " .. tostring(name))
        return nil
    end
    if def.id == 0 then return nil end

    local sound = Instance.new("Sound")
    sound.Name = "SFX_" .. name
    sound.SoundId = "rbxassetid://" .. def.id
    sound.Volume = def.volume
    return sound
end

local function playAndClean(sound : Sound)
    sound.Ended:Connect(function()
        sound:Destroy()
    end)
    Debris:AddItem(sound, CLEANUP_AFTER)
    sound:Play()
end

-- 3D: the sound comes from the part and fades with distance.
-- maxDistance (optional) is how far it carries; the default is the
-- full WORLD_SOUND_MAX_DISTANCE.
function SoundPlayer.playAt(name : string, part : BasePart?, maxDistance : number?)
    if not part then return end
    local sound = makeSound(name)
    if not sound then return end
    sound.RollOffMode = Enum.RollOffMode.InverseTapered
    sound.RollOffMaxDistance = maxDistance or SoundConfig.WORLD_SOUND_MAX_DISTANCE
    sound.Parent = part
    playAndClean(sound)
end

-- 2D: same volume wherever the player is. Client only; on the server
-- it would play for everyone, which is never what a 2D sound means here.
function SoundPlayer.play(name : string)
    if RunService:IsServer() then
        warn("SoundPlayer.play is client only; use playAt on the server")
        return
    end
    local sound = makeSound(name)
    if not sound then return end
    -- the SFX group, so a future volume setting can turn all of them down
    sound.SoundGroup = SoundService:FindFirstChild("SFX")
    sound.Parent = SoundService
    playAndClean(sound)
end

return SoundPlayer

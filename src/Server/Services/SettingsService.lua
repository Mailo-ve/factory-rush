-- SettingsService.lua
-- Owns: per-player options that are saved between visits (sound on/off)
-- Exposes: init
-- Saved data it uses: data.settings = { musicMuted, sfxMuted, ambienceMuted : boolean }
-- Does not: apply settings. The client does that (music is per player);
--           this only stores what the client asks and sends it back on join.
--
-- Only keys listed in ALLOWED can be written, each with a fixed type, so
-- a client can never write anything else into its save through this event.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local SettingsEvent     = ReplicatedStorage.Shared.RemoteEvents.SettingsEvent
local PlayerDataService = require(ServerScriptService.Server.Services.PlayerDataService)

local SettingsService = {}

local ALLOWED = {
    musicMuted    = "boolean",
    sfxMuted      = "boolean",
    ambienceMuted = "boolean",
}

-- Seconds to wait for a just-joined player's data before giving up
local DATA_WAIT_TIMEOUT = 15

local function sendSettings(player : Player)
    local data = PlayerDataService.waitForData(player, DATA_WAIT_TIMEOUT)
    if not data then return end
    SettingsEvent:FireClient(player, { action = "SETTINGS", settings = data.settings })
end

local function onClientEvent(player : Player, payload)
    if typeof(payload) ~= "table" then return end

    if payload.action == "READY" then
        sendSettings(player)

    elseif payload.action == "SET" then
        local expectedType = ALLOWED[payload.key]
        if not expectedType or typeof(payload.value) ~= expectedType then return end

        local data = PlayerDataService.get(player)
        if not data then return end
        if data.settings[payload.key] == payload.value then return end
        data.settings[payload.key] = payload.value
        PlayerDataService.save(player)   -- merged with other saves by its cooldown
    end
end

function SettingsService.init()
    SettingsEvent.OnServerEvent:Connect(onClientEvent)
end

return SettingsService

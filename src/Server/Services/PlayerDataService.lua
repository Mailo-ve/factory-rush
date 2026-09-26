-- PlayerDataService.lua
-- Owns: the in-memory, per-session copy of each player's full
--       persisted data — the SINGLE owner of DataService reads and
--       writes for a player, so multiple systems (wins, purchases,
--       inventory) never independently save and clobber each other
-- Exposes: initPlayer, removePlayer, get, save

local ServerScriptService = game:GetService("ServerScriptService")

local function getDataService()
    return require(ServerScriptService.Server.Services.DataService)
end

local PlayerDataService = {}

local playerData = {}   -- [userId] = the full loaded data table

-- Loads a player's data once, at session start
function PlayerDataService.initPlayer(player : Player)
    playerData[player.UserId] = getDataService().loadPlayerData(player)
end

function PlayerDataService.removePlayer(player : Player)
    playerData[player.UserId] = nil
end

-- Returns the player's full in-memory data table. Callers mutate it
-- directly (data.savedWins += 1, data.items.DisasterKey = ..., etc.)
-- then call save() to persist
function PlayerDataService.get(player : Player)
    return playerData[player.UserId]
end

-- Persists the current in-memory state immediately
function PlayerDataService.save(player : Player)
    local data = playerData[player.UserId]
    if data then
        getDataService().savePlayerData(player, data)
    end
end

return PlayerDataService
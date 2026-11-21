-- PlayerDataService.lua
-- Owns: the in-memory, per-session copy of each player's full
--       persisted data — the SINGLE owner of DataService reads and
--       writes for a player, so multiple systems (wins, purchases,
--       inventory) never independently save and clobber each other
-- Exposes: initPlayer, removePlayer, get, save

local ServerScriptService = game:GetService("ServerScriptService")
local Players             = game:GetService("Players")

local function getDataService()
    return require(ServerScriptService.Server.Services.DataService)
end

local PlayerDataService = {}

local playerData = {}   -- [userId] = the full loaded data table

-- Loads a player's data once, at session start. Fills in any fields
-- missing from data saved before those fields existed, so older saves
-- (which only have savedWins) don't break newer systems
function PlayerDataService.initPlayer(player : Player)
    local data = getDataService().loadPlayerData(player)

    data.savedWins          = data.savedWins or 0
    data.items               = data.items or {}
    data.grantedPurchaseIds   = data.grantedPurchaseIds or {}
    data.currencies            = data.currencies or {}
    -- lastClaimDay 0 = never claimed (day 0 is 1 Jan 1970)
    data.dailyReward            = data.dailyReward or { lastClaimDay = 0, streak = 0 }
    -- equipped is false (not nil) when empty so the key survives the save
    data.statues                 = data.statues or { owned = {}, equipped = false }

    playerData[player.UserId] = data
end

-- Returns the player's data, waiting up to timeout seconds for it to load.
-- Needed by anything that reacts to a player right after they join, since
-- loading from the DataStore takes a moment. Returns nil if it never loads
-- or the player leaves.
function PlayerDataService.waitForData(player : Player, timeout : number)
    local started = os.clock()
    while not playerData[player.UserId] do
        if not player.Parent or os.clock() - started > timeout then
            return nil
        end
        task.wait(0.25)
    end
    return playerData[player.UserId]
end

-- Removal is delayed slightly on purpose: other systems (MatchManager's
-- cleanup) also react to a player leaving and still need to read this
-- data. Roblox doesn't guarantee which PlayerRemoving handler runs
-- first, so rather than depend on ordering, this waits a moment.
-- The identity check stops a fast rejoin from having its fresh data
-- wiped by the old session's delayed removal.
function PlayerDataService.removePlayer(player : Player)
    local userId = player.UserId
    local data    = playerData[userId]

    task.delay(2, function()
        if playerData[userId] == data then
            playerData[userId] = nil
        end
    end)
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

-- Hooks into the player lifecycle. Call once, at server boot.
function PlayerDataService.init()
    Players.PlayerAdded:Connect(function(player)
        PlayerDataService.initPlayer(player)
    end)

    Players.PlayerRemoving:Connect(function(player)
        PlayerDataService.save(player)
        PlayerDataService.removePlayer(player)
    end)

    -- Anyone already connected before this ran
    for _, player in ipairs(Players:GetPlayers()) do
        task.spawn(PlayerDataService.initPlayer, player)
    end
end

return PlayerDataService
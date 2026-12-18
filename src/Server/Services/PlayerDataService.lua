-- PlayerDataService.lua
-- Owns: each player's save session for as long as they are in this
--       server — the SINGLE owner of player saves, so multiple systems
--       (wins, purchases, inventory) never independently save and
--       clobber each other
-- Exposes: initPlayer, removePlayer, waitForData, get, save,
--          saveAndConfirm, init
--
-- Callers mutate the table from get() directly (data.savedWins += 1,
-- data.items.DisasterKey = ..., etc.) and then call save(). ProfileStore
-- also auto-saves every few minutes and saves once more when the session
-- ends, so save() is about saving sooner, not about saving at all.

local ServerScriptService = game:GetService("ServerScriptService")
local Players             = game:GetService("Players")

local function getDataService()
    return require(ServerScriptService.Server.Services.DataService)
end

local PlayerDataService = {}

-- Seconds between requested saves for one player. DataStore writes to
-- one key are rate limited, so save() calls closer together than this
-- are merged into one delayed save.
local SAVE_COOLDOWN = 6
-- How long a player's session stays open after they leave, so other
-- PlayerRemoving handlers (MatchManager's cleanup) can still change data
-- that the final save then includes. Roblox does not guarantee which
-- PlayerRemoving handler runs first, so rather than depend on order,
-- this waits a moment.
local END_SESSION_DELAY = 2
-- How often saveAndConfirm checks whether the save went through
local CONFIRM_POLL = 0.5

-- [userId] = { profile, lastSaveAt : number, savePending : boolean }
local sessions = {}

local function getActiveSession(player : Player)
    local session = sessions[player.UserId]
    if session and session.profile:IsActive() then
        return session
    end
    return nil
end

local function requestSave(session)
    session.lastSaveAt = os.clock()
    session.profile:Save()   -- does not yield; the write runs in its own thread
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Loads and locks a player's save at session start. A player whose save
-- cannot be loaded is kicked rather than given an empty save, because an
-- empty save would later overwrite their real one.
function PlayerDataService.initPlayer(player : Player)
    local profile = getDataService().startSession(player)

    if not profile then
        if player.Parent == Players then
            player:Kick("We could not load your save. Please rejoin in a moment.")
        end
        return
    end

    -- left while their save was loading
    if player.Parent ~= Players then
        profile:EndSession()
        return
    end

    local session = { profile = profile, lastSaveAt = 0, savePending = false }
    sessions[player.UserId] = session
    -- the HUD Scrap counter reads balances from attributes
    require(ServerScriptService.Server.Services.CurrencyService).publishAll(player)

    -- Fires when the session ends for any reason: the player left, or
    -- another server took the lock (they joined somewhere else). Either
    -- way this server must stop using the data, and a player still here
    -- would otherwise keep playing on a save that no longer saves.
    profile.OnSessionEnd:Connect(function()
        if sessions[player.UserId] == session then
            sessions[player.UserId] = nil
        end
        if player.Parent == Players then
            player:Kick("Your save was opened on another server. Please rejoin.")
        end
    end)
end

-- Ends the player's session after a short delay (see END_SESSION_DELAY).
-- EndSession() makes the final save and releases the lock for other servers.
function PlayerDataService.removePlayer(player : Player)
    local session = sessions[player.UserId]
    if not session then return end

    task.delay(END_SESSION_DELAY, function()
        session.profile:EndSession()
    end)
end

-- Returns the player's data, waiting up to timeout seconds for it to load.
-- Needed by anything that reacts to a player right after they join, since
-- loading from the DataStore takes a moment. Returns nil if it never loads
-- or the player leaves.
function PlayerDataService.waitForData(player : Player, timeout : number)
    local started = os.clock()
    while not PlayerDataService.get(player) do
        if not player.Parent or os.clock() - started > timeout then
            return nil
        end
        task.wait(0.25)
    end
    return PlayerDataService.get(player)
end

-- Returns the player's data table, or nil if it is not loaded (or the
-- session has ended). Changes to it are saved.
function PlayerDataService.get(player : Player)
    local session = getActiveSession(player)
    return session and session.profile.Data
end

-- Asks for the current data to be saved soon. Does not yield. Calls
-- inside the cooldown are merged into one save at the end of it.
function PlayerDataService.save(player : Player)
    local session = getActiveSession(player)
    if not session then return end

    local waitFor = session.lastSaveAt + SAVE_COOLDOWN - os.clock()
    if waitFor <= 0 then
        requestSave(session)
        return
    end
    if session.savePending then return end

    session.savePending = true
    task.delay(waitFor, function()
        session.savePending = false
        if session.profile:IsActive() then
            requestSave(session)
        end
    end)
end

-- Saves now and yields until isSaved(lastSavedData) returns true, or until
-- timeout. Returns whether the change is confirmed on the DataStore.
-- For Robux receipts, which may only be confirmed once the grant is saved.
-- isSaved checks the saved copy (not the live table) for the change.
function PlayerDataService.saveAndConfirm(player : Player, isSaved : ({}) -> boolean, timeout : number) : boolean
    local session = getActiveSession(player)
    if not session then return false end

    local profile = session.profile
    if profile.LastSavedData and isSaved(profile.LastSavedData) then
        return true
    end

    requestSave(session)
    local deadline = os.clock() + timeout
    while os.clock() < deadline and profile:IsActive() do
        task.wait(CONFIRM_POLL)
        if profile.LastSavedData and isSaved(profile.LastSavedData) then
            return true
        end
    end
    return false
end

-- Hooks into the player lifecycle. Call once, at server boot.
-- Server shutdown needs nothing here: ProfileStore saves and releases
-- every open session on its own when the server closes.
function PlayerDataService.init()
    Players.PlayerAdded:Connect(function(player)
        PlayerDataService.initPlayer(player)
    end)

    Players.PlayerRemoving:Connect(function(player)
        PlayerDataService.removePlayer(player)
    end)

    -- Anyone already connected before this ran
    for _, player in ipairs(Players:GetPlayers()) do
        task.spawn(PlayerDataService.initPlayer, player)
    end
end

return PlayerDataService

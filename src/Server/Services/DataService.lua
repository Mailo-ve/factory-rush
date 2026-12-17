-- DataService.lua
-- Owns: the DataStore layer: the ProfileStore, the save template, and
--       starting a session for a player
-- Exposes: startSession
-- Does not: know what the data means, make game decisions, or keep
--           per-player state (PlayerDataService holds the sessions)
--
-- Session locking: ProfileStore marks a save as "in use" by one server.
-- If a player hops servers quickly, the new server waits for the old one
-- to finish its last save (or takes over a crashed server's lock) before
-- loading. Without this, two servers can both write the same save and
-- one overwrites the other: lost Scrap, or a statue bought twice.

local Players             = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local ProfileStore = require(ServerScriptService.Server.Packages.ProfileStore)

local DataService = {}

-- ─────────────────────────────────────────
-- PRIVATE STATE
-- ─────────────────────────────────────────

-- The DataStore this game writes to. v1 was the plain SetAsync format,
-- which ProfileStore cannot read, so profiles start in a new store.
-- Changing this string starts everyone from the template again.
local STORE_NAME = "FactoryRush_v2"

-- What a brand-new save looks like. Reconcile() copies any key missing
-- from an older save out of here, so adding a field is just adding it here.
-- Use false (never nil) for "empty" values so the key survives the save.
local TEMPLATE = {
    savedWins          = 0,
    items              = {},   -- [itemName] = count
    grantedPurchaseIds = {},   -- [PurchaseId] = true, makes receipts idempotent
    currencies         = {},   -- [currencyId] = balance
    -- lastClaimDay 0 = never claimed (day 0 is 1 Jan 1970)
    dailyReward        = { lastClaimDay = 0, streak = 0 },
    statues            = { owned = {}, equipped = false },
    -- total XP only; the level is worked out from it (Shared/Util/Progression).
    -- lastBonusDay: UTC day of the last "first match today" XP bonus
    progression        = { xp = 0, lastBonusDay = 0 },
    -- match money earned across every match (spending does not subtract);
    -- ranked on the TOP EARNERS lobby board
    lifetimeEarned     = 0,
    -- first-match guide. completed: finished it (or a player from before it
    -- existed); veteranChecked: that one-time check already ran (GuideService)
    guide              = { completed = false, veteranChecked = false },
    -- player options (SettingsService); the client applies them
    settings           = { musicMuted = false, sfxMuted = false, ambienceMuted = false },
    -- Scrap from world crates (ScrapCrateService): day = UTC day of the
    -- counter, collected = Scrap taken that day (capped)
    scrapCrates        = { day = 0, collected = 0 },
    -- titles (TitleService): the one shown, false = best win title
    titles             = { equipped = false },
    -- firstJoin: Unix time of the first visit (0 = not recorded yet);
    -- win streaks count matches won in a row, bots included
    stats              = { firstJoin = 0, winStreak = 0, bestWinStreak = 0 },
    -- plot floors (FloorService): owned = [floorId] = true for Scrap buys
    -- (Game Pass floors are owned on Roblox's side, never saved here);
    -- equipped = floor id, false = the default floor
    floors             = { owned = {}, equipped = false },
    -- victory effects (VictoryEffectService): same shape as floors
    victoryEffects     = { owned = {}, equipped = false },
}

local store = ProfileStore.New(STORE_NAME, TEMPLATE)

local function getKey(player : Player) : string
    -- UserId, not the name, so the key never changes
    return "player_" .. player.UserId
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Starts (and locks) the player's save. Yields until loaded; can take a
-- while if another server still holds the lock. Returns the profile, or
-- nil if it could not be loaded or the player left while waiting.
-- profile.Data is the save table; ProfileStore auto-saves it, and saves
-- it a last time when the session ends.
function DataService.startSession(player : Player)
    local profile = store:StartSessionAsync(getKey(player), {
        -- stop waiting for the lock if the player already left
        Cancel = function()
            return player.Parent ~= Players
        end,
    })
    if not profile then
        return nil
    end

    profile:AddUserId(player.UserId)   -- links the save to the user (GDPR deletion requests)
    profile:Reconcile()                -- fill in fields added since this save was made
    return profile
end

return DataService

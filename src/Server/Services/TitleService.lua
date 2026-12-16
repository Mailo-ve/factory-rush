-- TitleService.lua
-- Owns: which titles a player has unlocked, the one they show, their win
--       streak, and the Title/TitleTier attributes nameplates and boards read
-- Exposes: init, refresh, recordMatchResult
-- Saved data it uses: data.titles = { equipped : string | false }
--                     data.stats  = { firstJoin, winStreak, bestWinStreak : number }
--                     (reads savedWins, lifetimeEarned, progression.xp, statues.owned)
-- Does not: save after refresh (callers already save), or build UI
--
-- Equipping is validated here: the id must exist and be unlocked right now.

local Players             = game:GetService("Players")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TitleConfig  = require(ReplicatedStorage.Shared.Config.TitleConfig)
local StatueConfig = require(ReplicatedStorage.Shared.Config.StatueConfig)
local Progression  = require(ReplicatedStorage.Shared.Util.Progression)
local TitleEvent   = ReplicatedStorage.Shared.RemoteEvents.TitleEvent

local PlayerDataService   = require(ServerScriptService.Server.Services.PlayerDataService)
local NotificationService = require(ServerScriptService.Server.Services.NotificationService)
local PlayerMilestones    = require(ServerScriptService.Server.Services.PlayerMilestones)

local TitleService = {}

local DATA_WAIT_TIMEOUT = 15

local defsById = {}
for _, def in ipairs(TitleConfig.TITLES) do
    defsById[def.id] = def
end

-- [userId] = set of unlocked ids from the last refresh this session, so a
-- refresh can tell which titles are new
local known = {}
-- [userId] = true when firstJoin was set this session (a brand-new player)
local newThisSession = {}

-- ─────────────────────────────────────────
-- UNLOCK RULES
-- ─────────────────────────────────────────

local function ownsAllStatues(owned) : boolean
    for _, statue in ipairs(StatueConfig.STATUES) do
        if statue.purchasable ~= false and statue.id ~= StatueConfig.BOT_STATUE_ID and not owned[statue.id] then
            return false
        end
    end
    return true
end

-- Returns current and target for a rule, so the window can show progress.
-- Rules with no number (joinedBefore, allStatues) return nil, nil.
local function progressFor(rule, data)
    if rule.kind == "wins" then
        return data.savedWins or 0, rule.amount
    elseif rule.kind == "winStreak" then
        return data.stats.bestWinStreak, rule.amount
    elseif rule.kind == "lifetimeEarned" then
        return data.lifetimeEarned or 0, rule.amount
    elseif rule.kind == "level" then
        return Progression.levelFromXp(data.progression.xp), rule.amount
    end
    return nil, nil
end

local function isUnlocked(def, data) : boolean
    local rule = def.rule
    if rule.kind == "joinedBefore" then
        return data.stats.firstJoin > 0 and data.stats.firstJoin < rule.time
    elseif rule.kind == "allStatues" then
        return ownsAllStatues(data.statues.owned)
    end
    local current, target = progressFor(rule, data)
    return current ~= nil and current >= target
end

local function unlockedSet(data)
    local set = {}
    for _, def in ipairs(TitleConfig.TITLES) do
        if isUnlocked(def, data) then set[def.id] = true end
    end
    return set
end

-- The title shown with nothing equipped: the best win-ladder title
local function autoTitle(data)
    local best = TitleConfig.TITLES[1]
    for _, def in ipairs(TitleConfig.TITLES) do
        if def.rule.kind == "wins" and (data.savedWins or 0) >= def.rule.amount then
            best = def
        end
    end
    return best
end

-- ─────────────────────────────────────────
-- STATE
-- ─────────────────────────────────────────

local function sendState(player : Player, data, unlocked)
    local progress = {}
    for _, def in ipairs(TitleConfig.TITLES) do
        local current, target = progressFor(def.rule, data)
        if current then progress[def.id] = { current = current, target = target } end
    end
    TitleEvent:FireClient(player, {
        action   = "STATE",
        unlocked = unlocked,
        equipped = data.titles.equipped,
        progress = progress,
    })
end

-- Recomputes unlocks, tells the player about new ones, and updates the
-- shown title. Call after anything a rule reads changes. Does not save.
function TitleService.refresh(player : Player)
    local data = PlayerDataService.get(player)
    if not data then return end

    local unlocked = unlockedSet(data)
    local before = known[player.UserId]
    local fresh = {}
    for _, def in ipairs(TitleConfig.TITLES) do
        -- the first refresh of a session only seeds the set, except for a
        -- brand-new player, who hears about what they start with
        local isNew = unlocked[def.id] and (if before then not before[def.id] else newThisSession[player.UserId] == true)
        local isStarter = def.rule.kind == "wins" and def.rule.amount == 0
        if isNew and not isStarter then
            table.insert(fresh, string.upper(def.text))
        end
    end
    known[player.UserId] = unlocked
    newThisSession[player.UserId] = nil

    if #fresh > 0 then
        NotificationService.notify(player, (TitleConfig.UNLOCK_TEXT:gsub("{title}", table.concat(fresh, ", "))), "info", 6)
    end

    -- an equipped title that is somehow no longer unlocked falls back to auto
    local equipped = data.titles.equipped
    local def = equipped and unlocked[equipped] and defsById[equipped] or autoTitle(data)
    -- tier first: nameplates redraw when Title changes and read the tier then
    player:SetAttribute("TitleTier", def.tier)
    player:SetAttribute("Title", def.text)

    sendState(player, data, unlocked)
    PlayerMilestones.fire("statsChanged", player)
end

-- Updates the win streak after a match. Losing, a time-out with no winner
-- and leaving early all end the streak. Does not save (MatchManager does).
function TitleService.recordMatchResult(player : Player, isWinner : boolean)
    local data = PlayerDataService.get(player)
    if not data then return end
    local stats = data.stats
    if isWinner then
        stats.winStreak += 1
        stats.bestWinStreak = math.max(stats.bestWinStreak, stats.winStreak)
    else
        stats.winStreak = 0
    end
end

local function equip(player : Player, id)
    local data = PlayerDataService.get(player)
    if not data then return end
    if id ~= false and (type(id) ~= "string" or not defsById[id] or not isUnlocked(defsById[id], data)) then
        return
    end
    if data.titles.equipped == id then return end
    data.titles.equipped = id
    PlayerDataService.save(player)
    TitleService.refresh(player)
end

-- ─────────────────────────────────────────
-- INIT
-- ─────────────────────────────────────────

local function onPlayerAdded(player : Player)
    local data = PlayerDataService.waitForData(player, DATA_WAIT_TIMEOUT)
    if not data then return end
    if data.stats.firstJoin == 0 then
        data.stats.firstJoin = os.time()
        newThisSession[player.UserId] = true
        PlayerDataService.save(player)
    end
    TitleService.refresh(player)
end

function TitleService.init()
    TitleEvent.OnServerEvent:Connect(function(player : Player, payload)
        if typeof(payload) ~= "table" then return end
        if payload.action == "READY" then
            TitleService.refresh(player)
        elseif payload.action == "EQUIP" then
            equip(player, payload.id)
        end
    end)

    Players.PlayerAdded:Connect(onPlayerAdded)
    Players.PlayerRemoving:Connect(function(player)
        known[player.UserId] = nil
        newThisSession[player.UserId] = nil
    end)
    for _, player in ipairs(Players:GetPlayers()) do
        task.spawn(onPlayerAdded, player)
    end
end

return TitleService

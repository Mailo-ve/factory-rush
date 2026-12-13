-- ProgressionService.lua
-- Owns: XP and levels: granting XP, level-up rewards, and showing a
--       player's level and title (attributes + leaderstats)
-- Exposes: init, refresh, addXp, grantBonus, beginMatch, awardMatch, forgetMatch
-- Saved data it uses: data.progression = { xp : number, lastBonusDay : number }
-- Does not: save by itself (the caller saves once, like CurrencyService),
--           decide who won, or build UI
--
-- The level is never saved: Shared/Util/Progression works it out from
-- total XP, so the two cannot drift apart.

local Players             = game:GetService("Players")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ProgressionConfig = require(ReplicatedStorage.Shared.Config.ProgressionConfig)
local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)  -- Scrap id, day length
local Progression       = require(ReplicatedStorage.Shared.Util.Progression)
local ProgressionEvent  = ReplicatedStorage.Shared.RemoteEvents.ProgressionEvent

local PlayerDataService  = require(ServerScriptService.Server.Services.PlayerDataService)
local CurrencyService    = require(ServerScriptService.Server.Services.CurrencyService)
local InventoryService   = require(ServerScriptService.Server.Services.InventoryService)
local ParticipantService = require(ServerScriptService.Server.Services.ParticipantService)
local AnalyticsLogger = require(ServerScriptService.Server.Services.AnalyticsLogger)
local TitleService    = require(ServerScriptService.Server.Services.TitleService)

-- lazy: MachineService sits in the match dependency chain
local function getMachineService()
    return require(ServerScriptService.Server.Services.MachineService)
end

local ProgressionService = {}

-- [userId] = os.clock() when their current match started (humans only)
local matchStartedAt = {}

-- ─────────────────────────────────────────
-- PRIVATE HELPERS
-- ─────────────────────────────────────────

local function getToday() : number
    return os.time() // DailyRewardConfig.DAY_LENGTH
end

-- leaderstats is a Roblox convention: IntValues inside a Folder with this
-- exact name show up as columns in the built-in player list
local function ensureStat(player : Player, name : string) : IntValue
    local folder = player:FindFirstChild("leaderstats")
    if not folder then
        folder = Instance.new("Folder")
        folder.Name = "leaderstats"
        folder.Parent = player
    end
    local stat = folder:FindFirstChild(name)
    if not stat then
        stat = Instance.new("IntValue")
        stat.Name = name
        stat.Parent = folder
    end
    return stat
end

-- One granter per reward kind (see Progression.rewardsForLevel)
local REWARD_GRANTERS = {
    scrap = function(player, reward)
        CurrencyService.add(player, DailyRewardConfig.CURRENCY_ID, reward.amount)
        AnalyticsLogger.scrapGained(player, reward.amount, Enum.AnalyticsEconomyTransactionType.Gameplay.Name, "LevelUp")
    end,
    item = function(player, reward)
        InventoryService.grantItem(player, reward.item, reward.amount)
        AnalyticsLogger.itemGained(player, reward.item, reward.amount, Enum.AnalyticsEconomyTransactionType.Gameplay.Name, "LevelUp")
    end,
}

-- Grants the rewards for reaching one new level. Returns { level, rewards }
-- so the client can list them on the level-up popup.
local function grantLevelReward(player : Player, level : number)
    local rewards = Progression.rewardsForLevel(level)
    for _, reward in ipairs(rewards) do
        local grant = REWARD_GRANTERS[reward.kind]
        if grant then
            grant(player, reward)
        else
            warn("ProgressionService: no granter for reward kind " .. tostring(reward.kind))
        end
    end
    return { level = level, rewards = rewards }
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Pushes the player's current XP, level and title to their attributes
-- (which replicate to every client, for the HUD bar and nameplates) and
-- to leaderstats. Call after XP or wins change.
function ProgressionService.refresh(player : Player)
    local data = PlayerDataService.get(player)
    if not data then return end

    local level = Progression.levelFromXp(data.progression.xp)
    local wins  = data.savedWins or 0
    player:SetAttribute("XP", data.progression.xp)
    player:SetAttribute("Level", level)
    TitleService.refresh(player)   -- owns the Title attribute
    ensureStat(player, "Level").Value = level
    ensureStat(player, "Wins").Value  = wins
end

-- Adds XP and grants a reward for every level crossed. Does not save.
-- Returns { xpBefore, xpAfter, levelUps = { {level, rewards} } },
-- or nil if the player's data is not loaded.
function ProgressionService.addXp(player : Player, amount : number)
    assert(type(amount) == "number" and amount >= 0, "ProgressionService.addXp: amount must be a non-negative number")
    local data = PlayerDataService.get(player)
    if not data then return nil end

    local record   = data.progression
    local before   = record.xp
    local oldLevel = Progression.levelFromXp(before)
    record.xp      = before + math.floor(amount)
    local newLevel = Progression.levelFromXp(record.xp)

    local levelUps = {}
    for level = oldLevel + 1, newLevel do
        table.insert(levelUps, grantLevelReward(player, level))
    end

    ProgressionService.refresh(player)
    return { xpBefore = before, xpAfter = record.xp, levelUps = levelUps }
end

-- Grants XP outside a match (a daily claim) and tells the client.
-- reason is the line shown to the player. Does not save.
function ProgressionService.grantBonus(player : Player, amount : number, reason : string)
    local result = ProgressionService.addXp(player, amount)
    if not result then return end
    result.action = "XP_GAINED"
    result.lines  = { { label = reason, xp = amount } }
    ProgressionEvent:FireClient(player, result)
end

-- Remembers when each human's match started, for time-based XP.
function ProgressionService.beginMatch(participants)
    local now = os.clock()
    for _, participant in ipairs(participants) do
        if ParticipantService.isHuman(participant) then
            matchStartedAt[participant.UserId] = now
        end
    end
end

-- Drops a player's match timer (they left, or the match was awarded).
function ProgressionService.forgetMatch(player)
    matchStartedAt[player.UserId] = nil
end

-- Match XP for a human who was still in when the match ended. Call before
-- MachineService forgets their machines (the activity check reads them).
-- Does not save; the caller's save covers it.
-- result = { isWinner : boolean, rank : number, participantCount : number }
function ProgressionService.awardMatch(player : Player, result)
    local startedAt = matchStartedAt[player.UserId]
    ProgressionService.forgetMatch(player)
    if not ParticipantService.isHuman(player) or not startedAt then return end

    local data = PlayerDataService.get(player)
    if not data then return end

    -- idle check: no machine bought means no XP at all
    local machines = getMachineService().getPlayerMachines(player)
    if not machines or next(machines) == nil then
        ProgressionEvent:FireClient(player, { action = "MATCH_XP", idle = true })
        return
    end

    local lines = {}
    local function addLine(label : string, xp : number)
        if xp > 0 then
            table.insert(lines, { label = label, xp = xp })
        end
    end

    addLine("Finished the match", ProgressionConfig.XP_FOR_FINISHING)
    if result.isWinner then
        addLine("Won the match", ProgressionConfig.XP_FOR_WINNING)
    end
    -- placement only counts when someone placed below you
    if result.rank < result.participantCount then
        local placementXp = ProgressionConfig.XP_FOR_PLACEMENT[result.rank]
        if placementXp then
            addLine("Placed #" .. result.rank, placementXp)
        end
    end
    local minutes = math.floor((os.clock() - startedAt) / 60)
    addLine(minutes .. " min played", minutes * ProgressionConfig.XP_PER_MINUTE)

    local today = getToday()
    if data.progression.lastBonusDay < today then
        -- recorded before the grant, like daily rewards, so it pays once a day
        data.progression.lastBonusDay = today
        addLine("First match today", ProgressionConfig.XP_FIRST_MATCH_OF_DAY)
    end

    local total = 0
    for _, line in ipairs(lines) do
        total += line.xp
    end

    local granted = ProgressionService.addXp(player, total)
    if not granted then return end
    granted.action = "MATCH_XP"
    granted.lines  = lines
    ProgressionEvent:FireClient(player, granted)
end

-- Shows level and title for everyone as soon as their save loads.
function ProgressionService.init()
    local function onPlayerAdded(player : Player)
        if PlayerDataService.waitForData(player, DailyRewardConfig.DATA_WAIT_TIMEOUT) then
            ProgressionService.refresh(player)
        end
    end

    Players.PlayerAdded:Connect(onPlayerAdded)
    Players.PlayerRemoving:Connect(ProgressionService.forgetMatch)
    for _, player in ipairs(Players:GetPlayers()) do
        task.spawn(onPlayerAdded, player)
    end
end

return ProgressionService

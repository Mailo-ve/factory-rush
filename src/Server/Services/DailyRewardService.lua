-- DailyRewardService.lua
-- Owns: daily reward claim rules (one claim per UTC day, streaks) and the
--       lobby booth prompt
-- Exposes: init, sendStatus, claim
-- Saved data it uses: data.dailyReward = { lastClaimDay : number, streak : number }
-- Does not: build UI, or validate client payloads (DailyRewardEventHandler does)
--
-- Double-claim safety: the claim is recorded in the player's data BEFORE
-- anything is granted, and everything is persisted in one save. A second
-- request, however fast, sees lastClaimDay == today and is refused.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)
local ItemConfig        = require(ReplicatedStorage.Shared.Config.ItemConfig)
local PlotConfig        = require(ReplicatedStorage.Shared.Config.PlotConfig)
local DailyRewardEvent  = ReplicatedStorage.Shared.RemoteEvents.DailyRewardEvent

local PlayerDataService = require(ServerScriptService.Server.Services.PlayerDataService)
local CurrencyService   = require(ServerScriptService.Server.Services.CurrencyService)
local InventoryService  = require(ServerScriptService.Server.Services.InventoryService)
local StatueService     = require(ServerScriptService.Server.Services.StatueService)
local ProgressionConfig = require(ReplicatedStorage.Shared.Config.ProgressionConfig)
local AnalyticsLogger = require(ServerScriptService.Server.Services.AnalyticsLogger)
local ScrapBoost      = require(ReplicatedStorage.Shared.Util.ScrapBoost)

-- lazy: ProgressionService requires MachineService, which this file has
-- no reason to load at boot
local function getProgressionService()
    return require(ServerScriptService.Server.Services.ProgressionService)
end

local DailyRewardService = {}

-- ─────────────────────────────────────────
-- PRIVATE HELPERS
-- ─────────────────────────────────────────

-- os.time() is seconds since 1970 in UTC on Roblox servers, so integer
-- division by a day length gives the UTC calendar day number
local function getToday() : number
    return os.time() // DailyRewardConfig.DAY_LENGTH
end

-- Which reward-table entry a given streak day uses (the table repeats)
local function getRewardIndex(streak : number) : number
    return ((streak - 1) % #DailyRewardConfig.REWARDS) + 1
end

-- The streak a claim made today would produce
local function getNextStreak(record) : number
    if record.lastClaimDay == getToday() - 1 then
        return record.streak + 1
    end
    return 1
end

local function buildStatus(player : Player, record)
    local today    = getToday()
    local canClaim = record.lastClaimDay < today
    -- when a claim is ready, show the day you are about to get;
    -- otherwise show the day you already claimed
    local shownStreak = canClaim and getNextStreak(record) or record.streak

    return {
        action           = "STATUS",
        canClaim         = canClaim,
        streak           = shownStreak,
        rewardIndex      = getRewardIndex(shownStreak),
        secondsUntilNext = (today + 1) * DailyRewardConfig.DAY_LENGTH - os.time(),
        balance          = CurrencyService.getBalance(player, DailyRewardConfig.CURRENCY_ID),
    }
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Sends the player their current reward status. openPopup asks the client
-- to show the popup (used by the booth prompt).
function DailyRewardService.sendStatus(player : Player, openPopup : boolean?)
    local data = PlayerDataService.waitForData(player, DailyRewardConfig.DATA_WAIT_TIMEOUT)
    if not data then return end

    local status = buildStatus(player, data.dailyReward)
    status.openPopup = openPopup == true
    DailyRewardEvent:FireClient(player, status)
end

-- Grants today's reward if it has not been claimed yet.
-- Returns true on success, false plus a reason otherwise.
function DailyRewardService.claim(player : Player) : (boolean, string?)
    local data = PlayerDataService.get(player)
    if not data then
        return false, "data not loaded"
    end

    local record = data.dailyReward
    local today  = getToday()
    if record.lastClaimDay >= today then
        return false, "already claimed today"
    end

    -- 1. record the claim first (see header)
    local streak = getNextStreak(record)
    record.lastClaimDay = today
    record.streak       = streak

    -- 2. grant. Currency changes data without saving; grantItem saves the
    --    whole data table, so when an item is part of the reward that one
    --    save covers everything. Otherwise save once here.
    -- the equipped statue can boost the Scrap part (not the item)
    local reward = DailyRewardConfig.REWARDS[getRewardIndex(streak)]
    local scrap  = ScrapBoost.apply(math.floor(reward.scrap * StatueService.getEquippedMultiplier(player, "scrapDailyMultiplier")))
    CurrencyService.add(player, DailyRewardConfig.CURRENCY_ID, scrap)
    AnalyticsLogger.scrapGained(player, scrap, Enum.AnalyticsEconomyTransactionType.TimedReward.Name, "DailyReward")
    getProgressionService().grantBonus(player, ProgressionConfig.XP_FOR_DAILY_CLAIM, "Daily reward")
    if reward.item and ItemConfig[reward.item] then
        InventoryService.grantItem(player, reward.item, reward.itemAmount or 1)
        AnalyticsLogger.itemGained(player, reward.item, reward.itemAmount or 1,
            Enum.AnalyticsEconomyTransactionType.TimedReward.Name, "DailyReward")
    else
        PlayerDataService.save(player)
    end

    local status = buildStatus(player, record)
    status.action       = "CLAIMED"
    status.scrapGranted = scrap   -- may differ from the table when a statue boosts it
    DailyRewardEvent:FireClient(player, status)
    return true, nil
end

function DailyRewardService.init()
    local lobby = workspace:FindFirstChild("Lobby")
    local booth = lobby and lobby:FindFirstChild(DailyRewardConfig.BOOTH_PART)
    local host  = booth and (booth:IsA("Model") and booth.PrimaryPart or booth)
    if not host then
        warn("DailyRewardService: no " .. DailyRewardConfig.BOOTH_PART .. " in Lobby; popup still works on join")
        return
    end

    local prompt                 = Instance.new("ProximityPrompt")
    prompt.Name                  = "DailyRewardPrompt"
    prompt.ActionText            = "Open"
    prompt.ObjectText            = "Daily Reward"
    prompt.KeyboardKeyCode       = Enum.KeyCode.E
    prompt.MaxActivationDistance = PlotConfig.VENDOR_PROMPT_DISTANCE
    prompt.HoldDuration          = PlotConfig.PROMPT_HOLD_DURATION
    prompt.RequiresLineOfSight   = false
    prompt.Parent                = host

    -- the prompt only opens the popup; claiming is a separate request
    prompt.Triggered:Connect(function(player : Player)
        DailyRewardService.sendStatus(player, true)
    end)
end

return DailyRewardService

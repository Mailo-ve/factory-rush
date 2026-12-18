         -- MatchManager.lua
-- Owns: GameState machine and full match lifecycle
-- Exposes: init
-- Coordinates: EconomyService, MachineService, PlayerDataService,
--              PlotManager, WinConditionManager
-- Does not: calculate money, handle machine purchases,
--           update UI directly, persist data itself

local Players               = game:GetService("Players")
local ReplicatedStorage     = game:GetService("ReplicatedStorage")
local ServerScriptService   = game:GetService("ServerScriptService")

local MatchConfig           = require(ReplicatedStorage.Shared.Config.MatchConfig)
local ScrapBoost = require(ReplicatedStorage.Shared.Util.ScrapBoost)
local DailyRewardConfig     = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)  -- Scrap's id and name
local GameState             = require(ReplicatedStorage.Shared.State.GameState)
local MatchEvent            = ReplicatedStorage.Shared.RemoteEvents.MatchEvent

local EconomyService        = require(ServerScriptService.Server.Services.EconomyService)
local MachineService        = require(ServerScriptService.Server.Services.MachineService)
local MatchStatsService     = require(ServerScriptService.Server.Services.MatchStatsService)
local OverdriveService      = require(ServerScriptService.Server.Services.OverdriveService)
local SabotageService       = require(ServerScriptService.Server.Services.SabotageService)
local OverclockService      = require(ServerScriptService.Server.Services.OverclockService)
local PlotManager           = require(ServerScriptService.Server.Managers.PlotManager)
local WinConditionManager   = require(ServerScriptService.Server.Managers.WinConditionManager)

local PlotSetup             = require(ServerScriptService.Server.Services.PlotSetup)
local FloorService          = require(ServerScriptService.Server.Services.FloorService)
local VictoryEffectService  = require(ServerScriptService.Server.Services.VictoryEffectService)
local MachineSpawnService   = require(ServerScriptService.Server.Services.MachineSpawnService)
local PadService            = require(ServerScriptService.Server.Services.PadService)

local ResourceService       = require(ServerScriptService.Server.Services.ResourceService)
local ModifierManager       = require(ServerScriptService.Server.Managers.ModifierManager)
local EventManager          = require(ServerScriptService.Server.Managers.EventManager)

local ParticipantService    = require(ServerScriptService.Server.Services.ParticipantService)
local BotManager            = require(ServerScriptService.Server.Managers.BotManager)
local StatueService         = require(ServerScriptService.Server.Services.StatueService)
local AnalyticsLogger = require(ServerScriptService.Server.Services.AnalyticsLogger)
local PlayerMilestones = require(ServerScriptService.Server.Services.PlayerMilestones)

local MatchManager = {}

-- ─────────────────────────────────────────
-- PRIVATE STATE
-- ─────────────────────────────────────────

local currentState      = GameState.WAITING
local countdownThread   = nil   -- task thread for pre-match countdown
local countdownEndsAt   = 0     -- os.clock() when the countdown finishes, for late joiners
local matchTimerThread  = nil   -- task thread for hard match time cap

-- Players currently in the match, keyed by UserId for fast lookup
-- { [userId] = player }
local activePlayers = {}

-- ─────────────────────────────────────────
-- PRIVATE HELPERS
-- ─────────────────────────────────────────

local function getActivePlayerCount() : number
    local count = 0
    for _ in pairs(activePlayers) do
        count = count + 1
    end
    return count
end

-- Bots never keep a match alive on their own
local function getActiveHumanCount() : number
    local count = 0
    for _, participant in pairs(activePlayers) do
        if ParticipantService.isHuman(participant) then
            count = count + 1
        end
    end
    return count
end

local function getInventoryService()
    return require(ServerScriptService.Server.Services.InventoryService)
end

local function getKeyMachineService()
    return require(ServerScriptService.Server.Services.KeyMachineService)
end

local function getCurrencyService()
    return require(ServerScriptService.Server.Services.CurrencyService)
end

local function getProgressionService()
    return require(ServerScriptService.Server.Services.ProgressionService)
end

local function getTitleService()
    return require(ServerScriptService.Server.Services.TitleService)
end

local function getLeaderboardService()
    return require(ServerScriptService.Server.Services.LeaderboardService)
end

local function getNotificationService()
    return require(ServerScriptService.Server.Services.NotificationService)
end

-- Returns a snapshot of activePlayers as an array
-- Snapshot is important: we iterate this while modifying activePlayers,
-- so we need a stable copy that won't change mid-loop
local function getActivePlayerSnapshot() : {Player}
    local snapshot = {}
    for _, player in pairs(activePlayers) do
        table.insert(snapshot, player)
    end
    return snapshot
end

-- Transitions to a new GameState and notifies all clients
local function transitionTo(newState : string, targetPlayers : {Player}?, extraPayload : {[string]: any}?)
    currentState = newState

    local payload = {
        action   = "STATE_CHANGED",
        newState = newState,
    }

    if newState == GameState.COUNTDOWN then
        local modifier = ModifierManager.getCurrentModifier()
        if modifier then
            payload.modifierName        = modifier.name
            payload.modifierDescription = modifier.description
        end
    end

    if extraPayload then
        for key, value in pairs(extraPayload) do
            payload[key] = value
        end
    end

    if targetPlayers then
        for _, player in ipairs(targetPlayers) do
            ParticipantService.fireClient(MatchEvent, player, payload)
        end
    else
        MatchEvent:FireAllClients(payload)
    end

    -- Anyone who queued during the match gets matched now that it is over
    if newState == GameState.WAITING then
        require(ServerScriptService.Server.Managers.QueueManager).onWaiting()
    end
end

-- Saves one player's data and removes them from all services
-- isWinner: true increments their savedWins before saving
-- finished: true when they were still in when the match ended (earns Scrap
--           and XP); false when they left mid-match
-- placement: { rank, participantCount } for finished players, nil otherwise
-- Called both during endMatch and when a player leaves mid-match
local function cleanupPlayer(player : Player, isWinner : boolean, finished : boolean, placement)
    local PlayerDataService = require(ServerScriptService.Server.Services.PlayerDataService)
    local data                  = PlayerDataService.get(player)

    MatchStatsService.removeParticipant(player)   -- no-op once the match summary printed

    if data and isWinner then
        data.savedWins = (data.savedWins or 0) + 1
        if data.savedWins % 5 == 0 then
            getInventoryService().grantItem(player, "DisasterKey", 1)
            AnalyticsLogger.itemGained(player, "DisasterKey", 1, Enum.AnalyticsEconomyTransactionType.Gameplay.Name, "WinMilestone")
        end
    end

    -- Scrap is added in memory here and persisted by the save below
    if data and finished and ParticipantService.isHuman(player) then
        local base   = isWinner and MatchConfig.SCRAP_FOR_WINNING or MatchConfig.SCRAP_FOR_FINISHING
        local amount = ScrapBoost.apply(math.floor(base * StatueService.getLockedMultiplier(player, "scrapMatchMultiplier")))
        getCurrencyService().add(player, DailyRewardConfig.CURRENCY_ID, amount)
        AnalyticsLogger.scrapGained(player, amount, Enum.AnalyticsEconomyTransactionType.Gameplay.Name,
            isWinner and "MatchWin" or "MatchFinish")
        getNotificationService().notify(player, "+" .. amount .. " " .. DailyRewardConfig.CURRENCY_NAME
            .. (isWinner and " for winning" or " for finishing the match"), "info", 5)
    end

    if finished then
        PlayerMilestones.fire("matchFinished", player, { isWinner = isWinner })
    end

    -- XP reads their machines, so this runs before MachineService.removePlayer
    if data and finished and placement then
        getProgressionService().awardMatch(player, {
            isWinner         = isWinner,
            rank             = placement.rank,
            participantCount = placement.participantCount,
        })
    else
        getProgressionService().forgetMatch(player)
    end

    -- read before EconomyService.removePlayer below forgets this match's money
    if data and ParticipantService.isHuman(player) then
        data.lifetimeEarned = (data.lifetimeEarned or 0) + EconomyService.getEarned(player)
        -- after wins and earnings are counted, so new titles show up now
        getTitleService().recordMatchResult(player, isWinner)
        getTitleService().refresh(player)
    end

    if data then
        PlayerDataService.save(player)
        getLeaderboardService().submit(player)
    end

    EconomyService.removePlayer(player)
    PadService.releaseAllPads(player)
    MachineSpawnService.removePlayer(player)
    MachineService.removePlayer(player)
    getKeyMachineService().removePlayer(player)
    StatueService.release(player)
    OverdriveService.removePlayer(player)
    SabotageService.removePlayer(player)
    OverclockService.removePlayer(player)
    activePlayers[player.UserId] = nil
end

-- ─────────────────────────────────────────
-- PRIVATE MATCH FLOW
-- ─────────────────────────────────────────

-- Ends the current match
-- winnerPlayer: the Player who triggered the win, nil if match timed out
local function endMatch(winnerPlayer : Player?)
    if currentState ~= GameState.PLAYING then return end

    -- bots stop deciding first, before their records are cleaned up below
    BotManager.stopBots()
    EconomyService.stopTick()
    PadService.stopDecayTick()
    WinConditionManager.stopChecking()
    ModifierManager.clearModifier()
    StatueService.stopReveals()   -- no statue appears after the match is over
    SabotageService.clearAll()    -- thaw everything and let frozen characters go
    OverclockService.clearAll()

    if matchTimerThread and coroutine.running() ~= matchTimerThread then
        task.cancel(matchTimerThread)
    end
    matchTimerThread = nil

    local finishedPlayers = getActivePlayerSnapshot()

    local standings = {}
    for _, player in ipairs(finishedPlayers) do
        table.insert(standings, {
            name   = player.DisplayName,
            earned = EconomyService.getEarned(player),
            userId = player.UserId,
        })
    end
    table.sort(standings, function(a, b) return a.earned > b.earned end)
    local rankByUserId = {}
    for rank, entry in ipairs(standings) do
        rankByUserId[entry.userId] = rank
    end
    MatchStatsService.finish(winnerPlayer)   -- reads money, so before cleanup

    local showcase = VictoryEffectService.getShowcase(winnerPlayer)   -- needs the winner's body, so before cleanup
    transitionTo(GameState.ENDING, finishedPlayers, { standings = standings, showcase = showcase })

    for _, player in ipairs(finishedPlayers) do
        local isWinner = winnerPlayer ~= nil and player.UserId == winnerPlayer.UserId
        cleanupPlayer(player, isWinner, true, {
            rank             = rankByUserId[player.UserId],
            participantCount = #standings,
        })
    end
    -- after cleanup: the Scrap reward above reads each player's locked statue
    StatueService.releaseAll()

    PlotManager.releaseAllPlots()
    PlotSetup.despawnAllPlots()
    ResourceService.stopSpawning()
    EventManager.stopEvents()
    BotManager.clearBots()

    -- the victory effect plays first, then the results get their full time
    local showcaseSeconds = showcase and showcase.seconds or 0
    task.delay(showcaseSeconds + MatchConfig.RESULTS_DURATION, function()
        for _, player in ipairs(finishedPlayers) do
            if ParticipantService.isHuman(player) and player.Parent then
                PlotSetup.teleportPlayerToLobby(player)
            end
        end
        transitionTo(GameState.WAITING)
    end)
end

-- small public getter, used by QueueManager's guard
function MatchManager.isPlayerInMatch(player : Player) : boolean
    return activePlayers[player.UserId] ~= nil
end

-- Initializes all systems and starts the match
-- Only callable from COUNTDOWN state
local function startMatch(players : {Player})
    if currentState ~= GameState.COUNTDOWN then return end

    for _, player in ipairs(players) do
        activePlayers[player.UserId] = player
    end

    PlotManager.initPlots(MatchConfig.PLOT_IDS)
    OverdriveService.clearAll()   -- everyone starts at level 0

    -- statues are locked now so a mid-match swap only affects the next match
    StatueService.lockForMatch(players)
    local plotsByUserId = {}

    for _, player in ipairs(players) do
        local plotId    = PlotManager.assignPlot(player)
        local plotModel = PlotSetup.spawnPlot(player, plotId)

        if plotModel then
            plotsByUserId[player.UserId] = plotModel
            MachineSpawnService.initPlayer(player, plotModel)
            -- bots get a body from BotManager instead of a teleport, and
            -- have no inventory, so they skip the key machine
            if ParticipantService.isHuman(player) then
                FloorService.applyToPlot(player, plotModel)
                PlotSetup.teleportPlayerToPlot(player, plotModel)
                getKeyMachineService().setupForPlayer(player, plotModel)
            end
        end

        EconomyService.initPlayer(player)
        MachineService.initPlayer(player)
        PadService.initPads(player)
    end

    transitionTo(GameState.PLAYING, players)

    MatchStatsService.begin(players)   -- every economy exists by now
    SabotageService.beginMatch(players)   -- starts the PvP lock clock
    getProgressionService().beginMatch(players)   -- starts the minutes-played clock
    for _, player in ipairs(players) do
        PlayerMilestones.fire("matchStarted", player)
    end
    for _, player in ipairs(players) do
        OverdriveService.sendState(player)   -- level 0 and the first price (bots are skipped)
    end
    EconomyService.startTick()
    PadService.startDecayTick()
    ResourceService.startSpawning()
    EventManager.startEvents()
    BotManager.startBots()
    StatueService.startReveals(plotsByUserId)

    -- Start win detection, passing endMatch as the callback
    -- WinConditionManager calls this when a player crosses WIN_CONDITION
    WinConditionManager.startChecking(players, function(winnerPlayer : Player)
        endMatch(winnerPlayer)
    end)

    -- Start the hard cap timer
    -- If nobody wins within MATCH_DURATION seconds, end the match anyway
    matchTimerThread = task.spawn(function()
        task.wait(MatchConfig.MATCH_DURATION)
        if currentState == GameState.PLAYING then
            warn("MatchManager: match time limit reached, forcing end")
            endMatch(nil)
        end
    end)
end

-- Starts the pre-match countdown
-- Only callable from WAITING state
function MatchManager.beginCountdown()
    if currentState ~= GameState.WAITING then return end

    local QueueManager = require(ServerScriptService.Server.Managers.QueueManager)
    local queuedAtStart = QueueManager.getQueueSnapshot()

    ModifierManager.rollModifier()
    countdownEndsAt = os.clock() + MatchConfig.COUNTDOWN_DURATION
    transitionTo(GameState.COUNTDOWN, queuedAtStart, { secondsLeft = MatchConfig.COUNTDOWN_DURATION })

    countdownThread = task.spawn(function()
        task.wait(MatchConfig.COUNTDOWN_DURATION)
        countdownThread = nil

        local queuedSnapshot = QueueManager.getQueueSnapshot()
        local botCount       = BotManager.getFillCount(#queuedSnapshot)

        if #queuedSnapshot >= 1 and #queuedSnapshot + botCount >= MatchConfig.MIN_PLAYERS then
            QueueManager.removePlayers(queuedSnapshot)
            local participants = table.clone(queuedSnapshot)
            for _, bot in ipairs(BotManager.createBots(botCount, queuedSnapshot)) do
                table.insert(participants, bot)
            end
            startMatch(participants)
        else
            warn("MatchManager: not enough players after countdown, resetting")
            transitionTo(GameState.WAITING)
        end
    end)
end

function MatchManager.isCountingDown() : boolean
    return currentState == GameState.COUNTDOWN
end

-- Someone queued mid-countdown: send the time actually left (and the
-- modifier) so their screen ends when the server starts the match
function MatchManager.notifyLateJoiner(player : Player)
    local payload = {
        action      = "STATE_CHANGED",
        newState    = GameState.COUNTDOWN,
        secondsLeft = math.max(math.ceil(countdownEndsAt - os.clock()), 0),
    }
    local modifier = ModifierManager.getCurrentModifier()
    if modifier then
        payload.modifierName        = modifier.name
        payload.modifierDescription = modifier.description
    end
    MatchEvent:FireClient(player, payload)
end

-- ─────────────────────────────────────────
-- PLAYER LIFECYCLE
-- ─────────────────────────────────────────

local function onPlayerRemoving(player : Player)
    if not activePlayers[player.UserId] then return end

    if currentState == GameState.PLAYING then
        cleanupPlayer(player, false, false)
        PlotManager.releasePlot(player)

        -- end when no humans are left, or when only one participant is
        -- left (a lone human with no bots has no one to race)
        if getActiveHumanCount() == 0 or getActivePlayerCount() <= 1 then
            warn("MatchManager: too few players remain, ending match")
            endMatch(nil)
        end
    else
        activePlayers[player.UserId] = nil
    end
end


-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Boots MatchManager and connects all player lifecycle events
-- Called once by Main.server.lua at server startup
function MatchManager.init()

    Players.PlayerRemoving:Connect(onPlayerRemoving)

end

-- Returns the current GameState string
-- Read-only — only MatchManager writes to currentState
function MatchManager.getCurrentState() : string
    return currentState
end

return MatchManager
-- UIService.lua
-- Owns: the match-flow screens: lobby status, match HUD (money, timer,
--       standings, event banner), the machine panel, the end screen, and
--       notifications
-- Listens to server RemoteEvents and updates those screens
-- Does not: fire RemoteEvents, make game decisions, or store
--           authoritative state (the server's messages are the truth)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")
local StarterGui        = game:GetService("StarterGui")
local TweenService      = game:GetService("TweenService")

local GameState     = require(ReplicatedStorage.Shared.State.GameState)
local UIConfig      = require(ReplicatedStorage.Shared.Config.UIConfig)
local MatchConfig   = require(ReplicatedStorage.Shared.Config.MatchConfig)
local TitleConfig = require(ReplicatedStorage.Shared.Config.TitleConfig)
local UpgradeConfig = require(ReplicatedStorage.Shared.Config.UpgradeConfig)
local UITheme       = require(script.Parent.Parent.UITheme)
local ScreenManager = require(script.Parent.ScreenManager)

local EconomyEvent     = ReplicatedStorage.Shared.RemoteEvents.EconomyEvent
local LeaderboardEvent = ReplicatedStorage.Shared.RemoteEvents.LeaderboardEvent
local MatchEvent       = ReplicatedStorage.Shared.RemoteEvents.MatchEvent
local NotifyEvent      = ReplicatedStorage.Shared.RemoteEvents.NotifyEvent
local QueueEvent       = ReplicatedStorage.Shared.RemoteEvents.QueueEvent

local COLORS = UITheme.COLORS

local UIService = {}

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- UI references, filled by collectUIReferences()
local ui = {}

local queued          = false
local countdownThread = nil
local matchTimerThread = nil
local eventBannerThread = nil
local noticeThread    = nil
local showcaseThread  = nil   -- opens the results once the victory effect is done

-- ─────────────────────────────────────────
-- FORMATTING
-- ─────────────────────────────────────────

-- 1000 -> "$1,000"
local function formatMoney(amount : number) : string
    local digits = tostring(math.floor(amount))
    local formatted = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if formatted:sub(1, 1) == "," then
        formatted = formatted:sub(2)
    end
    return UIConfig.CURRENCY_SYMBOL .. formatted
end

-- 1500 -> "$1.5k", 2000000 -> "$2M", for tight spaces
local function formatShort(amount : number) : string
    if amount >= 1e6 then return string.format("%s%gM", UIConfig.CURRENCY_SYMBOL, math.floor(amount / 1e4) / 100) end
    if amount >= 1e3 then return string.format("%s%gk", UIConfig.CURRENCY_SYMBOL, math.floor(amount / 100) / 10) end
    return UIConfig.CURRENCY_SYMBOL .. math.floor(amount)
end

local function formatClock(seconds : number) : string
    seconds = math.max(0, math.floor(seconds))
    return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function stopThread(thread)
    if thread and coroutine.running() ~= thread then
        task.cancel(thread)
    end
end

-- ─────────────────────────────────────────
-- LOBBY STATUS
-- ─────────────────────────────────────────

local function setLobbyStatus(title : string, subtitle : string, titleColor : Color3?)
    ui.statusTitle.Text = title
    ui.statusTitle.TextColor3 = titleColor or COLORS.text
    ui.statusSubtitle.Text = subtitle
end

local function showIdleStatus()
    setLobbyStatus("PLAY", "Step into the PLAY gate to join the next match", COLORS.amber)
end

-- Relabels the queue gate's prompt for this player only. A property set
-- on the client does not replicate, so everyone sees their own label;
-- pressing it still goes to the server, which decides join or leave.
local function setQueuePromptLabel(isQueued : boolean)
    local lobby  = workspace:FindFirstChild("Lobby")
    local area   = lobby and lobby:FindFirstChild("QueueArea")
    local prompt = area and area:FindFirstChildWhichIsA("ProximityPrompt")
    if prompt then
        prompt.ActionText = isQueued and "Leave Queue" or "Join Queue"
    end
end

local function stopCountdownDisplay()
    stopThread(countdownThread)
    countdownThread = nil
end

-- secondsLeft comes from the server (late joiners get less than the full time)
local function startCountdownDisplay(modifierText : string, secondsLeft : number?)
    stopCountdownDisplay()
    countdownThread = task.spawn(function()
        local from = if type(secondsLeft) == "number" then secondsLeft else MatchConfig.COUNTDOWN_DURATION
        for remaining = from, 0, -1 do
            setLobbyStatus("MATCH STARTS IN " .. remaining, modifierText, COLORS.tesla)
            task.wait(1)
        end
    end)
end

-- ─────────────────────────────────────────
-- MATCH HUD
-- ─────────────────────────────────────────

local function onMoneyUpdated(payload)
    ui.moneyLabel.Text = formatMoney(payload.newBalance)
    ui.incomeLabel.Text = "+" .. formatMoney(payload.currentIncome) .. " " .. UIConfig.INCOME_LABEL
    -- the bar tracks earnings, which is what wins (spending does not move it back)
    local progress = math.clamp((payload.earned or 0) / MatchConfig.WIN_CONDITION, 0, 1)
    ui.goalFill.Size = UDim2.new(progress, 0, 1, 0)
end

-- "+$X" that rises out of the money label and fades: a one-off pickup or
-- reward (MONEY_GAINED). Placed just past the end of the money text.
local function showMoneyGain(amount : number)
    local label = ui.moneyLabel
    if not label or not label.Parent then return end

    local gain = Instance.new("TextLabel")
    gain.Name = "MoneyGain"
    gain.BackgroundTransparency = 1
    gain.Font = label.Font
    gain.TextSize = 22
    gain.TextColor3 = COLORS.amber
    gain.TextStrokeTransparency = 0.4
    gain.TextXAlignment = Enum.TextXAlignment.Left
    gain.Text = "+" .. formatMoney(amount)
    gain.Size = UDim2.new(0, 160, 0, 26)
    local startX = label.Position.X.Offset + label.TextBounds.X + 10
    gain.Position = UDim2.new(label.Position.X.Scale, startX, label.Position.Y.Scale, label.Position.Y.Offset + 2)
    gain.ZIndex = label.ZIndex + 1
    gain.Parent = label.Parent

    local rise = TweenInfo.new(UIConfig.MONEY_GAIN_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    local tween = TweenService:Create(gain, rise, {
        Position = gain.Position - UDim2.new(0, 0, 0, 18),
        TextTransparency = 1,
        TextStrokeTransparency = 1,
    })
    tween.Completed:Connect(function()
        gain:Destroy()
    end)
    tween:Play()
end

-- Counts the match clock down on the client from the shared duration.
-- Display only: the server ends the match on its own timer.
local function startMatchTimer()
    stopThread(matchTimerThread)
    local startedAt = os.clock()
    matchTimerThread = task.spawn(function()
        while true do
            local elapsed = os.clock() - startedAt
            ui.timerLabel.Text = formatClock(MatchConfig.MATCH_DURATION - elapsed)
            local accelerated = elapsed >= MatchConfig.ACCELERATOR_START
            ui.timerLabel.TextColor3 = accelerated and COLORS.danger or COLORS.text
            if accelerated then
                ui.goalLabel.Text = "INCOME x" .. MatchConfig.ACCELERATOR_MULTIPLIER
                ui.goalLabel.TextColor3 = COLORS.amber
            else
                ui.goalLabel.Text = "EARN " .. formatShort(MatchConfig.WIN_CONDITION)
                ui.goalLabel.TextColor3 = COLORS.subtext
            end
            task.wait(0.5)
        end
    end)
end

-- A player's title as a small colored RichText tag, or "" (bots have none)
local function titleTag(userId : number?, size : number) : string
    local p = userId and Players:GetPlayerByUserId(userId)
    local title = p and p:GetAttribute("Title")
    if not title then return "" end
    local color = TitleConfig.TIER_COLORS[p:GetAttribute("TitleTier")] or COLORS.amber
    return string.format('  <font size="%d" color="#%s">%s</font>', size, color:ToHex(), string.upper(title))
end

local function onLeaderboardUpdated(payload)
    for _, child in ipairs(ui.leaderboard:GetChildren()) do
        if child:IsA("Frame") and child ~= ui.leaderboardTemplate then
            child:Destroy()
        end
    end

    for rank, entry in ipairs(payload.players) do
        if rank > UIConfig.LEADERBOARD_MAX_ENTRIES then break end
        local row = ui.leaderboardTemplate:Clone()
        row.Name = "Entry" .. rank
        row.LayoutOrder = rank
        row.Rank.Text = tostring(rank)
        row.NameLabel.RichText = true
        row.NameLabel.Text = entry.name .. titleTag(entry.userId, 10)
        row.Money.Text = formatShort(entry.earned or 0)
        if entry.userId == player.UserId then
            row.BackgroundTransparency = 0.2   -- your own row stands out
            row.Rank.TextColor3 = COLORS.tesla
        end
        row.Visible = true
        row.Parent = ui.leaderboard
    end
end

-- The Roblox player list sits in the top-right corner, where the match
-- standings go. Hide it during a match and bring it back in the lobby
-- (where it shows Level and Wins).
local function setPlayerListVisible(visible : boolean)
    pcall(function()
        StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, visible)
    end)
end

-- ─────────────────────────────────────────
-- EVENT BANNER
-- ─────────────────────────────────────────

local function stopEventBannerTimer()
    stopThread(eventBannerThread)
    eventBannerThread = nil
end

-- color tints the title and edge; the card stays the theme's dark panel.
-- duration nil means it stays up until something hides it.
local function showEventBanner(title : string, subtitle : string, color : Color3, duration : number?)
    stopEventBannerTimer()
    ui.bannerTitle.Text = title
    ui.bannerTitle.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.3)   -- brighter, readable on dark
    ui.bannerStroke.Color = color
    ui.bannerSubtitle.Text = subtitle
    ui.banner.Visible = true

    if duration then
        eventBannerThread = task.delay(duration, function()
            eventBannerThread = nil
            ui.banner.Visible = false
        end)
    end
end

local function hideEventBanner()
    stopEventBannerTimer()
    ui.banner.Visible = false
end

-- Banner whose subtitle ends in a live seconds countdown. It stays up at
-- 0s; the server's next message replaces or hides it.
local function showCountdownBanner(title : string, subtitle : string, color : Color3, seconds : number)
    showEventBanner(title, subtitle, color, nil)
    eventBannerThread = task.spawn(function()
        for remaining = seconds, 0, -1 do
            ui.bannerSubtitle.Text = subtitle .. " " .. remaining .. "s"
            task.wait(1)
        end
        eventBannerThread = nil
    end)
end

local function showEventAnnouncement(eventName : string, description : string, countdown : number)
    showEventBanner(eventName .. "!", description, COLORS.danger, nil)
    eventBannerThread = task.spawn(function()
        for remaining = countdown, 1, -1 do
            ui.bannerSubtitle.Text = description .. " (" .. remaining .. "s)"
            task.wait(1)
        end
        eventBannerThread = nil
        ui.banner.Visible = false
    end)
end

local EVENT_COLORS = {
    blackout = Color3.fromRGB(200, 160, 60),
    good     = COLORS.success,
    danger   = COLORS.danger,
}

local function onWorldEvent(payload : {[string]: any})
    local action = payload.action

    if action == "EVENT_ANNOUNCE" then
        showEventAnnouncement(payload.eventName, payload.description, payload.countdown)

    elseif action == "BLACKOUT_START" then
        showEventBanner("POWER OUTAGE", "Find the generators and hold E to restore power.", EVENT_COLORS.blackout, nil)

    elseif action == "BLACKOUT_END" then
        hideEventBanner()

    elseif action == "BLACKOUT_SUPPLY_FIXED" then
        showEventBanner("GENERATOR " .. payload.supply .. " RESTORED",
            payload.playerName .. " earned" .. payload.rewardText, EVENT_COLORS.good, 4)

    elseif action == "FLOOR_IS_LAVA_START" then
        showEventBanner("FLOOR IS LAVA", "Stay off the ground. Get onto a pad or machine!", EVENT_COLORS.danger, nil)

    elseif action == "FLOOR_IS_LAVA_END" then
        hideEventBanner()

    elseif action == "EVACUATION_START" then
        showCountdownBanner("EVACUATE", "Get to the flashing safe zone! Lockdown in", EVENT_COLORS.danger, payload.evacuateTime)

    elseif action == "EVACUATION_LOCKDOWN" then
        showCountdownBanner("LOCKDOWN", "Anyone outside the safe zone is eliminated! Ends in", EVENT_COLORS.danger, payload.remaining)

    elseif action == "EVACUATION_END" then
        hideEventBanner()
    end
end

-- ─────────────────────────────────────────
-- STATE CHANGES
-- ─────────────────────────────────────────

local function onStateChanged(payload)
    local newState = payload.newState
    stopCountdownDisplay()

    if newState == GameState.COUNTDOWN then
        local modifier = payload.modifierName
            and (payload.modifierName .. ": " .. payload.modifierDescription)
            or "Get ready"
        startCountdownDisplay(modifier, payload.secondsLeft)

    elseif newState == GameState.PLAYING then
        queued = false
        setQueuePromptLabel(false)
        ScreenManager.closeAll()   -- no lobby window stays open on the field
        ui.lobbyStatus.Enabled = false
        hideEventBanner()
        ui.hud.Enabled = true
        setPlayerListVisible(false)
        startMatchTimer()

    elseif newState == GameState.ENDING then
        ScreenManager.closeAll()
        stopThread(matchTimerThread)
        hideEventBanner()
        ui.hud.Enabled = false
        stopThread(showcaseThread)
        if type(payload.showcase) == "table" then
            showcaseThread = task.delay(payload.showcase.seconds, function()
                showcaseThread = nil
                ui.winScreen.Enabled = true
            end)
        else
            ui.winScreen.Enabled = true
        end
        local standings = payload.standings or {}
        for i, row in ipairs(ui.standingsRows) do
            local entry = standings[i]
            row.Visible = entry ~= nil
            if entry then
                row.RichText = true
                row.Text = i .. ".  " .. entry.name .. titleTag(entry.userId, 12) .. "   " .. formatShort(entry.earned or 0) .. " earned"
                row.TextColor3 = entry.userId == player.UserId and COLORS.tesla or COLORS.text
            end
        end

    elseif newState == GameState.WAITING then
        stopThread(matchTimerThread)
        stopThread(showcaseThread)
        ui.hud.Enabled = false
        ui.winScreen.Enabled = false
        ui.lobbyStatus.Enabled = true
        setPlayerListVisible(true)
        if queued then
            setLobbyStatus("IN QUEUE", "Next match starts soon...", COLORS.tesla)
        else
            showIdleStatus()
        end
    end
end

local function onGameWon(payload)
    if payload.winnerName then
        ui.winLabel.Text = string.upper(payload.winnerName) .. " " .. string.upper(UIConfig.WIN_MESSAGE)
        ui.winDetail.Text = "Earned " .. formatMoney(payload.winnerMoney)
    else
        -- no winner name means the match hit its time limit
        ui.winLabel.Text = "TIME'S UP"
        ui.winDetail.Text = "Nobody earned " .. formatShort(MatchConfig.WIN_CONDITION) .. " this time."
    end
end

local function onQueueStatus(payload)
    if type(payload) ~= "table" then return end

    if payload.action == "QUEUE_JOINED" then
        queued = true
        setQueuePromptLabel(true)
        setLobbyStatus("IN QUEUE", "Next match starts soon...", COLORS.tesla)

    elseif payload.action == "QUEUE_UPDATE" then
        -- a running countdown owns the card until it ends
        if countdownThread then return end
        -- bots fill empty plots, so nobody ever waits on more players
        setLobbyStatus("IN QUEUE  " .. payload.count .. " / " .. payload.max,
            "Next match starts soon...", COLORS.tesla)

    elseif payload.action == "QUEUE_LEFT" then
        queued = false
        setQueuePromptLabel(false)
        showIdleStatus()
    end
end

-- ─────────────────────────────────────────
-- NOTIFICATIONS
-- ─────────────────────────────────────────

local NOTICE_EDGE = {
    error   = COLORS.danger,
    info    = COLORS.edge,
    success = COLORS.success,
}

local function onNotify(payload)
    if type(payload) ~= "table" or not payload.text then return end
    stopThread(noticeThread)

    local edge = NOTICE_EDGE[payload.kind] or NOTICE_EDGE.info
    ui.noticeStroke.Color = edge
    ui.noticeLabel.TextColor3 = payload.kind == "error" and COLORS.danger or COLORS.text
    ui.noticeLabel.Text = payload.text
    ui.noticeToast.Enabled = true

    noticeThread = task.delay(payload.duration or 2.5, function()
        noticeThread = nil
        ui.noticeToast.Enabled = false
    end)
end

-- ─────────────────────────────────────────
-- SETUP
-- ─────────────────────────────────────────

local function connectEvents()
    EconomyEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" then return end
        if payload.action == "MONEY_UPDATED" then
            onMoneyUpdated(payload)
        elseif payload.action == "MONEY_GAINED" and type(payload.amount) == "number" then
            showMoneyGain(payload.amount)
        end
    end)

    LeaderboardEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.action == "UPDATED" then
            onLeaderboardUpdated(payload)
        end
    end)

    MatchEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" then return end
        if payload.action == "STATE_CHANGED" then
            onStateChanged(payload)
        elseif payload.action == "GAME_WON" then
            onGameWon(payload)
        else
            onWorldEvent(payload)
        end
    end)

    QueueEvent.OnClientEvent:Connect(onQueueStatus)
    NotifyEvent.OnClientEvent:Connect(onNotify)
end

-- Looks up every piece UIBuilder made. The names must match UIBuilder.
local function collectUIReferences()
    ui.lobbyStatus    = playerGui:WaitForChild("LobbyStatus")
    local statusCard  = ui.lobbyStatus:WaitForChild("Card")
    ui.statusTitle    = statusCard:WaitForChild("Title")
    ui.statusSubtitle = statusCard:WaitForChild("Subtitle")

    ui.hud = playerGui:WaitForChild("HUD")
    local stack = ui.hud:WaitForChild("TopCenter")
    local moneyCard = stack:WaitForChild("MoneyCard")
    ui.moneyLabel  = moneyCard:WaitForChild("MoneyLabel")
    ui.incomeLabel = moneyCard:WaitForChild("IncomeLabel")
    ui.timerLabel  = moneyCard:WaitForChild("TimerLabel")
    ui.goalLabel   = moneyCard:WaitForChild("GoalLabel")
    ui.goalFill    = moneyCard:WaitForChild("GoalBar"):WaitForChild("Fill")

    ui.banner         = stack:WaitForChild("EventBanner")
    ui.bannerTitle    = ui.banner:WaitForChild("Title")
    ui.bannerSubtitle = ui.banner:WaitForChild("Subtitle")
    ui.bannerStroke   = ui.banner:FindFirstChildOfClass("UIStroke")

    ui.leaderboard         = ui.hud:WaitForChild("Leaderboard")
    ui.leaderboardTemplate = ui.leaderboard:WaitForChild("EntryTemplate")

    ui.winScreen = playerGui:WaitForChild("WinScreen")
    local winCard = ui.winScreen:WaitForChild("Overlay"):WaitForChild("Card")
    ui.winLabel  = winCard:WaitForChild("WinLabel")
    ui.winDetail = winCard:WaitForChild("WinDetail")
    ui.standingsRows = {}
    local standingsList = winCard:WaitForChild("StandingsList")
    for i = 1, 8 do
        ui.standingsRows[i] = standingsList:WaitForChild("Row" .. i)
    end

    ui.machinePanel = playerGui:WaitForChild("MachinePanel")
    local machineCard = ui.machinePanel:WaitForChild("Overlay"):WaitForChild("Card")
    local machineBody = machineCard:WaitForChild("Body")
    ui.statsMachineTypeLabel   = machineBody:WaitForChild("MachineTypeLabel")
    ui.statsUpgradeBranchA     = machineBody:WaitForChild("UpgradeBranchA")
    ui.statsUpgradeBranchB     = machineBody:WaitForChild("UpgradeBranchB")
    ui.statsUpgradeStatusLabel = machineBody:WaitForChild("UpgradeStatusLabel")
    ui.statsCloseButton        = machineCard:WaitForChild("CloseButton")

    ui.noticeToast  = playerGui:WaitForChild("NoticeToast")
    local noticeCard = ui.noticeToast:WaitForChild("Card")
    ui.noticeLabel  = noticeCard:WaitForChild("Label")
    ui.noticeStroke = noticeCard:FindFirstChildOfClass("UIStroke")
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

function UIService.init()
    collectUIReferences()
    ScreenManager.register("MachinePanel", ui.machinePanel)
    ui.statsCloseButton.Activated:Connect(function()
        ScreenManager.close("MachinePanel")
    end)
    connectEvents()
    showIdleStatus()
end

-- Shows the machine panel with its upgrade options.
-- isUpgraded: true hides the buttons and shows a status line instead.
-- PadController connects the buttons (see getStatsPanelButtons).
function UIService.showStatsPanel(machineType : string, isUpgraded : boolean, lockedBranch : string?)
    local upgradeConfig = UpgradeConfig[machineType]
    ui.statsMachineTypeLabel.Text = string.upper(machineType)

    if isUpgraded then
        ui.statsUpgradeBranchA.Visible = false
        ui.statsUpgradeBranchB.Visible = false
        ui.statsUpgradeStatusLabel.Visible = true
        ui.statsUpgradeStatusLabel.Text = "UPGRADED"
    else
        ui.statsUpgradeStatusLabel.Visible = false
        local showA = not lockedBranch or lockedBranch == "A"
        local showB = not lockedBranch or lockedBranch == "B"
        ui.statsUpgradeBranchA.Visible = showA
        ui.statsUpgradeBranchB.Visible = showB

        if upgradeConfig then
            for branch, button in pairs({ A = ui.statsUpgradeBranchA, B = ui.statsUpgradeBranchB }) do
                local def = upgradeConfig[branch]
                button.Text = def.name .. "\n" .. def.description .. "\n" .. formatMoney(upgradeConfig.cost)
            end
        end
    end

    ScreenManager.open("MachinePanel")
end

function UIService.hideStatsPanel()
    ScreenManager.close("MachinePanel")
end

-- The panel's buttons, so PadController can connect upgrade requests
function UIService.getStatsPanelButtons()
    return {
        branchA = ui.statsUpgradeBranchA,
        branchB = ui.statsUpgradeBranchB,
        close   = ui.statsCloseButton,
    }
end

return UIService

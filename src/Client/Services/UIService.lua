-- UIService.lua
-- Owns: all UI state and rendering
-- Listens to all server RemoteEvents and updates UI accordingly
-- Does not: fire RemoteEvents, make game decisions,
--           store authoritative state

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

local GameState         = require(ReplicatedStorage.Shared.State.GameState)
local UIConfig          = require(ReplicatedStorage.Shared.Config.UIConfig)
local EconomyEvent      = ReplicatedStorage.Shared.RemoteEvents.EconomyEvent
local LeaderboardEvent  = ReplicatedStorage.Shared.RemoteEvents.LeaderboardEvent
local MatchEvent        = ReplicatedStorage.Shared.RemoteEvents.MatchEvent
local NotifyEvent       = ReplicatedStorage.Shared.RemoteEvents.NotifyEvent

local QueueEvent = ReplicatedStorage.Shared.RemoteEvents.QueueEvent

local UpgradeConfig = require(ReplicatedStorage.Shared.Config.UpgradeConfig)

local UIService = {}

local MatchConfig = require(ReplicatedStorage.Shared.Config.MatchConfig)
local countdownThread = nil

-- ─────────────────────────────────────────
-- PRIVATE STATE
-- ─────────────────────────────────────────

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- UI element references — populated in init()
-- All names must match exactly what is built in Studio
local ui = {
    -- HUD elements
    moneyLabel      = nil,  -- TextLabel showing current balance
    incomeLabel     = nil,  -- TextLabel showing currentIncome per tick
    shopPanel       = nil,  -- Frame containing machine buy buttons
    upgradePanel    = nil,  -- Frame containing upgrade branch buttons

    -- Leaderboard elements
    leaderboardFrame    = nil,  -- Frame containing leaderboard entries
    leaderboardTemplate = nil,  -- Template TextLabel cloned per entry

    -- Full-screen panels
    waitingScreen   = nil,  -- shown during WAITING
    countdownScreen = nil,  -- shown during COUNTDOWN
    countdownLabel  = nil,  -- TextLabel showing countdown number
    hudScreen       = nil,  -- shown during PLAYING
    winScreen       = nil,  -- shown during ENDING
    winLabel        = nil,  -- TextLabel showing winner name and money
}

-- ─────────────────────────────────────────
-- PRIVATE HELPERS
-- ─────────────────────────────────────────

-- Formats a number as a readable money string
-- 1000 → "$1,000"   1000000 → "$1,000,000"
local function formatMoney(amount : number) : string
    local formatted = tostring(math.floor(amount))
    local result    = ""
    local length    = #formatted

    for i = 1, length do
        if i > 1 and (length - i + 1) % 3 == 0 then
            result = result .. ","
        end
        result = result .. string.sub(formatted, i, i)
    end

    return UIConfig.CURRENCY_SYMBOL .. result
end

-- Hides all full-screen panels
-- Called before showing the correct one for the current state
local function hideAllScreens()
    if ui.waitingScreen   then ui.waitingScreen.Enabled   = false end
    if ui.countdownScreen then ui.countdownScreen.Enabled = false end
    if ui.hudScreen       then ui.hudScreen.Enabled       = false end
    if ui.winScreen       then ui.winScreen.Enabled       = false end
end

-- ─────────────────────────────────────────
-- PRIVATE EVENT HANDLERS
-- ─────────────────────────────────────────

-- Called when server fires EconomyEvent(MONEY_UPDATED)
-- Updates the player's money and income labels
local function onMoneyUpdated(payload)
    if not payload or type(payload) ~= "table" then return end

    if ui.moneyLabel then
        ui.moneyLabel.Text = formatMoney(payload.newBalance)
    end

    if ui.incomeLabel then
        ui.incomeLabel.Text = formatMoney(payload.currentIncome)
            .. " " .. UIConfig.INCOME_LABEL
    end
end

-- Called when server fires LeaderboardEvent(UPDATED)
-- Rebuilds the leaderboard UI from the sorted player array
local function onLeaderboardUpdated(payload)
    if not payload or type(payload) ~= "table" then return end
    if not ui.leaderboardFrame or not ui.leaderboardTemplate then return end

    -- Clear existing entries (except the template itself)
    for _, child in ipairs(ui.leaderboardFrame:GetChildren()) do
        if child ~= ui.leaderboardTemplate and child:IsA("TextLabel") then
            child:Destroy()
        end
    end

    -- Rebuild from sorted payload
    for rank, entry in ipairs(payload.players) do
        local label = ui.leaderboardTemplate:Clone()
        label.Text    = rank .. ". " .. entry.name .. "  " .. formatMoney(entry.money)
        label.Visible = true
        label.Parent  = ui.leaderboardFrame
    end
end

local function stopCountdownDisplay()
    if countdownThread then
        task.cancel(countdownThread)
        countdownThread = nil
    end
end

local function startCountdownDisplay()
    stopCountdownDisplay()
    countdownThread = task.spawn(function()
        local remaining = MatchConfig.COUNTDOWN_DURATION
        while remaining > 0 do
            if ui.countdownLabel then ui.countdownLabel.Text = tostring(remaining) end
            task.wait(1)
            remaining -= 1
        end
        if ui.countdownLabel then ui.countdownLabel.Text = "0" end
    end)
end

-- Relabels the queue gate's prompt for this player only. A property set
-- on the client does not replicate, so everyone sees their own label;
-- pressing it still goes to the server, which decides join or leave.
local function setQueuePromptLabel(queued : boolean)
    local lobby  = workspace:FindFirstChild("Lobby")
    local area   = lobby and lobby:FindFirstChild("QueueArea")
    local prompt = area and area:FindFirstChildWhichIsA("ProximityPrompt")
    if prompt then
        prompt.ActionText = queued and "Leave Queue" or "Join Queue"
    end
end

-- Called when server fires MatchEvent(STATE_CHANGED)
-- Shows the correct full-screen panel for the new state
local function onStateChanged(payload)
    if not payload or type(payload) ~= "table" then return end
    hideAllScreens()
    stopCountdownDisplay()
    local newState = payload.newState

    if newState == GameState.COUNTDOWN then
        if ui.countdownScreen then ui.countdownScreen.Enabled = true end
        if ui.modifierLabel then
            if payload.modifierName then
                ui.modifierLabel.Text = payload.modifierName .. ": " .. payload.modifierDescription
            else
                ui.modifierLabel.Text = ""
            end
        end
        startCountdownDisplay() 
    elseif newState == GameState.PLAYING then
        if ui.hudScreen then ui.hudScreen.Enabled = true end
        setQueuePromptLabel(false)   -- the match start took us out of the queue
    elseif newState == GameState.ENDING then
        if ui.winScreen then ui.winScreen.Enabled = true end
        if ui.standingsRows and payload.standings then
            for i, row in ipairs(ui.standingsRows) do
                local entry = payload.standings[i]
                if entry then
                    row.Text    = i .. ". " .. entry.name .. " — $" .. entry.money
                    row.Visible = true
                else
                    row.Visible = false
                end
            end
        end
    end
end

-- Called when server fires MatchEvent(GAME_WON)
-- Displays the win screen with winner information
local function onGameWon(payload)
    if not payload or type(payload) ~= "table" then return end

    hideAllScreens()

    if ui.winScreen then ui.winScreen.Enabled = true end

    if ui.winLabel then
        if payload.winnerName then
            ui.winLabel.Text = payload.winnerName
                .. " " .. UIConfig.WIN_MESSAGE
                .. "\n" .. formatMoney(payload.winnerMoney)
        else
            -- nil winnerName means match ended by timeout
            ui.winLabel.Text = "Time's up!\nNo winner this match."
        end
    end
end

-- ─────────────────────────────────────────
-- PRIVATE SETUP
-- ─────────────────────────────────────────

local function onQueueStatus(payload)
    if not payload or type(payload) ~= "table" then return end

    if payload.action == "QUEUE_JOINED" then
        if ui.waitingScreen then ui.waitingScreen.Enabled = true end
        setQueuePromptLabel(true)

    elseif payload.action == "QUEUE_UPDATE" then
        if ui.waitingScreen then ui.waitingScreen.Enabled = true end
        if ui.waitingSubtitle then
            ui.waitingSubtitle.Text = payload.count .. " / " .. payload.max
                .. " players — need " .. payload.needed .. " to start"
        end

    elseif payload.action == "QUEUE_LEFT" then
        if ui.waitingScreen then ui.waitingScreen.Enabled = false end
        setQueuePromptLabel(false)
    end
end

local eventBannerThread = nil

local function stopEventBannerTimer()
    if eventBannerThread then
        task.cancel(eventBannerThread)
        eventBannerThread = nil
    end
end

-- duration nil means "stays up until something explicitly hides it"
local function showEventBanner(title : string, subtitle : string, color : Color3, duration : number?)
    stopEventBannerTimer()

    if ui.eventBannerCard then ui.eventBannerCard.BackgroundColor3 = color end
    if ui.eventBannerTitle then ui.eventBannerTitle.Text = title end
    if ui.eventBannerSubtitle then ui.eventBannerSubtitle.Text = subtitle end
    if ui.eventBanner then ui.eventBanner.Enabled = true end

    if duration then
        eventBannerThread = task.delay(duration, function()
            eventBannerThread = nil
            if ui.eventBanner then ui.eventBanner.Enabled = false end
        end)
    end
end

local function hideEventBanner()
    stopEventBannerTimer()
    if ui.eventBanner then ui.eventBanner.Enabled = false end
end

-- Banner whose subtitle ends in a live "(Ns)" countdown. It stays up at
-- 0s; the server's next message replaces or hides it.
local function showCountdownBanner(title : string, subtitle : string, color : Color3, seconds : number)
    showEventBanner(title, subtitle, color, nil)

    eventBannerThread = task.spawn(function()
        local remaining = seconds
        while remaining >= 0 do
            if ui.eventBannerSubtitle then
                ui.eventBannerSubtitle.Text = subtitle .. " " .. remaining .. "s"
            end
            task.wait(1)
            remaining -= 1
        end
        eventBannerThread = nil
    end)
end

local function showEventAnnouncement(eventName : string, description : string, countdown : number)
    stopEventBannerTimer()
    if ui.eventBannerCard then ui.eventBannerCard.BackgroundColor3 = Color3.fromRGB(120, 40, 40) end
    if ui.eventBannerTitle then ui.eventBannerTitle.Text = eventName .. "!" end

    eventBannerThread = task.spawn(function()
        local remaining = countdown
        while remaining > 0 do
            if ui.eventBannerSubtitle then
                ui.eventBannerSubtitle.Text = description .. " (" .. remaining .. "s)"
            end
            if ui.eventBanner then ui.eventBanner.Enabled = true end
            task.wait(1)
            remaining -= 1
        end
        eventBannerThread = nil
        if ui.eventBanner then ui.eventBanner.Enabled = false end
    end)
end

local function onWorldEvent(payload : {[string]: any})
    local action = payload.action

    if action == "EVENT_ANNOUNCE" then
        showEventAnnouncement(payload.eventName, payload.description, payload.countdown)

    elseif action == "BLACKOUT_START" then
        showEventBanner("Power Outage",
            "Find the generators and hold E to restore power...",
            Color3.fromRGB(70, 55, 20), nil)

    elseif action == "BLACKOUT_END" then
        hideEventBanner()

    elseif action == "BLACKOUT_SUPPLY_FIXED" then
        showEventBanner(
            "Generator " .. payload.supply .. " Restored!",
            payload.playerName .. " earned" .. payload.rewardText,
            Color3.fromRGB(40, 110, 60), 4
        )

    elseif action == "FLOOR_IS_LAVA_START" then
        showEventBanner("FLOOR IS LAVA",
            "Stay off the ground — get to a pad or machine!",
            Color3.fromRGB(150, 40, 20), nil)

    elseif action == "FLOOR_IS_LAVA_END" then
        hideEventBanner()

    elseif action == "EVACUATION_START" then
        showCountdownBanner("EVACUATE",
            "Get to the flashing safe zone! Lockdown in",
            Color3.fromRGB(150, 40, 20), payload.evacuateTime)

    elseif action == "EVACUATION_LOCKDOWN" then
        showCountdownBanner("LOCKDOWN",
            "Anyone outside the safe zone is eliminated! Ends in",
            Color3.fromRGB(110, 20, 20), payload.remaining)

    elseif action == "EVACUATION_END" then
        hideEventBanner()
    end
end

local NOTICE_STYLES = {
    error = { background = Color3.fromRGB(235, 225, 225), text = Color3.fromRGB(150, 20, 20) },
    info  = { background = Color3.fromRGB(45, 45, 60),     text = Color3.fromRGB(230, 230, 240) },
}

local noticeThread = nil

local function onNotify(payload)
    if not payload or not payload.text then return end

    local style = NOTICE_STYLES[payload.kind] or NOTICE_STYLES.info

    if noticeThread then
        task.cancel(noticeThread)
        noticeThread = nil
    end

    ui.noticeCard.BackgroundColor3 = style.background
    ui.noticeLabel.TextColor3       = style.text
    ui.noticeLabel.Text               = payload.text
    ui.noticeToast.Enabled             = true

    noticeThread = task.delay(payload.duration or 2.5, function()
        noticeThread = nil
        ui.noticeToast.Enabled = false
    end)
end

-- Connects all RemoteEvent listeners
local function connectEvents()
    -- EconomyEvent carries multiple actions in future
    -- Route by action field same pattern as server EventHandlers
    EconomyEvent.OnClientEvent:Connect(function(payload)
        if not payload then return end
        if payload.action == "MONEY_UPDATED" then
            onMoneyUpdated(payload)
        end
    end)

    LeaderboardEvent.OnClientEvent:Connect(function(payload)
        if not payload then return end
        if payload.action == "UPDATED" then
            onLeaderboardUpdated(payload)
        end
    end)

    MatchEvent.OnClientEvent:Connect(function(payload)
        if not payload then return end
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

-- Collects all UI element references from PlayerGui
-- WaitForChild used throughout so script works even if UI loads slightly late
-- All names here must match exactly what is built in Studio
local function collectUIReferences()
    local hud = playerGui:WaitForChild("HUD")

    -- HUD elements

    -- was: ui.moneyLabel = hud:WaitForChild("MoneyLabel")
    local moneyDisplay = hud:WaitForChild("MoneyDisplay")
    ui.moneyLabel   = moneyDisplay:WaitForChild("MoneyLabel")
    ui.incomeLabel  = moneyDisplay:WaitForChild("IncomeLabel")

    -- Leaderboard
    local leaderboard       = hud:WaitForChild("Leaderboard")
    ui.leaderboardFrame     = leaderboard
    ui.leaderboardTemplate  = leaderboard:WaitForChild("EntryTemplate")
    ui.leaderboardTemplate.Visible = false  -- hide template, only clones are shown

    -- Full-screen panels
    ui.waitingScreen    = playerGui:WaitForChild("WaitingScreen")
    ui.countdownScreen   = playerGui:WaitForChild("CountdownScreen")
    local countdownCard  = ui.countdownScreen:WaitForChild("Overlay"):WaitForChild("Card")
    ui.countdownLabel    = countdownCard:WaitForChild("CountdownLabel")
    ui.modifierLabel = countdownCard:WaitForChild("ModifierLabel")

    -- Reference to Subtitle
    local waitingCard  = ui.waitingScreen:WaitForChild("Card")
    ui.waitingSubtitle = waitingCard:WaitForChild("Subtitle")


    ui.hudScreen         = hud

    ui.winScreen         = playerGui:WaitForChild("WinScreen")
    local winCard        = ui.winScreen:WaitForChild("Overlay"):WaitForChild("Card")
    ui.winLabel          = winCard:WaitForChild("WinLabel")

    ui.standingsRows = {}
    local standingsList = winCard:WaitForChild("StandingsList")
    for i = 1, 8 do
        ui.standingsRows[i] = standingsList:WaitForChild("Row" .. i)
    end

    ui.eventBanner         = playerGui:WaitForChild("EventBanner")
    ui.eventBannerCard     = ui.eventBanner:WaitForChild("Card")
    ui.eventBannerTitle    = ui.eventBannerCard:WaitForChild("Title")
    ui.eventBannerSubtitle = ui.eventBannerCard:WaitForChild("Subtitle")

    -- StatsPanel
    local statsPanel            = hud:WaitForChild("StatsPanel")
    ui.statsPanel               = statsPanel
    ui.statsMachineTypeLabel    = statsPanel:WaitForChild("MachineTypeLabel")
    ui.statsUpgradeBranchA      = statsPanel:WaitForChild("UpgradeBranchA")
    ui.statsUpgradeBranchB      = statsPanel:WaitForChild("UpgradeBranchB")
    ui.statsUpgradeStatusLabel  = statsPanel:WaitForChild("UpgradeStatusLabel")
    ui.statsCloseButton         = statsPanel:WaitForChild("CloseStats")

    ui.statsCloseButton.Activated:Connect(function()
        UIService.hideStatsPanel()
    end)

    ui.noticeToast = playerGui:WaitForChild("NoticeToast")
    ui.noticeCard   = ui.noticeToast:WaitForChild("Card")
    ui.noticeLabel   = ui.noticeCard:WaitForChild("Label")

end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Initializes UIService by collecting UI references and connecting events
-- Called once by Main.client.lua at startup
function UIService.init()
    collectUIReferences()
    connectEvents()
    hideAllScreens()

    -- Show waiting screen as the default starting state
    if ui.waitingScreen then
        ui.waitingScreen.Enabled = true
    end
end

-- Shows the StatsPanel populated with machine info and upgrade options
-- isUpgraded: true hides buttons and shows status label instead
-- Returns button references so PadController can connect upgrade logic
function UIService.showStatsPanel(
    machineType   : string,
    isUpgraded    : boolean,
    lockedBranch   : string?
)
    local upgradeConfig = UpgradeConfig[machineType]

    ui.statsMachineTypeLabel.Text = machineType

    if isUpgraded then
        ui.statsUpgradeBranchA.Visible      = false
        ui.statsUpgradeBranchB.Visible      = false
        ui.statsUpgradeStatusLabel.Visible  = true
        ui.statsUpgradeStatusLabel.Text     = "Already upgraded"
    else
        ui.statsUpgradeStatusLabel.Visible  = false

        local showA = not lockedBranch or lockedBranch == "A"
        local showB = not lockedBranch or lockedBranch == "B"

        ui.statsUpgradeBranchA.Visible = showA
        ui.statsUpgradeBranchB.Visible = showB

        if upgradeConfig then
            if showA then
                ui.statsUpgradeBranchA.Text = upgradeConfig.A.name
                    .. "\n" .. upgradeConfig.A.description
                    .. "\nCost: $" .. upgradeConfig.cost
            end
            if showB then
                ui.statsUpgradeBranchB.Text = upgradeConfig.B.name
                    .. "\n" .. upgradeConfig.B.description
                    .. "\nCost: $" .. upgradeConfig.cost
            end
        end
    end

    ui.statsPanel.Visible = true
end

-- Hides the StatsPanel
function UIService.hideStatsPanel()
    if ui.statsPanel then
        ui.statsPanel.Visible = false
    end
end

-- Returns upgrade buttons so PadController can connect them
function UIService.getStatsPanelButtons()
    return {
        branchA = ui.statsUpgradeBranchA,
        branchB = ui.statsUpgradeBranchB,
        close   = ui.statsCloseButton,
    }
end

return UIService
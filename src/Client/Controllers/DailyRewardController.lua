-- DailyRewardController.lua
-- Owns: the daily reward popup's state and input
-- Asks the server for status on join, opens the popup if a reward is
-- ready, and sends CLAIM when the button is pressed.
-- Does not: decide whether a claim is allowed or what it grants; the
--           server's reply is the only thing that changes what is shown

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)
local ItemConfig        = require(ReplicatedStorage.Shared.Config.ItemConfig)
local DailyRewardEvent  = ReplicatedStorage.Shared.RemoteEvents.DailyRewardEvent
local UITheme           = require(script.Parent.Parent.UITheme)
local ScreenManager     = require(script.Parent.Parent.Services.ScreenManager)

local DailyRewardController = {}

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local WINDOW = "DailyRewardPopup"
local COLORS = UITheme.COLORS

local ui = {}
local lastStatus   = nil
local nextClaimAt  = 0      -- os.clock() when the next claim unlocks
local timerThread  = nil
local claimPending = false  -- blocks double clicks until the server replies

-- ─────────────────────────────────────────
-- RENDERING
-- ─────────────────────────────────────────

local function formatDuration(seconds : number) : string
    seconds = math.max(0, math.floor(seconds))
    local h = seconds // 3600
    local m = (seconds % 3600) // 60
    if h > 0 then
        return string.format("%dh %dm", h, m)
    end
    return string.format("%dm %ds", m, seconds % 60)
end

local function updateStreakText()
    local s = lastStatus
    if not s then return end
    if s.canClaim then
        ui.streakLabel.Text = "Day " .. s.streak .. " of your streak is ready"
    else
        ui.streakLabel.Text = "Day " .. s.streak .. " claimed. Next reward in "
            .. formatDuration(nextClaimAt - os.clock())
    end
end

local function render(status)
    lastStatus  = status
    nextClaimAt = os.clock() + status.secondsUntilNext

    for i = 1, #DailyRewardConfig.REWARDS do
        local tile  = ui.days:FindFirstChild("Day" .. i)
        local state = tile.StateLabel
        local isCurrent = i == status.rewardIndex
        local isPast    = i < status.rewardIndex or (isCurrent and not status.canClaim)

        -- past days dim, today gets a bright amber edge
        tile.BackgroundTransparency = isPast and 0.5 or 0
        tile.Highlight.Color = isCurrent and COLORS.amber or COLORS.edge
        tile.Highlight.Thickness = isCurrent and 2.5 or 1
        if isPast then
            state.Text, state.TextColor3 = "CLAIMED", COLORS.success
        elseif isCurrent then
            state.Text, state.TextColor3 = "TODAY", COLORS.amber
        else
            state.Text = ""
        end
    end

    ui.balanceLabel.Text = "You have " .. status.balance .. " " .. DailyRewardConfig.CURRENCY_NAME

    ui.claimButton.Active = status.canClaim
    UITheme.setButtonStyle(ui.claimButton, status.canClaim and "primary" or "disabled")
    ui.claimButton.Text   = status.canClaim and "CLAIM" or "COME BACK TOMORROW"
    updateStreakText()
end

-- ─────────────────────────────────────────
-- OPEN / CLOSE
-- ─────────────────────────────────────────

-- runs however the window closes (its X, another window, a match start)
local function onClosed()
    if timerThread and coroutine.running() ~= timerThread then
        task.cancel(timerThread)
    end
    timerThread = nil
end

local function open()
    if ScreenManager.isOpen(WINDOW) then return end
    ScreenManager.open(WINDOW)

    -- keep the "next reward in" countdown ticking while open
    timerThread = task.spawn(function()
        while ui.gui.Enabled do
            updateStreakText()
            task.wait(1)
        end
    end)
end

-- ─────────────────────────────────────────
-- SERVER MESSAGES
-- ─────────────────────────────────────────

local function onServerMessage(payload)
    if type(payload) ~= "table" then return end

    if payload.action == "STATUS" then
        claimPending = false
        render(payload)
        if payload.openPopup then open() end

    elseif payload.action == "CLAIMED" then
        claimPending = false
        render(payload)
        local reward = DailyRewardConfig.REWARDS[payload.rewardIndex]
        local text = "+" .. (payload.scrapGranted or reward.scrap) .. " " .. DailyRewardConfig.CURRENCY_NAME
        if reward.item and ItemConfig[reward.item] then
            text = text .. "  +" .. (reward.itemAmount or 1) .. " " .. ItemConfig[reward.item].name
        end
        ui.claimButton.Text = text
    end
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

function DailyRewardController.init()
    ui.gui          = playerGui:WaitForChild(WINDOW)
    local card      = ui.gui:WaitForChild("Overlay"):WaitForChild("Card")
    local body      = card:WaitForChild("Body")
    ui.days         = body:WaitForChild("Days")
    ui.streakLabel  = body:WaitForChild("StreakLabel")
    ui.balanceLabel = body:WaitForChild("BalanceLabel")
    ui.claimButton  = body:WaitForChild("ClaimButton")

    ScreenManager.register(WINDOW, ui.gui, onClosed)
    card:WaitForChild("CloseButton").Activated:Connect(function()
        ScreenManager.close(WINDOW)
    end)

    ui.claimButton.Activated:Connect(function()
        if claimPending or not (lastStatus and lastStatus.canClaim) then return end
        claimPending = true
        ui.claimButton.Text = "..."
        DailyRewardEvent:FireServer({ action = "CLAIM" })
    end)

    DailyRewardEvent.OnClientEvent:Connect(onServerMessage)

    -- shortly after joining, ask for status and pop up if a reward is waiting
    task.delay(DailyRewardConfig.POPUP_DELAY, function()
        DailyRewardEvent:FireServer({ action = "STATUS" })
    end)
    -- the first STATUS reply opens the popup only when a claim is ready
    local firstReply
    firstReply = DailyRewardEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.action == "STATUS" then
            firstReply:Disconnect()
            if payload.canClaim then open() end
        end
    end)
end

return DailyRewardController

-- DailyRewardController.lua
-- Owns: the daily reward popup's state and input
-- Asks the server for status on join, opens the popup if a reward is
-- ready, and sends CLAIM when the button is pressed.
-- Does not: decide whether a claim is allowed or what it grants; the
--           server's reply is the only thing that changes what is shown

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")
local TweenService      = game:GetService("TweenService")

local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)
local ItemConfig        = require(ReplicatedStorage.Shared.Config.ItemConfig)
local DailyRewardEvent  = ReplicatedStorage.Shared.RemoteEvents.DailyRewardEvent

local DailyRewardController = {}

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local COLORS = {
    tile        = Color3.fromRGB(45, 45, 60),
    tileClaimed = Color3.fromRGB(34, 52, 40),
    claim       = Color3.fromRGB(46, 150, 80),
    disabled    = Color3.fromRGB(70, 70, 80),
    today       = Color3.fromRGB(255, 206, 90),
    done        = Color3.fromRGB(100, 220, 130),
}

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

        tile.BackgroundColor3 = isPast and COLORS.tileClaimed or COLORS.tile
        tile.Highlight.Enabled = isCurrent
        if isPast then
            state.Text, state.TextColor3 = "CLAIMED", COLORS.done
        elseif isCurrent then
            state.Text, state.TextColor3 = "TODAY", COLORS.today
        else
            state.Text = ""
        end
    end

    ui.balanceLabel.Text = "You have " .. status.balance .. " " .. DailyRewardConfig.CURRENCY_NAME

    ui.claimButton.Active          = status.canClaim
    ui.claimButton.AutoButtonColor = status.canClaim
    ui.claimButton.BackgroundColor3 = status.canClaim and COLORS.claim or COLORS.disabled
    ui.claimButton.Text            = status.canClaim and "CLAIM" or "COME BACK TOMORROW"
    updateStreakText()
end

-- ─────────────────────────────────────────
-- OPEN / CLOSE
-- ─────────────────────────────────────────

local function close()
    ui.gui.Enabled = false
    if timerThread and coroutine.running() ~= timerThread then
        task.cancel(timerThread)
    end
    timerThread = nil
end

local function open()
    if ui.gui.Enabled then return end
    ui.gui.Enabled = true

    -- pop-in: start slightly small and spring to full size
    ui.scale.Scale = 0.85
    TweenService:Create(ui.scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()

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
    ui.gui          = playerGui:WaitForChild("DailyRewardPopup")
    local card      = ui.gui:WaitForChild("Overlay"):WaitForChild("Card")
    ui.scale        = card:WaitForChild("PopScale")
    ui.days         = card:WaitForChild("Days")
    ui.streakLabel  = card:WaitForChild("StreakLabel")
    ui.balanceLabel = card:WaitForChild("BalanceLabel")
    ui.claimButton  = card:WaitForChild("ClaimButton")

    card:WaitForChild("CloseButton").Activated:Connect(close)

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

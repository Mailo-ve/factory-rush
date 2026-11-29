-- OverdriveController.lua
-- Owns: the HUD Overdrive button's display and input
-- Shows the level and next price the server last sent, dims the button
-- when the player cannot afford it, and sends OVERDRIVE when pressed.
-- Does not: decide prices, levels or whether a purchase goes through;
--           the server's OVERDRIVE_STATE reply is the only thing that
--           changes the level shown

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

local OverdriveConfig = require(ReplicatedStorage.Shared.Config.OverdriveConfig)
local MachineEvent    = ReplicatedStorage.Shared.RemoteEvents.MachineEvent
local EconomyEvent    = ReplicatedStorage.Shared.RemoteEvents.EconomyEvent

local UITheme = require(script.Parent.Parent.UITheme)

local OverdriveController = {}

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local ui = {}
local state = {
    level    = 0,
    nextCost = nil,   -- nil until the server sends a price, or at max level
    money    = 0,
    pending  = false, -- blocks repeat presses until the server replies
}

local function formatShort(amount : number) : string
    if amount >= 1e6 then return string.format("$%.2fM", amount / 1e6) end
    if amount >= 1e3 then return string.format("$%.1fk", amount / 1e3) end
    return "$" .. math.floor(amount)
end

local function canAfford() : boolean
    return state.nextCost ~= nil and state.money >= state.nextCost
end

local function render()
    local bonusPercent = math.floor(OverdriveConfig.INCOME_BONUS_PER_LEVEL * 100 + 0.5)
    ui.title.Text = "OVERDRIVE  Lv " .. state.level

    if state.nextCost == nil then
        ui.detail.Text = state.level > 0 and "MAX LEVEL" or ""
    else
        ui.detail.Text = "+" .. bonusPercent .. "% income  |  " .. formatShort(state.nextCost)
    end

    local ready = canAfford() and not state.pending
    UITheme.setButtonStyle(ui.button, ready and "primary" or "disabled")
    -- the labels sit inside the button, so they follow its text color
    local textColor = ready and UITheme.COLORS.dark or UITheme.COLORS.subtext
    ui.title.TextColor3  = textColor
    ui.detail.TextColor3 = textColor
end

local function onPressed()
    if state.pending or not canAfford() then return end
    state.pending = true
    render()
    MachineEvent:FireServer({ action = "OVERDRIVE" })
end

function OverdriveController.init()
    local hud = playerGui:WaitForChild("HUD")
    ui.button = hud:WaitForChild("TopCenter"):WaitForChild("OverdriveButton")
    ui.title  = ui.button:WaitForChild("TitleLabel")
    ui.detail = ui.button:WaitForChild("DetailLabel")

    ui.button.Activated:Connect(onPressed)

    -- the server sends this at match start and after every press
    MachineEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" or payload.action ~= "OVERDRIVE_STATE" then return end
        state.level    = payload.level or 0
        state.nextCost = payload.nextCost
        state.pending  = false
        render()
    end)

    -- money changes every tick; only the affordable look depends on it
    EconomyEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" or payload.action ~= "MONEY_UPDATED" then return end
        state.money = payload.newBalance or 0
        render()
    end)

    render()
end

return OverdriveController

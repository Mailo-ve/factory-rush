-- ScrapCounterController.lua
-- Owns: the Scrap counter in the top-right corner (the mirror of the level
--       badge in the top left). Shown in the lobby, where Scrap is spent;
--       hidden during a match, where that corner holds the STANDINGS.
-- Exposes: init
-- Does not: know where Scrap comes from. CurrencyService mirrors the saved
--           balance to the "Currency_Scrap" player attribute; this only shows it.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")

local UITheme           = require(script.Parent.Parent.UITheme)
local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)
local GameState         = require(ReplicatedStorage.Shared.State.GameState)

local MatchEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("MatchEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local COLORS    = UITheme.COLORS
local FONTS     = UITheme.FONTS

local ScrapCounterController = {}

local ATTRIBUTE = "Currency_" .. DailyRewardConfig.CURRENCY_ID
-- same placeholder gear the level road uses for Scrap rewards
local ICON  = "rbxthumb://type=Asset&id=183390140&w=150&h=150"
local WIDTH, HEIGHT = 200, 64   -- the level badge is 280 x 64

local ui = nil
local shown = 0   -- the number on screen (it counts up to the real balance)

local function format(amount : number) : string
    -- 12345 -> 12,345
    local text = tostring(math.floor(amount))
    local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (formatted:gsub("^,", ""))
end

local function build()
    local gui = UITheme.screenGui(playerGui, "ScrapCounter", UITheme.LAYER.badge, true)
    local panel = UITheme.panel(gui, "Counter", UDim2.new(1, -UITheme.MARGIN, 0, 8), UDim2.new(0, WIDTH, 0, HEIGHT))
    panel.AnchorPoint = Vector2.new(1, 0)   -- autoScale shrinks toward the corner it hugs
    UITheme.autoScale(panel, UITheme.HUD_DESIGN_WIDTH, UITheme.HUD_DESIGN_HEIGHT)

    local iconBox = Instance.new("Frame")
    iconBox.Name = "IconBox"
    iconBox.Position = UDim2.new(0, 6, 0, 6)
    iconBox.Size = UDim2.new(0, HEIGHT - 12, 0, HEIGHT - 12)
    iconBox.BackgroundColor3 = COLORS.amberDark
    iconBox.BorderSizePixel = 0
    iconBox.Parent = panel
    UITheme.corner(iconBox, 8)
    UITheme.stroke(iconBox, COLORS.amber, 1.5)

    local icon = Instance.new("ImageLabel")
    icon.Name = "Icon"
    icon.Image = ICON
    icon.BackgroundTransparency = 1
    icon.Position = UDim2.new(0, 4, 0, 4)
    icon.Size = UDim2.new(1, -8, 1, -8)
    icon.Parent = iconBox

    local amount = UITheme.label(panel, "Amount", "0", FONTS.number, 30, COLORS.amber)
    amount.Position = UDim2.new(0, HEIGHT, 0, 6)
    amount.Size = UDim2.new(1, -HEIGHT - 10, 0, 32)
    amount.TextXAlignment = Enum.TextXAlignment.Center

    local unit = UITheme.label(panel, "Unit", DailyRewardConfig.CURRENCY_NAME:upper(), FONTS.header, 16, COLORS.subtext)
    unit.Position = UDim2.new(0, HEIGHT, 0, 38)
    unit.Size = UDim2.new(1, -HEIGHT - 10, 0, 18)
    unit.TextXAlignment = Enum.TextXAlignment.Center

    ui = { gui = gui, panel = panel, amount = amount, iconBox = iconBox }
end

-- Counts the number up (or down) to the new balance, and flashes on a gain
local countThread = nil
local function setBalance(balance : number, animate : boolean)
    if countThread and coroutine.running() ~= countThread then
        task.cancel(countThread)
    end
    if not animate or balance == shown then
        shown = balance
        ui.amount.Text = format(balance)
        return
    end

    if balance > shown then
        ui.iconBox.BackgroundColor3 = COLORS.amber
        TweenService:Create(ui.iconBox, TweenInfo.new(0.8), { BackgroundColor3 = COLORS.amberDark }):Play()
    end
    local from, startedAt, duration = shown, os.clock(), 0.6
    countThread = task.spawn(function()
        while true do
            local t = math.min(1, (os.clock() - startedAt) / duration)
            shown = from + (balance - from) * t
            ui.amount.Text = format(shown)
            if t >= 1 then break end
            task.wait()
        end
        shown = balance
        countThread = nil
    end)
end

function ScrapCounterController.init()
    build()
    setBalance(player:GetAttribute(ATTRIBUTE) or 0, false)
    player:GetAttributeChangedSignal(ATTRIBUTE):Connect(function()
        setBalance(player:GetAttribute(ATTRIBUTE) or 0, true)
    end)

    -- only match players get PLAYING, so spectators in the lobby keep it
    MatchEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" or payload.action ~= "STATE_CHANGED" then return end
        local inMatch = payload.newState == GameState.PLAYING or payload.newState == GameState.ENDING
        ui.gui.Enabled = not inMatch
    end)
end

return ScrapCounterController

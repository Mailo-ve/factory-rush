-- StatueController.lua
-- Owns: the statue shop's state and input
-- Opens when the server answers the vendor prompt, renders each card from
-- the server's STATE (owned, equipped, balance), and sends BUY / EQUIP.
-- Does not: decide prices or ownership. Only the server's reply changes
--           what is shown; result messages come through the notice toast.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")
local TweenService      = game:GetService("TweenService")

local StatueConfig = require(ReplicatedStorage.Shared.Config.StatueConfig)
local StatueModel  = require(ReplicatedStorage.Shared.Util.StatueModel)
local GameState    = require(ReplicatedStorage.Shared.State.GameState)
local StatueEvent  = ReplicatedStorage.Shared.RemoteEvents.StatueEvent
local MatchEvent   = ReplicatedStorage.Shared.RemoteEvents.MatchEvent

local StatueController = {}

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local COLORS = {
    buy       = Color3.fromRGB(46, 150, 80),
    equip     = Color3.fromRGB(60, 120, 200),
    equipped  = Color3.fromRGB(150, 110, 40),
    equippedOutline = Color3.fromRGB(255, 206, 90),
    disabled  = Color3.fromRGB(70, 70, 80),
    card      = Color3.fromRGB(45, 45, 60),
    cardDim   = Color3.fromRGB(34, 34, 44),
}

local ui = {}
local lastState = nil
local pending   = false   -- one request at a time, cleared by the reply

-- ─────────────────────────────────────────
-- RENDERING
-- ─────────────────────────────────────────

local function renderCard(def, state)
    local card = ui.grid:FindFirstChild("Card_" .. def.id)
    if not card then return end
    local button   = card.ActionButton
    local owned    = state.owned[def.id] == true
    local equipped = state.equipped == def.id
    local canAfford = state.balance >= def.cost

    -- dim cards the player cannot buy yet, so goals stand out
    local dim = not owned and not canAfford
    card.BackgroundColor3           = dim and COLORS.cardDim or COLORS.card
    card.Preview.ImageTransparency  = dim and 0.5 or 0
    card.RarityStroke.Transparency  = dim and 0.6 or 0

    -- the equipped card gets a thick gold outline; its button removes it
    card.RarityStroke.Thickness = equipped and 4 or 2
    card.RarityStroke.Color = equipped and COLORS.equippedOutline or StatueModel.getStyle(def).color
    if equipped then
        button.Text, button.BackgroundColor3 = "UNEQUIP", COLORS.equipped
    elseif owned then
        button.Text, button.BackgroundColor3 = "EQUIP", COLORS.equip
    else
        button.Text = "BUY  " .. def.cost .. " Scrap"
        button.BackgroundColor3 = canAfford and COLORS.buy or COLORS.disabled
    end
    button.AutoButtonColor = owned or canAfford
end

local function render(state)
    lastState = state
    ui.balanceLabel.Text = "You have " .. state.balance .. " Scrap"
    for _, def in ipairs(StatueConfig.STATUES) do
        if def.purchasable ~= false then
            renderCard(def, state)
        end
    end
end

-- ─────────────────────────────────────────
-- OPEN / CLOSE
-- ─────────────────────────────────────────

local function close()
    ui.gui.Enabled = false
end

local function open()
    if ui.gui.Enabled then return end
    ui.gui.Enabled = true
    ui.scale.Scale = 0.85
    TweenService:Create(ui.scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

-- ─────────────────────────────────────────
-- INPUT
-- ─────────────────────────────────────────

local function onCardPressed(def)
    if pending or not lastState then return end
    local owned = lastState.owned[def.id] == true

    local request
    if lastState.equipped == def.id then
        request = { action = "EQUIP", statueId = false }
    elseif owned then
        request = { action = "EQUIP", statueId = def.id }
    else
        -- still sent when it looks unaffordable; the server's answer
        -- ("Not enough Scrap") is clearer than a button that does nothing
        request = { action = "BUY", statueId = def.id }
    end

    pending = true
    StatueEvent:FireServer(request)
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

function StatueController.init()
    ui.gui          = playerGui:WaitForChild("StatueShop")
    local card      = ui.gui:WaitForChild("Overlay"):WaitForChild("Card")
    ui.scale        = card:WaitForChild("PopScale")
    ui.grid         = card:WaitForChild("Grid")
    ui.balanceLabel = card:WaitForChild("BalanceLabel")

    card:WaitForChild("CloseButton").Activated:Connect(close)

    for _, def in ipairs(StatueConfig.STATUES) do
        local item = def.purchasable ~= false and ui.grid:FindFirstChild("Card_" .. def.id)
        if item then
            item.ActionButton.Activated:Connect(function()
                onCardPressed(def)
            end)
        end
    end

    StatueEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" or payload.action ~= "STATE" then return end
        pending = false
        render(payload)
        if payload.openShop then open() end
    end)

    -- the shop is a lobby thing; get it out of the way when a match starts
    MatchEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.newState == GameState.PLAYING then
            close()
        end
    end)
end

return StatueController

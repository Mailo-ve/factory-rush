-- StatueController.lua
-- Owns: the statue shop's state and input
-- Opens when the server answers the vendor prompt, renders each card from
-- the server's STATE (owned, equipped, balance), and sends BUY / EQUIP.
-- Does not: decide prices or ownership. Only the server's reply changes
--           what is shown; result messages come through the notice toast.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

local StatueConfig  = require(ReplicatedStorage.Shared.Config.StatueConfig)
local StatueModel   = require(ReplicatedStorage.Shared.Util.StatueModel)
local StatueEvent   = ReplicatedStorage.Shared.RemoteEvents.StatueEvent
local UITheme       = require(script.Parent.Parent.UITheme)
local ScreenManager = require(script.Parent.Parent.Services.ScreenManager)

local StatueController = {}

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local WINDOW = "StatueShop"
local COLORS = UITheme.COLORS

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
    card.BackgroundTransparency     = dim and 0.5 or 0
    card.Preview.ImageTransparency  = dim and 0.5 or 0
    card.RarityStroke.Transparency  = dim and 0.6 or 0

    -- the equipped card gets a thick amber outline; its button removes it
    card.RarityStroke.Thickness = equipped and 4 or 2
    card.RarityStroke.Color = equipped and COLORS.amber or StatueModel.getStyle(def).color
    if equipped then
        button.Text = "UNEQUIP"
        UITheme.setButtonStyle(button, "secondary")
    elseif owned then
        button.Text = "EQUIP"
        UITheme.setButtonStyle(button, "tesla")
    else
        button.Text = "BUY  " .. def.cost .. " Scrap"
        UITheme.setButtonStyle(button, canAfford and "primary" or "disabled")
    end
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

local function open()
    ScreenManager.open(WINDOW)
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
    ui.gui          = playerGui:WaitForChild(WINDOW)
    local card      = ui.gui:WaitForChild("Overlay"):WaitForChild("Card")
    local body      = card:WaitForChild("Body")
    ui.grid         = body:WaitForChild("Grid")
    ui.balanceLabel = body:WaitForChild("BalanceLabel")

    ScreenManager.register(WINDOW, ui.gui)
    card:WaitForChild("CloseButton").Activated:Connect(function()
        ScreenManager.close(WINDOW)
    end)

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
    -- UIService closes every window when a match starts (ScreenManager.closeAll)
end

return StatueController

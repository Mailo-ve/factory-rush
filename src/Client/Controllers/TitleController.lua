-- TitleController.lua
-- Owns: the TITLES button (right of SETTINGS) and the titles window
-- Exposes: init
-- Does not: decide unlocks or save. TitleService sends the state and
--           checks every equip request.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme       = require(script.Parent.Parent.UITheme)
local ScreenManager = require(script.Parent.Parent.Services.ScreenManager)
local TitleConfig   = require(ReplicatedStorage.Shared.Config.TitleConfig)

local TitleEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("TitleEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local COLORS    = UITheme.COLORS
local FONTS     = UITheme.FONTS

local TitleController = {}

local WINDOW     = "TitlesWindow"
local ROW_HEIGHT = 48
local SETTINGS_WIDTH = 110   -- the SETTINGS button this one sits beside

local state = { unlocked = {}, equipped = false, progress = {} }
local rows = {}   -- id -> { frame, hint, button }

-- "$2.5M", "1.2k" style for progress numbers
local function short(n : number) : string
    -- gsub returns two values; the parentheses keep only the string
    if n >= 1e6 then return (string.format("%.1fM", n / 1e6):gsub("%.0M", "M")) end
    if n >= 1e3 then return (string.format("%.1fk", n / 1e3):gsub("%.0k", "k")) end
    return tostring(math.floor(n))
end

local function refresh()
    for _, def in ipairs(TitleConfig.TITLES) do
        local row = rows[def.id]
        if row then
            local unlocked = state.unlocked[def.id] == true
            local equipped = state.equipped == def.id
            local progress = state.progress[def.id]
            local hint = def.hint
            if not unlocked and progress then
                local prefix = def.rule.kind == "lifetimeEarned" and "$" or ""
                hint ..= string.format("  (%s%s / %s%s)", prefix, short(progress.current), prefix, short(progress.target))
            end
            row.hint.Text = hint
            row.name.TextTransparency = unlocked and 0 or 0.55

            if equipped then
                row.button.Text = "UNEQUIP"
                UITheme.setButtonStyle(row.button, "secondary")
            elseif unlocked then
                row.button.Text = "EQUIP"
                UITheme.setButtonStyle(row.button, "tesla")
            else
                row.button.Text = "LOCKED"
                UITheme.setButtonStyle(row.button, "disabled")
            end
        end
    end
end

-- ─────────────────────────────────────────
-- UI
-- ─────────────────────────────────────────

local function buildButton()
    local STACK = UITheme.LEFT_STACK
    local gui = UITheme.screenGui(playerGui, "TitlesButton", UITheme.LAYER.badge, true)

    local button = UITheme.button(gui, "Open", "TITLES", "secondary", UDim2.new(0, SETTINGS_WIDTH, 0, STACK.settingsHeight))
    button.TextSize = 14

    -- same row as SETTINGS, just to its right, scaling with it
    local scale = UITheme.autoScale(button, UITheme.HUD_DESIGN_WIDTH, UITheme.HUD_DESIGN_HEIGHT)
    local function place()
        local s = scale.Scale
        button.Position = UDim2.new(0, UITheme.MARGIN + (SETTINGS_WIDTH + STACK.gap) * s,
            0, STACK.top + (STACK.badgeHeight + STACK.gap) * s)
    end
    scale:GetPropertyChangedSignal("Scale"):Connect(place)
    place()

    button.Activated:Connect(function()
        if ScreenManager.isOpen(WINDOW) then
            ScreenManager.close(WINDOW)
        else
            ScreenManager.open(WINDOW)
        end
    end)
end

local function buildWindow()
    local window = UITheme.window(playerGui, WINDOW, "TITLES", 560, 460)

    local note = UITheme.label(window.body, "Note", "Your title shows above your head, on the match board and in the final standings.",
        FONTS.body, 14, COLORS.subtext)
    note.Size = UDim2.new(1, 0, 0, 20)
    note.TextXAlignment = Enum.TextXAlignment.Left

    local list = Instance.new("ScrollingFrame")
    list.Name = "List"
    list.Position = UDim2.new(0, 0, 0, 28)
    list.Size = UDim2.new(1, 0, 1, -28)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollBarThickness = 6
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.CanvasSize = UDim2.new()
    -- the scrollbar gets its own lane instead of drawing over the rows
    list.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
    list.Parent = window.body
    UITheme.list(list, Enum.FillDirection.Vertical, 6)
    -- A ScrollingFrame clips at its edges and row outlines draw just outside
    -- the row, so inset the rows to keep the outline visible (as the level road does)
    UITheme.padding(list, 4)

    for i, def in ipairs(TitleConfig.TITLES) do
        local row = UITheme.panel(list, def.id, UDim2.new(), UDim2.new(1, 0, 0, ROW_HEIGHT))
        row.LayoutOrder = i
        row.BackgroundColor3 = COLORS.panelLight
        UITheme.padding(row, 6)

        local name = UITheme.label(row, "Name", string.upper(def.text), FONTS.header, 18,
            TitleConfig.TIER_COLORS[def.tier] or COLORS.text)
        name.Size = UDim2.new(1, -110, 0, 20)
        name.TextXAlignment = Enum.TextXAlignment.Left

        local hint = UITheme.label(row, "Hint", def.hint, FONTS.body, 13, COLORS.subtext)
        hint.Position = UDim2.new(0, 0, 0, 20)
        hint.Size = UDim2.new(1, -110, 0, 16)
        hint.TextXAlignment = Enum.TextXAlignment.Left
        hint.TextTruncate = Enum.TextTruncate.AtEnd

        local button = UITheme.button(row, "Equip", "LOCKED", "disabled", UDim2.new(0, 100, 1, 0))
        button.AnchorPoint = Vector2.new(1, 0)
        button.Position = UDim2.new(1, 0, 0, 0)
        button.TextSize = 14
        button.Activated:Connect(function()
            if state.equipped == def.id then
                TitleEvent:FireServer({ action = "EQUIP", id = false })
            elseif state.unlocked[def.id] then
                TitleEvent:FireServer({ action = "EQUIP", id = def.id })
            end
        end)

        rows[def.id] = { name = name, hint = hint, button = button }
    end

    ScreenManager.register(WINDOW, window.gui)
    window.close.Activated:Connect(function()
        ScreenManager.close(WINDOW)
    end)
end

function TitleController.init()
    buildButton()
    buildWindow()

    TitleEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" or payload.action ~= "STATE" then return end
        state.unlocked = type(payload.unlocked) == "table" and payload.unlocked or {}
        state.equipped = payload.equipped or false
        state.progress = type(payload.progress) == "table" and payload.progress or {}
        refresh()
    end)
    TitleEvent:FireServer({ action = "READY" })
end

return TitleController

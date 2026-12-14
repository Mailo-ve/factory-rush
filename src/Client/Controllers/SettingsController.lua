-- SettingsController.lua
-- Owns: the SETTINGS button (under the level badge), the settings window,
--       and this player's copy of their saved options
-- Does not: save anything itself (SettingsService on the server does) or
--           play sound (SoundController applies the sound options)
--
-- The server sends the saved options on join; every toggle updates the
-- screen at once and asks the server to save the new value.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme         = require(script.Parent.Parent.UITheme)
local ScreenManager   = require(script.Parent.Parent.Services.ScreenManager)
local SoundController = require(script.Parent.SoundController)

local SettingsEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents"):WaitForChild("SettingsEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local SettingsController = {}

local WINDOW = "SettingsWindow"

-- The options in the window, top to bottom. key is the saved field;
-- each one is "muted", so the toggle shows ON when the value is false.
local OPTIONS = {
    { key = "musicMuted",    label = "MUSIC" },
    { key = "sfxMuted",      label = "SOUND EFFECTS" },
    { key = "ambienceMuted", label = "AMBIENCE",
      hint = "Wind, fires and the hum of the city" },
}

local settings = { musicMuted = false, sfxMuted = false, ambienceMuted = false }
local toggles = {}   -- key -> TextButton

local function refresh()
    for _, option in ipairs(OPTIONS) do
        local button = toggles[option.key]
        if button then
            local muted = settings[option.key] == true
            button.Text = muted and "OFF" or "ON"
            UITheme.setButtonStyle(button, muted and "disabled" or "tesla")
            button.AutoButtonColor = true   -- still clickable when off
        end
    end
    SoundController.applySettings(settings)
end

-- ─────────────────────────────────────────
-- UI
-- ─────────────────────────────────────────

local function buildButton()
    local STACK = UITheme.LEFT_STACK
    local gui = UITheme.screenGui(playerGui, "SettingsButton", UITheme.LAYER.badge, true)

    local button = UITheme.button(gui, "Open", "SETTINGS", "secondary", UDim2.new(0, STACK.buttonWidth, 0, STACK.settingsHeight))
    button.TextSize = 14

    -- shrinks with the badge on small screens, and stays right under it
    local scale = UITheme.autoScale(button, UITheme.HUD_DESIGN_WIDTH, UITheme.HUD_DESIGN_HEIGHT)
    local function place()
        button.Position = UDim2.new(0, UITheme.MARGIN, 0, STACK.top + (STACK.badgeHeight + STACK.gap) * scale.Scale)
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
    local window = UITheme.window(playerGui, WINDOW, "SETTINGS", 420, 250)
    UITheme.list(window.body, Enum.FillDirection.Vertical, 10)

    for i, option in ipairs(OPTIONS) do
        local row = UITheme.group(window.body, "Row" .. i, UDim2.new(), UDim2.new(1, 0, 0, 48))
        row.LayoutOrder = i

        local name = UITheme.label(row, "Label", option.label, UITheme.FONTS.header, 20)
        name.Size = UDim2.new(1, -110, 0, option.hint and 26 or 48)
        name.TextXAlignment = Enum.TextXAlignment.Left
        if option.hint then
            local hint = UITheme.label(row, "Hint", option.hint, nil, 13, UITheme.COLORS.subtext)
            hint.Position = UDim2.new(0, 0, 0, 26)
            hint.Size = UDim2.new(1, -110, 0, 20)
            hint.TextXAlignment = Enum.TextXAlignment.Left
        end

        local toggle = UITheme.button(row, "Toggle", "ON", "tesla", UDim2.new(0, 96, 0, 40))
        toggle.AnchorPoint = Vector2.new(1, 0.5)
        toggle.Position = UDim2.new(1, 0, 0.5, 0)
        toggles[option.key] = toggle

        toggle.Activated:Connect(function()
            settings[option.key] = not settings[option.key]
            refresh()
            SettingsEvent:FireServer({ action = "SET", key = option.key, value = settings[option.key] })
        end)
    end

    ScreenManager.register(WINDOW, window.gui)
    window.close.Activated:Connect(function()
        ScreenManager.close(WINDOW)
    end)
end

-- ─────────────────────────────────────────
-- INIT
-- ─────────────────────────────────────────

function SettingsController.init()
    buildButton()
    buildWindow()
    refresh()

    SettingsEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" or payload.action ~= "SETTINGS" or type(payload.settings) ~= "table" then
            return
        end
        for _, option in ipairs(OPTIONS) do
            settings[option.key] = payload.settings[option.key] == true
        end
        refresh()
    end)
    SettingsEvent:FireServer({ action = "READY" })
end

return SettingsController

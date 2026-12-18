-- ChaosConsoleController.lua
-- Owns: the Chaos Console window (KEYS, FREEZE and OVERCLOCK tabs), opened at the
--       plot's KeyMachine part. Only used with PvP on
--       (SabotageConfig.ENABLED); with it off the machine uses a key directly.
-- Exposes: init
-- Does not: decide anything. It shows the server's STATE and sends requests
--           (USE_KEY, FREEZE, OVERCLOCK); KeyMachineService, SabotageService
--           and OverclockService check
--           every rule and send a fresh STATE back.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme        = require(script.Parent.Parent.UITheme)
local ScreenManager  = require(script.Parent.Parent.Services.ScreenManager)
local SabotageConfig = require(ReplicatedStorage.Shared.Config.SabotageConfig)
local OverclockConfig = require(ReplicatedStorage.Shared.Config.OverclockConfig)
local MachineConfig  = require(ReplicatedStorage.Shared.Config.MachineConfig)

local KeyMachineEvent = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RemoteEvents")
    :WaitForChild("KeyMachineEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local COLORS    = UITheme.COLORS
local FONTS     = UITheme.FONTS

local ChaosConsoleController = {}

local WINDOW        = "ChaosConsoleWindow"
local WIDTH, HEIGHT = 580, 420
local ROW_HEIGHT    = 64
local REFRESH_EVERY = 3      -- seconds between fresh STATE requests while open

local ui        = nil        -- the built window's pieces
local state     = nil        -- the last STATE from the server
local stateAt   = 0          -- os.clock() when it arrived (for countdowns)
local activeTab = "KEYS"

-- ─────────────────────────────────────────
-- HELPERS
-- ─────────────────────────────────────────

-- A countdown from the last STATE, still ticking on this device
local function left(seconds : number?) : number
    return math.max(0, (seconds or 0) - (os.clock() - stateAt))
end

local function clearRows()
    for _, child in ipairs(ui.list:GetChildren()) do
        if child:IsA("GuiObject") then child:Destroy() end
    end
end

local function newRow(order : number) : Frame
    local row = UITheme.panel(ui.list, "Row" .. order, UDim2.new(), UDim2.new(1, 0, 0, ROW_HEIGHT))
    row.LayoutOrder = order
    row.BackgroundColor3 = COLORS.panelLight
    UITheme.padding(row, 10)
    return row
end

local function rowTitle(row : Frame, text : string, subText : string, subColor : Color3?)
    local title = UITheme.label(row, "Title", text, FONTS.header, 20, COLORS.text)
    title.Size = UDim2.new(0.45, 0, 0, 24)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextTruncate = Enum.TextTruncate.AtEnd

    local sub = UITheme.label(row, "Sub", subText, FONTS.body, 14, subColor or COLORS.subtext)
    sub.Position = UDim2.new(0, 0, 0, 24)
    sub.Size = UDim2.new(0.45, 0, 0, 20)
    sub.TextXAlignment = Enum.TextXAlignment.Left
    sub.TextTruncate = Enum.TextTruncate.AtEnd
end

-- Machine types in build order (cheapest first), for the freeze buttons
local function machineTypesInOrder() : {string}
    local names = {}
    for name in pairs(MachineConfig) do table.insert(names, name) end
    table.sort(names, function(a, b)
        return (MachineConfig[a].tier or 0) < (MachineConfig[b].tier or 0)
    end)
    return names
end

-- ─────────────────────────────────────────
-- TABS
-- ─────────────────────────────────────────

local function renderKeys()
    ui.status.Text = "Every key starts a world event for the whole match."
    ui.breakStatus.Text = ""
    ui.status.TextColor3 = COLORS.subtext
    for i, key in ipairs(state.keys) do
        local row = newRow(i)
        rowTitle(row, key.name, "You have " .. key.count)

        local use = UITheme.button(row, "Use", "USE", key.count > 0 and "primary" or "disabled",
            UDim2.new(0, 120, 1, 0))
        use.AnchorPoint = Vector2.new(1, 0)
        use.Position = UDim2.new(1, 0, 0, 0)
        if key.count > 0 then
            use.Activated:Connect(function()
                KeyMachineEvent:FireServer({ action = "USE_KEY", itemName = key.id })
            end)
        end
    end
end

local function renderFreeze()
    local lock, cooldown = left(state.lock), left(state.cooldown)
    if lock > 0 then
        ui.status.Text = "PvP opens in " .. math.ceil(lock) .. "s"
        ui.status.TextColor3 = COLORS.subtext
    elseif cooldown > 0 then
        ui.status.Text = "Freeze recharging: " .. math.ceil(cooldown) .. "s"
        ui.status.TextColor3 = COLORS.subtext
    else
        ui.status.Text = "Freeze ready. Pick a rival and a machine type ("
            .. SabotageConfig.FREEZE_SECONDS .. "s)."
        ui.status.TextColor3 = COLORS.tesla
    end
    local breakLeft = left(state.breakCooldown)
    if lock <= 0 and breakLeft <= 0 then
        ui.breakStatus.Text = "Break ready: hold E on a rival's machine, at their plot."
        ui.breakStatus.TextColor3 = COLORS.danger
    elseif lock <= 0 then
        ui.breakStatus.Text = "Break recharging: " .. math.ceil(breakLeft) .. "s"
        ui.breakStatus.TextColor3 = COLORS.subtext
    else
        ui.breakStatus.Text = ""
    end
    local canFreeze = lock <= 0 and cooldown <= 0

    if #state.targets == 0 then
        local row = newRow(1)
        rowTitle(row, "No rivals", "There is nobody else in this match.")
        return
    end

    local types = machineTypesInOrder()
    for i, target in ipairs(state.targets) do
        local shield = left(target.shield)
        local subText, subColor, open = "Ready", COLORS.success, true
        if shield > 0 then
            subText, subColor, open = "Shielded " .. math.ceil(shield) .. "s", COLORS.tesla, false
        elseif target.lastPlace then
            subText, subColor, open = "Last place: protected", COLORS.subtext, false
        end
        local row = newRow(i)
        rowTitle(row, target.name, subText, subColor)

        local buttons = UITheme.group(row, "Machines", UDim2.new(0.45, 0, 0, 0), UDim2.new(0.55, 0, 1, 0))
        local layout = UITheme.list(buttons, Enum.FillDirection.Horizontal, 6)
        layout.HorizontalAlignment = Enum.HorizontalAlignment.Right

        for order, machineType in ipairs(types) do
            local count = target.machines[machineType] or 0
            local usable = canFreeze and open and count > 0
            local button = UITheme.button(buttons, machineType,
                machineType:upper() .. "\n" .. count .. " running",
                usable and "tesla" or "disabled", UDim2.new(0, 92, 1, 0))
            button.LayoutOrder = order
            button.TextSize = 13
            if usable then
                button.Activated:Connect(function()
                    KeyMachineEvent:FireServer({
                        action = "FREEZE", targetUserId = target.userId, machineType = machineType,
                    })
                end)
            end
        end
    end
end

local function renderOverclock()
    local oc = state.overclock
    local activeLeft, cooldown = left(oc.activeLeft), left(oc.cooldown)
    local percent = math.floor((OverclockConfig.INCOME_MULTIPLIER - 1) * 100 + 0.5)
    if oc.activeType and activeLeft > 0 then
        ui.status.Text = "Overclocking your " .. oc.activeType .. "s: " .. math.ceil(activeLeft) .. "s left"
        ui.status.TextColor3 = COLORS.amber
    elseif cooldown > 0 then
        ui.status.Text = "Overclock cooling down: " .. math.ceil(cooldown) .. "s"
        ui.status.TextColor3 = COLORS.subtext
    else
        ui.status.Text = "Ready: +" .. percent .. "% income from one machine type, and faster legs, for "
            .. OverclockConfig.SECONDS .. "s."
        ui.status.TextColor3 = COLORS.amber
    end
    ui.breakStatus.Text = "Afterwards those machines wear down, and some may burn out."
    ui.breakStatus.TextColor3 = COLORS.subtext

    local ready = not (oc.activeType and activeLeft > 0) and cooldown <= 0
    for order, machineType in ipairs(machineTypesInOrder()) do
        local count = oc.machines[machineType] or 0
        local row = newRow(order)
        rowTitle(row, machineType, count > 0 and (count .. " running") or "None built yet")
        local usable = ready and count > 0
        local button = UITheme.button(row, "Overclock", "OVERCLOCK", usable and "primary" or "disabled",
            UDim2.new(0, 140, 1, 0))
        button.AnchorPoint = Vector2.new(1, 0)
        button.Position = UDim2.new(1, 0, 0, 0)
        if usable then
            button.Activated:Connect(function()
                KeyMachineEvent:FireServer({ action = "OVERCLOCK", machineType = machineType })
            end)
        end
    end
end

local RENDERERS = { KEYS = renderKeys, FREEZE = renderFreeze, OVERCLOCK = renderOverclock }

local function render()
    if not ui or not state then return end
    clearRows()
    for name, button in pairs(ui.tabs) do
        UITheme.setButtonStyle(button, activeTab == name and "tesla" or "secondary")
    end
    RENDERERS[activeTab]()
end

-- ─────────────────────────────────────────
-- WINDOW
-- ─────────────────────────────────────────

local function buildWindow()
    local window = UITheme.window(playerGui, WINDOW, SabotageConfig.CONSOLE_NAME:upper(), WIDTH, HEIGHT)

    local tabs = UITheme.group(window.body, "Tabs", UDim2.new(), UDim2.new(1, 0, 0, 36))
    UITheme.list(tabs, Enum.FillDirection.Horizontal, 8)
    local tabButtons = {}
    for order, name in ipairs({ "KEYS", "FREEZE", "OVERCLOCK" }) do
        local button = UITheme.button(tabs, name .. "Tab", name, "secondary", UDim2.new(0, 130, 1, 0))
        button.LayoutOrder = order
        button.Activated:Connect(function()
            activeTab = name
            render()
        end)
        tabButtons[name] = button
    end

    local status = UITheme.label(window.body, "Status", "", FONTS.body, 15, COLORS.subtext)
    status.Position = UDim2.new(0, 0, 0, 44)
    status.Size = UDim2.new(1, 0, 0, 20)
    status.TextXAlignment = Enum.TextXAlignment.Left

    local breakStatus = UITheme.label(window.body, "BreakStatus", "", FONTS.body, 15, COLORS.subtext)
    breakStatus.Position = UDim2.new(0, 0, 0, 66)
    breakStatus.Size = UDim2.new(1, 0, 0, 20)
    breakStatus.TextXAlignment = Enum.TextXAlignment.Left

    local list = Instance.new("ScrollingFrame")
    list.Name = "List"
    list.Position = UDim2.new(0, 0, 0, 94)
    list.Size = UDim2.new(1, 0, 1, -94)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollBarThickness = 6
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.CanvasSize = UDim2.new()
    -- the scrollbar gets its own lane instead of drawing over the rows
    list.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
    list.Parent = window.body
    UITheme.list(list, Enum.FillDirection.Vertical, 8)
    -- A ScrollingFrame clips at its edges and row outlines draw just outside
    -- the row, so inset the rows to keep the outline visible (as TITLES does)
    UITheme.padding(list, 4)

    ui = { tabs = tabButtons, status = status, breakStatus = breakStatus, list = list }

    ScreenManager.register(WINDOW, window.gui)
    window.close.Activated:Connect(function()
        ScreenManager.close(WINDOW)
    end)
end

-- While the window is open: redraw every second (countdowns) and ask for a
-- fresh STATE every few seconds (rivals build and get hit meanwhile)
local function keepFresh()
    local sinceRequest = 0
    while ScreenManager.isOpen(WINDOW) do
        task.wait(1)
        sinceRequest += 1
        if sinceRequest >= REFRESH_EVERY then
            sinceRequest = 0
            KeyMachineEvent:FireServer({ action = "REQUEST_STATE" })
        end
        render()
    end
end

function ChaosConsoleController.init()
    if not SabotageConfig.ENABLED then return end
    buildWindow()

    KeyMachineEvent.OnClientEvent:Connect(function(payload)
        if type(payload) ~= "table" or payload.action ~= "STATE" then return end
        state, stateAt = payload, os.clock()
        if payload.open and not ScreenManager.isOpen(WINDOW) then
            ScreenManager.open(WINDOW)
            task.spawn(keepFresh)
        end
        render()
    end)
end

return ChaosConsoleController

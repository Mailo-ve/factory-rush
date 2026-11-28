-- ProgressionController.lua
-- Owns: the client side of XP: the level badge and XP bar (top left),
--       the end-of-match XP breakdown, and the level-up popup
-- Reads: the LocalPlayer's XP attribute (set by ProgressionService) and
--        ProgressionEvent payloads. Displays only; the server grants XP.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local TweenService      = game:GetService("TweenService")

local Progression       = require(ReplicatedStorage.Shared.Util.Progression)
local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)  -- Scrap's display name
local GameState         = require(ReplicatedStorage.Shared.State.GameState)
local UITheme           = require(script.Parent.Parent.UITheme)

local ProgressionEvent = ReplicatedStorage.Shared.RemoteEvents:WaitForChild("ProgressionEvent")
local MatchEvent       = ReplicatedStorage.Shared.RemoteEvents:WaitForChild("MatchEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local COLORS, FONTS = UITheme.COLORS, UITheme.FONTS

-- Display timing (seconds). Cosmetic only, so it lives here, not in Config.
local LINE_DELAY     = 0.3    -- between breakdown lines appearing
local FILL_DURATION  = 1.6    -- the XP bar counting up after the lines
local POPUP_DURATION = 2.6    -- how long each level-up popup stays

local ProgressionController = {}

local ui = {}
local animating = false   -- true while the breakdown bar runs; the badge waits for it
local resultsThread = nil

-- ─────────────────────────────────────────
-- BUILDING
-- ─────────────────────────────────────────

local function makeGui(name : string, displayOrder : number) : ScreenGui
    local gui = Instance.new("ScreenGui")
    gui.Name = name
    gui.ResetOnSpawn = false
    gui.DisplayOrder = displayOrder
    gui.Parent = playerGui
    return gui
end

-- Top-left badge: level number, title, and progress to the next level
local function buildBadge()
    local gui = makeGui("ProgressionBadge", 5)
    local panel = UITheme.panel(gui, "Badge", UDim2.new(0, 12, 0, 8), UDim2.new(0, 236, 0, 52))

    local levelBox = Instance.new("Frame")
    levelBox.Name = "LevelBox"
    levelBox.Position = UDim2.new(0, 6, 0, 6)
    levelBox.Size = UDim2.new(0, 40, 0, 40)
    levelBox.BackgroundColor3 = COLORS.teslaDark
    levelBox.BorderSizePixel = 0
    levelBox.Parent = panel
    UITheme.corner(levelBox, 8)
    UITheme.stroke(levelBox, COLORS.tesla, 1.5)

    local levelNumber = UITheme.label(levelBox, "Level", "1", FONTS.header, 24, COLORS.text)
    levelNumber.Size = UDim2.new(1, 0, 1, 0)

    local title = UITheme.label(panel, "Title", "", FONTS.header, 15, COLORS.amber)
    title.Position = UDim2.new(0, 54, 0, 3)
    title.Size = UDim2.new(1, -62, 0, 20)
    title.TextXAlignment = Enum.TextXAlignment.Left

    local _, fill = UITheme.bar(panel, "Bar", UDim2.new(0, 54, 0, 26), UDim2.new(1, -62, 0, 10))

    local xpText = UITheme.label(panel, "XPText", "", FONTS.body, 11, COLORS.subtext)
    xpText.Position = UDim2.new(0, 54, 0, 37)
    xpText.Size = UDim2.new(1, -62, 0, 12)
    xpText.TextXAlignment = Enum.TextXAlignment.Left

    ui.badge = { levelNumber = levelNumber, title = title, fill = fill, xpText = xpText, levelBox = levelBox }
end

-- End-of-match card: one line per XP source, a total, and a bar that
-- fills from the old XP to the new XP (looping through level-ups)
local function buildResults()
    local gui = makeGui("MatchXP", 8)
    gui.Enabled = false

    local panel = UITheme.panel(gui, "Panel", UDim2.new(0.5, -180, 1, -232), UDim2.new(0, 360, 0, 216))
    UITheme.padding(panel, 14)

    local header = UITheme.label(panel, "Header", "MATCH XP", FONTS.header, 20, COLORS.tesla)
    header.Size = UDim2.new(1, 0, 0, 24)
    header.TextXAlignment = Enum.TextXAlignment.Left

    local list = Instance.new("Frame")
    list.Name = "Lines"
    list.BackgroundTransparency = 1
    list.Position = UDim2.new(0, 0, 0, 28)
    list.Size = UDim2.new(1, 0, 0, 108)
    list.Parent = panel
    local layout = Instance.new("UIListLayout")
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 2)
    layout.Parent = list

    local total = UITheme.label(panel, "Total", "", FONTS.header, 18, COLORS.text)
    total.Position = UDim2.new(0, 0, 0, 138)
    total.Size = UDim2.new(1, 0, 0, 22)
    total.TextXAlignment = Enum.TextXAlignment.Right

    local level = UITheme.label(panel, "Level", "", FONTS.header, 16, COLORS.text)
    level.Position = UDim2.new(0, 0, 0, 138)
    level.Size = UDim2.new(0.5, 0, 0, 22)
    level.TextXAlignment = Enum.TextXAlignment.Left

    local _, fill = UITheme.bar(panel, "Bar", UDim2.new(0, 0, 0, 166), UDim2.new(1, 0, 0, 14))

    local xpText = UITheme.label(panel, "XPText", "", FONTS.body, 12, COLORS.subtext)
    xpText.Position = UDim2.new(0, 0, 0, 182)
    xpText.Size = UDim2.new(1, 0, 0, 14)
    xpText.TextXAlignment = Enum.TextXAlignment.Right

    ui.results = { gui = gui, list = list, total = total, level = level, fill = fill, xpText = xpText }
end

-- Center popup for each level reached
local function buildLevelUp()
    local gui = makeGui("LevelUp", 12)
    gui.Enabled = false

    local panel = UITheme.panel(gui, "Panel", UDim2.new(0.5, 0, 0.36, 0), UDim2.new(0, 300, 0, 128))
    panel.AnchorPoint = Vector2.new(0.5, 0.5)
    -- recolor the panel's edge: only one UIStroke per frame is drawn
    local edge = panel:FindFirstChildOfClass("UIStroke")
    edge.Color = COLORS.tesla
    edge.Thickness = 2
    local scale = Instance.new("UIScale")   -- scaled for the pop-in animation
    scale.Parent = panel

    local caption = UITheme.label(panel, "Caption", "LEVEL UP", FONTS.header, 18, COLORS.tesla)
    caption.Position = UDim2.new(0, 0, 0, 10)
    caption.Size = UDim2.new(1, 0, 0, 22)

    local level = UITheme.label(panel, "Level", "", FONTS.header, 44, COLORS.text)
    level.Position = UDim2.new(0, 0, 0, 32)
    level.Size = UDim2.new(1, 0, 0, 50)

    local rewards = UITheme.label(panel, "Rewards", "", FONTS.body, 15, COLORS.amber)
    rewards.Position = UDim2.new(0, 0, 0, 90)
    rewards.Size = UDim2.new(1, 0, 0, 22)

    ui.levelUp = { gui = gui, scale = scale, level = level, rewards = rewards }
end

-- ─────────────────────────────────────────
-- DISPLAY
-- ─────────────────────────────────────────

local function formatXpText(totalXp : number) : (number, string, number)
    local level, into, needed = Progression.fromTotalXp(totalXp)
    return level, math.floor(into) .. " / " .. needed .. " XP", into / needed
end

local function updateBadge()
    if animating then return end   -- the breakdown calls this again when it ends
    local level, text, fraction = formatXpText(player:GetAttribute("XP") or 0)
    local badge = ui.badge
    if badge.levelNumber.Text ~= tostring(level) and badge.levelNumber.Text ~= "" then
        -- brief flash on the badge when the level changes
        badge.levelBox.BackgroundColor3 = COLORS.tesla
        TweenService:Create(badge.levelBox, TweenInfo.new(0.8), { BackgroundColor3 = COLORS.teslaDark }):Play()
    end
    badge.levelNumber.Text = tostring(level)
    badge.xpText.Text = text
    badge.title.Text = string.upper(player:GetAttribute("Title") or "")
    TweenService:Create(badge.fill, TweenInfo.new(0.4, Enum.EasingStyle.Quad), { Size = UDim2.new(fraction, 0, 1, 0) }):Play()
end

local function showLevelUp(reward)
    local popup = ui.levelUp
    local parts = { "+" .. reward.scrap .. " " .. DailyRewardConfig.CURRENCY_NAME }
    if reward.keys > 0 then
        table.insert(parts, "+" .. reward.keys .. " Disaster Key")
    end
    popup.level.Text = "LEVEL " .. reward.level
    popup.rewards.Text = table.concat(parts, "   ")

    popup.scale.Scale = 0.6
    popup.gui.Enabled = true
    TweenService:Create(popup.scale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
    task.wait(POPUP_DURATION)
    popup.gui.Enabled = false
end

local function addLine(text : string, xp : number?, order : number)
    local row = UITheme.label(ui.results.list, "Line" .. order, text, FONTS.body, 15, COLORS.text)
    row.LayoutOrder = order
    row.TextXAlignment = Enum.TextXAlignment.Left
    if xp then
        local amount = UITheme.label(row, "XP", "+" .. xp, FONTS.number, 15, COLORS.tesla)
        amount.Size = UDim2.new(1, 0, 1, 0)
        amount.TextXAlignment = Enum.TextXAlignment.Right
    end
    row.TextTransparency = 1
    TweenService:Create(row, TweenInfo.new(0.25), { TextTransparency = 0 }):Play()
end

-- Counts the bar from xpBefore to xpAfter over FILL_DURATION, wrapping to
-- an empty bar each time a level is crossed
local function runFill(xpBefore : number, xpAfter : number)
    local results = ui.results
    local started = os.clock()
    while true do
        local alpha = math.min((os.clock() - started) / FILL_DURATION, 1)
        alpha = 1 - (1 - alpha) ^ 2   -- ease out: fast start, slow finish
        local level, text, fraction = formatXpText(xpBefore + (xpAfter - xpBefore) * alpha)
        results.level.Text = "LEVEL " .. level
        results.xpText.Text = text
        results.fill.Size = UDim2.new(fraction, 0, 1, 0)
        if alpha >= 1 then break end
        RunService.Heartbeat:Wait()
    end
end

local function clearLines()
    for _, child in ipairs(ui.results.list:GetChildren()) do
        if child:IsA("TextLabel") then child:Destroy() end
    end
end

local function hideResults()
    if resultsThread and coroutine.running() ~= resultsThread then
        task.cancel(resultsThread)
    end
    resultsThread = nil
    ui.results.gui.Enabled = false
    ui.levelUp.gui.Enabled = false
    animating = false
    updateBadge()
end

-- Plays the whole breakdown. Runs in its own thread so it can wait.
local function playResults(payload)
    local results = ui.results
    clearLines()
    results.total.Text = ""
    results.gui.Enabled = true

    if payload.idle then
        addLine("No XP: buy a machine to earn XP", nil, 1)
        local _, text, fraction = formatXpText(player:GetAttribute("XP") or 0)
        results.xpText.Text = text
        results.fill.Size = UDim2.new(fraction, 0, 1, 0)
        return
    end

    animating = true
    runFill(payload.xpBefore, payload.xpBefore)   -- show the starting bar
    local total = 0
    for i, line in ipairs(payload.lines) do
        task.wait(LINE_DELAY)
        addLine(line.label, line.xp, i)
        total += line.xp
        results.total.Text = "+" .. total .. " XP"
    end
    task.wait(LINE_DELAY)
    runFill(payload.xpBefore, payload.xpAfter)
    animating = false
    updateBadge()

    for _, reward in ipairs(payload.levelUps) do
        showLevelUp(reward)
    end
end

-- ─────────────────────────────────────────
-- EVENTS
-- ─────────────────────────────────────────

local function onProgressionEvent(payload)
    if type(payload) ~= "table" then return end

    if payload.action == "MATCH_XP" then
        hideResults()
        resultsThread = task.spawn(playResults, payload)
    elseif payload.action == "XP_GAINED" and type(payload.levelUps) == "table" then
        -- outside a match: the badge updates from the attribute; just
        -- celebrate any level reached
        task.spawn(function()
            for _, reward in ipairs(payload.levelUps) do
                showLevelUp(reward)
            end
        end)
    end
end

function ProgressionController.init()
    buildBadge()
    buildResults()
    buildLevelUp()

    player:GetAttributeChangedSignal("XP"):Connect(updateBadge)
    player:GetAttributeChangedSignal("Title"):Connect(updateBadge)
    updateBadge()

    ProgressionEvent.OnClientEvent:Connect(onProgressionEvent)

    -- the breakdown belongs to the end screen; close it when the next
    -- match flow starts
    MatchEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.action == "STATE_CHANGED"
            and payload.newState ~= GameState.ENDING then
            hideResults()
        end
    end)
end

return ProgressionController

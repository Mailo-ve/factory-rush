-- ProgressionController.lua
-- Owns: the client side of XP: the level badge and XP bar (top left),
--       the level road (opened from the badge), the end-of-match XP
--       breakdown, and the level-up popup
-- Reads: the LocalPlayer's XP attribute (set by ProgressionService) and
--        ProgressionEvent payloads. Displays only; the server grants XP.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local TweenService      = game:GetService("TweenService")

local Progression = require(ReplicatedStorage.Shared.Util.Progression)
local GameState   = require(ReplicatedStorage.Shared.State.GameState)
local UITheme     = require(script.Parent.Parent.UITheme)

local ProgressionEvent = ReplicatedStorage.Shared.RemoteEvents:WaitForChild("ProgressionEvent")
local MatchEvent       = ReplicatedStorage.Shared.RemoteEvents:WaitForChild("MatchEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local COLORS, FONTS = UITheme.COLORS, UITheme.FONTS

-- Display timing and sizes. Cosmetic only, so they live here, not in Config.
local LINE_DELAY     = 0.3    -- between breakdown lines appearing
local FILL_DURATION  = 1.6    -- the XP bar counting up after the lines
local POPUP_DURATION = 2.6    -- how long each level-up popup stays
local ROAD_AHEAD     = 25     -- levels shown past the current one
local ROAD_BEHIND    = 2      -- reached levels still shown, for context
local CARD_WIDTH     = 120

local ProgressionController = {}

local ui = {}
local animating = false   -- true while the breakdown bar runs; the badge waits for it
local resultsThread = nil

-- ─────────────────────────────────────────
-- HELPERS
-- ─────────────────────────────────────────

local function makeGui(name : string, displayOrder : number) : ScreenGui
    local gui = Instance.new("ScreenGui")
    gui.Name = name
    gui.ResetOnSpawn = false
    gui.DisplayOrder = displayOrder
    gui.Parent = playerGui
    return gui
end

local function formatXpText(totalXp : number) : (number, string, number)
    local level, into, needed = Progression.fromTotalXp(totalXp)
    return level, math.floor(into) .. " / " .. needed .. " XP", into / needed
end

local function describeRewards(rewards, separator : string) : string
    local parts = {}
    for _, reward in ipairs(rewards) do
        table.insert(parts, "+" .. Progression.describeReward(reward))
    end
    return table.concat(parts, separator)
end

-- First milestone level above the given one (for the badge teaser)
local function nextMilestone(level : number) : number
    local candidate = level + 1
    while not Progression.isMilestone(candidate) do
        candidate += 1
    end
    return candidate
end

-- ─────────────────────────────────────────
-- BUILDING
-- ─────────────────────────────────────────

-- Top-left badge: level, title, progress, and a teaser for the next
-- milestone. Clicking it opens the level road.
local function buildBadge()
    local gui = makeGui("ProgressionBadge", 5)
    local panel = UITheme.panel(gui, "Badge", UDim2.new(0, 12, 0, 8), UDim2.new(0, 280, 0, 64))

    local levelBox = Instance.new("Frame")
    levelBox.Name = "LevelBox"
    levelBox.Position = UDim2.new(0, 8, 0, 8)
    levelBox.Size = UDim2.new(0, 48, 0, 48)
    levelBox.BackgroundColor3 = COLORS.teslaDark
    levelBox.BorderSizePixel = 0
    levelBox.Parent = panel
    UITheme.corner(levelBox, 8)
    UITheme.stroke(levelBox, COLORS.tesla, 1.5)

    local levelNumber = UITheme.label(levelBox, "Level", "1", FONTS.header, 30, COLORS.text)
    levelNumber.Size = UDim2.new(1, 0, 1, 0)

    local title = UITheme.label(panel, "Title", "", FONTS.header, 20, COLORS.amber)
    title.Position = UDim2.new(0, 66, 0, 4)
    title.Size = UDim2.new(1, -74, 0, 22)
    title.TextXAlignment = Enum.TextXAlignment.Left

    local _, fill = UITheme.bar(panel, "Bar", UDim2.new(0, 66, 0, 29), UDim2.new(1, -74, 0, 12))

    local xpText = UITheme.label(panel, "XPText", "", FONTS.body, 13, COLORS.subtext)
    xpText.Position = UDim2.new(0, 66, 0, 43)
    xpText.Size = UDim2.new(0.5, -40, 0, 16)
    xpText.TextXAlignment = Enum.TextXAlignment.Left

    local teaser = UITheme.label(panel, "Teaser", "", FONTS.body, 13, COLORS.tesla)
    teaser.Position = UDim2.new(0.5, 0, 0, 43)
    teaser.Size = UDim2.new(0.5, -8, 0, 16)
    teaser.TextXAlignment = Enum.TextXAlignment.Right

    -- an invisible button over the whole badge makes it clickable/tappable
    local button = Instance.new("TextButton")
    button.Name = "OpenRoad"
    button.Text = ""
    button.BackgroundTransparency = 1
    button.Size = UDim2.new(1, 0, 1, 0)
    button.ZIndex = 5
    button.Parent = panel

    ui.badge = {
        levelNumber = levelNumber, title = title, fill = fill, xpText = xpText,
        teaser = teaser, levelBox = levelBox, button = button,
    }
end

-- The level road: a horizontal strip of upcoming levels and their rewards
local function buildRoad()
    local gui = makeGui("LevelRoad", 11)
    gui.Enabled = false

    local panel = UITheme.panel(gui, "Panel", UDim2.new(0.5, 0, 0.5, 0), UDim2.new(0.92, 0, 0, 300))
    panel.AnchorPoint = Vector2.new(0.5, 0.5)
    panel.BackgroundTransparency = 0.04
    UITheme.padding(panel, 16)
    local sizeLimit = Instance.new("UISizeConstraint")   -- caps width on big screens
    sizeLimit.MaxSize = Vector2.new(860, 300)
    sizeLimit.Parent = panel

    local header = UITheme.label(panel, "Header", "LEVEL ROAD", FONTS.header, 26, COLORS.tesla)
    header.Size = UDim2.new(1, -40, 0, 30)
    header.TextXAlignment = Enum.TextXAlignment.Left

    local subtitle = UITheme.label(panel, "Subtitle", "", FONTS.body, 14, COLORS.subtext)
    subtitle.Position = UDim2.new(0, 0, 0, 32)
    subtitle.Size = UDim2.new(1, -40, 0, 18)
    subtitle.TextXAlignment = Enum.TextXAlignment.Left

    local close = Instance.new("TextButton")
    close.Name = "Close"
    close.Text = "X"
    close.Font = FONTS.header
    close.TextSize = 20
    close.TextColor3 = COLORS.text
    close.BackgroundColor3 = COLORS.panelLight
    close.Position = UDim2.new(1, -34, 0, 0)
    close.Size = UDim2.new(0, 34, 0, 34)
    close.Parent = panel
    UITheme.corner(close, 6)

    local strip = Instance.new("ScrollingFrame")
    strip.Name = "Strip"
    strip.Position = UDim2.new(0, 0, 0, 62)
    strip.Size = UDim2.new(1, 0, 1, -62)
    strip.BackgroundTransparency = 1
    strip.BorderSizePixel = 0
    strip.ScrollingDirection = Enum.ScrollingDirection.X
    strip.AutomaticCanvasSize = Enum.AutomaticSize.X   -- canvas grows with the cards
    strip.CanvasSize = UDim2.new(0, 0, 0, 0)
    strip.ScrollBarThickness = 6
    strip.ScrollBarImageColor3 = COLORS.edge
    strip.Parent = panel
    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Horizontal
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 10)
    layout.Parent = strip

    ui.road = { gui = gui, subtitle = subtitle, strip = strip, close = close }
end

-- End-of-match card: one line per XP source, a total, and a bar that
-- fills from the old XP to the new XP (looping through level-ups)
local function buildResults()
    local gui = makeGui("MatchXP", 8)
    gui.Enabled = false

    local panel = UITheme.panel(gui, "Panel", UDim2.new(0.5, -190, 1, -246), UDim2.new(0, 380, 0, 230))
    UITheme.padding(panel, 14)

    local header = UITheme.label(panel, "Header", "MATCH XP", FONTS.header, 24, COLORS.tesla)
    header.Size = UDim2.new(1, 0, 0, 26)
    header.TextXAlignment = Enum.TextXAlignment.Left

    local list = Instance.new("Frame")
    list.Name = "Lines"
    list.BackgroundTransparency = 1
    list.Position = UDim2.new(0, 0, 0, 30)
    list.Size = UDim2.new(1, 0, 0, 112)
    list.Parent = panel
    local layout = Instance.new("UIListLayout")
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 2)
    layout.Parent = list

    local total = UITheme.label(panel, "Total", "", FONTS.header, 20, COLORS.text)
    total.Position = UDim2.new(0, 0, 0, 146)
    total.Size = UDim2.new(1, 0, 0, 24)
    total.TextXAlignment = Enum.TextXAlignment.Right

    local level = UITheme.label(panel, "Level", "", FONTS.header, 20, COLORS.text)
    level.Position = UDim2.new(0, 0, 0, 146)
    level.Size = UDim2.new(0.5, 0, 0, 24)
    level.TextXAlignment = Enum.TextXAlignment.Left

    local _, fill = UITheme.bar(panel, "Bar", UDim2.new(0, 0, 0, 174), UDim2.new(1, 0, 0, 14))

    local xpText = UITheme.label(panel, "XPText", "", FONTS.body, 13, COLORS.subtext)
    xpText.Position = UDim2.new(0, 0, 0, 188)
    xpText.Size = UDim2.new(1, 0, 0, 16)
    xpText.TextXAlignment = Enum.TextXAlignment.Right

    ui.results = { gui = gui, list = list, total = total, level = level, fill = fill, xpText = xpText }
end

-- Center popup for each level reached
local function buildLevelUp()
    local gui = makeGui("LevelUp", 12)
    gui.Enabled = false

    local panel = UITheme.panel(gui, "Panel", UDim2.new(0.5, 0, 0.36, 0), UDim2.new(0, 320, 0, 136))
    panel.AnchorPoint = Vector2.new(0.5, 0.5)
    -- recolor the panel's edge: only one UIStroke per frame is drawn
    local edge = panel:FindFirstChildOfClass("UIStroke")
    edge.Color = COLORS.tesla
    edge.Thickness = 2
    local scale = Instance.new("UIScale")   -- scaled for the pop-in animation
    scale.Parent = panel

    local caption = UITheme.label(panel, "Caption", "LEVEL UP", FONTS.header, 22, COLORS.tesla)
    caption.Position = UDim2.new(0, 0, 0, 8)
    caption.Size = UDim2.new(1, 0, 0, 26)

    local level = UITheme.label(panel, "Level", "", FONTS.header, 48, COLORS.text)
    level.Position = UDim2.new(0, 0, 0, 34)
    level.Size = UDim2.new(1, 0, 0, 54)

    local rewards = UITheme.label(panel, "Rewards", "", FONTS.body, 16, COLORS.amber)
    rewards.Position = UDim2.new(0, 0, 0, 96)
    rewards.Size = UDim2.new(1, 0, 0, 24)

    ui.levelUp = { gui = gui, scale = scale, level = level, rewards = rewards }
end

-- ─────────────────────────────────────────
-- LEVEL ROAD
-- ─────────────────────────────────────────

-- state: "reached", "next" (the level being worked toward) or "locked"
local function buildRoadCard(level : number, state : string, fraction : number)
    local milestone = Progression.isMilestone(level)
    local card = Instance.new("Frame")
    card.Name = "Level" .. level
    card.LayoutOrder = level
    card.Size = UDim2.new(0, CARD_WIDTH, 1, -12)
    card.BackgroundColor3 = state == "next" and COLORS.teslaDark or COLORS.panelLight
    card.BackgroundTransparency = state == "reached" and 0.5 or 0
    card.BorderSizePixel = 0
    card.Parent = ui.road.strip
    UITheme.corner(card, 8)
    UITheme.padding(card, 8)
    local edgeColor = (state == "next" and COLORS.tesla) or (milestone and COLORS.amber) or COLORS.edge
    UITheme.stroke(card, edgeColor, (state == "next" or milestone) and 2 or 1)

    local textColor = state == "reached" and COLORS.subtext or COLORS.text
    local levelLabel = UITheme.label(card, "Level", "LV " .. level, FONTS.header, 26, textColor)
    levelLabel.Size = UDim2.new(1, 0, 0, 30)

    local rewards = UITheme.label(card, "Rewards", describeRewards(Progression.rewardsForLevel(level), "\n"),
        FONTS.body, 15, milestone and COLORS.amber or textColor)
    rewards.Position = UDim2.new(0, 0, 0, 36)
    rewards.Size = UDim2.new(1, 0, 1, -66)
    rewards.TextWrapped = true
    rewards.TextYAlignment = Enum.TextYAlignment.Top

    local status = UITheme.label(card, "Status", "", FONTS.header, 15, COLORS.subtext)
    status.Position = UDim2.new(0, 0, 1, -22)
    status.Size = UDim2.new(1, 0, 0, 20)
    if state == "reached" then
        status.Text = "UNLOCKED"
    elseif state == "next" then
        -- progress toward this level, inside the card
        local _, fill = UITheme.bar(card, "Bar", UDim2.new(0, 0, 1, -16), UDim2.new(1, 0, 0, 10))
        fill.Size = UDim2.new(fraction, 0, 1, 0)
        status.Position = UDim2.new(0, 0, 1, -38)
        status.Text = "NEXT"
        status.TextColor3 = COLORS.tesla
    end
end

local function refreshRoad()
    local road = ui.road
    for _, child in ipairs(road.strip:GetChildren()) do
        if child:IsA("Frame") then child:Destroy() end
    end

    local level, into, needed = Progression.fromTotalXp(player:GetAttribute("XP") or 0)
    road.subtitle.Text = string.format("Level %d  ·  %d / %d XP to level %d. Every level pays out; gold levels pay extra.",
        level, math.floor(into), needed, level + 1)

    local first = math.max(2, level - ROAD_BEHIND + 1)   -- level 1 is where everyone starts
    for shown = first, level + ROAD_AHEAD do
        local state = (shown <= level and "reached") or (shown == level + 1 and "next") or "locked"
        buildRoadCard(shown, state, into / needed)
    end

    -- the strip starts a level or two before "next", so the start is the right view
    road.strip.CanvasPosition = Vector2.new(0, 0)
end

local function setRoadOpen(open : boolean)
    if open then refreshRoad() end
    ui.road.gui.Enabled = open
end

-- ─────────────────────────────────────────
-- DISPLAY
-- ─────────────────────────────────────────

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
    badge.teaser.Text = "Next reward: LV " .. nextMilestone(level) .. " >"
    badge.title.Text = string.upper(player:GetAttribute("Title") or "")
    TweenService:Create(badge.fill, TweenInfo.new(0.4, Enum.EasingStyle.Quad), { Size = UDim2.new(fraction, 0, 1, 0) }):Play()

    if ui.road.gui.Enabled then refreshRoad() end
end

-- levelUp = { level, rewards } from ProgressionService
local function showLevelUp(levelUp)
    local popup = ui.levelUp
    popup.level.Text = "LEVEL " .. levelUp.level
    popup.rewards.Text = describeRewards(levelUp.rewards, "   ")

    popup.scale.Scale = 0.6
    popup.gui.Enabled = true
    TweenService:Create(popup.scale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
    task.wait(POPUP_DURATION)
    popup.gui.Enabled = false
end

local function addLine(text : string, xp : number?, order : number)
    local row = UITheme.label(ui.results.list, "Line" .. order, text, FONTS.body, 16, COLORS.text)
    row.LayoutOrder = order
    row.TextXAlignment = Enum.TextXAlignment.Left
    if xp then
        local amount = UITheme.label(row, "XP", "+" .. xp, FONTS.number, 16, COLORS.tesla)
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
        local level, text, fraction = formatXpText(player:GetAttribute("XP") or 0)
        results.level.Text = "LEVEL " .. level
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

    for _, levelUp in ipairs(payload.levelUps) do
        showLevelUp(levelUp)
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
            for _, levelUp in ipairs(payload.levelUps) do
                showLevelUp(levelUp)
            end
        end)
    end
end

-- Opens the level road (the badge does this; a lobby prompt could too)
function ProgressionController.openRoad()
    setRoadOpen(true)
end

function ProgressionController.init()
    buildBadge()
    buildRoad()
    buildResults()
    buildLevelUp()

    ui.badge.button.Activated:Connect(function()
        setRoadOpen(not ui.road.gui.Enabled)
    end)
    ui.road.close.Activated:Connect(function()
        setRoadOpen(false)
    end)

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

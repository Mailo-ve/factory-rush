-- ProgressionController.lua
-- Owns: the client side of XP: the level badge (top left), the level road
--       window (opened from the badge), the XP column of the end screen,
--       and the level-up popup
-- Reads: the LocalPlayer's XP attribute (set by ProgressionService) and
--        ProgressionEvent payloads. Displays only; the server grants XP.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local TweenService      = game:GetService("TweenService")

local Progression   = require(ReplicatedStorage.Shared.Util.Progression)
local GameState     = require(ReplicatedStorage.Shared.State.GameState)
local UITheme       = require(script.Parent.Parent.UITheme)
local ScreenManager = require(script.Parent.Parent.Services.ScreenManager)

local ProgressionEvent = ReplicatedStorage.Shared.RemoteEvents:WaitForChild("ProgressionEvent")
local MatchEvent       = ReplicatedStorage.Shared.RemoteEvents:WaitForChild("MatchEvent")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local COLORS, FONTS, LAYER = UITheme.COLORS, UITheme.FONTS, UITheme.LAYER

-- Display timing and sizes. Cosmetic only, so they live here, not in Config.
local LINE_DELAY     = 0.3    -- between breakdown lines appearing
local FILL_DURATION  = 1.6    -- the XP bar counting up after the lines
local POPUP_DURATION = 2.6    -- how long each level-up popup stays
local ROAD_AHEAD     = 25     -- levels shown past the current one
local ROAD_BEHIND    = 2      -- reached levels still shown, for context
local CARD_WIDTH     = 120
local ICON_SIZE      = 48
-- Picture under each level road card's rewards, by reward kind. Placeholder
-- Creator Store icons (rbxthumb shows an asset's image); swap in our own art.
local REWARD_ICONS = {
    scrap = "rbxthumb://type=Asset&id=183390140&w=150&h=150",    -- gear
    item  = "rbxthumb://type=Asset&id=9687658780&w=150&h=150",   -- key
}
local ROAD_WINDOW    = "LevelRoad"

local ProgressionController = {}

local ui = {}
local animating = false   -- true while the breakdown bar runs; the badge waits for it
local resultsThread = nil

-- ─────────────────────────────────────────
-- HELPERS
-- ─────────────────────────────────────────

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
    local gui = UITheme.screenGui(playerGui, "ProgressionBadge", LAYER.badge, true)
    local panel = UITheme.panel(gui, "Badge", UDim2.new(0, UITheme.MARGIN, 0, 8), UDim2.new(0, 280, 0, 64))
    UITheme.autoScale(panel, UITheme.HUD_DESIGN_WIDTH, UITheme.HUD_DESIGN_HEIGHT)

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
    local window = UITheme.window(playerGui, ROAD_WINDOW, "LEVEL ROAD", 820, 320)

    local subtitle = UITheme.label(window.body, "Subtitle", "", FONTS.body, 15, COLORS.subtext)
    subtitle.Size = UDim2.new(1, 0, 0, 20)
    subtitle.TextXAlignment = Enum.TextXAlignment.Left

    local strip = Instance.new("ScrollingFrame")
    strip.Name = "Strip"
    strip.Position = UDim2.new(0, 0, 0, 30)
    strip.Size = UDim2.new(1, 0, 1, -30)
    strip.BackgroundTransparency = 1
    strip.BorderSizePixel = 0
    strip.ScrollingDirection = Enum.ScrollingDirection.X
    strip.AutomaticCanvasSize = Enum.AutomaticSize.X   -- canvas grows with the cards
    strip.CanvasSize = UDim2.new(0, 0, 0, 0)
    strip.ScrollBarThickness = 6
    strip.ScrollBarImageColor3 = COLORS.edge
    strip.Parent = window.body
    UITheme.list(strip, Enum.FillDirection.Horizontal, 10)
    -- A ScrollingFrame clips at its edges, and card outlines (Border strokes)
    -- draw outside the card, so leave room for them on every side
    UITheme.padding(strip, 4)

    ScreenManager.register(ROAD_WINDOW, window.gui)
    window.close.Activated:Connect(function()
        ScreenManager.close(ROAD_WINDOW)
    end)

    ui.road = { gui = window.gui, subtitle = subtitle, strip = strip }
end

-- The XP column of the end screen (WinScreen's XPSlot, built by UIBuilder):
-- one line per XP source, a total, and a bar that fills from the old XP to
-- the new XP, looping through level-ups
local function buildResults()
    local slot = playerGui:WaitForChild("WinScreen"):WaitForChild("Overlay"):WaitForChild("Card"):WaitForChild("XPSlot")

    local header = UITheme.label(slot, "Header", "MATCH XP", FONTS.header, 18, COLORS.tesla)
    header.TextXAlignment = Enum.TextXAlignment.Left

    local total = UITheme.label(slot, "Total", "", FONTS.header, 18, COLORS.text)
    total.TextXAlignment = Enum.TextXAlignment.Right

    local list = UITheme.group(slot, "Lines", UDim2.new(0, 0, 0, 28), UDim2.new(1, 0, 1, -112))
    UITheme.list(list, Enum.FillDirection.Vertical, 2)

    local level = UITheme.label(slot, "Level", "", FONTS.header, 20, COLORS.text)
    level.AnchorPoint = Vector2.new(0, 1)
    level.Position = UDim2.new(0, 0, 1, -58)
    level.TextXAlignment = Enum.TextXAlignment.Left

    local xpText = UITheme.label(slot, "XPText", "", FONTS.body, 13, COLORS.subtext)
    xpText.AnchorPoint = Vector2.new(0, 1)
    xpText.Position = UDim2.new(0, 0, 1, -58)
    xpText.TextXAlignment = Enum.TextXAlignment.Right

    local _, fill = UITheme.bar(slot, "Bar", UDim2.new(0, 0, 1, -54), UDim2.new(1, 0, 0, 14))

    -- level-ups during the end screen show here instead of as a popup
    local levelUpLine = UITheme.label(slot, "LevelUpLine", "", FONTS.header, 18, COLORS.amber)
    levelUpLine.AnchorPoint = Vector2.new(0, 1)
    levelUpLine.Position = UDim2.new(0, 0, 1, 0)
    levelUpLine.Size = UDim2.new(1, 0, 0, 34)
    levelUpLine.TextWrapped = true
    levelUpLine.TextXAlignment = Enum.TextXAlignment.Left

    ui.results = {
        list = list, total = total, level = level, fill = fill,
        xpText = xpText, levelUpLine = levelUpLine,
    }
end

-- Center popup for a level reached outside the end screen
local function buildLevelUp()
    local gui = UITheme.screenGui(playerGui, "LevelUp", LAYER.celebration, false)

    local panel = UITheme.panel(gui, "Panel", UDim2.new(0.5, 0, 0.36, 0), UDim2.new(0, 320, 0, 136))
    panel.AnchorPoint = Vector2.new(0.5, 0.5)
    local edge = panel:FindFirstChildOfClass("UIStroke")
    edge.Color = COLORS.tesla
    edge.Thickness = 2
    UITheme.autoScale(panel, 400, 320)
    local scale = Instance.new("UIScale")   -- tweened for the pop-in
    scale.Name = "PopScale"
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
    local card = UITheme.group(ui.road.strip, "Level" .. level, UDim2.new(), UDim2.new(0, CARD_WIDTH, 1, -12))
    card.LayoutOrder = level
    card.BackgroundTransparency = state == "reached" and 0.5 or 0
    card.BackgroundColor3 = state == "next" and COLORS.teslaDark or COLORS.panelLight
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
    rewards.Size = UDim2.new(1, 0, 1, -76)
    rewards.TextWrapped = true
    rewards.TextYAlignment = Enum.TextYAlignment.Top

    -- One picture per card: a key level shows the key, otherwise Scrap
    local iconKind = nil
    for _, reward in ipairs(Progression.rewardsForLevel(level)) do
        if reward.kind == "item" or not iconKind then
            iconKind = reward.kind
        end
    end
    if iconKind and REWARD_ICONS[iconKind] then
        local icon = Instance.new("ImageLabel")
        icon.Name = "Icon"
        icon.BackgroundTransparency = 1
        icon.Image = REWARD_ICONS[iconKind]
        icon.ImageColor3 = milestone and COLORS.amber or COLORS.text
        icon.ImageTransparency = state == "reached" and 0.5 or 0
        icon.ScaleType = Enum.ScaleType.Fit
        icon.AnchorPoint = Vector2.new(0.5, 1)
        icon.Position = UDim2.new(0.5, 0, 1, -44)
        icon.Size = UDim2.new(0, ICON_SIZE, 0, ICON_SIZE)
        icon.Parent = card
    end

    local status = UITheme.label(card, "Status", "", FONTS.header, 15, COLORS.subtext)
    status.Position = UDim2.new(0, 0, 1, -22)
    status.Size = UDim2.new(1, 0, 0, 20)
    if state == "reached" then
        status.Text = "UNLOCKED"
    elseif state == "next" then
        -- progress toward this level, inside the card
        local _, fill = UITheme.bar(card, "Bar", UDim2.new(0, 0, 1, -12), UDim2.new(1, 0, 0, 10))
        fill.Size = UDim2.new(fraction, 0, 1, 0)
        status.Position = UDim2.new(0, 0, 1, -36)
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
    road.subtitle.Text = string.format("Level %d  -  %d / %d XP to level %d. Gold levels pay extra.",
        level, math.floor(into), needed, level + 1)

    local first = math.max(2, level - ROAD_BEHIND + 1)   -- level 1 is where everyone starts
    for shown = first, level + ROAD_AHEAD do
        local state = (shown <= level and "reached") or (shown == level + 1 and "next") or "locked"
        buildRoadCard(shown, state, into / needed)
    end
    -- the strip starts a level or two before "next", so the start is the right view
    road.strip.CanvasPosition = Vector2.new(0, 0)
end

local function openRoad()
    refreshRoad()
    ScreenManager.open(ROAD_WINDOW)
end

-- ─────────────────────────────────────────
-- DISPLAY
-- ─────────────────────────────────────────

local function updateBadge()
    if animating then return end   -- the breakdown calls this again when it ends
    local level, text, fraction = formatXpText(player:GetAttribute("XP") or 0)
    local badge = ui.badge
    if badge.levelNumber.Text ~= tostring(level) then
        -- brief flash on the badge when the level changes
        badge.levelBox.BackgroundColor3 = COLORS.tesla
        TweenService:Create(badge.levelBox, TweenInfo.new(0.8), { BackgroundColor3 = COLORS.teslaDark }):Play()
    end
    badge.levelNumber.Text = tostring(level)
    badge.xpText.Text = text
    badge.teaser.Text = "Next reward: LV " .. nextMilestone(level) .. " >"
    badge.title.Text = string.upper(player:GetAttribute("Title") or "")
    TweenService:Create(badge.fill, TweenInfo.new(0.4, Enum.EasingStyle.Quad), { Size = UDim2.new(fraction, 0, 1, 0) }):Play()

    if ScreenManager.isOpen(ROAD_WINDOW) then refreshRoad() end
end

-- levelUp = { level, rewards } from ProgressionService. Waits for any open
-- window to close first, so it never lands on top of one.
local function showLevelUp(levelUp)
    ScreenManager.waitUntilClear()
    local popup = ui.levelUp
    popup.level.Text = "LEVEL " .. levelUp.level
    popup.rewards.Text = describeRewards(levelUp.rewards, "   ")
    popup.gui.Enabled = true
    UITheme.popIn(popup.scale)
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

local function clearResults()
    if resultsThread and coroutine.running() ~= resultsThread then
        task.cancel(resultsThread)
    end
    resultsThread = nil
    for _, child in ipairs(ui.results.list:GetChildren()) do
        if child:IsA("TextLabel") then child:Destroy() end
    end
    ui.results.total.Text = ""
    ui.results.levelUpLine.Text = ""
    animating = false
    updateBadge()
end

-- Plays the whole breakdown. Runs in its own thread so it can wait.
local function playResults(payload)
    local results = ui.results
    animating = not payload.idle   -- the badge must not show the new XP before the bar does

    -- the results open after the victory effect; start when they can be seen
    local winScreen = playerGui:WaitForChild("WinScreen")
    if not winScreen.Enabled then
        winScreen:GetPropertyChangedSignal("Enabled"):Wait()
    end

    if payload.idle then
        addLine("No XP this match: buy a machine to earn XP", nil, 1)
        runFill(player:GetAttribute("XP") or 0, player:GetAttribute("XP") or 0)
        return
    end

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

    if #payload.levelUps > 0 then
        local last = payload.levelUps[#payload.levelUps]
        local rewards = {}
        for _, levelUp in ipairs(payload.levelUps) do
            table.insert(rewards, describeRewards(levelUp.rewards, "  "))
        end
        results.levelUpLine.Text = "LEVEL UP!  LV " .. last.level .. "   " .. table.concat(rewards, "  ")
        results.levelUpLine.TextTransparency = 1
        TweenService:Create(results.levelUpLine, TweenInfo.new(0.4), { TextTransparency = 0 }):Play()
    end
end

-- ─────────────────────────────────────────
-- EVENTS
-- ─────────────────────────────────────────

local function onProgressionEvent(payload)
    if type(payload) ~= "table" then return end

    if payload.action == "MATCH_XP" then
        clearResults()
        resultsThread = task.spawn(playResults, payload)
    elseif payload.action == "XP_GAINED" and type(payload.levelUps) == "table" then
        -- outside a match: the badge updates from the attribute; celebrate
        -- any level reached once the player's window is closed
        task.spawn(function()
            for _, levelUp in ipairs(payload.levelUps) do
                showLevelUp(levelUp)
            end
        end)
    end
end

-- Opens the level road (the badge does this; a lobby prompt could too)
function ProgressionController.openRoad()
    openRoad()
end

function ProgressionController.init()
    buildBadge()
    buildRoad()
    buildResults()
    buildLevelUp()

    ui.badge.button.Activated:Connect(function()
        if ScreenManager.isOpen(ROAD_WINDOW) then
            ScreenManager.close(ROAD_WINDOW)
        else
            openRoad()
        end
    end)

    player:GetAttributeChangedSignal("XP"):Connect(updateBadge)
    player:GetAttributeChangedSignal("Title"):Connect(updateBadge)
    updateBadge()

    ProgressionEvent.OnClientEvent:Connect(onProgressionEvent)

    -- the XP column belongs to one end screen; wipe it for the next match
    MatchEvent.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" and payload.action == "STATE_CHANGED"
            and payload.newState == GameState.WAITING then
            clearResults()
        end
    end)
end

return ProgressionController

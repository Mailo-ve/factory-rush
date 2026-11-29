-- LeaderboardService.lua
-- Owns: the global all-time rankings (one OrderedDataStore per board) and
--       drawing them on the lobby boards
-- Exposes: init, submit
-- Does not: own the numbers it ranks. Wins and lifetime earnings live in
--           the player's save (PlayerDataService); this only copies them
--           into sorted stores so "who is top 10" can be asked.
--
-- An OrderedDataStore keeps one number per key and can return its keys
-- sorted by that number, which a normal DataStore cannot. Keys here are
-- user ids, so each player has one entry per board that is overwritten.

local DataStoreService    = game:GetService("DataStoreService")
local Players             = game:GetService("Players")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local LeaderboardConfig = require(ReplicatedStorage.Shared.Config.LeaderboardConfig)
local DailyRewardConfig = require(ReplicatedStorage.Shared.Config.DailyRewardConfig)

local PlayerDataService  = require(ServerScriptService.Server.Services.PlayerDataService)
local ParticipantService = require(ServerScriptService.Server.Services.ParticipantService)

local LeaderboardService = {}

-- refreshes triggered by a new score wait at least this long after the
-- previous one, so a match ending with 8 players causes one read, not 8
local MIN_REFRESH_GAP = 30

-- board canvas while showing rows: wider than the sign default so ten
-- rows of small text stay sharp
local CANVAS = Vector2.new(640, 380)

local stores = {}            -- [boardId] = OrderedDataStore
local lastSubmitted = {}     -- [userId] = { [boardId] = value }, skips unchanged writes
local nameCache = {}         -- [userId] = username
local lastRefreshAt = -math.huge
local refreshRequested = false

-- the saved number each board ranks
local function valueFor(boardId : string, data) : number
    if boardId == "wins" then
        return data.savedWins or 0
    end
    return data.lifetimeEarned or 0
end

local function formatValue(value : number, format : string) : string
    if format ~= "money" then
        return tostring(value)
    end
    if value >= 1e9 then return string.format("$%.2fB", value / 1e9) end
    if value >= 1e6 then return string.format("$%.2fM", value / 1e6) end
    if value >= 1e3 then return string.format("$%.1fk", value / 1e3) end
    return "$" .. value
end

-- Usernames for ids not in this server need a web call, so they are cached
local function nameOf(userId : number) : string
    if nameCache[userId] then return nameCache[userId] end
    local player = Players:GetPlayerByUserId(userId)
    local name = player and player.Name
    if not name then
        local ok, result = pcall(Players.GetNameFromUserIdAsync, Players, userId)
        name = ok and result or nil
    end
    if name then
        nameCache[userId] = name
    end
    return name or "Player"
end

-- ─────────────────────────────────────────
-- DRAWING
-- ─────────────────────────────────────────

local function findBoardGui(partName : string)
    local scenery = workspace:FindFirstChild("LobbyScenery")
    local boards  = scenery and scenery:FindFirstChild("Boards")
    local part    = boards and boards:FindFirstChild(partName)
    return part and part:FindFirstChildWhichIsA("SurfaceGui")
end

local function makeLabel(parent, name, text, xScale, wScale, align, color)
    local l = Instance.new("TextLabel")
    l.Name = name
    l.BackgroundTransparency = 1
    l.Position = UDim2.new(xScale, 0, 0, 0)
    l.Size = UDim2.new(wScale, 0, 1, 0)
    l.Font = Enum.Font.GothamMedium
    l.TextScaled = true
    l.TextXAlignment = align
    l.TextColor3 = color
    l.Text = text
    l.Parent = parent
    return l
end

-- Draws rows into the board's existing sign (built by BuildLobby_v2's
-- signText: Plate > Title, Subtitle). rows = { {userId, value}, ... }
local function render(board, rows)
    local gui = findBoardGui(board.part)
    local plate = gui and gui:FindFirstChild("Plate")
    if not plate then return end   -- lobby not built in this place

    gui.CanvasSize = CANVAS
    local title = plate:FindFirstChild("Title")
    local subtitle = plate:FindFirstChild("Subtitle")
    if title then
        title.Text = board.title
        title.Size = UDim2.new(1, 0, 0.17, 0)
    end

    local old = plate:FindFirstChild("Rows")
    if old then old:Destroy() end

    if #rows == 0 then
        -- an empty board still tells people how to get on it
        if subtitle then
            subtitle.Visible = true
            subtitle.Position = UDim2.new(0, 0, 0.45, 0)
            subtitle.Size = UDim2.new(1, 0, 0.14, 0)
            subtitle.Text = board.id == "wins" and "Win a match to claim the first spot"
                or "Finish a match to claim the first spot"
        end
        return
    end
    if subtitle then subtitle.Visible = false end

    local accent = title and title.TextColor3 or Color3.new(1, 1, 1)
    local list = Instance.new("Frame")
    list.Name = "Rows"
    list.BackgroundTransparency = 1
    list.Position = UDim2.new(0, 0, 0.2, 0)
    list.Size = UDim2.new(1, 0, 0.8, 0)
    list.Parent = plate
    local layout = Instance.new("UIListLayout")
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = list

    local rowHeight = 1 / LeaderboardConfig.TOP_COUNT
    for i, row in ipairs(rows) do
        local r = Instance.new("Frame")
        r.Name = "Row" .. i
        r.LayoutOrder = i
        r.BackgroundTransparency = 1
        r.Size = UDim2.new(1, 0, rowHeight, 0)
        r.Parent = list
        -- the top three stand out in the board's accent color
        local color = i <= 3 and accent or Color3.fromRGB(225, 225, 230)
        local inner = Instance.new("Frame")
        inner.BackgroundTransparency = 1
        inner.Position = UDim2.new(0, 0, 0.1, 0)
        inner.Size = UDim2.new(1, 0, 0.8, 0)
        inner.Parent = r
        makeLabel(inner, "Rank", "#" .. i, 0, 0.1, Enum.TextXAlignment.Left, color)
        makeLabel(inner, "NameLabel", row.name, 0.12, 0.58, Enum.TextXAlignment.Left, color)
        makeLabel(inner, "Value", formatValue(row.value, board.format), 0.7, 0.3, Enum.TextXAlignment.Right, color)
    end
end

-- ─────────────────────────────────────────
-- READ / WRITE
-- ─────────────────────────────────────────

local function refresh()
    lastRefreshAt = os.clock()
    refreshRequested = false
    for _, board in ipairs(LeaderboardConfig.BOARDS) do
        local ok, pages = pcall(function()
            return stores[board.id]:GetSortedAsync(false, LeaderboardConfig.TOP_COUNT)
        end)
        if ok then
            local rows = {}
            for _, entry in ipairs(pages:GetCurrentPage()) do
                local userId = tonumber(entry.key)
                if userId and entry.value > 0 then
                    table.insert(rows, { name = nameOf(userId), value = entry.value })
                end
            end
            render(board, rows)
        else
            -- keep the last drawn rows; the next refresh tries again
            warn("LeaderboardService: could not read " .. board.store .. ": " .. tostring(pages))
        end
    end
end

-- Copies the player's saved numbers into the ranking stores. Call after
-- their wins or earnings change. Does not yield; bots are ignored.
function LeaderboardService.submit(player : Player)
    if not ParticipantService.isHuman(player) or player.UserId <= 0 then return end
    local data = PlayerDataService.get(player)
    if not data then return end

    local userId = player.UserId
    local sent = lastSubmitted[userId] or {}
    lastSubmitted[userId] = sent
    for _, board in ipairs(LeaderboardConfig.BOARDS) do
        local value = math.floor(valueFor(board.id, data))
        if value > 0 and sent[board.id] ~= value then
            sent[board.id] = value
            task.spawn(function()
                local ok, err = pcall(function()
                    stores[board.id]:SetAsync(tostring(userId), value)
                end)
                if ok then
                    refreshRequested = true
                else
                    sent[board.id] = nil   -- retry on the next submit
                    warn("LeaderboardService: could not write " .. board.store .. ": " .. tostring(err))
                end
            end)
        end
    end
end

-- ─────────────────────────────────────────
-- INIT
-- ─────────────────────────────────────────

function LeaderboardService.init()
    for _, board in ipairs(LeaderboardConfig.BOARDS) do
        stores[board.id] = DataStoreService:GetOrderedDataStore(board.store)
    end

    -- on join: puts existing players' numbers on the boards right away,
    -- instead of only after their next match
    local function onPlayerAdded(player : Player)
        if PlayerDataService.waitForData(player, DailyRewardConfig.DATA_WAIT_TIMEOUT) then
            LeaderboardService.submit(player)
        end
    end
    Players.PlayerAdded:Connect(onPlayerAdded)
    Players.PlayerRemoving:Connect(function(player)
        lastSubmitted[player.UserId] = nil
    end)
    for _, player in ipairs(Players:GetPlayers()) do
        task.spawn(onPlayerAdded, player)
    end

    -- one loop for both the regular refresh and the sooner one after a
    -- new score, so reads never overlap
    task.spawn(function()
        while true do
            local since = os.clock() - lastRefreshAt
            if since >= LeaderboardConfig.REFRESH_SECONDS
                or (refreshRequested and since >= MIN_REFRESH_GAP) then
                refresh()
            end
            task.wait(1)
        end
    end)
end

return LeaderboardService

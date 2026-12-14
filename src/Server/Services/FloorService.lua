-- FloorService.lua
-- Owns: plot floor ownership (Scrap buys and Game Pass floors), the
--       equipped floor, and painting it onto the player's plot
-- Exposes: init, applyToPlot
-- Does not: build plots (PlotSetup) or decide who has which plot
--           (PlotManager). Bots keep the default floor.
--
-- Two kinds of ownership:
--   Scrap floors      saved in data.floors.owned when bought
--   Game Pass floors  owned on Roblox's side. Checked once per session with
--                     UserOwnsGamePassAsync and remembered in passOwned;
--                     a purchase made right now arrives through
--                     PromptGamePassPurchaseFinished.

local MarketplaceService  = game:GetService("MarketplaceService")
local Players             = game:GetService("Players")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local FloorConfig = require(ReplicatedStorage.Shared.Config.FloorConfig)

local PlayerDataService   = require(ServerScriptService.Server.Services.PlayerDataService)
local CurrencyService     = require(ServerScriptService.Server.Services.CurrencyService)
local NotificationService = require(ServerScriptService.Server.Services.NotificationService)
local AnalyticsLogger     = require(ServerScriptService.Server.Services.AnalyticsLogger)
local PlotSetup           = require(ServerScriptService.Server.Services.PlotSetup)
local PlotManager         = require(ServerScriptService.Server.Managers.PlotManager)

local FloorEvent = ReplicatedStorage.Shared.RemoteEvents.FloorEvent

local FloorService = {}

local DATA_WAIT_TIMEOUT = 15
local GRID_NAME         = "FloorGrid"

local defsById = {}
for _, def in ipairs(FloorConfig.FLOORS) do
    defsById[def.id] = def
end

-- [userId] = { [floorId] = true } for Game Pass floors owned this session
local passOwned = {}

-- ─────────────────────────────────────────
-- OWNERSHIP
-- ─────────────────────────────────────────

local function isFree(def) : boolean
    return def.cost == nil and def.gamePassId == nil
end

local function owns(player : Player, def, data) : boolean
    if isFree(def) then return true end
    if def.gamePassId then
        return passOwned[player.UserId] ~= nil and passOwned[player.UserId][def.id] == true
    end
    return data.floors.owned[def.id] == true
end

-- Asks Roblox which floor passes this player owns. A failed check (Roblox
-- down) just means the floor looks unowned until they rejoin; it never
-- grants anything by mistake.
local function loadPassOwnership(player : Player)
    local owned = {}
    for _, def in ipairs(FloorConfig.FLOORS) do
        if def.gamePassId and def.gamePassId ~= 0 then
            local ok, result = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, def.gamePassId)
            if ok and result then
                owned[def.id] = true
            end
        end
    end
    passOwned[player.UserId] = owned
end

-- ─────────────────────────────────────────
-- PAINTING THE PLOT
-- ─────────────────────────────────────────

-- Thin glowing lines on top of the floor. They are pure decoration:
-- no collision, no touch, and no raycast hits (Floor Is Lava raycasts down
-- to see if you stand on "Platform", and a line must not hide the floor).
local function buildGrid(plotModel : Model, platform : BasePart, grid)
    local folder = Instance.new("Folder")
    folder.Name = GRID_NAME

    local size = platform.Size
    local top = size.Y / 2 + 0.03
    local function line(offset : Vector3, lineSize : Vector3)
        local part = Instance.new("Part")
        part.Name = "GridLine"
        part.Anchored = true
        part.CanCollide = false
        part.CanTouch = false
        part.CanQuery = false
        part.CastShadow = false
        part.Material = Enum.Material.Neon
        part.Color = grid.color
        part.Size = lineSize
        part.CFrame = platform.CFrame * CFrame.new(offset)
        part.Parent = folder
    end

    local x = -size.X / 2 + grid.spacing
    while x < size.X / 2 do
        line(Vector3.new(x, top, 0), Vector3.new(grid.width, 0.05, size.Z))
        x += grid.spacing
    end
    local z = -size.Z / 2 + grid.spacing
    while z < size.Z / 2 do
        line(Vector3.new(0, top, z), Vector3.new(size.X, 0.05, grid.width))
        z += grid.spacing
    end

    folder.Parent = plotModel
end

local function paint(plotModel : Model, def)
    local platform = plotModel:FindFirstChild("Platform")
    if not platform or not platform:IsA("BasePart") then return end

    -- remember the template's look the first time, so the default floor
    -- can be put back after a swap mid-match
    if platform:GetAttribute("BaseMaterial") == nil then
        platform:SetAttribute("BaseMaterial", platform.Material.Name)
        platform:SetAttribute("BaseColor", platform.Color)
    end

    local oldGrid = plotModel:FindFirstChild(GRID_NAME)
    if oldGrid then oldGrid:Destroy() end

    if def.material then
        platform.Material = def.material
        platform.Color    = def.color
    else
        platform.Material = Enum.Material[platform:GetAttribute("BaseMaterial")]
        platform.Color    = platform:GetAttribute("BaseColor")
    end

    if def.grid then
        buildGrid(plotModel, platform, def.grid)
    end
end

-- The equipped floor, or the default if it is missing or no longer owned
-- (a Game Pass that failed to load, or a floor removed from the config)
local function equippedDef(player : Player, data)
    local def = data.floors.equipped and defsById[data.floors.equipped]
    if def and owns(player, def, data) then
        return def
    end
    return FloorConfig.FLOORS[1]
end

-- Paints the player's equipped floor onto their plot. MatchManager calls
-- this right after the plot is spawned; equipping mid-match calls it too.
function FloorService.applyToPlot(player : Player, plotModel : Model?)
    local data = PlayerDataService.get(player)
    if not data then return end
    if not plotModel then
        local plotId = PlotManager.getPlotForPlayer(player)
        plotModel = plotId and PlotSetup.getPlotModel(plotId)
    end
    if plotModel then
        paint(plotModel, equippedDef(player, data))
    end
end

-- ─────────────────────────────────────────
-- STATE, BUY, EQUIP
-- ─────────────────────────────────────────

local function sendState(player : Player)
    local data = PlayerDataService.get(player)
    if not data then return end
    local owned = {}
    for _, def in ipairs(FloorConfig.FLOORS) do
        owned[def.id] = owns(player, def, data)
    end
    FloorEvent:FireClient(player, {
        action   = "STATE",
        owned    = owned,
        equipped = equippedDef(player, data).id,
        balance  = CurrencyService.getBalance(player, FloorConfig.CURRENCY_ID),
    })
end

local function equip(player : Player, data, def)
    data.floors.equipped = if isFree(def) then false else def.id
    PlayerDataService.save(player)
    FloorService.applyToPlot(player)
end

local function buy(player : Player, id)
    local data = PlayerDataService.get(player)
    local def = type(id) == "string" and defsById[id]
    if not data or not def then return end

    if owns(player, def, data) then
        NotificationService.notify(player, "You already own " .. def.name, "info")
        return
    end

    if def.gamePassId then
        if def.gamePassId == 0 then
            NotificationService.notify(player, def.name .. " is coming soon", "info")
            return
        end
        -- Roblox shows its own purchase window; the result comes back
        -- through PromptGamePassPurchaseFinished below
        MarketplaceService:PromptGamePassPurchase(player, def.gamePassId)
        return
    end

    if not CurrencyService.spend(player, FloorConfig.CURRENCY_ID, def.cost) then
        NotificationService.notify(player, "Not enough Scrap", "error")
        sendState(player)
        return
    end
    data.floors.owned[def.id] = true
    AnalyticsLogger.scrapSpent(player, def.cost, "Floor_" .. def.id)
    equip(player, data, def)   -- saves
    NotificationService.notify(player, "Bought " .. def.name .. ". It is on your plot now.", "info")
    sendState(player)
end

local function onEquipRequest(player : Player, id)
    local data = PlayerDataService.get(player)
    if not data then return end
    local def = if id == false then FloorConfig.FLOORS[1] else (type(id) == "string" and defsById[id])
    if not def or not owns(player, def, data) then return end
    equip(player, data, def)
    sendState(player)
end

local function onPassPurchaseFinished(player : Player, passId : number, purchased : boolean)
    if not purchased then return end
    for _, def in ipairs(FloorConfig.FLOORS) do
        if def.gamePassId == passId and passId ~= 0 then
            passOwned[player.UserId] = passOwned[player.UserId] or {}
            passOwned[player.UserId][def.id] = true
            local data = PlayerDataService.get(player)
            if data then
                equip(player, data, def)
            end
            NotificationService.notify(player, "Thanks! " .. def.name .. " is yours and on your plot.", "info", 5)
            sendState(player)
        end
    end
end

-- ─────────────────────────────────────────
-- INIT
-- ─────────────────────────────────────────

local function onPlayerAdded(player : Player)
    loadPassOwnership(player)
    if PlayerDataService.waitForData(player, DATA_WAIT_TIMEOUT) then
        sendState(player)
    end
end

function FloorService.init()
    FloorEvent.OnServerEvent:Connect(function(player : Player, payload)
        if typeof(payload) ~= "table" then return end
        if payload.action == "READY" then
            sendState(player)
        elseif payload.action == "BUY" then
            buy(player, payload.id)
        elseif payload.action == "EQUIP" then
            onEquipRequest(player, payload.id)
        end
    end)

    MarketplaceService.PromptGamePassPurchaseFinished:Connect(onPassPurchaseFinished)
    Players.PlayerAdded:Connect(onPlayerAdded)
    Players.PlayerRemoving:Connect(function(player)
        passOwned[player.UserId] = nil
    end)
    for _, player in ipairs(Players:GetPlayers()) do
        task.spawn(onPlayerAdded, player)
    end
end

return FloorService

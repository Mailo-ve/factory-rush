-- ScrapCrateService.lua
-- Owns: the Scrap crates out in the world: where they spawn, opening them,
--       and each player's daily crate limit
-- Exposes: init
-- Saved data it uses: data.scrapCrates = { day : number, collected : number }
-- Does not: build the spot markers (tools/generators/BuildStreetProps.lua does)
--
-- Double-claim safety: a crate is marked opened before anything is granted,
-- with no yield in between. Roblox runs one Luau thread at a time, so two
-- players triggering the same crate in the same frame are handled one after
-- the other and the second one sees it already opened.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ScrapCrateConfig = require(ReplicatedStorage.Shared.Config.ScrapCrateConfig)
local SoundPlayer      = require(ReplicatedStorage.Shared.Util.SoundPlayer)
local ScrapBoost       = require(ReplicatedStorage.Shared.Util.ScrapBoost)

local PlayerDataService   = require(ServerScriptService.Server.Services.PlayerDataService)
local CurrencyService     = require(ServerScriptService.Server.Services.CurrencyService)
local NotificationService = require(ServerScriptService.Server.Services.NotificationService)
local AnalyticsLogger     = require(ServerScriptService.Server.Services.AnalyticsLogger)

local ScrapCrateService = {}

local spots : { BasePart } = {}
local occupied : { [BasePart]: boolean } = {}
local rng = Random.new()

-- A Scrap boost event scales the crate amounts and the daily cap together
local function dailyCap() : number
    return ScrapBoost.apply(ScrapCrateConfig.DAILY_CAP)
end

local function getToday() : number
    return os.time() // ScrapCrateConfig.DAY_LENGTH
end

local function format(text : string, values) : string
    return (text:gsub("{(%w+)}", function(key)
        return tostring(values[key])
    end))
end

-- ─────────────────────────────────────────
-- THE CRATE MODEL
-- ─────────────────────────────────────────

local function addPart(model, name, cframe, size, material, color)
    local p = Instance.new("Part")
    p.Name = name
    p.Anchored = true
    p.Size = size
    p.CFrame = cframe
    p.Material = material
    p.Color = color
    p.TopSurface = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    p.Parent = model
    return p
end

-- A small work crate with a hazard band and a warm glow, so it can be
-- spotted in the dark from a distance
local function buildCrate(spot : BasePart) : (Model, BasePart)
    local model = Instance.new("Model")
    model.Name = "ScrapCrate"
    local base = spot.CFrame * CFrame.Angles(0, math.rad(rng:NextNumber(0, 360)), 0)
    local body = addPart(model, "Body", base * CFrame.new(0, 1.1, 0), Vector3.new(3.4, 2.2, 2.4),
        Enum.Material.WoodPlanks, Color3.fromRGB(122, 88, 54))
    addPart(model, "Band", base * CFrame.new(0, 1.1, 0), Vector3.new(3.5, 0.5, 2.5),
        Enum.Material.SmoothPlastic, Color3.fromRGB(230, 180, 30))
    addPart(model, "Lid", base * CFrame.new(0, 2.35, 0), Vector3.new(3.6, 0.3, 2.6),
        Enum.Material.Metal, Color3.fromRGB(70, 72, 76))
    model.PrimaryPart = body

    local light = Instance.new("PointLight")
    light.Color = ScrapCrateConfig.GLOW_COLOR
    light.Range = 10
    light.Brightness = 1.5
    light.Shadows = false
    light.Parent = body

    model.Parent = spot.Parent
    return model, body
end

-- ─────────────────────────────────────────
-- SPAWNING AND OPENING
-- ─────────────────────────────────────────

local spawnCrate   -- defined below; opening a crate schedules the next one

local function freeSpot() : BasePart?
    local free = {}
    for _, spot in ipairs(spots) do
        if not occupied[spot] then table.insert(free, spot) end
    end
    if #free == 0 then return nil end
    return free[rng:NextInteger(1, #free)]
end

-- Returns how much Scrap this player can still get from crates today,
-- resetting their counter when a new UTC day has started
local function remainingToday(record) : number
    local today = getToday()
    if record.day ~= today then
        record.day = today
        record.collected = 0
    end
    return dailyCap() - record.collected
end

local function onTriggered(player : Player, crate : Model, spot : BasePart, state)
    if state.opened then return end
    local data = PlayerDataService.get(player)
    if not data then return end

    local record = data.scrapCrates
    local left = remainingToday(record)
    if left <= 0 then
        -- the crate stays for someone else
        NotificationService.notify(player, ScrapCrateConfig.CAPPED_TEXT, "error")
        return
    end

    -- 1. mark the crate opened and record the Scrap (see header)
    state.opened = true
    local amount = math.min(ScrapBoost.apply(rng:NextInteger(ScrapCrateConfig.SCRAP_MIN, ScrapCrateConfig.SCRAP_MAX)), left)
    record.collected += amount

    -- 2. grant and save once
    CurrencyService.add(player, ScrapCrateConfig.CURRENCY_ID, amount)
    AnalyticsLogger.scrapGained(player, amount, Enum.AnalyticsEconomyTransactionType.Gameplay.Name, "ScrapCrate")
    PlayerDataService.save(player)

    NotificationService.notify(player, format(ScrapCrateConfig.GRANT_TEXT, {
        amount = amount, today = record.collected, cap = dailyCap(),
    }), "info")
    -- the spot marker stays, so the sound is not cut off when the crate goes
    SoundPlayer.playAt(ScrapCrateConfig.OPEN_SOUND, spot)

    crate:Destroy()
    occupied[spot] = nil
    task.delay(ScrapCrateConfig.RESPAWN_SECONDS, spawnCrate)
end

function spawnCrate()
    local spot = freeSpot()
    if not spot then return end
    occupied[spot] = true

    local crate, body = buildCrate(spot)
    local state = { opened = false }

    local prompt = Instance.new("ProximityPrompt")
    prompt.Name = "ScrapCratePrompt"
    prompt.ActionText = "Open"
    prompt.ObjectText = ScrapCrateConfig.PROMPT_TEXT
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt.HoldDuration = ScrapCrateConfig.PROMPT_HOLD
    prompt.MaxActivationDistance = ScrapCrateConfig.PROMPT_DISTANCE
    prompt.RequiresLineOfSight = false
    prompt.Parent = body

    prompt.Triggered:Connect(function(player : Player)
        onTriggered(player, crate, spot, state)
    end)
end

function ScrapCrateService.init()
    local folder : Instance? = workspace
    for _, name in ipairs(ScrapCrateConfig.SPOTS_PATH) do
        folder = folder and folder:FindFirstChild(name)
    end
    if not folder then
        warn("ScrapCrateService: no crate spots (run the BuildStreetProps generator); crates are off")
        return
    end

    for _, spot in ipairs(folder:GetChildren()) do
        if spot:IsA("BasePart") then table.insert(spots, spot) end
    end
    for _ = 1, math.min(ScrapCrateConfig.ACTIVE_CRATES, #spots) do
        spawnCrate()
    end
end

return ScrapCrateService

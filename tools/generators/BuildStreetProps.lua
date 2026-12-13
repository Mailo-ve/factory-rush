-- BuildStreetProps.lua
-- Run from the Studio command bar: require(game.ServerStorage.Generators.BuildStreetProps:Clone())
-- Scatters small street clutter (wrecked cars, bins, dumpsters, crates, oil
-- drums, tyre stacks, cones) over the open ground between the fence and the
-- map edge, into workspace.StreetPropsScenery. Safe to re-run: it removes and
-- rebuilds StreetPropsScenery each time. Touches nothing outside it.
--
-- Run it LAST, after the other generators: each cluster is only placed where
-- the ground is clear (an overlap test against everything already built), and
-- never on the ring road, so it fills the gaps between zones without blocking
-- doors, gates or the sprint lanes.

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local WorldConfig = require(game.ReplicatedStorage.Shared.Config.WorldConfig:Clone())

local CONFIG = {
    SEED        = 47,
    CLUSTERS    = 70,     -- how many to place (fewer if the map runs out of room)
    ATTEMPTS    = 900,
    SPACING     = 16,     -- minimum distance between cluster centres
    CLEARANCE   = 2,      -- free space kept around each cluster
    ROAD_MARGIN = 3,      -- distance kept from the road
    PARKED_STEP = 30,     -- spacing of parking spots along the outer side of the road
    PARKED_CHANCE = 0.45, -- chance a parking spot gets a car
    CRATE_SPOTS = 14,     -- markers where ScrapCrateService can put a Scrap crate
    FENCE_X     = 214,    -- just outside the fence and its posts
    FENCE_Z     = 134,
}

-- Each cluster kind with its footprint (half size in studs) and pick weight
local KINDS = {
    { name = "car",       half = Vector2.new(5, 9),   weight = 2 },
    { name = "bins",      half = Vector2.new(4, 3),   weight = 3 },
    { name = "dumpster",  half = Vector2.new(5, 4),   weight = 2 },
    { name = "crates",    half = Vector2.new(4, 4),   weight = 3 },
    { name = "drums",     half = Vector2.new(4, 4),   weight = 3 },
    { name = "tyres",     half = Vector2.new(3, 3),   weight = 2 },
    { name = "roadworks", half = Vector2.new(6, 3),   weight = 2 },
}

local C = {
    carColors = {
        Color3.fromRGB(96, 40, 36), Color3.fromRGB(52, 66, 78), Color3.fromRGB(110, 102, 86),
        Color3.fromRGB(58, 72, 52), Color3.fromRGB(40, 40, 44),
    },
    rust    = Color3.fromRGB(116, 72, 52),
    burnt   = Color3.fromRGB(34, 30, 28),
    glass   = Color3.fromRGB(26, 32, 38),
    tyre    = Color3.fromRGB(28, 28, 30),
    metal   = Color3.fromRGB(70, 72, 76),
    bin     = Color3.fromRGB(78, 84, 80),
    bag     = Color3.fromRGB(22, 22, 24),
    green   = Color3.fromRGB(46, 70, 52),
    wood    = Color3.fromRGB(130, 96, 60),
    drums   = { Color3.fromRGB(150, 56, 40), Color3.fromRGB(46, 70, 110), Color3.fromRGB(116, 72, 52) },
    cone    = Color3.fromRGB(240, 110, 30),
    stripe  = Color3.fromRGB(230, 180, 30),
    stripe2 = Color3.fromRGB(30, 30, 32),
}

local rng = Random.new(CONFIG.SEED)
local partCount = 0

-- ─────────────────────────────────────────
-- HELPERS (the same frame style as BuildConstruction)
-- ─────────────────────────────────────────

local function makePart(parent, name, cframe, size, material, color, class)
    local p = Instance.new(class or "Part")
    p.Name = name
    p.Anchored = true
    p.Size = size
    p.CFrame = cframe
    p.Material = material
    p.Color = color
    p.TopSurface = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    p.Parent = parent
    partCount += 1
    return p
end

-- A box in frame f, by its bottom-center point
local function box(m, f, name, x, y0, z, sx, sy, sz, material, color, turn)
    local cf = f * CFrame.new(x, y0 + sy / 2, z)
    if turn then cf = cf * turn end
    return makePart(m, name, cf, Vector3.new(sx, sy, sz), material, color)
end

-- An upright cylinder in frame f, by its bottom-center point
local function cyl(m, f, name, x, y0, z, diameter, height, material, color)
    local p = makePart(m, name, f * CFrame.new(x, y0 + height / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
        Vector3.new(height, diameter, diameter), material, color)
    p.Shape = Enum.PartType.Cylinder
    return p
end

local function pick(list)
    return list[rng:NextInteger(1, #list)]
end

-- ─────────────────────────────────────────
-- CLUSTERS (each drawn in its own frame, y = 0 on the ground)
-- ─────────────────────────────────────────

local BUILD = {}

-- An abandoned car; one in three is a burnt-out shell
function BUILD.car(m, f)
    local burnt = rng:NextNumber() < 0.33
    local color = burnt and C.burnt or pick(C.carColors)
    local mat = burnt and Enum.Material.CorrodedMetal or Enum.Material.Metal
    box(m, f, "CarBody", 0, 0.9, 0, 6.4, 2, 15, mat, color)
    box(m, f, "CarCabin", 0, 2.9, -0.5, 5.8, 1.9, 7, mat, color)
    box(m, f, "CarGlass", 0, 3.1, -0.5, 6, 1.4, 6.2, Enum.Material.Glass, C.glass)
    box(m, f, "Bumper", 0, 1, 7.6, 6.6, 0.8, 0.4, Enum.Material.Metal, C.metal)
    box(m, f, "Bumper", 0, 1, -7.6, 6.6, 0.8, 0.4, Enum.Material.Metal, C.metal)
    for _, sx in ipairs({ -1, 1 }) do
        for _, sz in ipairs({ -1, 1 }) do
            -- a burnt car has lost a wheel or two and sits lower on that corner
            if not (burnt and rng:NextNumber() < 0.4) then
                local w = makePart(m, "Wheel", f * CFrame.new(sx * 3, 1.1, sz * 4.8), Vector3.new(1, 2.2, 2.2),
                    Enum.Material.Rubber, C.tyre)
                w.Shape = Enum.PartType.Cylinder
            end
        end
    end
end

function BUILD.bins(m, f)
    local n = rng:NextInteger(2, 3)
    for i = 1, n do
        local x = (i - (n + 1) / 2) * 2.6
        cyl(m, f, "Bin", x, 0, 0, 2.2, 3, Enum.Material.Metal, C.bin)
        cyl(m, f, "BinLid", x, 3, 0, 2.4, 0.25, Enum.Material.Metal, C.metal)
    end
    for _ = 1, rng:NextInteger(1, 3) do
        local bag = makePart(m, "TrashBag", f * CFrame.new(rng:NextNumber(-3, 3), 0.7, rng:NextNumber(1.6, 2.6)),
            Vector3.new(1.8, 1.4, 1.6), Enum.Material.Plastic, C.bag)
        bag.Shape = Enum.PartType.Ball
    end
end

function BUILD.dumpster(m, f)
    box(m, f, "Dumpster", 0, 0.3, 0, 8, 4, 4.5, Enum.Material.CorrodedMetal, C.green)
    -- the lid hangs half open
    box(m, f, "DumpsterLid", 0, 4.6, -1.6, 8.2, 0.25, 2.6, Enum.Material.Metal, C.green, CFrame.Angles(math.rad(-35), 0, 0))
    for _, x in ipairs({ -3.4, 3.4 }) do
        box(m, f, "DumpsterFoot", x, 0, 0, 0.6, 0.3, 4, Enum.Material.Metal, C.metal)
    end
    local bag = makePart(m, "TrashBag", f * CFrame.new(rng:NextNumber(-3, 3), 0.7, 3.2),
        Vector3.new(1.8, 1.4, 1.6), Enum.Material.Plastic, C.bag)
    bag.Shape = Enum.PartType.Ball
end

function BUILD.crates(m, f)
    local spots = { { -1.6, -1.4 }, { 1.6, -1.2 }, { 0, 1.6 } }
    for _, s in ipairs(spots) do
        local size = rng:NextNumber(2.6, 3.4)
        box(m, f, "Crate", s[1], 0, s[2], size, size, size, Enum.Material.WoodPlanks, C.wood,
            CFrame.Angles(0, math.rad(rng:NextNumber(-15, 15)), 0))
    end
    box(m, f, "Crate", -0.6, 3.1, -1.2, 2.4, 2.4, 2.4, Enum.Material.WoodPlanks, C.wood,
        CFrame.Angles(0, math.rad(rng:NextNumber(10, 40)), 0))
end

function BUILD.drums(m, f)
    local spots = { { -1.3, -1 }, { 1.3, -1 }, { 0, 1.2 } }
    for _, s in ipairs(spots) do
        cyl(m, f, "Drum", s[1], 0, s[2], 2.2, 3.2, Enum.Material.CorrodedMetal, pick(C.drums))
    end
    -- one more lying on its side
    local d = makePart(m, "Drum", f * CFrame.new(2.6, 1.1, 2.4) * CFrame.Angles(0, math.rad(rng:NextNumber(0, 180)), 0),
        Vector3.new(3.2, 2.2, 2.2), Enum.Material.CorrodedMetal, pick(C.drums))
    d.Shape = Enum.PartType.Cylinder
end

function BUILD.tyres(m, f)
    for i = 0, rng:NextInteger(2, 4) do
        cyl(m, f, "Tyre", rng:NextNumber(-0.2, 0.2), i * 0.9, rng:NextNumber(-0.2, 0.2), 3, 0.9, Enum.Material.Rubber, C.tyre)
    end
    local loose = makePart(m, "Tyre", f * CFrame.new(2.2, 1.5, 1) * CFrame.Angles(0, math.rad(rng:NextNumber(0, 180)), 0),
        Vector3.new(0.9, 3, 3), Enum.Material.Rubber, C.tyre)
    loose.Shape = Enum.PartType.Cylinder
end

-- A striped barrier with cones on both sides
function BUILD.roadworks(m, f)
    box(m, f, "Barrier", 0, 2, 0, 6, 0.6, 0.3, Enum.Material.SmoothPlastic, C.stripe)
    box(m, f, "Barrier", 0, 1.2, 0, 6, 0.6, 0.3, Enum.Material.SmoothPlastic, C.stripe2)
    for _, s in ipairs({ -1, 1 }) do
        box(m, f, "BarrierLeg", s * 2.6, 0, 0, 0.3, 2.6, 1.6, Enum.Material.Metal, C.metal)
        for _, dx in ipairs({ 4.2, 5.6 }) do
            local x = s * dx
            cyl(m, f, "Cone", x, 0, rng:NextNumber(-1, 1), 1.4, 0.3, Enum.Material.SmoothPlastic, C.stripe2)
            cyl(m, f, "Cone", x, 0.3, rng:NextNumber(-0.1, 0.1) , 0.9, 2.2, Enum.Material.SmoothPlastic, C.cone)
        end
    end
end

-- ─────────────────────────────────────────
-- PLACEMENT
-- ─────────────────────────────────────────

local root = Instance.new("Folder")
root.Name = "StreetPropsScenery"

local totalWeight = 0
for _, k in ipairs(KINDS) do totalWeight += k.weight end
local function pickKind()
    local r = rng:NextNumber() * totalWeight
    for _, k in ipairs(KINDS) do
        r -= k.weight
        if r <= 0 then return k end
    end
    return KINDS[#KINDS]
end

local B = WorldConfig.BOUNDARY
local function inPlayArea(x, z)
    if x < B.WEST_X + 8 or x > B.EAST_X - 8 or math.abs(z) > -B.NORTH_Z - 8 then return false end
    if math.abs(x) < CONFIG.FENCE_X and math.abs(z) < CONFIG.FENCE_Z then return false end   -- the field
    if x > CONFIG.FENCE_X and math.abs(z) < 160 then return false end                        -- east corridor and lobby
    return true
end

local function nearRoad(x, z, r)
    for _, road in ipairs(WorldConfig.ROADS) do
        if x > road.min.X - r and x < road.max.X + r and z > road.min.Y - r and z < road.max.Y + r then
            return true
        end
    end
    return false
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.FilterDescendantsInstances = { root }

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude

local placed = {}
local function farFromOthers(x, z)
    for _, p in ipairs(placed) do
        if (p - Vector2.new(x, z)).Magnitude < CONFIG.SPACING then return false end
    end
    return true
end

local recording = ChangeHistoryService:TryBeginRecording("BuildStreetProps")

-- Unparent instead of Destroy so Ctrl+Z can bring the old build back, and so
-- the old props do not block the overlap test
local old = workspace:FindFirstChild("StreetPropsScenery")
if old then old.Parent = nil end

local baseplate = workspace:FindFirstChild("Baseplate")
overlap.FilterDescendantsInstances = { root, workspace.Terrain, baseplate }

local kindByName = {}
for _, k in ipairs(KINDS) do kindByName[k.name] = k end

local count = 0

-- Places one cluster if the ground there is open and clear. Returns true if it did.
local function tryPlace(kind, x, z, yaw, allowNearRoad, parent)
    local reach = kind.half.Magnitude + CONFIG.CLEARANCE
    if not inPlayArea(x, z) or not farFromOthers(x, z) then return false end
    if not allowNearRoad and nearRoad(x, z, reach + CONFIG.ROAD_MARGIN) then return false end
    -- only on open ground: the first thing under the point must be near y = 0
    local hit = workspace:Raycast(Vector3.new(x, 80, z), Vector3.new(0, -160, 0), rayParams)
    if not hit or hit.Position.Y > 1.5 then return false end
    local f = CFrame.new(x, hit.Position.Y, z) * CFrame.Angles(0, math.rad(yaw), 0)
    -- the box starts a little above the ground so flat paving and dirt do not count
    local size = Vector3.new((kind.half.X + CONFIG.CLEARANCE) * 2, 9, (kind.half.Y + CONFIG.CLEARANCE) * 2)
    if #workspace:GetPartBoundsInBox(f * CFrame.new(0, 5, 0), size, overlap) > 0 then return false end
    local m = Instance.new("Model")
    m.Name = kind.name
    BUILD[kind.name](m, f)
    m.Parent = parent or root
    table.insert(placed, Vector2.new(x, z))
    count += 1
    return true
end

-- Pass 1: cars parked along the outer side of the ring road, lined up with it
local car = kindByName.car
local parkOffset = car.half.X + 1
for _, road in ipairs(WorldConfig.ROADS) do
    if road.name ~= "East" then
        local alongX = (road.max.X - road.min.X) > (road.max.Y - road.min.Y)
        local from = alongX and road.min.X or road.min.Y
        local to = alongX and road.max.X or road.max.Y
        for s = from + 10, to - 10, CONFIG.PARKED_STEP do
            if rng:NextNumber() < CONFIG.PARKED_CHANCE then
                local jitter = rng:NextNumber(-4, 4)
                if alongX then
                    -- outer side: away from the field (north road parks to the north)
                    local z = road.min.Y < 0 and road.min.Y - parkOffset or road.max.Y + parkOffset
                    tryPlace(car, s + jitter, z, 90 + rng:NextNumber(-6, 6) + (rng:NextNumber() < 0.5 and 180 or 0), true)
                else
                    tryPlace(car, road.min.X - parkOffset, s + jitter, rng:NextNumber(-6, 6) + (rng:NextNumber() < 0.5 and 180 or 0), true)
                end
            end
        end
    end
end
local parked = count

-- Pass 2: random clusters in the open gaps
local attempts = 0
while count < CONFIG.CLUSTERS + parked and attempts < CONFIG.ATTEMPTS do
    attempts += 1
    tryPlace(pickKind(), rng:NextNumber(B.WEST_X, B.EAST_X), rng:NextNumber(B.NORTH_Z, -B.NORTH_Z), rng:NextNumber(0, 360), false)
end

-- Pass 3: invisible crate spot markers (ScrapCrateService spawns crates on
-- them). Placed last, in leftover open ground, so a crate never sits inside
-- a prop. The service finds them at StreetPropsScenery.CrateSpots.
local spotsFolder = Instance.new("Folder")
spotsFolder.Name = "CrateSpots"
spotsFolder.Parent = root
local spotKind = { name = "crateSpot", half = Vector2.new(2.5, 2.5) }
function BUILD.crateSpot(m, f)
    local p = makePart(m, "CrateSpot", f * CFrame.new(0, 0.1, 0), Vector3.new(3, 0.2, 3),
        Enum.Material.SmoothPlastic, C.stripe)
    p.Transparency = 1
    p.CanCollide = false
    p.CanQuery = false
    p.CanTouch = false
end
local spotCount, spotTries = 0, 0
while spotCount < CONFIG.CRATE_SPOTS and spotTries < CONFIG.ATTEMPTS do
    spotTries += 1
    if tryPlace(spotKind, rng:NextNumber(B.WEST_X, B.EAST_X), rng:NextNumber(B.NORTH_Z, -B.NORTH_Z), rng:NextNumber(0, 360), false, spotsFolder) then
        spotCount += 1
    end
end
-- flatten: the service wants the marker parts directly in CrateSpots
for i, m in ipairs(spotsFolder:GetChildren()) do
    local p = m:FindFirstChild("CrateSpot")
    p.Name = "CrateSpot" .. i
    p.Parent = spotsFolder
    m:Destroy()
end

root.Parent = workspace

if recording then
    ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

print(string.format("BuildStreetProps: placed %d clusters (%d parked cars, %d parts) in workspace.StreetPropsScenery",
    count, parked, partCount))
print(string.format("BuildStreetProps: %d crate spots", spotCount))

-- Rojo syncs this file to ServerStorage.Generators as a ModuleScript (see CLAUDE.md).
return true

-- BuildBounds.lua
-- Run from the Studio command bar: require(game.ServerStorage.Generators.BuildBounds:Clone())
-- Builds the ring road around the field and the world boundary into
-- workspace.BoundsScenery. Safe to re-run: it removes and rebuilds
-- BoundsScenery each time. Touches nothing outside it.
-- Plan: docs/MAP_LAYOUT.md and docs/map-layout.svg
--
-- Ring road: the asphalt uses WorldConfig.ROADS, the same rectangles the speed
--   boost in SprintController checks, so the boost always matches the road.
-- Boundary: three detailed building designs (brick mill, concrete works,
--   metal gas shed) repeated along the edge with small variations, a smokestack
--   at each corner, a ROAD CLOSED barricade on the lobby's east street, and
--   invisible walls (100 tall) on the outer line. Buildings are only detailed on
--   the side players see.

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ReplicatedStorage    = game:GetService("ReplicatedStorage")

-- Clone: Studio caches a required module for the whole session, so a plain
-- require would keep returning an old copy after the config file changes
local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig:Clone())

local CONFIG = {
    -- outer lines of the boundary (WorldConfig.BOUNDARY, shared with the lobby skyline)
    WEST_X     = WorldConfig.BOUNDARY.WEST_X,
    NORTH_Z    = WorldConfig.BOUNDARY.NORTH_Z,   -- the south edge is at -NORTH_Z
    EAST_X     = WorldConfig.BOUNDARY.EAST_X,    -- walls that close the bands beside the lobby
    LOBBY_Z    = 80,     -- the lobby's own buildings close it in up to |z| = 76
    LOBBY_EAST = 448,    -- lobby east edge (444) plus a margin
    STREET_END = 504,    -- where the east street is closed off
    STREET_HALF = 19,    -- half width of the east street walls
    MAX_DEPTH  = 24,     -- deepest building design; corners are left this deep
    GAP        = 2,      -- alley between neighbouring buildings
    WALL_HEIGHT = 100,   -- invisible walls
    -- distant skyline outside the edge: silhouettes that fade into the fog
    SKYLINE = {
        NEAR = { from = 40,  to = 90,  heightMin = 50, heightMax = 95 },    -- studs past the edge
        FAR  = { from = 120, to = 230, heightMin = 90, heightMax = 170 },
        SPACING = 55,          -- average distance between towers along a row
        EAST_LIMIT = 700,      -- north and south rows run this far east, past the lobby
        COLOR = Color3.fromRGB(34, 38, 48),
    },
    SEED = 21,
}

local C = {
    asphalt  = Color3.fromRGB(58, 56, 54),
    line     = Color3.fromRGB(214, 170, 40),
    soot     = Color3.fromRGB(34, 34, 38),
    glass    = Color3.fromRGB(30, 38, 44),
    windowLit= Color3.fromRGB(200, 130, 60),
    stone    = Color3.fromRGB(150, 142, 128),
    girder   = Color3.fromRGB(58, 50, 46),
    rust     = Color3.fromRGB(116, 72, 52),
    lamp     = Color3.fromRGB(255, 176, 96),
    sand     = Color3.fromRGB(146, 130, 96),
    stripe   = Color3.fromRGB(230, 180, 30),
    wood     = Color3.fromRGB(96, 72, 50),
    warning  = Color3.fromRGB(255, 60, 40),
    -- per-design palettes; each building picks one, so repeats do not look identical
    millBrick   = { Color3.fromRGB(112, 62, 48), Color3.fromRGB(96, 58, 50), Color3.fromRGB(124, 78, 58) },
    concrete    = { Color3.fromRGB(128, 124, 116), Color3.fromRGB(112, 110, 106), Color3.fromRGB(138, 130, 116) },
    shedMetal   = { Color3.fromRGB(78, 92, 96), Color3.fromRGB(96, 88, 78), Color3.fromRGB(70, 78, 70) },
}

local rng = Random.new(CONFIG.SEED)
local partCount, lightCount = 0, 0
local NO_COLLIDE = { CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }

-- ─────────────────────────────────────────
-- HELPERS
-- ─────────────────────────────────────────

local function folder(parent, name)
    local f = Instance.new("Folder")
    f.Name = name
    f.Parent = parent
    return f
end

local function makePart(class, parent, name, size, cframe, material, color, props)
    local p = Instance.new(class)
    p.Name = name
    p.Anchored = true
    p.Size = size
    p.CFrame = cframe
    p.Material = material
    p.Color = color
    p.TopSurface = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    if props then for k, v in pairs(props) do p[k] = v end end
    p.Parent = parent
    partCount += 1
    return p
end

-- World box by its bottom-center point
local function box(parent, name, cx, y0, cz, sx, sy, sz, material, color, props)
    return makePart("Part", parent, name, Vector3.new(sx, sy, sz), CFrame.new(cx, y0 + sy / 2, cz),
        material, color, props)
end

-- World upright cylinder by its bottom-center point (cylinders lie along X, so roll them up)
local function cyl(parent, name, cx, y0, cz, diameter, height, material, color)
    local p = makePart("Part", parent, name, Vector3.new(height, diameter, diameter),
        CFrame.new(cx, y0 + height / 2, cz) * CFrame.Angles(0, 0, math.rad(90)), material, color)
    p.Shape = Enum.PartType.Cylinder
    return p
end

local function light(parent, range, brightness)
    local l = Instance.new("PointLight")
    l.Range = range
    l.Brightness = brightness
    l.Color = C.lamp
    l.Shadows = false
    l.Parent = parent
    lightCount += 1
end

local function pick(list)
    return list[rng:NextInteger(1, #list)]
end

-- ─────────────────────────────────────────
-- RING ROAD
-- ─────────────────────────────────────────

local function buildRoad(root)
    local f = folder(root, "RingRoad")
    for _, r in ipairs(WorldConfig.ROADS) do
        local sx, sz = r.max.X - r.min.X, r.max.Y - r.min.Y
        local cx, cz = (r.min.X + r.max.X) / 2, (r.min.Y + r.max.Y) / 2
        -- the east corridor sits a hair higher so it does not flicker where it overlaps
        local top = r.name == "East" and 0.12 or 0.10
        box(f, "Road" .. r.name, cx, top - 0.02, cz, sx, 0.02, sz, Enum.Material.Asphalt, C.asphalt, NO_COLLIDE)

        -- yellow edge lines along both long sides (not on the lobby side of the corridor)
        local alongX = sx > sz
        for _, side in ipairs({ -1, 1 }) do
            if not (r.name == "East" and side == 1) then
                if alongX then
                    box(f, "EdgeLine", cx, 0.12, cz + side * (sz / 2 - 1), sx - 2, 0.02, 0.5,
                        Enum.Material.SmoothPlastic, C.line, NO_COLLIDE)
                else
                    box(f, "EdgeLine", cx + side * (sx / 2 - 1), 0.14, cz, 0.5, 0.02, sz - 2,
                        Enum.Material.SmoothPlastic, C.line, NO_COLLIDE)
                end
            end
        end
    end

    -- street lamps on the outer edge, arm over the road
    local lamps = {
        { -200, -161, 1 }, { -100, -161, 1 }, { -20, -161, 1 }, { 60, -161, 1 }, { 160, -161, 1 },
        { -200, 161, -1 }, { -100, 161, -1 }, { 0, 161, -1 }, { 100, 161, -1 }, { 200, 161, -1 },
    }
    for _, l in ipairs(lamps) do
        local x, z, dir = l[1], l[2], l[3]
        cyl(f, "LampPost", x, 0, z, 0.7, 14, Enum.Material.Metal, C.girder)
        box(f, "LampArm", x, 13.6, z + dir * 1.5, 0.4, 0.4, 3, Enum.Material.Metal, C.girder)
        local head = box(f, "LampHead", x, 12.8, z + dir * 3, 1.4, 0.8, 1.4, Enum.Material.Neon, C.lamp, NO_COLLIDE)
        light(head, 34, 1.3)
    end
    for _, z in ipairs({ -90, 0, 90 }) do
        cyl(f, "LampPost", -241, 0, z, 0.7, 14, Enum.Material.Metal, C.girder)
        box(f, "LampArm", -239.5, 13.6, z, 3, 0.4, 0.4, Enum.Material.Metal, C.girder)
        local head = box(f, "LampHead", -238, 12.8, z, 1.4, 0.8, 1.4, Enum.Material.Neon, C.lamp, NO_COLLIDE)
        light(head, 34, 1.3)
    end
end

-- ─────────────────────────────────────────
-- BOUNDARY BUILDINGS
-- Each design is drawn in a local frame: x runs along the boundary line
-- (centered on the building), y up from the ground, z from the outer line (0)
-- toward the play area. The face players see is at z = depth.
-- ─────────────────────────────────────────

-- A part in the building's local frame, by bottom-center point
local function lpart(m, frame, name, x, y0, z, sx, sy, sz, material, color, props, class, turn)
    local cf = frame * CFrame.new(x, y0 + sy / 2, z)
    if turn then cf = cf * turn end
    return makePart(class or "Part", m, name, Vector3.new(sx, sy, sz), cf, material, color, props)
end

-- A cylinder in the local frame lying along local x (pipes)
local function lpipe(m, frame, name, x, yc, z, length, diameter, color)
    local p = makePart("Part", m, name, Vector3.new(length, diameter, diameter),
        frame * CFrame.new(x, yc, z), Enum.Material.CorrodedMetal, color)
    p.Shape = Enum.PartType.Cylinder
    return p
end

-- Design 1: brick mill. Concrete pilasters split the face into tall glass bays;
-- a sawtooth roof of rusted sheds with glazed north lights.
local function brickMill(m, frame, w)
    local D, H = 22, rng:NextNumber(36, 44)
    local brick = pick(C.millBrick)
    local bays = w >= 44 and 3 or 2
    local bayW = w / bays
    lpart(m, frame, "Body", 0, 0, D / 2, w, H, D, Enum.Material.Brick, brick)
    lpart(m, frame, "Base", 0, 0, D + 0.4, w, 4, 0.8, Enum.Material.Concrete, C.stone)
    lpart(m, frame, "Cornice", 0, H - 1.6, D + 0.5, w + 0.6, 1.6, 1, Enum.Material.Concrete, C.stone)
    for i = 0, bays do
        local x = math.clamp(-w / 2 + i * bayW, -w / 2 + 1, w / 2 - 1)
        lpart(m, frame, "Pilaster", x, 0, D + 0.5, 2, H - 1.6, 1, Enum.Material.Concrete, C.stone)
    end
    for i = 1, bays do
        local x = -w / 2 + (i - 0.5) * bayW
        local winH = H - 16
        lpart(m, frame, "Window", x, 8, D + 0.15, bayW - 6, winH, 0.3, Enum.Material.Glass, C.glass,
            { Transparency = 0.1, Reflectance = 0.1 })
        lpart(m, frame, "Transom", x, 8 + winH * 0.55, D + 0.4, bayW - 6, 0.8, 0.6, Enum.Material.Concrete, C.stone)
        lpart(m, frame, "Lintel", x, 8 + winH, D + 0.45, bayW - 4, 1.4, 0.9, Enum.Material.Concrete, C.stone)
    end
    -- sawtooth roof: wedges turned so each tooth rises along x, with glass on its tall side
    for i = 1, bays do
        local x = -w / 2 + (i - 0.5) * bayW
        lpart(m, frame, "RoofTooth", x, H, D / 2, D, 7, bayW, Enum.Material.CorrodedMetal, C.rust,
            nil, "WedgePart", CFrame.Angles(0, math.rad(90), 0))
        lpart(m, frame, "NorthLight", x + bayW / 2 - 0.3, H, D / 2, 0.3, 6.4, D - 2, Enum.Material.Glass, C.glass,
            { Transparency = 0.2 })
    end
end

-- Design 2: concrete works. Tall block with ribbon windows and floor slabs,
-- a steel fire escape on the face, a wooden water tank on the roof, and a
-- shelled corner with rebar showing.
local function concreteWorks(m, frame, w)
    local D, H = 20, rng:NextNumber(50, 62)
    local concrete = pick(C.concrete)
    local floors = 4
    lpart(m, frame, "Body", 0, 0, D / 2, w, H, D, Enum.Material.Concrete, concrete)
    for f = 1, floors do
        local y = 6 + (f - 1) * 12
        local lit = rng:NextNumber() < 0.2
        lpart(m, frame, "Ribbon", 0, y, D + 0.15, w - 6, 4.5, 0.3,
            lit and Enum.Material.Neon or Enum.Material.Glass, lit and C.windowLit or C.glass,
            lit and { Transparency = 0.4 } or { Transparency = 0.1, Reflectance = 0.1 })
        lpart(m, frame, "FloorSlab", 0, y - 2, D + 0.4, w + 0.4, 0.9, 0.8, Enum.Material.Concrete, C.stone)
    end
    -- fire escape: a landing at each floor and two posts
    local fx = w / 2 - 7
    for f = 1, floors do
        lpart(m, frame, "Landing", fx, 4 + (f - 1) * 12, D + 2, 9, 0.4, 3.2, Enum.Material.DiamondPlate, C.girder)
    end
    for _, s in ipairs({ -1, 1 }) do
        lpart(m, frame, "EscapePost", fx + s * 4.3, 0, D + 3.4, 0.4, 4 + (floors - 1) * 12 + 4, 0.4,
            Enum.Material.Metal, C.girder)
    end
    -- water tank on stilts
    local tx = -w / 4
    lpart(m, frame, "TankStand", tx, H, D / 2, 7, 4, 0.6, Enum.Material.Metal, C.girder)
    lpart(m, frame, "TankStand", tx, H, D / 2, 0.6, 4, 7, Enum.Material.Metal, C.girder)
    local tank = makePart("Part", m, "Tank", Vector3.new(8, 8, 8),
        frame * CFrame.new(tx, H + 8, D / 2) * CFrame.Angles(0, 0, math.rad(90)), Enum.Material.WoodPlanks, C.wood)
    tank.Shape = Enum.PartType.Cylinder
    -- rebar sticking out of the broken top corner
    for i = 1, 3 do
        lpart(m, frame, "Rebar", w / 2 - 1 - i * 1.2, H, D - 1 - i, 0.3, rng:NextNumber(3, 6), 0.3,
            Enum.Material.Metal, C.rust)
    end
end

-- Design 3: gas shed. Corroded metal shed with roller doors and a gable roof,
-- pipes along the face, and a steel lattice tower with a red warning light.
local function gasShed(m, frame, w)
    local D, H = 24, rng:NextNumber(26, 32)
    local metal = pick(C.shedMetal)
    lpart(m, frame, "Body", 0, 0, D / 2, w, H, D, Enum.Material.CorrodedMetal, metal)
    -- gable: two wedges meeting over the middle of the depth
    lpart(m, frame, "Roof", 0, H, D / 4, w, 6, D / 2, Enum.Material.CorrodedMetal, C.rust, nil, "WedgePart")
    lpart(m, frame, "Roof", 0, H, D * 3 / 4, w, 6, D / 2, Enum.Material.CorrodedMetal, C.rust, nil, "WedgePart",
        CFrame.Angles(0, math.rad(180), 0))
    for _, s in ipairs({ -1, 1 }) do
        local x = s * w / 4
        lpart(m, frame, "RollerDoor", x, 0, D + 0.2, 12, 14, 0.4, Enum.Material.DiamondPlate, Color3.fromRGB(92, 94, 98))
        lpart(m, frame, "DoorHeader", x, 14, D + 0.35, 13, 1, 0.7, Enum.Material.SmoothPlastic, C.stripe)
    end
    -- two pipes along the face on brackets
    for i, y in ipairs({ 18, 21 }) do
        lpipe(m, frame, "Pipe", 0, y, D + 1.4 + i * 0.2, w - 4, 1.6, C.rust)
    end
    for _, x in ipairs({ -w / 3, 0, w / 3 }) do
        lpart(m, frame, "PipeBracket", x, 16.8, D + 0.8, 0.5, 5.4, 1.8, Enum.Material.Metal, C.girder)
    end
    -- lattice tower at one end, standing on the roof
    local tx = (rng:NextNumber() < 0.5 and -1 or 1) * (w / 2 - 6)
    local th = rng:NextNumber(30, 40)
    for _, dx in ipairs({ -3, 3 }) do
        for _, dz in ipairs({ -3, 3 }) do
            lpart(m, frame, "TowerLeg", tx + dx, H, D / 2 + dz, 0.8, th, 0.8, Enum.Material.Metal, C.girder)
        end
    end
    -- X braces on the side players see
    for _, a in ipairs({ 35, -35 }) do
        lpart(m, frame, "TowerBrace", tx, H + 2, D / 2 + 3, 0.4, th - 4, 0.4, Enum.Material.Metal, C.girder,
            nil, nil, CFrame.Angles(0, 0, math.rad(a / 4)))
    end
    lpart(m, frame, "TowerDeck", tx, H + th, D / 2, 8, 0.6, 8, Enum.Material.DiamondPlate, C.girder)
    local beacon = lpart(m, frame, "Beacon", tx, H + th + 0.6, D / 2, 1.4, 1.4, 1.4, Enum.Material.Neon, C.warning,
        NO_COLLIDE)
    beacon.Shape = Enum.PartType.Ball
end

local DESIGNS = {
    { name = "BrickMill",     build = brickMill,     width = 48 },
    { name = "ConcreteWorks", build = concreteWorks, width = 40 },
    { name = "GasShed",       build = gasShed,       width = 52 },
}

-- Fill one boundary line with the designs in turn. origin is a point on the
-- outer line, alongDir the unit direction the line runs, inward the unit
-- direction toward the play area; the line covers length studs from origin.
local function buildingLine(parent, origin : Vector3, alongDir : Vector3, inward : Vector3, length : number, startDesign)
    local look = -inward   -- CFrame.lookAt-style: local -Z faces look, so local +Z faces inward
    local right = alongDir
    local a = 0
    local i = startDesign
    while a < length - 1 do
        local design = DESIGNS[(i - 1) % #DESIGNS + 1]
        local w = design.width + rng:NextNumber(-4, 4)
        if length - (a + w + CONFIG.GAP) < 30 then w = length - a - CONFIG.GAP end   -- last one fills the rest
        if w < 20 then break end
        local center = origin + alongDir * (a + w / 2)
        local frame = CFrame.fromMatrix(center, right, Vector3.yAxis, -look)
        local m = Instance.new("Model")
        m.Name = design.name
        m.Parent = parent
        design.build(m, frame, w)
        a += w + CONFIG.GAP
        i += 1
    end
end

local function smokestack(parent, x, z)
    cyl(parent, "Smokestack", x, 0, z, 9, 95, Enum.Material.Brick, C.millBrick[2])
    cyl(parent, "StackBand", x, 80, z, 9.8, 2, Enum.Material.Concrete, C.stone)
    cyl(parent, "StackCap", x, 95, z, 10.4, 1.5, Enum.Material.Concrete, C.soot)
    local s = box(parent, "StackSmoke", x, 96.5, z, 1, 1, 1, Enum.Material.SmoothPlastic, C.soot,
        { Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
    local smoke = Instance.new("Smoke")
    smoke.Size = 12
    smoke.Opacity = 0.15
    smoke.RiseVelocity = 8
    smoke.Color = Color3.fromRGB(110, 112, 118)
    smoke.Parent = s
end

local function buildBoundary(root)
    local f = folder(root, "Boundary")
    local W, N, E, M = CONFIG.WEST_X, CONFIG.NORTH_Z, CONFIG.EAST_X, CONFIG.MAX_DEPTH
    local X, Z = Vector3.xAxis, Vector3.zAxis

    -- north and south run the full width; west and east fit between them
    buildingLine(f, Vector3.new(W, 0, N), X, Z, E - W, 1)                     -- north
    buildingLine(f, Vector3.new(E, 0, -N), -X, -Z, E - W, 2)                  -- south
    buildingLine(f, Vector3.new(W, 0, -N - M), -Z, X, -2 * N - 2 * M, 3)      -- west
    buildingLine(f, Vector3.new(E, 0, N + M), Z, -X, -CONFIG.LOBBY_Z - N - M, 2)   -- east, north of the lobby
    buildingLine(f, Vector3.new(E, 0, CONFIG.LOBBY_Z), Z, -X, -N - M - CONFIG.LOBBY_Z, 1) -- east, south of the lobby

    for _, c in ipairs({ { W + 10, N + 10 }, { E - 10, N + 10 }, { W + 10, -N - 10 }, { E - 10, -N - 10 } }) do
        smokestack(f, c[1], c[2])
    end
end

-- ROAD CLOSED barricade across the end of the lobby's east street
local function buildBarricade(root)
    local f = folder(root, "Barricade")
    local x = CONFIG.STREET_END - 6
    -- burned-out tram across the road (the lobby already has crates and rubble on the sidewalks here)
    box(f, "Tram", x, 0.5, 0, 7, 8, 20, Enum.Material.CorrodedMetal, C.rust)
    box(f, "TramWindows", x - 3.6, 4.5, 0, 0.3, 2.5, 17, Enum.Material.SmoothPlastic, C.glass)
    box(f, "TramRoof", x, 8.5, 0, 6, 0.6, 19, Enum.Material.Metal, C.soot)
    for i = -2, 2 do
        box(f, "Sandbag", x - 6, 0.5, i * 4, 1.4, 1.2, 3.6, Enum.Material.Fabric, C.sand)
    end
    for _, s in ipairs({ -1, 1 }) do
        box(f, "Hazard", x - 4.5, 0.5, s * 7, 0.4, 3, 4, Enum.Material.SmoothPlastic, C.stripe)
    end
    local sign = box(f, "ClosedSign", x - 4, 9.5, 0, 0.4, 3, 14, Enum.Material.Metal, C.soot)
    local g = Instance.new("SurfaceGui")
    g.Face = Enum.NormalId.Left
    g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    g.PixelsPerStud = 40
    g.LightInfluence = 0
    g.Parent = sign
    local t = Instance.new("TextLabel")
    t.Size = UDim2.fromScale(1, 1)
    t.BackgroundColor3 = C.stripe
    t.TextColor3 = C.soot
    t.Font = Enum.Font.Oswald
    t.TextScaled = true
    t.Text = "ROAD CLOSED"
    t.Parent = g
end

-- ─────────────────────────────────────────
-- INVISIBLE WALLS (the real boundary; the buildings are what players see)
-- ─────────────────────────────────────────

local function wall(parent, x0, z0, x1, z1)
    local t = 4
    local sx = math.max(math.abs(x1 - x0), t)
    local sz = math.max(math.abs(z1 - z0), t)
    box(parent, "InvisibleWall", (x0 + x1) / 2, 0, (z0 + z1) / 2, sx, CONFIG.WALL_HEIGHT, sz,
        Enum.Material.SmoothPlastic, C.soot,
        { Transparency = 1, CanCollide = true, CanQuery = false, CanTouch = false, CastShadow = false })
end

local function buildWalls(root)
    local f = folder(root, "InvisibleWalls")
    local W, N, E = CONFIG.WEST_X - 2, CONFIG.NORTH_Z - 2, CONFIG.EAST_X + 2
    local LZ, LE, SE, SH = CONFIG.LOBBY_Z, CONFIG.LOBBY_EAST, CONFIG.STREET_END, CONFIG.STREET_HALF
    wall(f, W, N, E, N)            -- north
    wall(f, W, -N, E, -N)          -- south
    wall(f, W, N, W, -N)           -- west
    wall(f, E, N, E, -LZ)          -- east, north of the lobby
    wall(f, E, LZ, E, -N)          -- east, south of the lobby
    wall(f, E, -LZ, LE, -LZ)       -- behind the lobby's north buildings
    wall(f, E, LZ, LE, LZ)         -- behind the lobby's south buildings
    wall(f, LE, -LZ, LE, -SH)      -- lobby east edge, beside the street
    wall(f, LE, SH, LE, LZ)
    wall(f, LE, -SH, SE, -SH)      -- east street sides
    wall(f, LE, SH, SE, SH)
    wall(f, SE, -SH, SE, SH)       -- east street end
end

-- ─────────────────────────────────────────
-- DISTANT SKYLINE (outside the edge, never reachable)
-- Plain dark silhouettes: the fog (Lighting.Atmosphere) fades them with
-- distance, so the world looks like it keeps going. No collision, no shadows.
-- The east side already has the lobby's own skyline (BuildLobby_v2).
-- ─────────────────────────────────────────

local function skylineRow(parent, a0, a1, place, spec)
    local S = CONFIG.SKYLINE
    local a = a0 + rng:NextNumber() * S.SPACING
    while a < a1 do
        local dist = rng:NextNumber(spec.from, spec.to)
        local x, z = place(a, dist)
        local w, d = rng:NextNumber(20, 45), rng:NextNumber(20, 45)
        local h = rng:NextNumber(spec.heightMin, spec.heightMax)
        box(parent, "Tower", x, 0, z, w, h, d, Enum.Material.Concrete, S.COLOR, NO_COLLIDE)
        local roll = rng:NextNumber()
        if roll < 0.3 then
            box(parent, "TowerChimney", x + w * 0.3, h, z, 4, rng:NextNumber(20, 40), 4,
                Enum.Material.Brick, Color3.fromRGB(44, 38, 40), NO_COLLIDE)
        elseif roll < 0.45 then
            box(parent, "TowerAntenna", x - w * 0.25, h, z, 0.6, rng:NextNumber(14, 26), 0.6,
                Enum.Material.Metal, S.COLOR, NO_COLLIDE)
        end
        a += S.SPACING * rng:NextNumber(0.7, 1.3)
    end
end

local function buildSkyline(root)
    local f = folder(root, "Skyline")
    local S, W, N = CONFIG.SKYLINE, CONFIG.WEST_X, CONFIG.NORTH_Z
    for _, spec in ipairs({ S.NEAR, S.FAR }) do
        -- north and south rows run from past the west corner to past the lobby
        skylineRow(f, W - spec.to, S.EAST_LIMIT, function(a, dist) return a, N - dist end, spec)
        skylineRow(f, W - spec.to, S.EAST_LIMIT, function(a, dist) return a, -N + dist end, spec)
        -- west row between them
        skylineRow(f, N, -N, function(a, dist) return W - dist, a end, spec)
    end
end

-- ─────────────────────────────────────────
-- RUN
-- ─────────────────────────────────────────

local recording = ChangeHistoryService:TryBeginRecording("BuildBounds")

-- Unparent instead of Destroy so Ctrl+Z can bring the old build back
local old = workspace:FindFirstChild("BoundsScenery")
if old then old.Parent = nil end

local root = Instance.new("Folder")
root.Name = "BoundsScenery"
buildRoad(root)
buildBoundary(root)
buildBarricade(root)
buildWalls(root)
buildSkyline(root)   -- last, so it does not change the random layout of everything above
root.Parent = workspace

if recording then
    ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

print(string.format("BuildBounds: built %d parts and %d lights in workspace.BoundsScenery",
    partCount, lightCount))

-- Rojo syncs this file to ServerStorage.Generators as a ModuleScript, so it can be
-- run from the command bar with: require(game.ServerStorage.Generators.BuildBounds:Clone())
-- (Clone, because require caches a module and would not run it a second time.)
return true

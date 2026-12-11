-- BuildBounds.lua
-- Run once from the Studio command bar (or the MCP). Builds the ring road around
-- the field and the world boundary into workspace.BoundsScenery. Safe to re-run:
-- it removes and rebuilds BoundsScenery each time. Touches nothing outside it.
-- Plan: docs/MAP_LAYOUT.md and docs/map-layout.svg
--
-- Ring road: the asphalt uses WorldConfig.ROADS, the same rectangles the speed
--   boost in SprintController checks, so the boost always matches the road.
-- Boundary: a ring of tall ruined facades (detailed only on the side players
--   see), smokestacks at the corners, a ROAD CLOSED barricade on the lobby's
--   east street, and invisible walls (100 tall) on the outer line.

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ReplicatedStorage    = game:GetService("ReplicatedStorage")

local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)

local CONFIG = {
    WEST_X     = -330,   -- outer line of the west boundary
    NORTH_Z    = -255,   -- outer line of the north boundary (south is +255)
    EAST_X     = 292,    -- outer line of the walls that close the bands beside the lobby
    LOBBY_Z    = 80,     -- the lobby's own buildings close it in up to |z| = 76
    LOBBY_EAST = 448,    -- lobby east edge (444) plus a margin
    STREET_END = 504,    -- where the east street is closed off
    STREET_HALF = 19,    -- half width of the east street walls
    DEPTH      = 16,     -- facade depth
    HEIGHT_MIN = 40, HEIGHT_MAX = 70,
    WALL_HEIGHT = 100,   -- invisible walls
    -- stretches of the north/south lines left open for feature buildings that
    -- form the boundary there themselves (x ranges)
    NORTH_GAPS = { { 112, 188 } },   -- Machine Museum
    SOUTH_GAPS = {},
    SEED = 21,
}

local C = {
    asphalt  = Color3.fromRGB(58, 56, 54),
    line     = Color3.fromRGB(214, 170, 40),
    brick    = { Color3.fromRGB(104, 82, 72), Color3.fromRGB(88, 72, 66), Color3.fromRGB(112, 90, 78),
                 Color3.fromRGB(76, 66, 64) },
    soot     = Color3.fromRGB(34, 34, 38),
    window   = Color3.fromRGB(22, 25, 30),
    windowLit= Color3.fromRGB(200, 130, 60),
    trim     = Color3.fromRGB(132, 126, 116),
    girder   = Color3.fromRGB(58, 50, 46),
    rust     = Color3.fromRGB(116, 72, 52),
    lamp     = Color3.fromRGB(255, 176, 96),
    sand     = Color3.fromRGB(146, 130, 96),
    stripe   = Color3.fromRGB(230, 180, 30),
}

local rng = Random.new(CONFIG.SEED)
local partCount, lightCount = 0, 0
local NO_COLLIDE = { CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }

-- ─────────────────────────────────────────
-- HELPERS (world coordinates; y0 is the bottom of the part)
-- ─────────────────────────────────────────

local function folder(parent, name)
    local f = Instance.new("Folder")
    f.Name = name
    f.Parent = parent
    return f
end

local function box(parent, name, cx, y0, cz, sx, sy, sz, material, color, props)
    local p = Instance.new("Part")
    p.Name = name
    p.Anchored = true
    p.Size = Vector3.new(sx, sy, sz)
    p.CFrame = CFrame.new(cx, y0 + sy / 2, cz)
    p.Material = material
    p.Color = color
    p.TopSurface = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    if props then for k, v in pairs(props) do p[k] = v end end
    p.Parent = parent
    partCount += 1
    return p
end

local function cyl(parent, name, cx, y0, cz, diameter, height, material, color)
    local p = box(parent, name, cx, y0, cz, height, diameter, diameter, material, color)
    p.CFrame = CFrame.new(cx, y0 + height / 2, cz) * CFrame.Angles(0, 0, math.rad(90))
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

local function pickBrick()
    return C.brick[rng:NextInteger(1, #C.brick)]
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
        { -200, -161, 1 }, { -100, -161, 1 }, { -20, -161, 1 }, { 60, -161, 1 }, { 205, -161, 1 },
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
-- BOUNDARY FACADES
-- ─────────────────────────────────────────

-- One ruined building front. along = "x" or "z"; a0..a1 is its span on that
-- axis; outer is the outer line; inward is +1 or -1 toward the play area.
local function facade(parent, along, a0, a1, outer, inward, low)
    local w = a1 - a0 - 1               -- 1 stud gap between buildings
    local mid = (a0 + a1) / 2
    local depthC = outer + inward * CONFIG.DEPTH / 2
    local innerFace = outer + inward * CONFIG.DEPTH
    local h = low and rng:NextNumber(10, 15) or rng:NextNumber(CONFIG.HEIGHT_MIN, CONFIG.HEIGHT_MAX)

    local function at(a, d)   -- along-axis position and depth position to world x, z
        if along == "x" then return a, d else return d, a end
    end
    local function size(sa, sd)
        if along == "x" then return sa, sd else return sd, sa end
    end

    local m = Instance.new("Model")
    m.Name = low and "RubbleWall" or "Facade"
    m.Parent = parent

    local x, z = at(mid, depthC)
    local sx, sz = size(w, CONFIG.DEPTH)
    box(m, "Block", x, 0, z, sx, h, sz, Enum.Material.Brick, pickBrick())

    -- broken top: one or two smaller blocks sticking up off-center
    for i = 1, rng:NextInteger(1, 2) do
        local bw = w * rng:NextNumber(0.2, 0.45)
        local ba = mid + rng:NextNumber(-0.5, 0.5) * (w - bw)
        local bx, bz = at(ba, depthC + inward * rng:NextNumber(-2, 2))
        local bsx, bsz = size(bw, CONFIG.DEPTH - 4)
        box(m, "Top", bx, h, bz, bsx, rng:NextNumber(3, 9), bsz, Enum.Material.Brick, pickBrick())
    end

    if low then return end

    -- window bands on the face players see, some lit
    local rows = math.floor((h - 8) / 11)
    for r = 1, math.min(rows, 4) do
        local lit = rng:NextNumber() < 0.15
        local wx, wz = at(mid, innerFace + inward * 0.15)
        local wsx, wsz = size(w * 0.8, 0.3)
        box(m, "Windows", wx, 6 + (r - 1) * 11, wz, wsx, 4, wsz,
            lit and Enum.Material.Neon or Enum.Material.SmoothPlastic, lit and C.windowLit or C.window,
            lit and { Transparency = 0.35 } or nil)
    end
    -- stone ledge at the top of the face
    local lx, lz = at(mid, innerFace + inward * 0.4)
    local lsx, lsz = size(w, 0.8)
    box(m, "Ledge", lx, h - 1.2, lz, lsx, 1.2, lsz, Enum.Material.Concrete, C.trim)
end

-- Fill a line from a0 to a1 with facades of random width; every few is low rubble.
-- Gaps (left open for feature buildings) split the line, and each piece is
-- filled right up to the gap's edge.
local function facadeLine(parent, along, a0, a1, outer, inward, gaps)
    local pieces, start = {}, a0
    table.sort(gaps or {}, function(g, h) return g[1] < h[1] end)
    for _, g in ipairs(gaps or {}) do
        if g[1] > start then table.insert(pieces, { start, math.min(g[1], a1) }) end
        start = math.max(start, g[2])
    end
    if start < a1 then table.insert(pieces, { start, a1 }) end

    local n = 0
    for _, piece in ipairs(pieces) do
        local a = piece[1]
        while a < piece[2] - 1 do
            local w = rng:NextNumber(28, 46)
            if piece[2] - (a + w) < 14 then w = piece[2] - a end   -- no thin slivers at the end
            n += 1
            facade(parent, along, a, a + w, outer, inward, n % 5 == 0)
            a += w
        end
    end
end

local function smokestack(parent, x, z)
    cyl(parent, "Smokestack", x, 0, z, 9, 95, Enum.Material.Brick, C.brick[2])
    cyl(parent, "StackBand", x, 80, z, 9.8, 2, Enum.Material.Concrete, C.trim)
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
    local W, N, E, D = CONFIG.WEST_X, CONFIG.NORTH_Z, CONFIG.EAST_X, CONFIG.DEPTH
    local inner = -N - D   -- |z| of the inner face of the north/south lines

    facadeLine(f, "x", W, E, N, 1, CONFIG.NORTH_GAPS)            -- north
    facadeLine(f, "x", W, E, -N, -1, CONFIG.SOUTH_GAPS)          -- south
    facadeLine(f, "z", N + D, -N - D, W, 1)                      -- west
    facadeLine(f, "z", -inner, -CONFIG.LOBBY_Z, E, -1)           -- east, north of the lobby
    facadeLine(f, "z", CONFIG.LOBBY_Z, inner, E, -1)             -- east, south of the lobby

    for _, c in ipairs({ { W + 8, N + 8 }, { E - 8, N + 8 }, { W + 8, -N - 8 }, { E - 8, -N - 8 } }) do
        smokestack(f, c[1], c[2])
    end
end

-- ROAD CLOSED barricade across the end of the lobby's east street
local function buildBarricade(root)
    local f = folder(root, "Barricade")
    local x = CONFIG.STREET_END - 6
    -- burned-out tram across the road (the lobby already has crates and rubble on the sidewalks here)
    box(f, "Tram", x, 0.5, 0, 7, 8, 20, Enum.Material.CorrodedMetal, C.rust)
    box(f, "TramWindows", x - 3.6, 4.5, 0, 0.3, 2.5, 17, Enum.Material.SmoothPlastic, C.window)
    box(f, "TramRoof", x, 8.5, 0, 6, 0.6, 19, Enum.Material.Metal, C.soot)
    -- sandbags in front
    for i = -2, 2 do
        box(f, "Sandbag", x - 6, 0.5, i * 4, 1.4, 1.2, 3.6, Enum.Material.Fabric, C.sand)
    end
    -- striped hazard boards with the sign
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
-- INVISIBLE WALLS (the real boundary; the facades are what players see)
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
root.Parent = workspace

if recording then
    ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

print(string.format("BuildBounds: built %d parts and %d lights in workspace.BoundsScenery",
    partCount, lightCount))

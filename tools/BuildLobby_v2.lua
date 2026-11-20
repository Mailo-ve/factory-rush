--[[
    BuildLobby v2  -  Factory Rush lobby, one-time build script
    ------------------------------------------------------------
    HOW TO RUN
      1. Save a copy of the place first (File > Save a Copy).
      2. View > Command Bar, paste this ENTIRE file, press Enter.
      3. Read the Output window: it lists everything the script changed.
      4. Re-run any time: it deletes its own previous build first
         (v1 and v2 both live in Workspace.LobbyScenery, so v2 replaces v1).
      5. Ctrl+Z undoes a whole run in one step.

    LAYOUT (u = east/west from lobby centre, v = north/south; -v is north)
      Plaza 104 x 94 inside a 140 x 130 footprint.
      North row : NW corner block | leaderboards (2) | casino (roulette, shuttered)
      South row : hangout corner | cosmetics (shuttered) | KEYS (live) | spare (shuttered) | corner block
      West/East : end blocks with a short tunnel and an iron arch exit each
      Centre    : Tesla coil. Queue gate east of it. Spawn west of it.
      Slot markers for future features: Workspace.LobbyScenery.Slots

    WHAT IT TOUCHES
      Creates : Workspace.LobbyScenery, plus a few Lighting objects tagged "LobbyScenery"
      Moves   : Lobby.Spawn, Lobby.QueueArea, Lobby.KeyVendor (X/Z only; height and
                rotation kept). KeyVendor is created if missing.
      Changes : Spawn look (hides star decal), Lighting properties, Baseplate look.
      Never deletes anything it did not create.
]]

----------------------------------------------------------------------
-- CONFIG (edit and re-run)
----------------------------------------------------------------------
local CONFIG = {
    CENTER_X = 360,          -- lobby centre. West edge = 290, east edge = 430.
    CENTER_Z = 0,            -- centred on the field's long axis so the west street meets the fence
    FLOOR_Y = 0.5,           -- height of the walking surface
    SEED = 11,               -- change for a different rubble / window layout
    WEST_STREET_END_X = 207, -- west street stops here, just outside the field fence

    APPLY_LIGHTING = true,       -- foggy blue-gray dusk
    RETEXTURE_BASEPLATE = true,  -- hide the checker grid, dark concrete
    MOVE_PLACEHOLDERS = true,    -- Spawn / QueueArea / KeyVendor
    SKYLINE = true,              -- distant towers, gas holder and rail bridge
    ONLY_CLEAR = false,          -- true = just delete what was built, build nothing
}

local CX, CZ, FY = CONFIG.CENTER_X, CONFIG.CENTER_Z, CONFIG.FLOOR_Y

-- footprint constants
local HU, HV = 70, 65     -- half extents of the lobby (140 x 130)
local NS_FRONT = 47       -- |v| of the north/south building fronts
local EW_FRONT = 52       -- |u| of the end-block fronts
local DEPTH = 18          -- building depth
local ROAD_HALF = 9       -- half width of the main road / exit gaps

local Lighting = game:GetService("Lighting")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

----------------------------------------------------------------------
-- STATE + LOG
----------------------------------------------------------------------
local ROOT
local rng
local stats = { parts = 0, lights = 0, effects = 0 }
local log = {}
local function note(s) table.insert(log, s) end

----------------------------------------------------------------------
-- PALETTE
----------------------------------------------------------------------
local C = {
    brick = {
        Color3.fromRGB(104, 82, 72), Color3.fromRGB(88, 72, 66),
        Color3.fromRGB(76, 66, 64), Color3.fromRGB(112, 90, 78),
    },
    soot      = Color3.fromRGB(34, 34, 38),
    concrete  = Color3.fromRGB(122, 122, 120),
    pave      = Color3.fromRGB(84, 86, 90),
    cobble    = Color3.fromRGB(70, 72, 76),
    asphalt   = Color3.fromRGB(46, 47, 51),
    darkMetal = Color3.fromRGB(46, 50, 58),
    rust      = Color3.fromRGB(116, 72, 52),
    rustDark  = Color3.fromRGB(88, 62, 52),
    copper    = Color3.fromRGB(176, 108, 52),
    window    = Color3.fromRGB(22, 25, 30),
    wood      = Color3.fromRGB(110, 84, 56),
    sand      = Color3.fromRGB(146, 130, 96),
    warm      = Color3.fromRGB(255, 190, 110),
    lamp      = Color3.fromRGB(255, 176, 96),
    fire      = Color3.fromRGB(255, 140, 40),
    fire2     = Color3.fromRGB(255, 70, 20),
    electric  = Color3.fromRGB(120, 205, 255),
    green     = Color3.fromRGB(90, 255, 150),
    purple    = Color3.fromRGB(190, 120, 255),
    gold      = Color3.fromRGB(255, 206, 90),
    cream     = Color3.fromRGB(190, 185, 160),
    shutter   = Color3.fromRGB(96, 100, 106),
    far       = Color3.fromRGB(34, 38, 48),
}

----------------------------------------------------------------------
-- LOW-LEVEL HELPERS
-- Coordinates: u = east/west offset from lobby centre, v = north/south
-- offset (+v = +Z), y = height above the floor surface.
----------------------------------------------------------------------
local function folder(parent, name)
    local f = Instance.new("Folder")
    f.Name = name
    f.Parent = parent
    return f
end

local function model(parent, name)
    local m = Instance.new("Model")
    m.Name = name
    m.Parent = parent
    return m
end

local function boxCF(parent, name, cf, size, color, mat)
    local p = Instance.new("Part")
    p.Name = name
    p.Anchored = true
    p.Size = size
    p.CFrame = cf
    p.Color = color
    p.Material = mat
    p.TopSurface = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    p.Parent = parent
    stats.parts = stats.parts + 1
    return p
end

local function box(parent, name, u, v, y0, sx, sy, sz, color, mat, yaw)
    local cf = CFrame.new(CX + u, FY + y0 + sy / 2, CZ + v) * CFrame.Angles(0, yaw or 0, 0)
    return boxCF(parent, name, cf, Vector3.new(sx, sy, sz), color, mat)
end

-- vertical cylinder
local function cyl(parent, name, u, v, y0, diam, height, color, mat)
    local cf = CFrame.new(CX + u, FY + y0 + height / 2, CZ + v) * CFrame.Angles(0, 0, math.pi / 2)
    local p = boxCF(parent, name, cf, Vector3.new(height, diam, diam), color, mat)
    p.Shape = Enum.PartType.Cylinder
    return p
end

-- ball, yc = height of the CENTRE above the floor
local function ball(parent, name, u, v, yc, diam, color, mat)
    local p = boxCF(parent, name, CFrame.new(CX + u, FY + yc, CZ + v),
        Vector3.new(diam, diam, diam), color, mat)
    p.Shape = Enum.PartType.Ball
    return p
end

local function noCollide(p)
    p.CanCollide = false
    return p
end

local function invisibleBox(parent, name, u, v, y0, sx, sy, sz)
    local p = box(parent, name, u, v, y0, sx, sy, sz, Color3.fromRGB(0, 0, 0), Enum.Material.SmoothPlastic)
    p.Transparency = 1
    return p
end

local function addLight(parent, range, brightness, color)
    local l = Instance.new("PointLight")
    l.Range = range
    l.Brightness = brightness
    l.Color = color
    l.Shadows = false
    l.Parent = parent
    stats.lights = stats.lights + 1
    return l
end

local function fireOn(parent, name, u, v, y0, size)
    local p = noCollide(invisibleBox(parent, name, u, v, y0, 1, 1, 1))
    local f = Instance.new("Fire")
    f.Size = size
    f.Heat = 9
    f.Color = C.fire
    f.SecondaryColor = C.fire2
    f.Parent = p
    addLight(p, 26, 2.0, Color3.fromRGB(255, 150, 70))
    stats.effects = stats.effects + 1
    return p
end

local function smokeOn(parent, name, u, v, y0, size, opacity)
    local p = noCollide(invisibleBox(parent, name, u, v, y0, 1, 1, 1))
    local s = Instance.new("Smoke")
    s.Size = size
    s.Opacity = opacity or 0.25
    s.RiseVelocity = 5
    s.Color = Color3.fromRGB(110, 112, 118)
    s.Parent = p
    stats.effects = stats.effects + 1
    return p
end

local function signText(part, face, text, textColor, bgColor, canvasW, canvasH)
    local g = Instance.new("SurfaceGui")
    g.Face = face
    g.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
    g.CanvasSize = Vector2.new(canvasW, canvasH)
    g.Parent = part
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, 0, 1, 0)
    l.BackgroundColor3 = bgColor
    l.BorderSizePixel = 0
    l.TextColor3 = textColor
    l.TextScaled = true
    l.Font = Enum.Font.GothamBold
    l.Text = text
    l.Parent = g
    return g
end

local function pickBrick()
    return C.brick[rng:NextInteger(1, #C.brick)]
end

----------------------------------------------------------------------
-- CLEANUP
----------------------------------------------------------------------
local function cleanup()
    local removed = 0
    local old = workspace:FindFirstChild("LobbyScenery")
    if old then
        old:Destroy()
        removed = removed + 1
    end
    for _, inst in ipairs(Lighting:GetChildren()) do
        if inst:GetAttribute("LobbyScenery") then
            inst:Destroy()
            removed = removed + 1
        end
    end
    if removed > 0 then
        note("Cleared previous build (" .. removed .. " top-level objects removed)")
    end
end

----------------------------------------------------------------------
-- GROUND + STREETS
----------------------------------------------------------------------
local function buildGround(parent)
    local g = folder(parent, "Ground")
    -- slab: footprint plus a 4-stud margin; top surface = FLOOR_Y
    boxCF(g, "LobbyFloor", CFrame.new(CX, FY - 1, CZ), Vector3.new(HU * 2 + 8, 2, HV * 2 + 8), C.cobble, Enum.Material.Cobblestone)
    -- central road (exit to exit)
    box(g, "PlazaRoad", 0, 0, 0, HU * 2, 0.15, ROAD_HALF * 2, C.asphalt, Enum.Material.Asphalt)
    -- paved ring around the Tesla coil
    cyl(g, "CoilPavement", 0, 0, 0, 40, 0.12, C.pave, Enum.Material.Concrete)
    -- cracks / patches
    for i = 1, 24 do
        local u = (rng:NextNumber() - 0.5) * (HU * 2 - 10)
        local v = (rng:NextNumber() - 0.5) * (NS_FRONT * 2)
        noCollide(box(g, "Crack", u, v, 0.15, 2 + rng:NextNumber() * 6, 0.05, 0.3 + rng:NextNumber() * 1.2,
            Color3.fromRGB(30, 31, 34), Enum.Material.Asphalt, rng:NextNumber() * math.pi))
    end
    -- sidewalks in front of the north and south rows
    for _, side in ipairs({ -1, 1 }) do
        box(g, "Sidewalk", 0, side * (NS_FRONT - 1.5), 0, HU * 2, 0.6, 3, C.pave, Enum.Material.Concrete)
    end
    return g
end

local function streetSection(parent, name, u0, u1)
    local len = u1 - u0
    local uc = (u0 + u1) / 2
    local s = folder(parent, name)
    boxCF(s, "Road", CFrame.new(CX + uc, FY - 1, CZ), Vector3.new(len, 2, 18), C.asphalt, Enum.Material.Asphalt)
    boxCF(s, "SidewalkN", CFrame.new(CX + uc, FY - 1, CZ - 11), Vector3.new(len, 2, 4), C.pave, Enum.Material.Concrete)
    boxCF(s, "SidewalkS", CFrame.new(CX + uc, FY - 1, CZ + 11), Vector3.new(len, 2, 4), C.pave, Enum.Material.Concrete)
    local u = u0 + 4
    while u < u1 - 3 do
        noCollide(box(s, "LaneDash", u, 0, 0, 4, 0.05, 0.4, C.cream, Enum.Material.SmoothPlastic))
        u = u + 10
    end
    return s
end

----------------------------------------------------------------------
-- RUBBLE / SMALL PROPS
----------------------------------------------------------------------
local function rubble(parent, u, v, count, spread, maxh)
    local cols = { Color3.fromRGB(96, 92, 88), Color3.fromRGB(110, 70, 60), Color3.fromRGB(70, 70, 72) }
    for i = 1, count do
        local s = rng:NextNumber() * 2.5 + 1.2
        local du = (rng:NextNumber() - 0.5) * spread
        local dv = (rng:NextNumber() - 0.5) * spread
        local mat = (rng:NextInteger(1, 2) == 1) and Enum.Material.Concrete or Enum.Material.Brick
        box(parent, "Rubble", u + du, v + dv, rng:NextNumber() * maxh * 0.5, s, s * 0.8, s * 1.1,
            cols[rng:NextInteger(1, 3)], mat, rng:NextNumber() * math.pi)
    end
end

local function sandbags(parent, u, v, yaw)
    local base = CFrame.new(CX + u, FY, CZ + v) * CFrame.Angles(0, yaw, 0)
    local rows = { 3, 2, 1 }
    for r = 1, 3 do
        local n = rows[r]
        for i = 1, n do
            local lx = (i - (n + 1) / 2) * 3.5
            local cf = base * CFrame.new(lx, (r - 0.5) * 1.1, 0) * CFrame.Angles(0, (rng:NextNumber() - 0.5) * 0.3, 0)
            boxCF(parent, "Sandbag", cf, Vector3.new(3.4, 1.1, 1.8), C.sand, Enum.Material.Fabric)
        end
    end
end

local function crates(parent, u, v, yaw)
    local base = CFrame.new(CX + u, FY, CZ + v) * CFrame.Angles(0, yaw, 0)
    boxCF(parent, "Crate", base * CFrame.new(0, 1.5, 0), Vector3.new(3, 3, 3), C.wood, Enum.Material.Wood)
    boxCF(parent, "Crate", base * CFrame.new(3.2, 1.5, 0.3), Vector3.new(3, 3, 3), C.wood, Enum.Material.Wood)
    boxCF(parent, "Crate", base * CFrame.new(1.4, 4.5, 0.1) * CFrame.Angles(0, 0.3, 0), Vector3.new(3, 3, 3),
        Color3.fromRGB(96, 72, 48), Enum.Material.Wood)
end

local function barrel(parent, u, v, burning)
    local m = model(parent, burning and "BurningBarrel" or "Barrel")
    cyl(m, "Drum", u, v, 0, 3, 3.6, C.rust, Enum.Material.CorrodedMetal)
    cyl(m, "Rim", u, v, 3.4, 3.2, 0.3, C.darkMetal, Enum.Material.Metal)
    if burning then
        fireOn(m, "Fire", u, v, 3.6, 5)
    end
    return m
end

local function lamp(parent, u, v)
    local m = model(parent, "Lamp")
    cyl(m, "Base", u, v, 0, 1.8, 1.2, C.darkMetal, Enum.Material.Metal)
    cyl(m, "Post", u, v, 1.2, 0.7, 11, C.darkMetal, Enum.Material.Metal)
    local head = box(m, "Lantern", u, v, 12.2, 1.3, 1.9, 1.3, C.lamp, Enum.Material.Neon)
    head.Transparency = 0.35
    box(m, "Cap", u, v, 14.2, 2.4, 0.4, 2.4, C.darkMetal, Enum.Material.Metal)
    addLight(head, 30, 1.5, Color3.fromRGB(255, 196, 130))
    return m
end

local function bench(parent, u, v, yaw)
    local m = model(parent, "Bench")
    local base = CFrame.new(CX + u, FY, CZ + v) * CFrame.Angles(0, yaw, 0)
    boxCF(m, "Seat", base * CFrame.new(0, 1.7, 0), Vector3.new(6, 0.4, 1.8), C.wood, Enum.Material.Wood)
    boxCF(m, "Back", base * CFrame.new(0, 2.9, -0.8), Vector3.new(6, 1.8, 0.3), C.wood, Enum.Material.Wood)
    for _, lx in ipairs({ -2.5, 2.5 }) do
        boxCF(m, "Leg", base * CFrame.new(lx, 0.85, 0), Vector3.new(0.4, 1.7, 1.6), C.darkMetal, Enum.Material.Metal)
    end
    return m
end

local function cart(parent, u, v, yaw)
    local m = model(parent, "MarketCart")
    local base = CFrame.new(CX + u, FY, CZ + v) * CFrame.Angles(0, yaw, 0)
    boxCF(m, "Bed", base * CFrame.new(0, 2.2, 0), Vector3.new(6, 0.5, 3.4), C.wood, Enum.Material.Wood)
    for _, s in ipairs({ -1, 1 }) do
        boxCF(m, "Side", base * CFrame.new(0, 3.0, s * 1.6), Vector3.new(6, 1.2, 0.2), C.wood, Enum.Material.Wood)
        local wheel = boxCF(m, "Wheel", base * CFrame.new(0, 1.3, s * 1.9) * CFrame.Angles(0, math.pi / 2, 0),
            Vector3.new(0.4, 2.6, 2.6), C.darkMetal, Enum.Material.Metal)
        wheel.Shape = Enum.PartType.Cylinder
    end
    boxCF(m, "Handle", base * CFrame.new(-4.2, 2.6, 0), Vector3.new(3, 0.3, 0.3), C.darkMetal, Enum.Material.Metal)
    boxCF(m, "Canopy", base * CFrame.new(0, 5.4, 0) * CFrame.Angles(0, 0, 0.12), Vector3.new(6.6, 0.25, 4.4), Color3.fromRGB(96, 52, 44), Enum.Material.Fabric)
    for _, d in ipairs({ { -2.8, -1.8 }, { 2.8, -1.8 }, { -2.8, 1.8 }, { 2.8, 1.8 } }) do
        boxCF(m, "CanopyPole", base * CFrame.new(d[1], 3.8, d[2]), Vector3.new(0.25, 3.2, 0.25), C.darkMetal, Enum.Material.Metal)
    end
    return m
end

local function wreck(parent, u, v, yaw)
    local m = model(parent, "WreckedCar")
    local base = CFrame.new(CX + u, FY, CZ + v) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(0.05, 0, 0.06)
    boxCF(m, "Body", base * CFrame.new(0, 1.9, 0), Vector3.new(11, 2.6, 5), C.rustDark, Enum.Material.CorrodedMetal)
    boxCF(m, "Cabin", base * CFrame.new(-0.8, 3.9, 0), Vector3.new(5.5, 2.2, 4.4), Color3.fromRGB(64, 52, 48), Enum.Material.Metal)
    boxCF(m, "Hood", base * CFrame.new(4.2, 3.35, 0), Vector3.new(2.8, 0.3, 4.6), C.rust, Enum.Material.CorrodedMetal)
    for _, w in ipairs({ { 3.6, 2.2 }, { 3.6, -2.2 }, { -3.6, 2.2 }, { -3.6, -2.2 } }) do
        local wheel = boxCF(m, "Wheel", base * CFrame.new(w[1], 1.3, w[2]) * CFrame.Angles(0, math.pi / 2, 0),
            Vector3.new(1.2, 2.6, 2.6), Color3.fromRGB(20, 20, 22), Enum.Material.Metal)
        wheel.Shape = Enum.PartType.Cylinder
    end
    smokeOn(m, "Smolder", u, v, 4.5, 3, 0.2)
    return m
end

----------------------------------------------------------------------
-- BUILDINGS
-- axis "x": runs along u, front faces +-v (north/south rows)
-- axis "z": runs along v, front faces +-u (end blocks)
-- side: -1 / +1 = which side of the lobby the building sits on
-- frontC: |c| of the plaza-facing wall;  depth goes outward from it
----------------------------------------------------------------------
local function building(parent, name, axis, side, a0, a1, frontC, hmax, hdrop)
    local f = model(parent, name)
    local w = a1 - a0
    local frontAbs = side * frontC
    local rearAbs = side * (frontC + DEPTH)
    local cc = side * (frontC + DEPTH / 2)
    local out = -side -- toward the plaza

    -- (a, c) -> (u, v)
    local function uv(a, c)
        if axis == "x" then return a, c end
        return c, a
    end
    local function bx(nm, a, c, y0, sa, sy, sc, col, mat)
        if axis == "x" then
            return box(f, nm, a, c, y0, sa, sy, sc, col, mat)
        end
        return box(f, nm, c, a, y0, sc, sy, sa, col, mat)
    end

    local n = math.max(1, math.floor(w / 6))
    local cw = w / n
    local doorCol = rng:NextInteger(1, n)
    local minH = hmax - hdrop

    for i = 1, n do
        local a = a0 + (i - 0.5) * cw
        local h = hmax - rng:NextInteger(0, hdrop)
        bx("Wall", a, cc, 0, cw, h, DEPTH, pickBrick(), Enum.Material.Brick)

        -- cornice, or a broken top with rubble
        if rng:NextNumber() > 0.3 then
            bx("Cornice", a, frontAbs + out * 0.6, h - 0.2, cw + 0.3, 1.2, 1.6, C.concrete, Enum.Material.Concrete)
        else
            local pu, pv = uv(a, cc)
            rubble(f, pu, pv, 2, cw, 3)
        end

        -- rooftop clutter
        local roll = rng:NextNumber()
        if roll < 0.30 then
            local pu, pv = uv(a, frontAbs + side * (3 + rng:NextNumber() * (DEPTH - 6)))
            local kind = rng:NextInteger(1, 3)
            if kind == 1 then -- water tank on legs
                for _, d in ipairs({ { -1.8, -1.8 }, { 1.8, -1.8 }, { -1.8, 1.8 }, { 1.8, 1.8 } }) do
                    noCollide(box(f, "TankLeg", pu + d[1], pv + d[2], h, 0.5, 2, 0.5, C.darkMetal, Enum.Material.Metal))
                end
                cyl(f, "Tank", pu, pv, h + 2, 5, 5.5, Color3.fromRGB(108, 82, 54), Enum.Material.Wood)
                cyl(f, "TankLid", pu, pv, h + 7.5, 5.6, 0.5, C.darkMetal, Enum.Material.Metal)
            elseif kind == 2 then -- vent stack
                cyl(f, "Vent", pu, pv, h, 1.6, 3.2, C.rustDark, Enum.Material.CorrodedMetal)
                cyl(f, "VentCap", pu, pv, h + 3.2, 2.6, 0.4, C.darkMetal, Enum.Material.Metal)
            else -- antenna
                noCollide(box(f, "Antenna", pu, pv, h, 0.3, 10, 0.3, C.darkMetal, Enum.Material.Metal))
                noCollide(box(f, "AntennaBar", pu, pv, h + 8, 3, 0.25, 0.25, C.darkMetal, Enum.Material.Metal))
                noCollide(box(f, "AntennaBar", pu, pv, h + 6, 2, 0.25, 0.25, C.darkMetal, Enum.Material.Metal))
            end
        end

        -- windows: front (every floor) and rear (about 60%)
        for fl = 0, 2 do
            local y0 = 3 + fl * 11
            if h >= y0 + 7 then
                if fl == 0 and i == doorCol then
                    noCollide(bx("Door", a, frontAbs + out * 0.1, 0, 4, 8, 0.4, Color3.fromRGB(14, 14, 17), Enum.Material.SmoothPlastic))
                    bx("DoorLintel", a, frontAbs + out * 0.45, 8, 5, 0.9, 1, C.concrete, Enum.Material.Concrete)
                else
                    local r = rng:NextNumber()
                    local mat, col = Enum.Material.SmoothPlastic, C.window
                    if r < 0.15 then
                        mat, col = Enum.Material.Neon, C.warm
                    elseif r < 0.30 then
                        mat, col = Enum.Material.Wood, C.wood
                    end
                    noCollide(bx("Window", a, frontAbs + out * 0.1, y0, 3.6, 6, 0.4, col, mat))
                    noCollide(bx("Sill", a, frontAbs + out * 0.4, y0 - 0.8, 4.6, 0.8, 1, C.concrete, Enum.Material.Concrete))
                    noCollide(bx("Lintel", a, frontAbs + out * 0.4, y0 + 6, 4.6, 0.8, 0.9, C.concrete, Enum.Material.Concrete))
                end
                -- rear window
                if rng:NextNumber() < 0.6 then
                    local rcol, rmat = C.window, Enum.Material.SmoothPlastic
                    if rng:NextNumber() < 0.1 then rcol, rmat = C.warm, Enum.Material.Neon end
                    noCollide(bx("RearWindow", a, rearAbs + side * 0.1, y0, 3.4, 5, 0.4, rcol, rmat))
                    noCollide(bx("RearSill", a, rearAbs + side * 0.3, y0 - 0.7, 4.2, 0.7, 0.8, C.concrete, Enum.Material.Concrete))
                end
            end
        end
    end

    -- pipes and drain
    if axis == "x" then
        noCollide(boxCF(f, "Pipe", CFrame.new(CX + (a0 + a1) / 2, FY + 1.6, CZ + frontAbs + out * 0.6),
            Vector3.new(w - 1, 0.8, 0.8), C.rustDark, Enum.Material.Metal)).Shape = Enum.PartType.Cylinder
    end
    local du, dv = uv(a0 + 0.9, frontAbs + out * 0.7)
    noCollide(cyl(f, "Drain", du, dv, 0, 0.8, minH - 2, C.rustDark, Enum.Material.Metal))

    -- fire escape on the rear of north/south buildings
    if axis == "x" and w >= 20 and rng:NextNumber() < 0.7 and minH >= 20 then
        local fa = a0 + w * 0.5
        local base = CFrame.new(CX + fa, FY, CZ + rearAbs + side * 1.3)
        for fl = 0, 1 do
            local py = 3 + fl * 11 - 0.2
            boxCF(f, "FirePlatform", base * CFrame.new(0, py, 0), Vector3.new(6, 0.3, 2.4), C.darkMetal, Enum.Material.DiamondPlate)
            boxCF(f, "FireRail", base * CFrame.new(0, py + 0.8, side * 1.1), Vector3.new(6, 1.1, 0.15), C.darkMetal, Enum.Material.Metal)
            local tilt = (fl % 2 == 0) and 0.75 or -0.75
            boxCF(f, "FireStair", base * CFrame.new(0, py + 5.5, 0) * CFrame.Angles(0, 0, tilt),
                Vector3.new(9, 0.25, 1.4), C.darkMetal, Enum.Material.Metal)
        end
    end
    return f
end

local function chimney(parent, u, v)
    local m = model(parent, "Chimney")
    box(m, "ShaftLow", u, v, 0, 5.2, 24, 5.2, Color3.fromRGB(112, 62, 48), Enum.Material.Brick)
    box(m, "ShaftHigh", u, v, 24, 4.4, 22, 4.4, Color3.fromRGB(100, 56, 44), Enum.Material.Brick)
    box(m, "Rim", u, v, 45.5, 5.4, 1.2, 5.4, C.soot, Enum.Material.Concrete)
    smokeOn(m, "Smoke", u, v, 47, 8, 0.28)
    return m
end

----------------------------------------------------------------------
-- EXIT ARCHES
----------------------------------------------------------------------
local function buildArches(parent)
    local f = folder(parent, "Exits")
    for _, su in ipairs({ -1, 1 }) do
        local u = su * (HU - 2)
        local arch = model(f, "ExitArch")
        for _, sv in ipairs({ -1, 1 }) do
            box(arch, "Post", u, sv * 8.6, 0, 1.6, 16, 1.6, C.rustDark, Enum.Material.Metal)
            box(arch, "PostFoot", u, sv * 8.6, 0, 2.6, 1.2, 2.6, C.darkMetal, Enum.Material.Metal)
        end
        box(arch, "TopBeam", u, 0, 15.2, 2, 2, 19.6, C.rustDark, Enum.Material.Metal)
        box(arch, "LowBeam", u, 0, 12.4, 1.2, 0.8, 17.6, C.rustDark, Enum.Material.Metal)
        for k = -3, 3 do
            noCollide(box(arch, "Strut", u, k * 2.4, 13.2, 0.6, 2, 0.6, C.rustDark, Enum.Material.Metal))
        end
        local sign = noCollide(box(arch, "ExitSign", u, 0, 11.2, 0.4, 1.2, 8, C.soot, Enum.Material.Metal))
        signText(sign, Enum.NormalId.Left, "OPEN CITY", C.warm, Color3.fromRGB(24, 24, 28), 800, 120)
        signText(sign, Enum.NormalId.Right, "OPEN CITY", C.warm, Color3.fromRGB(24, 24, 28), 800, 120)
    end
    return f
end

----------------------------------------------------------------------
-- TESLA COIL (centrepiece)
----------------------------------------------------------------------
local FLICKER_SOURCE = [==[
-- Flickers the Tesla coil light and arcs. Purely cosmetic.
local coil = script.Parent
local light = coil:FindFirstChild("CoilLight", true)
local arcs = coil:FindFirstChild("Arcs")
local rng = Random.new()
while true do
    task.wait(0.08 + rng:NextNumber() * 0.25)
    local on = rng:NextNumber() > 0.35
    if light then
        light.Brightness = on and (2 + rng:NextNumber() * 1.5) or 0.8
    end
    if arcs then
        for _, a in ipairs(arcs:GetChildren()) do
            a.Transparency = (on and rng:NextNumber() > 0.5) and 0.1 or 1
        end
    end
end
]==]

local function arcSegment(parent, a, b)
    local len = (b - a).Magnitude
    local p = Instance.new("Part")
    p.Name = "ArcSegment"
    p.Anchored = true
    p.CanCollide = false
    p.Size = Vector3.new(0.35, 0.35, len)
    p.CFrame = CFrame.new(a:Lerp(b, 0.5), b)
    p.Color = C.electric
    p.Material = Enum.Material.Neon
    p.Transparency = 0.1
    p.Parent = parent
    stats.parts = stats.parts + 1
end

local function buildTesla(parent)
    local t = model(parent, "TeslaCoil")
    cyl(t, "BasePlate", 0, 0, 0, 20, 1, C.pave, Enum.Material.Concrete)
    cyl(t, "BaseStep", 0, 0, 1, 15, 1, C.darkMetal, Enum.Material.Metal)
    cyl(t, "Dais", 0, 0, 2, 9, 1, C.soot, Enum.Material.DiamondPlate)
    cyl(t, "Tower", 0, 0, 3, 5, 28, C.darkMetal, Enum.Material.Metal)
    local ringD = { 9, 8, 7, 6 }
    for i = 1, 4 do
        cyl(t, "CopperRing", 0, 0, 3 + i * 5, ringD[i], 1, C.copper, Enum.Material.Metal)
    end
    for k = 0, 3 do
        local yaw = k * math.pi / 2
        noCollide(box(t, "Arm", math.cos(yaw) * 5, math.sin(yaw) * -5, 14, 8, 0.8, 0.8, C.darkMetal, Enum.Material.Metal, yaw))
        ball(t, "ArmTip", math.cos(yaw) * 9.2, math.sin(yaw) * -9.2, 14.4, 1.4, C.electric, Enum.Material.Neon)
    end
    local topY = 3 + 28 + 2.5
    local orb = ball(t, "Orb", 0, 0, topY, 5, C.electric, Enum.Material.Neon)
    orb.Transparency = 0.15
    local light = addLight(orb, 60, 2.5, Color3.fromRGB(130, 210, 255))
    light.Name = "CoilLight"
    local pe = Instance.new("ParticleEmitter")
    pe.Rate = 30
    pe.Lifetime = NumberRange.new(0.3, 0.6)
    pe.Speed = NumberRange.new(16, 26)
    pe.SpreadAngle = Vector2.new(180, 180)
    pe.LightEmission = 1
    pe.Color = ColorSequence.new(C.electric)
    pe.Size = NumberSequence.new(0.5, 0)
    pe.Parent = orb
    stats.effects = stats.effects + 1

    local arcs = folder(t, "Arcs")
    local topPos = Vector3.new(CX, FY + topY, CZ)
    for k = 0, 3 do
        local ang = k * math.pi / 2 + math.pi / 4
        local ru, rv = math.cos(ang) * 11, math.sin(ang) * 11
        cyl(t, "GroundRod", ru, rv, 0, 0.8, 6, C.darkMetal, Enum.Material.Metal)
        local tip = Vector3.new(CX + ru, FY + 6.2, CZ + rv)
        local prev = topPos
        local steps = 5
        for s = 1, steps do
            local pt = topPos:Lerp(tip, s / steps)
            if s < steps then
                pt = pt + Vector3.new((rng:NextNumber() - 0.5) * 4, (rng:NextNumber() - 0.5) * 3, (rng:NextNumber() - 0.5) * 4)
            end
            arcSegment(arcs, prev, pt)
            prev = pt
        end
    end

    for k = 0, 9 do
        local ang = k * math.pi * 2 / 10
        cyl(t, "Bollard", math.cos(ang) * 13, math.sin(ang) * 13, 0, 1.2, 3, Color3.fromRGB(230, 190, 40), Enum.Material.Metal)
    end

    local ok = pcall(function()
        local s = Instance.new("Script")
        s.Name = "CoilFlicker"
        s.Source = FLICKER_SOURCE
        s.Parent = t
    end)
    if not ok then
        note("Could not add the CoilFlicker script (coil still works, it just will not flicker)")
    end
    return t
end

----------------------------------------------------------------------
-- ZONES: queue gate, spawn ring, shop slots, casino, hangout, boards
----------------------------------------------------------------------
local QUEUE_U, QUEUE_V = 26, 0
local SPAWN_U, SPAWN_V = -36, 0
local SLOT_COSMETICS_U, SLOT_KEYS_U, SLOT_SPARE_U = -24, 0, 24
local VENDOR_V = NS_FRONT - 1.8
local ROULETTE_U, ROULETTE_V = 36, -30

local function slotMarker(slots, name, u, v)
    local p = invisibleBox(slots, name, u, v, 0, 6, 0.2, 6)
    p.CanCollide = false
    p.CanQuery = false
    return p
end

local function buildQueueGate(parent)
    local g = model(parent, "QueueGate")
    for _, du in ipairs({ -5, 5 }) do
        box(g, "Post", QUEUE_U + du, QUEUE_V, 0, 1.2, 12, 1.2, C.darkMetal, Enum.Material.Metal)
        box(g, "PostFoot", QUEUE_U + du, QUEUE_V, 0, 2.2, 0.8, 2.2, C.rustDark, Enum.Material.Metal)
    end
    local sign = box(g, "Header", QUEUE_U, QUEUE_V, 10.8, 11, 2.4, 0.6, C.soot, Enum.Material.Metal)
    signText(sign, Enum.NormalId.Front, "MATCH QUEUE", C.green, Color3.fromRGB(14, 20, 16), 1100, 240)
    signText(sign, Enum.NormalId.Back, "MATCH QUEUE", C.green, Color3.fromRGB(14, 20, 16), 1100, 240)
    local strip = noCollide(box(g, "NeonStrip", QUEUE_U, QUEUE_V, 10.4, 10, 0.3, 0.3, C.green, Enum.Material.Neon))
    addLight(strip, 22, 1.0, C.green)
    local function line(du, dv, sx, sz)
        local p = noCollide(box(g, "FloorLine", QUEUE_U + du, QUEUE_V + dv, 0.15, sx, 0.05, sz, C.green, Enum.Material.Neon))
        p.Transparency = 0.35
    end
    line(0, -2.5, 10, 0.3)
    line(0, 2.5, 10, 0.3)
    line(-5, 0, 0.3, 5)
    line(5, 0, 0.3, 5)
    return g
end

local function buildSpawnRing(parent)
    local r = model(parent, "SpawnRing")
    local glow = cyl(r, "SpawnGlow", SPAWN_U, SPAWN_V, 0.01, 12.8, 0.08, C.warm, Enum.Material.Neon)
    glow.Transparency = 0.4
    noCollide(glow)
    cyl(r, "SpawnDisc", SPAWN_U, SPAWN_V, 0.05, 12, 0.14, C.darkMetal, Enum.Material.DiamondPlate)
    return r
end

-- A shop slot on the south row: awning + either a live vendor or a shutter
local function buildShopSlot(parent, slots, u, slotName, title, subtitle, live)
    local s = model(parent, slotName)
    local face = NS_FRONT
    -- awning against the building face
    local cf = CFrame.new(CX + u, FY + 10, CZ + face - 3.2) * CFrame.Angles(-0.25, 0, 0)
    boxCF(s, "Awning", cf, Vector3.new(14, 0.4, 6), Color3.fromRGB(110, 44, 44), Enum.Material.Fabric)
    for _, du in ipairs({ -6, 6 }) do
        box(s, "AwningPost", u + du, face - 6, 0.6, 0.5, 9.4, 0.5, C.darkMetal, Enum.Material.Metal)
    end
    local signBg = live and Color3.fromRGB(20, 14, 26) or Color3.fromRGB(22, 22, 26)
    local signCol = live and C.purple or C.warm
    local sign = box(s, "ShopSign", u, face - 0.6, 11.6, 12, 2.6, 0.5, C.soot, Enum.Material.Metal)
    signText(sign, Enum.NormalId.Front, title, signCol, signBg, 1200, 260)
    if live then
        local trim = noCollide(box(s, "VendorTrim", u, VENDOR_V - 1.7, 3.2, 4.4, 0.25, 0.2, C.purple, Enum.Material.Neon))
        addLight(trim, 20, 1.2, C.purple)
    else
        -- shuttered front: corrugated panel + ridges + notice
        local sh = box(s, "Shutter", u, face - 0.5, 0.6, 12, 8.4, 0.5, C.shutter, Enum.Material.CorrodedMetal)
        signText(sh, Enum.NormalId.Front, subtitle, Color3.fromRGB(220, 200, 150), Color3.fromRGB(70, 72, 78), 1200, 840)
        for k = 1, 6 do
            noCollide(box(s, "ShutterRib", u, face - 0.85, 0.6 + k * 1.2, 12, 0.18, 0.15, C.darkMetal, Enum.Material.Metal))
        end
    end
    slotMarker(slots, "Slot_" .. slotName, u, face - 4)
    return s
end

local function buildCasino(parent, slots)
    local c = model(parent, "Casino")
    local face = -NS_FRONT
    local u = ROULETTE_U
    -- shuttered double door
    local sh = box(c, "Shutter", u, face + 0.5, 0, 16, 9, 0.5, C.shutter, Enum.Material.CorrodedMetal)
    signText(sh, Enum.NormalId.Back, "COMING SOON", Color3.fromRGB(220, 200, 150), Color3.fromRGB(70, 72, 78), 1600, 900)
    for k = 1, 7 do
        noCollide(box(c, "ShutterRib", u, face + 0.85, k * 1.1, 16, 0.18, 0.15, C.darkMetal, Enum.Material.Metal))
    end
    -- marquee
    local mq = box(c, "Marquee", u, face + 1.0, 10.6, 20, 3.6, 1, Color3.fromRGB(28, 16, 34), Enum.Material.Metal)
    signText(mq, Enum.NormalId.Back, "LUCKY ROULETTE", C.gold, Color3.fromRGB(28, 16, 34), 2000, 360)
    for k = 0, 9 do
        local bulb = noCollide(box(c, "Bulb", u - 9 + k * 2, face + 1.6, 10.4, 0.7, 0.7, 0.7, C.gold, Enum.Material.Neon))
        bulb.Transparency = 0.2
    end
    addLight(mq, 28, 1.2, Color3.fromRGB(255, 200, 120))
    -- forecourt dais for the future roulette
    cyl(c, "Dais", ROULETTE_U, ROULETTE_V, 0, 18, 0.6, Color3.fromRGB(40, 36, 44), Enum.Material.Concrete)
    local ring = noCollide(cyl(c, "DaisRing", ROULETTE_U, ROULETTE_V, 0.62, 16, 0.08, C.purple, Enum.Material.Neon))
    ring.Transparency = 0.3
    cyl(c, "DaisCore", ROULETTE_U, ROULETTE_V, 0.62, 13, 0.1, Color3.fromRGB(28, 16, 34), Enum.Material.DiamondPlate)
    slotMarker(slots, "Slot_Roulette", ROULETTE_U, ROULETTE_V)
    return c
end

local function buildHangout(parent)
    local h = model(parent, "Hangout")
    local cu, cv = -38, 30
    cyl(h, "FirePit", cu, cv, 0, 4, 2.6, C.rust, Enum.Material.CorrodedMetal)
    fireOn(h, "PitFire", cu, cv, 2.6, 6)
    bench(h, cu, cv - 7, 0)
    bench(h, cu, cv + 7, math.pi)
    bench(h, cu - 8, cv, math.pi / 2)
    bench(h, cu + 8, cv, -math.pi / 2)
    crates(h, cu + 10, cv - 6, 0.4)
    -- billboard on the corner building
    local bb = box(h, "Billboard", -44, NS_FRONT - 0.6, 12, 14, 8, 0.6, Color3.fromRGB(30, 26, 24), Enum.Material.Metal)
    signText(bb, Enum.NormalId.Front, "FACTORY\nRUSH", Color3.fromRGB(214, 112, 52), Color3.fromRGB(30, 26, 24), 1400, 800)
    return h
end

local function buildBoard(parent, name, u, title)
    local y0 = 12
    local v = -NS_FRONT + 0.9
    local board = box(parent, name, u, v, y0, 14, 8, 0.8, Color3.fromRGB(16, 20, 26), Enum.Material.Metal)
    signText(board, Enum.NormalId.Back, title .. "\n(coming soon)", Color3.fromRGB(90, 210, 255),
        Color3.fromRGB(12, 16, 22), 1400, 800)
    local blue = Color3.fromRGB(90, 210, 255)
    local function edge(du, dy, sx, sy)
        noCollide(box(parent, name .. "Frame", u + du, v + 0.1, y0 + dy, sx, sy, 1, blue, Enum.Material.Neon))
    end
    edge(0, 8, 14.8, 0.4)
    edge(0, -0.4, 14.8, 0.4)
    edge(-7.2, 0, 0.4, 8)
    edge(7.2, 0, 0.4, 8)
    return board
end

----------------------------------------------------------------------
-- SKYLINE (far silhouettes so the lobby is not a lone box in the fog)
----------------------------------------------------------------------
local function buildSkyline(parent)
    local f = folder(parent, "Skyline")
    local n = 0
    for i = 1, 70 do
        local ang = rng:NextNumber() * math.pi * 2
        local dist = 210 + rng:NextNumber() * 190
        local u, v = math.cos(ang) * dist, math.sin(ang) * dist
        -- keep the western sector (toward the match field) clear
        if not (math.cos(ang) < -0.3 and math.abs(math.sin(ang)) < 0.75) then
            local w = 14 + rng:NextNumber() * 22
            local h = 50 + rng:NextNumber() * 90
            local d = 14 + rng:NextNumber() * 22
            local p = noCollide(box(f, "Tower", u, v, -0.5, w, h, d, C.far, Enum.Material.Concrete))
            n = n + 1
            if rng:NextNumber() < 0.35 then
                noCollide(box(f, "TowerChimney", u + w * 0.3, v, h - 0.5, 4, 30 + rng:NextNumber() * 30, 4, Color3.fromRGB(44, 38, 40), Enum.Material.Brick))
            end
        end
    end
    -- gas holder
    local gu, gv = 270, 140
    noCollide(cyl(f, "GasHolder", gu, gv, -0.5, 60, 34, Color3.fromRGB(40, 46, 56), Enum.Material.Metal))
    for k = 0, 7 do
        local ang = k * math.pi / 4
        noCollide(cyl(f, "GasColumn", gu + math.cos(ang) * 31, gv + math.sin(ang) * 31, -0.5, 2, 50, C.far, Enum.Material.Metal))
    end
    -- iron rail bridge behind the east exit (reference: giant girder bridge)
    local bu = 175
    for _, sv in ipairs({ -60, 60 }) do
        noCollide(box(f, "BridgePylon", bu, sv, -0.5, 8, 92, 8, Color3.fromRGB(44, 52, 60), Enum.Material.Metal))
    end
    local beam = noCollide(box(f, "BridgeBeam", bu, 0, 78, 9, 10, 128, Color3.fromRGB(48, 56, 64), Enum.Material.Metal))
    signText(beam, Enum.NormalId.Left, "RUSH RAILWAYS", Color3.fromRGB(190, 170, 120), Color3.fromRGB(34, 40, 46), 1600, 200)
    for k = -5, 5 do
        local tilt = (k % 2 == 0) and 0.7 or -0.7
        local cf = CFrame.new(CX + bu, FY + 83, CZ + k * 11) * CFrame.Angles(tilt, 0, 0)
        local d = boxCF(f, "BridgeBrace", cf, Vector3.new(0.8, 12, 0.8), Color3.fromRGB(48, 56, 64), Enum.Material.Metal)
        d.CanCollide = false
    end
    note("Skyline: " .. n .. " distant towers, a gas holder and a rail bridge east of the lobby")
    return f
end

----------------------------------------------------------------------
-- LIGHTING
----------------------------------------------------------------------
local function ensure(class)
    local inst = Lighting:FindFirstChildOfClass(class)
    if not inst then
        inst = Instance.new(class)
        inst:SetAttribute("LobbyScenery", true)
        inst.Parent = Lighting
        return inst, true
    end
    return inst, false
end

local function applyLighting()
    Lighting.ClockTime = 17.4
    Lighting.Brightness = 1.4
    Lighting.Ambient = Color3.fromRGB(62, 70, 84)
    Lighting.OutdoorAmbient = Color3.fromRGB(84, 94, 110)
    Lighting.ColorShift_Top = Color3.fromRGB(255, 210, 170)
    Lighting.EnvironmentDiffuseScale = 0.4
    Lighting.EnvironmentSpecularScale = 0.3
    Lighting.ExposureCompensation = -0.1
    Lighting.GlobalShadows = true

    local atmo = ensure("Atmosphere")
    atmo.Density = 0.36
    atmo.Offset = 0.25
    atmo.Color = Color3.fromRGB(158, 168, 180)
    atmo.Decay = Color3.fromRGB(96, 106, 120)
    atmo.Glare = 0.05
    atmo.Haze = 2.0

    local cc = ensure("ColorCorrectionEffect")
    cc.Brightness = -0.02
    cc.Contrast = 0.12
    cc.Saturation = -0.2
    cc.TintColor = Color3.fromRGB(222, 232, 248)

    local bloom = ensure("BloomEffect")
    bloom.Intensity = 0.2
    bloom.Size = 16
    bloom.Threshold = 1.4

    local rays = ensure("SunRaysEffect")
    rays.Intensity = 0.08
    rays.Spread = 0.6

    local sky = Lighting:FindFirstChildOfClass("Sky")
    if sky then
        sky.SunAngularSize = 5
        sky.MoonAngularSize = 8
    end

    note("Lighting: foggy dusk (ClockTime 17.4, Brightness 1.4); Atmosphere, ColorCorrection, softer Bloom, SunRays; sun disc made smaller")
end

local function retextureBaseplate()
    local bp = workspace:FindFirstChild("Baseplate")
    if not bp then
        note("Baseplate not found (looked for Workspace.Baseplate) - skipped retexture")
        return
    end
    bp.Material = Enum.Material.Concrete
    bp.Color = Color3.fromRGB(52, 54, 58)
    local hidden = 0
    for _, ch in ipairs(bp:GetChildren()) do
        if ch:IsA("Texture") or ch:IsA("Decal") then
            ch.Transparency = 1
            hidden = hidden + 1
        end
    end
    note("Baseplate: dark concrete, hid " .. hidden .. " grid texture(s)")
end

----------------------------------------------------------------------
-- PLACEHOLDER PARTS (Spawn / QueueArea / KeyVendor)
----------------------------------------------------------------------
local function movePlaceholder(name, u, v, fallbackCreate)
    local lobby = workspace:FindFirstChild("Lobby")
    local inst = lobby and lobby:FindFirstChild(name, true)
    if not inst then
        if fallbackCreate then
            local p = fallbackCreate(lobby or ROOT)
            note(name .. ": not found, created a new one at x=" .. (CX + u) .. ", z=" .. (CZ + v)
                .. ((lobby == nil) and " (no Workspace.Lobby found, placed inside LobbyScenery)" or ""))
            return p
        end
        note(name .. ": NOT FOUND in Workspace.Lobby - left alone")
        return nil
    end
    if inst:IsA("Model") then
        local cf = inst:GetPivot()
        inst:PivotTo(CFrame.new(CX + u, cf.Position.Y, CZ + v) * cf.Rotation)
    else
        inst.Position = Vector3.new(CX + u, inst.Position.Y, CZ + v)
    end
    note(name .. ": moved to x=" .. (CX + u) .. ", z=" .. (CZ + v) .. " (height and rotation kept)")
    return inst
end

local function restyleSpawn(inst)
    if not inst or not inst:IsA("BasePart") then return end
    local hidden = 0
    for _, ch in ipairs(inst:GetChildren()) do
        if ch:IsA("Decal") or ch:IsA("Texture") then
            ch.Transparency = 1
            hidden = hidden + 1
        end
    end
    inst.Material = Enum.Material.DiamondPlate
    inst.Color = C.darkMetal
    note("Spawn: hid " .. hidden .. " decal(s), dark metal look (a ring was added around it)")
end

local function createVendor(parent)
    local p = Instance.new("Part")
    p.Name = "KeyVendor"
    p.Anchored = true
    p.Size = Vector3.new(5, 7, 3)
    p.Position = Vector3.new(CX + SLOT_KEYS_U, FY + 0.6 + 3.5, CZ + VENDOR_V)
    p.Color = Color3.fromRGB(40, 36, 50)
    p.Material = Enum.Material.Metal
    p.Parent = parent
    return p
end

----------------------------------------------------------------------
-- BUILD
----------------------------------------------------------------------
local function build()
    rng = Random.new(CONFIG.SEED)
    ROOT = Instance.new("Folder")
    ROOT.Name = "LobbyScenery"
    ROOT:SetAttribute("LobbyScenery", true)

    buildGround(ROOT)
    local streets = folder(ROOT, "Streets")
    local westU0 = CONFIG.WEST_STREET_END_X - CX
    streetSection(streets, "WestStreet", westU0, -HU)
    streetSection(streets, "EastStreet", HU, HU + 60)
    boxCF(streets, "SpectatorApron", CFrame.new(CX + westU0 + 7, FY - 1, CZ), Vector3.new(14, 2, 34), C.pave, Enum.Material.Concrete)

    local bar = folder(ROOT, "Barriers")
    local bld = folder(ROOT, "Buildings")
    local props = folder(ROOT, "Props")
    local boards = folder(ROOT, "Boards")
    local slots = folder(ROOT, "Slots")

    -- north row (-v) and south row (+v)
    local northRow = { { -70, -44 }, { -40, -14 }, { -10, 22 }, { 26, 70 } }
    local southRow = { { -70, -37 }, { -34, -14 }, { -10, 10 }, { 14, 34 }, { 38, 70 } }
    for i, r in ipairs(northRow) do
        building(bld, "NorthBuilding" .. i, "x", -1, r[1], r[2], NS_FRONT, rng:NextInteger(32, 40), 10)
    end
    for i, r in ipairs(southRow) do
        building(bld, "SouthBuilding" .. i, "x", 1, r[1], r[2], NS_FRONT, rng:NextInteger(32, 40), 10)
    end

    -- end blocks: u = -/+ (52..70); v ranges either side of the exit gap
    local ends = { { -1, -47, -ROAD_HALF }, { -1, ROAD_HALF, 47 }, { 1, -47, -ROAD_HALF }, { 1, ROAD_HALF, 47 } }
    for i, e in ipairs(ends) do
        building(bld, "EndBlock" .. i, "z", e[1], e[2], e[3], EW_FRONT, rng:NextInteger(24, 30), 6)
    end

    -- fill the alleys between buildings with rubble + invisible barriers
    local function fillGaps(row, side)
        for i = 1, #row - 1 do
            local g0, g1 = row[i][2], row[i + 1][1]
            local gw = g1 - g0
            if gw > 0 then
                local uc = (g0 + g1) / 2
                rubble(props, uc, side * (NS_FRONT + 4), 5, gw + 2, 4)
                invisibleBox(bar, "AlleyBarrier", uc, side * (NS_FRONT + 3), 0, gw + 1, 40, 3)
            end
        end
    end
    fillGaps(northRow, -1)
    fillGaps(southRow, 1)

    -- chimneys rise out of the corner buildings
    chimney(props, -64, -56)
    chimney(props, 64, -56)
    chimney(props, -64, 56)
    chimney(props, 64, 56)

    buildArches(ROOT)
    buildTesla(ROOT)
    buildQueueGate(ROOT)
    buildSpawnRing(ROOT)

    -- shop row (south): cosmetics (shuttered), keys (live), spare (shuttered)
    buildShopSlot(ROOT, slots, SLOT_COSMETICS_U, "Cosmetics", "COSMETICS", "COSMETICS\nCOMING SOON", false)
    buildShopSlot(ROOT, slots, SLOT_KEYS_U, "Keys", "KEYS", "", true)
    buildShopSlot(ROOT, slots, SLOT_SPARE_U, "Spare", "COMING SOON", "COMING\nSOON", false)
    buildCasino(ROOT, slots)
    buildHangout(ROOT)

    buildBoard(boards, "LeaderboardWins", -27, "TOP WINS")
    buildBoard(boards, "LeaderboardMoney", 6, "TOP MONEY")

    -- lamps: plaza, tunnels, streets
    local lamps = {
        { -48, -34 }, { -50, 22 }, { 48, -24 }, { 48, 34 }, { -18, -34 }, { 18, -34 }, { -18, 34 }, { 18, 34 },
        { -62, 12 }, { -62, -12 }, { 62, 12 }, { 62, -12 },
        { -90, -11.5 }, { -114, 11.5 }, { -138, -11.5 }, { -148, 14 }, { -148, -14 },
        { 90, 11.5 }, { 112, -11.5 },
    }
    for _, l in ipairs(lamps) do
        lamp(props, l[1], l[2])
    end

    -- burning barrels around the plaza
    local barrels = { { -38, -22 }, { 46, -14 }, { -20, 26 }, { 40, 26 }, { 0, -36 }, { 0, 20 } }
    for _, b in ipairs(barrels) do
        barrel(props, b[1], b[2], true)
    end
    barrel(props, -50, -30, false)
    barrel(props, 48, 32, false)
    barrel(props, -122, 11.5, true)

    -- market carts for a lived-in plaza
    cart(props, -16, -26, 0.3)
    cart(props, 12, -28, -0.3)
    cart(props, 16, 25, 0.5)
    cart(props, -12, 29, -0.4)

    -- sandbags at the tunnel mouths, crates in corners
    sandbags(props, -56, -11, 0.2)
    sandbags(props, -56, 11, -0.2)
    sandbags(props, 56, -11, -0.2)
    sandbags(props, 56, 11, 0.2)
    crates(props, -46, -40, 0.3)
    crates(props, 46, 40, -0.4)
    crates(props, 16, -40, 0.8)

    -- wrecks and rubble on the streets
    wreck(props, -96, -4, 0.35)
    wreck(props, 96, 4, -0.25)
    rubble(props, -126, 12, 4, 8, 3)
    rubble(props, 118, -12, 4, 8, 3)

    if CONFIG.SKYLINE then buildSkyline(ROOT) end

    ROOT.Parent = workspace

    if CONFIG.APPLY_LIGHTING then applyLighting() end
    if CONFIG.RETEXTURE_BASEPLATE then retextureBaseplate() end

    if CONFIG.MOVE_PLACEHOLDERS then
        local sp = movePlaceholder("Spawn", SPAWN_U, SPAWN_V, nil)
        restyleSpawn(sp)
        movePlaceholder("QueueArea", QUEUE_U, QUEUE_V, nil)
        movePlaceholder("KeyVendor", SLOT_KEYS_U, VENDOR_V, createVendor)
    end
end

----------------------------------------------------------------------
-- RUN
----------------------------------------------------------------------
ChangeHistoryService:SetWaypoint("Before BuildLobby")
cleanup()
if not CONFIG.ONLY_CLEAR then
    build()
end
ChangeHistoryService:SetWaypoint("After BuildLobby")

print("==== BuildLobby v2 finished ====")
print(string.format("Parts created: %d | lights: %d | smoke/fire/spark effects: %d", stats.parts, stats.lights, stats.effects))
for _, line in ipairs(log) do
    print(" - " .. line)
end
if not CONFIG.ONLY_CLEAR then
    print(" - Decorations: Workspace.LobbyScenery. Leaderboard frames: LobbyScenery.Boards. Future-feature markers: LobbyScenery.Slots.")
end

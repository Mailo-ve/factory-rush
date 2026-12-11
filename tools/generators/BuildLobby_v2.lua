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
      Plaza 124 x 108 inside a 160 x 144 footprint. Buildings kept low so it feels open.
      West      : Spawn, facing east. The PLAY / queue gate is a few steps in front of it,
                  so the first thing a player sees and reaches is the match queue.
      Centre    : Tesla coil.
      Kiosks    : standalone booths around the coil, one accent colour each.
                  NW KEYS (live, purple)      NE LUCKY ROULETTE (gold, coming soon)
                  SW STATUES (live, pink)     SE DAILY REWARDS (live, warm orange)
      North     : two freestanding leaderboards (blue) between the NW and NE kiosks.
      NE corner : fire-pit hangout with benches.
      West/East : end blocks with an iron arch exit each. Gritty props (wrecks, rubble,
                  sandbags, fires) live out on the streets, not in the plaza.
      Slot markers for future features: Workspace.LobbyScenery.Slots

    WHAT IT TOUCHES
      Creates : Workspace.LobbyScenery, plus a few Lighting objects tagged "LobbyScenery"
      Moves   : Lobby.Spawn (X/Z, height kept, turned to face the queue gate),
                Lobby.QueueArea (X/Z only; height and rotation kept),
                Lobby.KeyVendor, Lobby.DailyRewardBooth and Lobby.StatueVendor (inside their
                kiosks, long side along the counter, resting on the kiosk floor).
                All are created if missing.
      Changes : Spawn look (hides star decal), Lighting properties, Baseplate look.
      Never deletes anything it did not create.
]]

----------------------------------------------------------------------
-- CONFIG (edit and re-run)
----------------------------------------------------------------------
local CONFIG = {
    CENTER_X = 360,          -- lobby centre. West edge = 280, east edge = 440.
    CENTER_Z = 0,            -- centred on the field's long axis so the west street meets the fence
    FLOOR_Y = 0.5,           -- height of the walking surface
    SEED = 11,               -- change for a different rubble / window layout
    WEST_STREET_END_X = 207, -- west street stops here, just outside the field fence

    APPLY_LIGHTING = true,       -- foggy blue-gray dusk
    RETEXTURE_BASEPLATE = true,  -- hide the checker grid, dark concrete
    MOVE_PLACEHOLDERS = true,    -- Spawn / QueueArea / KeyVendor
    SKYLINE = true,              -- distant towers, gas holder and rail bridge
    ONLY_CLEAR = false,          -- true = just delete what was built, build nothing
    -- transparent game logo (an Image id, not the Decal id; 0 = text sign instead)
    LOGO_IMAGE_ID = 79049970256611,
}

local CX, CZ, FY = CONFIG.CENTER_X, CONFIG.CENTER_Z, CONFIG.FLOOR_Y

-- footprint constants
local HU, HV = 80, 72     -- half extents of the lobby (160 x 144)
local NS_FRONT = 54       -- |v| of the north/south building fronts
local EW_FRONT = 62       -- |u| of the end-block fronts
local DEPTH = 18          -- building depth
local ROAD_HALF = 12      -- half width of the main road / exit gaps
-- building heights: kept low so the plaza feels open, not walled in
local ROW_H_MIN, ROW_H_MAX, ROW_H_DROP = 22, 28, 6
local END_H_MIN, END_H_MAX, END_H_DROP = 18, 24, 5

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
    pink      = Color3.fromRGB(255, 120, 200),
    blue      = Color3.fromRGB(90, 210, 255),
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

-- One sign style for the whole lobby, matching the screen UI (UITheme):
-- a dark plate with an accent border, a condensed Oswald title and an
-- optional smaller subtitle line. LightInfluence 0 makes the text glow
-- instead of being shaded, so signs stay readable in the dusk fog.
local SIGN_FONT_TITLE    = Enum.Font.Oswald
local SIGN_FONT_SUBTITLE = Enum.Font.GothamMedium

local function signText(part, face, text, textColor, bgColor, canvasW, canvasH, subtitle)
    local g = Instance.new("SurfaceGui")
    g.Face = face
    g.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
    -- TextScaled stops growing at 100 px, so a large canvas leaves the text
    -- small. Normalize every sign to 150 px on its short side.
    local k = 150 / math.min(canvasW, canvasH)
    canvasW, canvasH = math.floor(canvasW * k), math.floor(canvasH * k)
    g.CanvasSize = Vector2.new(canvasW, canvasH)
    g.LightInfluence = 0
    g.Brightness = 1.4
    g.Parent = part

    local plate = Instance.new("Frame")
    plate.Name = "Plate"
    plate.Size = UDim2.new(1, 0, 1, 0)
    plate.BackgroundColor3 = bgColor
    plate.BorderSizePixel = 0
    plate.Parent = g
    -- accent border, thickness relative to the sign's short side
    local edge = Instance.new("UIStroke")
    edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    edge.Color = textColor:Lerp(bgColor, 0.35)
    edge.Thickness = math.max(4, math.floor(math.min(canvasW, canvasH) * 0.035))
    edge.Parent = plate
    local pad = Instance.new("UIPadding")
    local padX, padY = math.floor(canvasW * 0.05), math.floor(canvasH * 0.1)
    pad.PaddingLeft, pad.PaddingRight = UDim.new(0, padX), UDim.new(0, padX)
    pad.PaddingTop, pad.PaddingBottom = UDim.new(0, padY), UDim.new(0, padY)
    pad.Parent = plate

    local title = Instance.new("TextLabel")
    title.Name = "Title"
    title.BackgroundTransparency = 1
    title.Size = UDim2.new(1, 0, subtitle and 0.64 or 1, 0)
    title.TextColor3 = textColor
    title.TextScaled = true
    title.Font = SIGN_FONT_TITLE
    title.Text = text
    title.Parent = plate

    if subtitle then
        local sub = Instance.new("TextLabel")
        sub.Name = "Subtitle"
        sub.BackgroundTransparency = 1
        sub.Position = UDim2.new(0, 0, 0.7, 0)
        sub.Size = UDim2.new(1, 0, 0.3, 0)
        sub.TextColor3 = textColor:Lerp(Color3.new(1, 1, 1), 0.55)
        sub.TextScaled = true
        sub.Font = SIGN_FONT_SUBTITLE
        sub.Text = subtitle
        sub.Parent = plate
    end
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
    -- unparent instead of Destroy: Ctrl+Z cannot bring back a destroyed
    -- instance (that is what the "Parent property is locked" spam was)
    if old then
        old.Parent = nil
        removed = removed + 1
    end
    for _, inst in ipairs(Lighting:GetChildren()) do
        if inst:GetAttribute("LobbyScenery") then
            inst.Parent = nil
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
        local postV = ROAD_HALF - 0.4
        for _, sv in ipairs({ -1, 1 }) do
            box(arch, "Post", u, sv * postV, 0, 1.6, 16, 1.6, C.rustDark, Enum.Material.Metal)
            box(arch, "PostFoot", u, sv * postV, 0, 2.6, 1.2, 2.6, C.darkMetal, Enum.Material.Metal)
        end
        box(arch, "TopBeam", u, 0, 15.2, 2, 2, postV * 2 + 2.4, C.rustDark, Enum.Material.Metal)
        box(arch, "LowBeam", u, 0, 12.4, 1.2, 0.8, postV * 2 + 0.4, C.rustDark, Enum.Material.Metal)
        for k = -4, 4 do
            noCollide(box(arch, "Strut", u, k * 2.5, 13.2, 0.6, 2, 0.6, C.rustDark, Enum.Material.Metal))
        end
        -- west arch leads to the match field, east arch to the open city
        local title, subtitle = "OPEN CITY", "Explore at your own risk"
        if su < 0 then
            title, subtitle = "THE FIELD", "Watch live matches"
        end
        local sign = noCollide(box(arch, "ExitSign", u, 0, 9.9, 0.4, 2.4, 10, C.soot, Enum.Material.Metal))   -- top at 12.3, under the low beam
        signText(sign, Enum.NormalId.Left, title, C.warm, Color3.fromRGB(24, 24, 28), 1000, 240, subtitle)
        signText(sign, Enum.NormalId.Right, title, C.warm, Color3.fromRGB(24, 24, 28), 1000, 240, subtitle)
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
-- Spawn and queue sit together on the west side: a new player spawns facing
-- east and the PLAY gate is the first thing in front of them.
local SPAWN_U, SPAWN_V = -52, 0
local QUEUE_U, QUEUE_V = -32, 0

-- kiosk centres (u, v). North kiosks face south, south kiosks face north,
-- so every booth opens toward the main road.
local KIOSK_KEYS      = { -22, -32 }
local KIOSK_ROULETTE  = { 34, -32 }
local KIOSK_COSMETICS = { -22, 32 }
local KIOSK_DAILY     = { 34, 32 }
local KIOSK_W, KIOSK_D = 12, 10   -- booth footprint
local KIOSK_FLOOR = 0.8           -- height of the booth floor above the plaza
local KIOSK_MARK_Z = -9.5         -- "stand here" circle, in booth-local z (front is -z)

-- leaderboards: freestanding, between the north kiosks
local BOARD_V = -40
local BOARD_WINS_U, BOARD_MONEY_U = 0, 16

local HANGOUT_U, HANGOUT_V = 52, -40

local function slotMarker(slots, name, u, v)
    local p = invisibleBox(slots, name, u, v, 0, 6, 0.2, 6)
    p.CanCollide = false
    p.CanQuery = false
    return p
end

-- The queue gate is an arch players walk through west -> east, so its signs
-- face the spawn (west, the Left face) and the plaza (east, the Right face).
local function buildQueueGate(parent)
    local g = model(parent, "QueueGate")
    for _, dv in ipairs({ -7, 7 }) do
        box(g, "Post", QUEUE_U, QUEUE_V + dv, 0, 1.4, 16, 1.4, C.darkMetal, Enum.Material.Metal)
        box(g, "PostFoot", QUEUE_U, QUEUE_V + dv, 0, 2.4, 0.8, 2.4, C.rustDark, Enum.Material.Metal)
    end
    local bg = Color3.fromRGB(14, 20, 16)
    local header = box(g, "Header", QUEUE_U, QUEUE_V, 12.6, 0.8, 3.6, 15.4, C.soot, Enum.Material.Metal)
    signText(header, Enum.NormalId.Left, "PLAY", C.green, bg, 1540, 360)
    signText(header, Enum.NormalId.Right, "PLAY", C.green, bg, 1540, 360)
    local sub = box(g, "SubHeader", QUEUE_U, QUEUE_V, 10.9, 0.6, 1.5, 13, C.soot, Enum.Material.Metal)
    signText(sub, Enum.NormalId.Left, "STEP IN TO JOIN THE RACE", Color3.fromRGB(200, 255, 220), bg, 1300, 150)
    signText(sub, Enum.NormalId.Right, "STEP IN TO JOIN THE RACE", Color3.fromRGB(200, 255, 220), bg, 1300, 150)
    local strip = noCollide(box(g, "NeonStrip", QUEUE_U, QUEUE_V, 16.3, 1, 0.35, 15.6, C.green, Enum.Material.Neon))
    addLight(strip, 30, 1.4, C.green)

    -- glowing pad under the arch, where the QueueArea part sits
    local pad = noCollide(box(g, "QueuePad", QUEUE_U, QUEUE_V, 0.15, 8, 0.1, 12, Color3.fromRGB(20, 34, 26), Enum.Material.DiamondPlate))
    pad.CanQuery = false
    local function line(du, dv, sx, sz)
        local p = noCollide(box(g, "FloorLine", QUEUE_U + du, QUEUE_V + dv, 0.25, sx, 0.05, sz, C.green, Enum.Material.Neon))
        p.Transparency = 0.35
        return p
    end
    line(-4, 0, 0.3, 12)
    line(4, 0, 0.3, 12)
    line(0, -6, 8, 0.3)
    line(0, 6, 8, 0.3)
    -- short guide path from the spawn ring to the pad
    local pathU0, pathU1 = SPAWN_U + 6.5, QUEUE_U - 4
    for _, dv in ipairs({ -2.5, 2.5 }) do
        line((pathU0 + pathU1) / 2 - QUEUE_U, dv, pathU1 - pathU0, 0.3)
    end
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

-- Booth-local frame. Local -Z is the booth's front; it always faces the main
-- road (north booths turn around to face south).
local function kioskFrame(u, v)
    local yaw = (v < 0) and math.pi or 0
    return CFrame.new(CX + u, FY, CZ + v) * CFrame.Angles(0, yaw, 0)
end

-- box in booth-local coordinates: (x, z) on the floor plan, y0 = bottom height
local function kbox(parent, name, cf, x, y0, z, sx, sy, sz, color, mat)
    return boxCF(parent, name, cf * CFrame.new(x, y0 + sy / 2, z), Vector3.new(sx, sy, sz), color, mat)
end

-- A standalone kiosk: floor, walls, counter, roof, a big two-sided sign and a
-- glowing "stand here" circle in front. Unfinished features get a shutter;
-- shutterText is { title, subtitle } for its sign.
-- Returns the model and the booth frame (used to place the KeyVendor).
local function buildKiosk(parent, slots, name, pos, title, accent, live, shutterText, subtitle)
    local k = model(parent, name)
    local cf = kioskFrame(pos[1], pos[2])
    local W, D, F = KIOSK_W, KIOSK_D, KIOSK_FLOOR
    local dark = accent:Lerp(Color3.new(0, 0, 0), 0.65)
    local signBg = accent:Lerp(Color3.new(0, 0, 0), 0.88)

    kbox(k, "Floor", cf, 0, 0, 0, W, F, D, C.darkMetal, Enum.Material.DiamondPlate)
    noCollide(kbox(k, "FloorTrim", cf, 0, F, -D / 2 + 0.15, W, 0.15, 0.3, accent, Enum.Material.Neon))
    kbox(k, "BackWall", cf, 0, F, D / 2 - 0.3, W, 9, 0.6, C.soot, Enum.Material.Metal)
    for _, sx in ipairs({ -1, 1 }) do
        kbox(k, "SideWall", cf, sx * (W / 2 - 0.3), F, 0, 0.6, 9, D - 0.6, C.darkMetal, Enum.Material.Metal)
    end
    kbox(k, "Counter", cf, 0, F, -D / 2 + 1.4, W - 1.2, 2.8, 1.4, C.wood, Enum.Material.Wood)
    local trim = noCollide(kbox(k, "CounterTrim", cf, 0, F + 2.8, -D / 2 + 0.75, W - 1.2, 0.2, 0.3, accent, Enum.Material.Neon))
    addLight(trim, 18, 1.2, accent)
    kbox(k, "Roof", cf, 0, F + 9, -0.3, W + 1.4, 0.6, D + 1, dark, Enum.Material.Metal)
    noCollide(kbox(k, "RoofTrim", cf, 0, F + 8.8, -D / 2 - 0.8, W + 1.6, 0.35, 0.35, accent, Enum.Material.Neon))

    -- sign on the roof, readable from the front and the back
    local sign = kbox(k, "Sign", cf, 0, F + 9.6, -1, W, 3.6, 0.6, C.soot, Enum.Material.Metal)
    signText(sign, Enum.NormalId.Front, title, accent, signBg, 1200, 360, subtitle)
    signText(sign, Enum.NormalId.Back, title, accent, signBg, 1200, 360, subtitle)
    addLight(sign, 26, 1.4, accent)

    if not live then
        local sh = kbox(k, "Shutter", cf, 0, F + 2.8, -D / 2 + 1.4, W - 1.2, 6.2, 0.3, C.shutter, Enum.Material.CorrodedMetal)
        local shutterTitle, shutterSub = shutterText[1], shutterText[2]
        signText(sh, Enum.NormalId.Front, shutterTitle, Color3.fromRGB(220, 200, 150), Color3.fromRGB(70, 72, 78), 1080, 620, shutterSub)
        for r = 1, 4 do
            noCollide(kbox(k, "ShutterRib", cf, 0, F + 2.8 + r * 1.2, -D / 2 + 1.15, W - 1.2, 0.15, 0.12, C.darkMetal, Enum.Material.Metal))
        end
    end

    -- "stand here" circle in front of the counter
    local markCF = cf * CFrame.new(0, 0.05, KIOSK_MARK_Z)
    local ring = boxCF(k, "StandRing", markCF * CFrame.Angles(0, 0, math.pi / 2), Vector3.new(0.08, 7, 7), accent, Enum.Material.Neon)
    ring.Shape = Enum.PartType.Cylinder
    ring.Transparency = 0.5
    noCollide(ring)
    ring.CanQuery = false

    slotMarker(slots, "Slot_" .. name, markCF.Position.X - CX, markCF.Position.Z - CZ)
    return k, cf
end

-- Height above the floor of the tallest building wall under (u, v), or 0.
-- Runs before ROOT is in the workspace, so it reads part bounds instead of raycasting.
local function roofTopAt(u, v)
    local x, z = CX + u, CZ + v
    local top = 0
    for _, p in ipairs(ROOT.Buildings:GetDescendants()) do
        if p:IsA("BasePart") and p.Name == "Wall" then
            local half = p.Size / 2
            if math.abs(x - p.Position.X) <= half.X and math.abs(z - p.Position.Z) <= half.Z then
                top = math.max(top, p.Position.Y + half.Y - FY)
            end
        end
    end
    return top
end

-- The game logo on a big rooftop billboard: two steel tube legs standing on
-- the north building behind the hangout, with a catwalk and three lamps.
-- Faces south (the Back face) towards the plaza. About 20 parts.
local function buildRooftopBillboard(parent, cu)
    local m = model(parent, "RooftopBillboard")
    local W, H = 30, 15                 -- sign face size
    local v = -NS_FRONT - 5             -- a few studs back from the roof edge; +v (south) faces the plaza
    local legU = { cu - 10, cu + 10 }
    local roofs = { roofTopAt(legU[1], v - 1.2), roofTopAt(legU[2], v - 1.2) }
    local bottom = math.max(roofs[1], roofs[2]) + 6
    local steel = Color3.fromRGB(70, 74, 82)

    for i, lu in ipairs(legU) do
        local legH = bottom + H - roofs[i]
        cyl(m, "Leg", lu, v - 1.2, roofs[i], 1.6, legH, steel, Enum.Material.Metal)
        cyl(m, "LegFoot", lu, v - 1.2, roofs[i], 3, 0.6, C.darkMetal, Enum.Material.Metal)
        -- diagonal brace from the roof behind (north) up to the leg
        local braceLen = math.sqrt(6 ^ 2 + (bottom - roofs[i]) ^ 2)
        local mid = Vector3.new(CX + lu, FY + (roofs[i] + bottom) / 2, CZ + v - 4.2)
        local tilt = math.atan2(6, bottom - roofs[i])
        boxCF(m, "Brace", CFrame.new(mid) * CFrame.Angles(tilt, 0, 0),
            Vector3.new(0.6, braceLen, 0.6), steel, Enum.Material.Metal)
    end

    -- cross beams behind the face
    for _, dy in ipairs({ 2, H - 2 }) do
        box(m, "CrossBeam", cu, v - 0.8, bottom + dy - 0.4, W - 2, 0.8, 0.8, steel, Enum.Material.Metal)
    end

    -- the sign face
    local face = box(m, "Billboard", cu, v, bottom, W, H, 0.8, Color3.fromRGB(20, 20, 24), Enum.Material.Metal)
    local g = Instance.new("SurfaceGui")
    g.Face = Enum.NormalId.Back
    g.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
    g.CanvasSize = Vector2.new(1000, 500)
    g.LightInfluence = 0
    g.Parent = face
    local plate = Instance.new("Frame")
    plate.Name = "Plate"
    plate.Size = UDim2.new(1, 0, 1, 0)
    plate.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
    plate.BorderSizePixel = 0
    plate.Parent = g
    local edge = Instance.new("UIStroke")
    edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    edge.Color = Color3.fromRGB(214, 112, 52)
    edge.Thickness = 10
    edge.Parent = plate
    if CONFIG.LOGO_IMAGE_ID ~= 0 then
        local logo = Instance.new("ImageLabel")
        logo.Name = "Logo"
        logo.BackgroundTransparency = 1
        logo.AnchorPoint = Vector2.new(0.5, 0.5)
        logo.Position = UDim2.new(0.5, 0, 0.5, 0)
        logo.Size = UDim2.new(0.98, 0, 0.98, 0)
        logo.ScaleType = Enum.ScaleType.Fit
        logo.Image = "rbxassetid://" .. CONFIG.LOGO_IMAGE_ID
        logo.Parent = plate
    else
        signText(face, Enum.NormalId.Back, "FACTORY RUSH", Color3.fromRGB(214, 112, 52), Color3.fromRGB(14, 14, 18), 1000, 500)
    end

    -- catwalk with a rail under the face, and lamps on arms above it
    box(m, "Catwalk", cu, v + 1.6, bottom - 0.4, W + 2, 0.3, 2.4, C.darkMetal, Enum.Material.DiamondPlate)
    box(m, "CatwalkRail", cu, v + 2.7, bottom - 0.1, W + 2, 0.2, 0.2, steel, Enum.Material.Metal)
    for k = -1, 1 do
        local lu = cu + k * 10
        box(m, "LampArm", lu, v + 1.6, bottom + H, 0.4, 0.4, 3.2, steel, Enum.Material.Metal)
        local head = noCollide(box(m, "LampHead", lu, v + 2.8, bottom + H - 0.6, 1.4, 0.6, 1, C.lamp, Enum.Material.Neon))
        addLight(head, 14, 1.2, C.lamp)
    end
    return face
end

local function buildHangout(parent)
    local h = model(parent, "Hangout")
    local cu, cv = HANGOUT_U, HANGOUT_V
    cyl(h, "FirePit", cu, cv, 0, 4, 2.6, C.rust, Enum.Material.CorrodedMetal)
    fireOn(h, "PitFire", cu, cv, 2.6, 6)
    bench(h, cu, cv - 7, 0)
    bench(h, cu, cv + 7, math.pi)
    bench(h, cu - 8, cv, math.pi / 2)
    bench(h, cu + 8, cv, -math.pi / 2)
    buildRooftopBillboard(h, cu)
    return h
end

-- Freestanding leaderboard on two posts, at eye level, facing south (Back face).
local function buildBoard(parent, name, u, title)
    local v = BOARD_V
    local y0 = 4
    local m = model(parent, name .. "Stand")
    for _, du in ipairs({ -5.4, 5.4 }) do
        box(m, "Post", u + du, v - 0.7, 0, 0.8, 12, 0.8, C.darkMetal, Enum.Material.Metal)
    end
    local board = box(parent, name, u, v, y0, 12, 7, 0.6, Color3.fromRGB(16, 20, 26), Enum.Material.Metal)
    signText(board, Enum.NormalId.Back, title, C.blue, Color3.fromRGB(12, 16, 22), 1200, 700, "Updated every few minutes")   -- LeaderboardService draws the rows in play
    addLight(board, 20, 1.0, C.blue)
    local function edge(du, dy, sx, sy)
        noCollide(box(m, "Frame", u + du, v + 0.1, y0 + dy, sx, sy, 0.8, C.blue, Enum.Material.Neon))
    end
    edge(0, 7, 12.8, 0.4)
    edge(0, -0.4, 12.8, 0.4)
    edge(-6.2, 0, 0.4, 7)
    edge(6.2, 0, 0.4, 7)
    return board
end

----------------------------------------------------------------------
-- SKYLINE (far silhouettes so the lobby is not a lone box in the fog)
----------------------------------------------------------------------
-- True if a tower footprint (world center x, z and its size) touches the walkable
-- world inside the edge (WorldConfig.BOUNDARY, built by tools/generators/BuildBounds.lua).
-- Towers there would stand in the play area, so the skyline skips them.
-- (a Clone, because Studio caches required modules and would return an old copy)
local WorldConfig = require(game:GetService("ReplicatedStorage").Shared.Config.WorldConfig:Clone())
local function insideWorldEdge(x, z, w, d)
    local B = WorldConfig.BOUNDARY
    local margin = 4
    return x - w / 2 < B.EAST_X + margin
        and x + w / 2 > B.WEST_X - margin
        and math.abs(z) - d / 2 < -B.NORTH_Z + margin
end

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
            local chimney = rng:NextNumber() < 0.35
            local chimneyH = chimney and (30 + rng:NextNumber() * 30) or 0
            -- All random numbers are drawn above even for skipped towers, so the
            -- seeded sequence (and everything built after this) stays the same.
            if not insideWorldEdge(CX + u, CZ + v, w, d) then
                noCollide(box(f, "Tower", u, v, -0.5, w, h, d, C.far, Enum.Material.Concrete))
                n = n + 1
                if chimney then
                    noCollide(box(f, "TowerChimney", u + w * 0.3, v, h - 0.5, 4, chimneyH, 4, Color3.fromRGB(44, 38, 40), Enum.Material.Brick))
                end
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

-- Spawn: move it and turn it to face east, toward the queue gate. Players are
-- placed using the spawn's CFrame, so they face the way the spawn faces.
local function placeSpawn()
    local lobby = workspace:FindFirstChild("Lobby")
    local sp = lobby and lobby:FindFirstChild("Spawn")
    if not (sp and sp:IsA("BasePart")) then
        note("Spawn: NOT FOUND in Workspace.Lobby - left alone")
        return nil
    end
    local pos = Vector3.new(CX + SPAWN_U, sp.Position.Y, CZ + SPAWN_V)
    sp.CFrame = CFrame.lookAt(pos, pos + Vector3.new(1, 0, 0))
    note("Spawn: moved to x=" .. pos.X .. ", z=" .. pos.Z .. ", turned to face the queue gate (east)")
    return sp
end

-- Places a gameplay part (one the server code finds by name in
-- workspace.Lobby) inside a live kiosk: behind the counter, long side along
-- the counter, resting on the kiosk floor. Created if missing.
local function placeBoothPart(partName, kioskCF, kioskLabel, defaultSize, color)
    local lobby = workspace:FindFirstChild("Lobby")
    local p = lobby and lobby:FindFirstChild(partName, true)
    local created = false
    if not p then
        p = Instance.new("Part")
        p.Name = partName
        p.Anchored = true
        p.Size = defaultSize
        p.Color = color
        p.Material = Enum.Material.Metal
        p.Parent = lobby or ROOT
        created = true
    end
    if not p:IsA("BasePart") then
        note(partName .. ": is not a Part - left alone")
        return p
    end
    local turn = (p.Size.Z > p.Size.X) and CFrame.Angles(0, math.pi / 2, 0) or CFrame.new()
    local depth = math.min(p.Size.X, p.Size.Z)
    local backInner = KIOSK_D / 2 - 0.6
    p.CFrame = kioskCF * CFrame.new(0, KIOSK_FLOOR + p.Size.Y / 2, backInner - depth / 2 - 0.2) * turn
    note(partName .. ": " .. (created and "created and " or "") .. "placed inside the " .. kioskLabel .. " kiosk at x="
        .. string.format("%.1f", p.Position.X) .. ", z=" .. string.format("%.1f", p.Position.Z))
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
    local northRow = { { -80, -50 }, { -46, -14 }, { -10, 22 }, { 26, 80 } }
    local southRow = { { -80, -46 }, { -42, -14 }, { -10, 14 }, { 18, 46 }, { 50, 80 } }
    for i, r in ipairs(northRow) do
        building(bld, "NorthBuilding" .. i, "x", -1, r[1], r[2], NS_FRONT, rng:NextInteger(ROW_H_MIN, ROW_H_MAX), ROW_H_DROP)
    end
    for i, r in ipairs(southRow) do
        building(bld, "SouthBuilding" .. i, "x", 1, r[1], r[2], NS_FRONT, rng:NextInteger(ROW_H_MIN, ROW_H_MAX), ROW_H_DROP)
    end

    -- end blocks: u = -/+ (EW_FRONT..HU); v ranges either side of the exit gap
    local ends = {
        { -1, -NS_FRONT, -ROAD_HALF }, { -1, ROAD_HALF, NS_FRONT },
        { 1, -NS_FRONT, -ROAD_HALF }, { 1, ROAD_HALF, NS_FRONT },
    }
    for i, e in ipairs(ends) do
        building(bld, "EndBlock" .. i, "z", e[1], e[2], e[3], EW_FRONT, rng:NextInteger(END_H_MIN, END_H_MAX), END_H_DROP)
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
    -- chimneys rise out of the corner buildings
    local chU, chV = HU - 8, NS_FRONT + DEPTH / 2
    chimney(props, -chU, -chV)
    chimney(props, chU, -chV)
    chimney(props, -chU, chV)
    chimney(props, chU, chV)

    buildArches(ROOT)
    buildTesla(ROOT)
    buildQueueGate(ROOT)
    buildSpawnRing(ROOT)

    -- kiosks around the coil, one accent colour each
    local _, keysCF = buildKiosk(ROOT, slots, "Keys", KIOSK_KEYS, "DISASTER KEYS", C.purple, true, nil,
        "Unleash chaos on every plot")
    buildKiosk(ROOT, slots, "Roulette", KIOSK_ROULETTE, "LUCKY ROULETTE", C.gold, false,
        { "OPENING SOON", "Check back after a few matches" })
    -- the cosmetics kiosk sells statues for now; its slot keeps the Cosmetics name
    local _, statueCF = buildKiosk(ROOT, slots, "Cosmetics", KIOSK_COSMETICS, "STATUES", C.pink, true, nil,
        "Stand tall on your plot")
    local _, dailyCF = buildKiosk(ROOT, slots, "Daily", KIOSK_DAILY, "DAILY REWARDS", C.warm, true, nil,
        "Free Scrap every day")
    buildHangout(ROOT)

    buildBoard(boards, "LeaderboardWins", BOARD_WINS_U, "TOP WINS")
    buildBoard(boards, "LeaderboardMoney", BOARD_MONEY_U, "TOP EARNERS")

    -- lamps: along the plaza road, at the exits, and down both streets
    local lamps = {
        { -14, -16 }, { -14, 16 }, { 20, -16 }, { 20, 16 }, { 50, -16 }, { 50, 16 },
        { -58, -15 }, { -58, 15 }, { 58, -15 }, { 58, 15 },
        { -100, -11.5 }, { -124, 11.5 }, { -146, -14 }, { -146, 14 },
        { 100, 11.5 }, { 124, -11.5 },
    }
    for _, l in ipairs(lamps) do
        lamp(props, l[1], l[2])
    end

    -- a few small touches in the plaza corners, away from the walking paths
    crates(props, -56, 46, 0.3)
    barrel(props, -50, 47, false)
    crates(props, 56, 46, -0.4)
    barrel(props, 50, 47, false)

    -- the gritty stuff lives out on the streets for people who explore
    sandbags(props, -88, -11, 0.1)
    sandbags(props, -88, 11, -0.1)
    sandbags(props, 88, -11, -0.1)
    sandbags(props, 88, 11, 0.1)
    wreck(props, -106, -4, 0.35)
    wreck(props, 108, 4, -0.25)
    barrel(props, -118, 11.5, true)
    barrel(props, 116, -11.5, true)
    crates(props, -138, -12, 0.3)
    crates(props, 132, 12, -0.4)
    rubble(props, -130, 12, 4, 8, 3)
    rubble(props, 126, -12, 4, 8, 3)

    if CONFIG.SKYLINE then buildSkyline(ROOT) end

    ROOT.Parent = workspace

    if CONFIG.APPLY_LIGHTING then applyLighting() end
    if CONFIG.RETEXTURE_BASEPLATE then retextureBaseplate() end

    if CONFIG.MOVE_PLACEHOLDERS then
        restyleSpawn(placeSpawn())
        movePlaceholder("QueueArea", QUEUE_U, QUEUE_V, nil)
        placeBoothPart("KeyVendor", keysCF, "KEYS", Vector3.new(9, 5, 4), Color3.fromRGB(40, 36, 50))
        placeBoothPart("DailyRewardBooth", dailyCF, "DAILY REWARDS", Vector3.new(6, 3.5, 3), Color3.fromRGB(150, 96, 40))
        placeBoothPart("StatueVendor", statueCF, "STATUES", Vector3.new(6, 3.5, 3), Color3.fromRGB(120, 50, 90))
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

-- Rojo syncs this file to ServerStorage.Generators as a ModuleScript, so it can be
-- run from the command bar with: require(game.ServerStorage.Generators.BuildLobby_v2:Clone())
return true

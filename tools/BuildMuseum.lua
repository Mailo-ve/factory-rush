-- BuildMuseum.lua
-- Run once from the Studio command bar (or the MCP). Builds the Machine Museum
-- hall into workspace.MuseumScenery. Safe to re-run: it removes and rebuilds
-- MuseumScenery each time. Touches nothing outside that folder.
--
-- The hall is geometry plus empty markers. MuseumService fills them at server
-- start: machine models on the plinths and all placard text, both from config.
-- So in Edit mode the plinths look empty; press Play to see the exhibits.
--
-- Markers MuseumService reads (keep these names and attributes):
--   Exhibits/<Model> with attributes MachineType, Stage ("Stock"/"A"/"B"), Yaw,
--     holding parts Plinth, Trim and Placard
--   Exhibits/RowSign (attribute MachineType), Exhibits/IntroSign
--
-- Placement: the empty lot between the field fence (x 203.5) and the lobby
-- (west edge x 276), north of the west street (z -13..13 with sidewalks).
-- The door faces the street. Local frame: +Z points out of the door.

local ChangeHistoryService = game:GetService("ChangeHistoryService")

local CONFIG = {
    CENTER   = Vector3.new(242, 0.5, -48),  -- floor top center; y matches the street top
    YAW      = 0,                           -- degrees; 0 = door faces +Z (the street)
    WIDTH    = 48,                          -- inside, along local X
    DEPTH    = 56,                          -- inside, along local Z
    HEIGHT   = 20,
    DOOR_W   = 14,
    DOOR_H   = 13,
    -- one row per machine, cheapest nearest the door; stages left to right
    ROWS     = {
        { machine = "Harvester",  z = 10 },
        { machine = "Assembler",  z = -6 },
        { machine = "Fabricator", z = -22 },
    },
    STAGES   = { { stage = "Stock", x = -15 }, { stage = "A", x = 0 }, { stage = "B", x = 15 } },
    SEED     = 5,
}

local C = {
    floor    = Color3.fromRGB(78, 78, 82),
    walk     = Color3.fromRGB(104, 106, 110),
    brick    = { Color3.fromRGB(104, 82, 72), Color3.fromRGB(88, 72, 66), Color3.fromRGB(112, 90, 78) },
    soot     = Color3.fromRGB(34, 34, 38),
    girder   = Color3.fromRGB(58, 50, 46),
    roof     = Color3.fromRGB(92, 78, 66),
    concrete = Color3.fromRGB(122, 120, 116),
    window   = Color3.fromRGB(22, 25, 30),
    lamp     = Color3.fromRGB(255, 176, 96),
    plate    = Color3.fromRGB(24, 24, 28),
    title    = Color3.fromRGB(255, 190, 110),
    crate    = Color3.fromRGB(110, 84, 56),
}

local W, D, H = CONFIG.WIDTH, CONFIG.DEPTH, CONFIG.HEIGHT
local HW, HD = W / 2, D / 2
local T = 2    -- wall thickness

local HALL = CFrame.new(CONFIG.CENTER) * CFrame.Angles(0, math.rad(CONFIG.YAW), 0)
local rng = Random.new(CONFIG.SEED)
local partCount, lightCount = 0, 0

-- ─────────────────────────────────────────
-- HELPERS (positions are in the hall's local frame, y = 0 is the floor top)
-- ─────────────────────────────────────────

local function folder(parent, name)
    local f = Instance.new("Folder")
    f.Name = name
    f.Parent = parent
    return f
end

local function partAt(parent, name, size, localCF, material, color, props)
    local p = Instance.new("Part")
    p.Name = name
    p.Anchored = true
    p.Size = size
    p.CFrame = HALL * localCF
    p.Material = material
    p.Color = color
    p.TopSurface = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    if props then
        for k, v in pairs(props) do p[k] = v end
    end
    p.Parent = parent
    partCount += 1
    return p
end

-- Box by its bottom-center point, so heights read naturally
local function box(parent, name, x, y0, z, sx, sy, sz, material, color, props)
    return partAt(parent, name, Vector3.new(sx, sy, sz), CFrame.new(x, y0 + sy / 2, z), material, color, props)
end

local NO_COLLIDE = { CanCollide = false, CanQuery = false, CanTouch = false }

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

-- Static sign text for the hall's own name (game text lives in MuseumService)
local function staticSign(part, title, subtitle)
    local g = Instance.new("SurfaceGui")
    g.Face = Enum.NormalId.Back
    g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    g.PixelsPerStud = 40
    g.LightInfluence = 0
    g.Brightness = 1.4
    g.Parent = part
    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromScale(1, 1)
    frame.BackgroundColor3 = C.plate
    frame.BorderSizePixel = 0
    frame.Parent = g
    local stroke = Instance.new("UIStroke")
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Color = C.title
    stroke.Thickness = 6
    stroke.Parent = frame
    for i, info in ipairs({ { title, Enum.Font.Oswald, C.title, 0.04, 0.6 },
                            { subtitle, Enum.Font.GothamMedium, Color3.fromRGB(200, 195, 180), 0.66, 0.28 } }) do
        local l = Instance.new("TextLabel")
        l.Name = i == 1 and "Title" or "Subtitle"
        l.BackgroundTransparency = 1
        l.Position = UDim2.fromScale(0.04, info[4])
        l.Size = UDim2.fromScale(0.92, info[5])
        l.Text = info[1]
        l.Font = info[2]
        l.TextColor3 = info[3]
        l.TextScaled = true
        l.Parent = frame
    end
end

-- ─────────────────────────────────────────
-- SHELL: floor, walls, windows, roof
-- ─────────────────────────────────────────

local function buildShell(root)
    local f = folder(root, "Shell")

    -- floor slab (top at y 0) and diamond-plate walkways in front of each row
    box(f, "Floor", 0, -1, 0, W + 2 * T, 1, D + 2 * T, Enum.Material.Concrete, C.floor)
    for _, row in ipairs(CONFIG.ROWS) do
        box(f, "Walkway", 0, 0, row.z + 9.5, W - 4, 0.05, 5, Enum.Material.DiamondPlate, C.walk, NO_COLLIDE)
    end
    box(f, "Walkway", 0, 0, HD - 3, CONFIG.DOOR_W, 0.05, 6, Enum.Material.DiamondPlate, C.walk, NO_COLLIDE)

    -- back wall
    box(f, "WallBack", 0, 0, -HD - T / 2, W + 2 * T, H, T, Enum.Material.Brick, pickBrick())

    -- west wall, whole
    box(f, "WallWest", -HW - T / 2, 0, 0, T, H, D, Enum.Material.Brick, pickBrick())

    -- east wall, broken: steps down toward the street like a shelled corner
    local seg = D / 3
    for i, h in ipairs({ H, H - 4, H - 9 }) do
        box(f, "WallEast", HW + T / 2, 0, -HD + seg * (i - 0.5), T, h, seg, Enum.Material.Brick, pickBrick())
    end

    -- front wall, split around the door, with a lintel above it
    local sideLen = HW + T - CONFIG.DOOR_W / 2
    for _, s in ipairs({ -1, 1 }) do
        box(f, "WallFront", s * (CONFIG.DOOR_W / 2 + sideLen / 2), 0, HD + T / 2, sideLen, H, T,
            Enum.Material.Brick, pickBrick())
    end
    box(f, "Lintel", 0, CONFIG.DOOR_H, HD + T / 2, CONFIG.DOOR_W, H - CONFIG.DOOR_H, T,
        Enum.Material.Brick, pickBrick())
    box(f, "DoorFrame", 0, CONFIG.DOOR_H - 1, HD + T + 0.1, CONFIG.DOOR_W + 1, 1, 0.4,
        Enum.Material.Metal, C.girder)

    -- dark windows along the side walls (slightly proud of the wall so they show)
    for _, z in ipairs({ -16, 0, 16 }) do
        box(f, "Window", -HW - T / 2, 8, z, T + 0.2, 6, 6, Enum.Material.SmoothPlastic, C.window)
    end
    box(f, "Window", HW + T / 2, 8, -16, T + 0.2, 6, 6, Enum.Material.SmoothPlastic, C.window)

    -- roof: girders across, two beams along, and rusted panels with gaps
    for z = -HD, HD, 14 do
        box(f, "Girder", 0, H, z, W + 2 * T, 1.2, 1, Enum.Material.Metal, C.girder)
    end
    for _, x in ipairs({ -12, 12 }) do
        box(f, "Beam", x, H, 0, 1, 1.2, D + 2 * T, Enum.Material.Metal, C.girder)
    end
    box(f, "RoofPanel", 0, H + 1.2, -HD + 13, W + 2 * T, 0.4, 26, Enum.Material.CorrodedMetal, C.roof)
    box(f, "RoofPanel", -8, H + 1.2, HD - 9, W + 2 * T - 16, 0.4, 18, Enum.Material.CorrodedMetal, C.roof)
end

-- ─────────────────────────────────────────
-- LIGHTS: one hanging lamp per row, two by the door
-- ─────────────────────────────────────────

local function buildLights(root)
    local f = folder(root, "Lights")
    for _, row in ipairs(CONFIG.ROWS) do
        local z = row.z - 1
        for _, x in ipairs({ -15, 15 }) do
            box(f, "LampRod", x, 16.5, z, 0.2, H - 16.5, 0.2, Enum.Material.Metal, C.girder, NO_COLLIDE)
            box(f, "LampShade", x, 15.8, z, 2.4, 0.7, 2.4, Enum.Material.Metal, C.soot, NO_COLLIDE)
            local bulb = box(f, "LampBulb", x, 15.3, z, 1, 0.5, 1, Enum.Material.Neon, C.lamp, NO_COLLIDE)
            light(bulb, 24, 1.4)
        end
    end
    for _, s in ipairs({ -1, 1 }) do
        local sconce = box(f, "DoorLamp", s * (CONFIG.DOOR_W / 2 + 2), 10, HD + T + 0.5, 1, 1.4, 1,
            Enum.Material.Neon, C.lamp, NO_COLLIDE)
        light(sconce, 18, 1.2)
    end
end

-- ─────────────────────────────────────────
-- EXHIBITS: plinths, trims, placards, row signs (filled by MuseumService)
-- ─────────────────────────────────────────

local function buildExhibit(parent, machine, stage, x, z)
    local m = Instance.new("Model")
    m.Name = machine .. "_" .. stage
    m:SetAttribute("MachineType", machine)
    m:SetAttribute("Stage", stage)
    m:SetAttribute("Yaw", 0)   -- turn the machine on its plinth if its front faces away
    m.Parent = parent

    box(m, "Plinth", x, 0, z, 9, 1.6, 9, Enum.Material.Concrete, C.concrete)
    box(m, "Trim", x, 1.1, z, 9.3, 0.3, 9.3, Enum.Material.CorrodedMetal, C.roof, NO_COLLIDE)

    -- placard on a short post at the front of the plinth, tilted back to read
    -- from standing height; its +Z face (Back) faces the visitor
    box(m, "PlacardPost", x, 0, z + 6.2, 0.4, 1.4, 0.4, Enum.Material.Metal, C.girder)
    partAt(m, "Placard", Vector3.new(7, 3, 0.25),
        CFrame.new(x, 2.5, z + 6.4) * CFrame.Angles(math.rad(-22), 0, 0),
        Enum.Material.Metal, C.soot)
end

local function buildExhibits(root)
    local f = folder(root, "Exhibits")
    for _, row in ipairs(CONFIG.ROWS) do
        for _, s in ipairs(CONFIG.STAGES) do
            buildExhibit(f, row.machine, s.stage, s.x, row.z)
        end

        -- row sign hanging from the girders, above and in front of the row
        local sign = partAt(f, "RowSign", Vector3.new(22, 2.6, 0.3),
            CFrame.new(0, 12.5, row.z + 4), Enum.Material.Metal, C.soot, NO_COLLIDE)
        sign:SetAttribute("MachineType", row.machine)
        for _, x in ipairs({ -9, 9 }) do
            box(f, "SignChain", x, 13.8, row.z + 4, 0.15, H - 13.8, 0.15, Enum.Material.Metal, C.girder, NO_COLLIDE)
        end
    end

    -- intro board just inside the door, on the left as you walk in
    partAt(f, "IntroSign", Vector3.new(11, 4, 0.3), CFrame.new(-15, 4.5, HD - 4),
        Enum.Material.Metal, C.soot)
    for _, x in ipairs({ -19.5, -10.5 }) do
        box(f, "IntroPost", x, 0, HD - 4.3, 0.4, 2.5, 0.4, Enum.Material.Metal, C.girder)
    end
end

-- ─────────────────────────────────────────
-- OUTSIDE: title sign, path to the sidewalk, rubble at the broken corner
-- ─────────────────────────────────────────

local function buildOutside(root)
    local f = folder(root, "Outside")

    local sign = box(f, "TitleSign", 0, CONFIG.DOOR_H + 1, HD + T + 0.25, 22, 4.5, 0.4,
        Enum.Material.Metal, C.soot)
    staticSign(sign, "MACHINE MUSEUM", "EVERY MACHINE. EVERY UPGRADE.")

    -- forecourt from the door to the street's north sidewalk
    box(f, "Forecourt", 0, -1, HD + T + 2.5, CONFIG.DOOR_W + 6, 1, 5, Enum.Material.Concrete, C.walk)

    -- rubble where the east wall broke
    for i = 1, 7 do
        local s = 1 + rng:NextNumber() * 2
        local p = box(f, "Rubble", HW + T + 2 + rng:NextNumber() * 4, -0.5, HD - 6 - rng:NextNumber() * 14,
            s, s * 0.6, s, Enum.Material.Brick, pickBrick())
        p.CFrame = p.CFrame * CFrame.Angles(0, rng:NextNumber() * math.pi, rng:NextNumber() * 0.4)
    end
    -- crates outside, left of the forecourt (ground is 0.5 below the hall floor)
    for i, x in ipairs({ -16, -19.5 }) do
        box(f, "Crate", x, -0.5, HD + T + 1.6 + i * 0.3, 3, 3, 3, Enum.Material.WoodPlanks, C.crate)
    end
end

-- ─────────────────────────────────────────
-- RUN
-- ─────────────────────────────────────────

-- Report anything already standing in the footprint (does not delete it)
local function reportOverlaps()
    local params = OverlapParams.new()
    local exclude = { workspace.Terrain }
    for _, name in ipairs({ "Baseplate", "MuseumScenery" }) do
        local inst = workspace:FindFirstChild(name)
        if inst then table.insert(exclude, inst) end
    end
    params.FilterDescendantsInstances = exclude
    params.FilterType = Enum.RaycastFilterType.Exclude
    local size = Vector3.new(W + 2 * T + 4, H, D + 2 * T + 4)
    local hits = workspace:GetPartBoundsInBox(HALL * CFrame.new(0, H / 2 + 0.6, 0), size, params)
    for i, p in ipairs(hits) do
        if i > 15 then
            warn("BuildMuseum: ...and " .. (#hits - 15) .. " more")
            break
        end
        warn("BuildMuseum: footprint overlaps " .. p:GetFullName())
    end
end

local recording = ChangeHistoryService:TryBeginRecording("BuildMuseum")

-- Unparent instead of Destroy so Ctrl+Z can bring the old build back
local old = workspace:FindFirstChild("MuseumScenery")
if old then old.Parent = nil end

reportOverlaps()

local root = Instance.new("Folder")
root.Name = "MuseumScenery"

buildShell(root)
buildLights(root)
buildExhibits(root)
buildOutside(root)

root.Parent = workspace

if recording then
    ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

print(string.format("BuildMuseum: built %d parts and %d lights in workspace.MuseumScenery",
    partCount, lightCount))

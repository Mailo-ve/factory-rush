-- BuildMuseum.lua
-- Run from the Studio command bar: require(game.ServerStorage.Generators.BuildMuseum:Clone())
-- Builds the Machine Museum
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
-- Placement: the north side of the ring road, close to the east corridor, door
-- facing down the east corridor toward the field, with room to walk behind it.
-- A short cobbled apron joins
-- the door to the ring road; the street signpost stays where it was placed by hand.
-- Local frame: +Z points out of the door; y = 0 is the hall floor top.

local ChangeHistoryService = game:GetService("ChangeHistoryService")

local CONFIG = {
    CENTER   = Vector3.new(244, 0.5, -203), -- floor top center (placed by hand at the top of the east
                                            -- corridor); front wall outer face at z -161
    YAW      = 0,                           -- degrees; 0 = door faces +Z (the street)
    STREET_Z = -152,                        -- world z where the apron ends (on the ring road)
    WIDTH    = 56,                          -- inside, along local X
    DEPTH    = 80,                          -- inside, along local Z
    HEIGHT   = 24,
    DOOR_W   = 16,
    DOOR_H   = 15,
    -- one row per machine, cheapest nearest the door; stages left to right
    ROWS     = {
        { machine = "Harvester",  z = 16 },
        { machine = "Assembler",  z = -6 },
        { machine = "Fabricator", z = -28 },
    },
    STAGES   = { { stage = "Stock", x = -18 }, { stage = "A", x = 0 }, { stage = "B", x = 18 } },
    SEED     = 5,
    LOGO_IMAGE_ID = 79049970256611,          -- the game logo (same as the lobby billboard)
    -- street signpost, placed by hand in Studio (world x, z)
    SIGNPOST = Vector2.new(232.75, -16.75),
}

local C = {
    floor    = Color3.fromRGB(78, 78, 82),
    walk     = Color3.fromRGB(104, 106, 110),
    cobble   = Color3.fromRGB(86, 84, 82),
    brick    = { Color3.fromRGB(104, 82, 72), Color3.fromRGB(88, 72, 66), Color3.fromRGB(112, 90, 78) },
    brickDark= Color3.fromRGB(72, 58, 54),
    trimStone= Color3.fromRGB(132, 126, 116),
    soot     = Color3.fromRGB(34, 34, 38),
    girder   = Color3.fromRGB(58, 50, 46),
    rust     = Color3.fromRGB(116, 72, 52),
    roof     = Color3.fromRGB(92, 78, 66),
    concrete = Color3.fromRGB(122, 120, 116),
    window   = Color3.fromRGB(22, 25, 30),
    windowLit= Color3.fromRGB(200, 130, 60),
    lamp     = Color3.fromRGB(255, 176, 96),
    plate    = Color3.fromRGB(24, 24, 28),
    title    = Color3.fromRGB(255, 190, 110),
    crate    = Color3.fromRGB(110, 84, 56),
    sand     = Color3.fromRGB(146, 130, 96),
    bannerA  = Color3.fromRGB(190, 110, 30),
    bannerB  = Color3.fromRGB(40, 110, 180),
    fire     = Color3.fromRGB(255, 140, 40),
    fire2    = Color3.fromRGB(255, 70, 20),
}

local W, D, H = CONFIG.WIDTH, CONFIG.DEPTH, CONFIG.HEIGHT
local HW, HD = W / 2, D / 2
local T = 2                     -- wall thickness
local FRONT = HD + T            -- local z of the front wall's outer face
local GROUND = -0.5             -- the baseplate top, in local y

local HALL = CFrame.new(CONFIG.CENTER) * CFrame.Angles(0, math.rad(CONFIG.YAW), 0)
local rng = Random.new(CONFIG.SEED)
local partCount, lightCount = 0, 0

-- ─────────────────────────────────────────
-- HELPERS (positions are in the hall's local frame)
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

-- Upright cylinder by its bottom-center point (cylinders lie along X, so roll them up)
local function cyl(parent, name, x, y0, z, diameter, height, material, color, props)
    local p = partAt(parent, name, Vector3.new(height, diameter, diameter),
        CFrame.new(x, y0 + height / 2, z) * CFrame.Angles(0, 0, math.rad(90)), material, color, props)
    p.Shape = Enum.PartType.Cylinder
    return p
end

local NO_COLLIDE = { CanCollide = false, CanQuery = false, CanTouch = false }

local function light(parent, range, brightness, color)
    local l = Instance.new("PointLight")
    l.Range = range
    l.Brightness = brightness
    l.Color = color or C.lamp
    l.Shadows = false
    l.Parent = parent
    lightCount += 1
end

local function pickBrick()
    return C.brick[rng:NextInteger(1, #C.brick)]
end

-- Static sign text for the hall's own name (game text lives in MuseumService)
local function staticSign(part, face, title, subtitle, pixelsPerStud)
    local g = Instance.new("SurfaceGui")
    g.Face = face
    g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    g.PixelsPerStud = pixelsPerStud or 40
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

local function fireBarrel(parent, x, z)
    cyl(parent, "Barrel", x, GROUND, z, 2.6, 3.4, Enum.Material.CorrodedMetal, C.rust)
    local flame = box(parent, "BarrelFire", x, GROUND + 3.4, z, 1, 1, 1, Enum.Material.SmoothPlastic, C.soot,
        { Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
    local f = Instance.new("Fire")
    f.Size = 4
    f.Heat = 8
    f.Color = C.fire
    f.SecondaryColor = C.fire2
    f.Parent = flame
    light(flame, 20, 1.6, Color3.fromRGB(255, 150, 70))
end

-- ─────────────────────────────────────────
-- SHELL: floor, walls, roof
-- ─────────────────────────────────────────

local function buildShell(root)
    local f = folder(root, "Shell")

    -- floor slab (top at y 0) and diamond-plate walkways in front of each row
    box(f, "Floor", 0, -1, 0, W + 2 * T, 1, D + 2 * T, Enum.Material.Concrete, C.floor)
    for _, row in ipairs(CONFIG.ROWS) do
        box(f, "Walkway", 0, 0, row.z + 11, W - 6, 0.05, 6, Enum.Material.DiamondPlate, C.walk, NO_COLLIDE)
    end
    box(f, "Walkway", 0, 0, HD - 5, CONFIG.DOOR_W, 0.05, 10, Enum.Material.DiamondPlate, C.walk, NO_COLLIDE)

    box(f, "WallBack", 0, 0, -HD - T / 2, W + 2 * T, H, T, Enum.Material.Brick, pickBrick())
    box(f, "WallWest", -HW - T / 2, 0, 0, T, H, D, Enum.Material.Brick, pickBrick())

    -- east wall, broken: steps down toward the street like a shelled corner
    local seg = D / 3
    for i, h in ipairs({ H, H - 5, H - 11 }) do
        box(f, "WallEast", HW + T / 2, 0, -HD + seg * (i - 0.5), T, h, seg, Enum.Material.Brick, pickBrick())
    end

    -- front wall, split around the door; the east end steps down with the broken side wall
    local sideLen = HW + T - CONFIG.DOOR_W / 2
    box(f, "WallFront", -(CONFIG.DOOR_W / 2 + sideLen / 2), 0, HD + T / 2, sideLen, H, T,
        Enum.Material.Brick, pickBrick())
    local brokenLen = 8
    local eastLen = sideLen - brokenLen
    box(f, "WallFront", CONFIG.DOOR_W / 2 + eastLen / 2, 0, HD + T / 2, eastLen, H, T,
        Enum.Material.Brick, pickBrick())
    box(f, "WallFront", HW + T - brokenLen / 2, 0, HD + T / 2, brokenLen, H - 11, T,
        Enum.Material.Brick, pickBrick())
    box(f, "Lintel", 0, CONFIG.DOOR_H, HD + T / 2, CONFIG.DOOR_W, H - CONFIG.DOOR_H, T,
        Enum.Material.Brick, pickBrick())

    -- roof: girders across, two beams along, rusted panels with an open gap
    for z = -HD, HD, 16 do
        box(f, "Girder", 0, H, z, W + 2 * T, 1.4, 1.2, Enum.Material.Metal, C.girder)
    end
    for _, x in ipairs({ -15, 15 }) do
        box(f, "Beam", x, H, 0, 1.2, 1.4, D + 2 * T, Enum.Material.Metal, C.girder)
    end
    box(f, "RoofPanel", 0, H + 1.4, -HD + 14, W + 2 * T, 0.4, 32, Enum.Material.CorrodedMetal, C.roof)
    box(f, "RoofPanel", -9, H + 1.4, HD - 13, W + 2 * T - 18, 0.4, 30, Enum.Material.CorrodedMetal, C.roof)
end

-- ─────────────────────────────────────────
-- FACADE: brick detail so the outside is not a plain box
-- ─────────────────────────────────────────

local function buildFacade(root)
    local f = folder(root, "Facade")
    local outW = W + 2 * T

    -- concrete base course around the bottom, proud of the wall
    box(f, "BaseCourse", 0, GROUND, -HD - T - 0.4, outW + 1.6, 3, 0.8, Enum.Material.Concrete, C.trimStone)
    box(f, "BaseCourse", -HW - T - 0.4, GROUND, 0, 0.8, 3, D + 2 * T, Enum.Material.Concrete, C.trimStone)
    box(f, "BaseCourse", HW + T + 0.4, GROUND, 0, 0.8, 3, D + 2 * T, Enum.Material.Concrete, C.trimStone)
    local frontSide = HW + T - CONFIG.DOOR_W / 2 - 1
    for _, s in ipairs({ -1, 1 }) do
        box(f, "BaseCourse", s * (CONFIG.DOOR_W / 2 + 1 + frontSide / 2), GROUND, FRONT + 0.4,
            frontSide + 0.8, 3, 0.8, Enum.Material.Concrete, C.trimStone)
    end

    -- cornice along the intact walls (not the broken east side)
    box(f, "Cornice", 0, H - 1.2, -HD - T - 0.5, outW + 2, 1.2, 1, Enum.Material.Concrete, C.trimStone)
    box(f, "Cornice", -HW - T - 0.5, H - 1.2, 0, 1, 1.2, D + 2 * T, Enum.Material.Concrete, C.trimStone)
    box(f, "Cornice", -(HW + T + 1) / 2 - CONFIG.DOOR_W / 4, H - 1.2, FRONT + 0.5,
        HW + T + 1 - CONFIG.DOOR_W / 2, 1.2, 1, Enum.Material.Concrete, C.trimStone)

    -- darker brick pilasters: side walls every 16 studs, and the front corners
    for z = -HD, HD, 16 do
        box(f, "Pilaster", -HW - T - 0.6, GROUND, z, 1.2, H + 0.5, 3, Enum.Material.Brick, C.brickDark)
    end
    for _, z in ipairs({ -HD, -HD + 16 }) do
        box(f, "Pilaster", HW + T + 0.6, GROUND, z, 1.2, H + 0.5, 3, Enum.Material.Brick, C.brickDark)
    end
    for _, x in ipairs({ -HW - T + 1.5, -CONFIG.DOOR_W / 2 - 3.5, CONFIG.DOOR_W / 2 + 3.5 }) do
        box(f, "Pilaster", x, GROUND, FRONT + 0.6, 3, H + 0.5, 1.2, Enum.Material.Brick, C.brickDark)
    end

    -- raised parapet over the entrance, carrying the title sign
    box(f, "Parapet", 0, H, HD + T / 2, 34, 7, T, Enum.Material.Brick, C.brickDark)
    box(f, "ParapetCap", 0, H + 7, HD + T / 2, 35, 0.8, T + 0.8, Enum.Material.Concrete, C.trimStone)
    local sign = box(f, "TitleSign", 0, H + 0.8, FRONT + 0.25, 30, 5.4, 0.4, Enum.Material.Metal, C.soot)
    staticSign(sign, Enum.NormalId.Back, "MACHINE MUSEUM", "EVERY MACHINE. EVERY UPGRADE.")

    -- game logo on the brick between the canopy and the title sign
    -- (same transparent image as the lobby billboard, LOGO_IMAGE_ID in BuildLobby_v2)
    local logoPart = box(f, "Logo", 0, CONFIG.DOOR_H + 3.3, FRONT + 0.1, 9, 6, 0.1, Enum.Material.SmoothPlastic, C.soot,
        { Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
    local logoGui = Instance.new("SurfaceGui")
    logoGui.Face = Enum.NormalId.Back
    logoGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    logoGui.PixelsPerStud = 60
    logoGui.LightInfluence = 0
    logoGui.Parent = logoPart
    local logo = Instance.new("ImageLabel")
    logo.Name = "Logo"
    logo.BackgroundTransparency = 1
    logo.Size = UDim2.fromScale(1, 1)
    logo.ScaleType = Enum.ScaleType.Fit
    logo.Image = "rbxassetid://" .. CONFIG.LOGO_IMAGE_ID
    logo.Parent = logoGui

    -- stone door frame and a metal canopy on two brackets
    for _, s in ipairs({ -1, 1 }) do
        box(f, "DoorJamb", s * (CONFIG.DOOR_W / 2 + 0.6), GROUND, FRONT + 0.3, 1.2, CONFIG.DOOR_H + 0.5, 0.6,
            Enum.Material.Concrete, C.trimStone)
        box(f, "CanopyBracket", s * (CONFIG.DOOR_W / 2 + 1), CONFIG.DOOR_H + 1.5, FRONT + 2, 0.4, 0.4, 4,
            Enum.Material.Metal, C.girder)
    end
    box(f, "DoorHead", 0, CONFIG.DOOR_H, FRONT + 0.3, CONFIG.DOOR_W + 2.4, 1.2, 0.6, Enum.Material.Concrete, C.trimStone)
    partAt(f, "Canopy", Vector3.new(CONFIG.DOOR_W + 4, 0.4, 5),
        CFrame.new(0, CONFIG.DOOR_H + 2, FRONT + 2.5) * CFrame.Angles(math.rad(10), 0, 0),
        Enum.Material.CorrodedMetal, C.rust)

    -- banners in the two upgrade colors either side of the door
    for _, b in ipairs({ { x = -CONFIG.DOOR_W / 2 - 7, color = C.bannerA }, { x = CONFIG.DOOR_W / 2 + 7, color = C.bannerB } }) do
        box(f, "BannerRod", b.x, H - 4, FRONT + 0.5, 5, 0.3, 0.3, Enum.Material.Metal, C.girder)
        box(f, "Banner", b.x, H - 15, FRONT + 0.4, 4, 11, 0.15, Enum.Material.Fabric, b.color, NO_COLLIDE)
    end

    -- windows with stone sills; a few lit from inside
    local function window(x, z, alongX, lit)
        local sx, sz = alongX and 5 or T + 0.3, alongX and T + 0.3 or 5
        box(f, "Window", x, 9, z, sx, 7, sz,
            lit and Enum.Material.Neon or Enum.Material.SmoothPlastic, lit and C.windowLit or C.window,
            lit and { Transparency = 0.35 } or nil)
        box(f, "Sill", x, 8.4, z, alongX and 6 or T + 1.2, 0.6, alongX and T + 1.2 or 6,
            Enum.Material.Concrete, C.trimStone)
    end
    for i, z in ipairs({ -32, -16, 0, 16 }) do
        window(-HW - T / 2, z, false, i == 2 or i == 4)
    end
    window(HW + T / 2, -32, false, true)
    window(HW + T / 2, -16, false, false)
    for _, x in ipairs({ -22 }) do
        window(x, HD + T / 2, true, x < 0)
    end

    -- drain pipes down the west wall
    for _, z in ipairs({ -4, 20 }) do
        cyl(f, "Pipe", -HW - T - 0.8, GROUND, z, 0.8, H + 0.5, Enum.Material.CorrodedMetal, C.rust)
    end

    -- smoking chimney standing against the back wall (the west side is near the fence)
    local cx, cz = -HW + 6, -HD - T - 2.5
    cyl(f, "Chimney", cx, GROUND, cz, 5, H + 12, Enum.Material.Brick, C.brickDark)
    cyl(f, "ChimneyCap", cx, GROUND + H + 12, cz, 5.8, 1, Enum.Material.Concrete, C.trimStone)
    local smokePart = box(f, "ChimneySmoke", cx, GROUND + H + 13, cz, 1, 1, 1, Enum.Material.SmoothPlastic, C.soot,
        { Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
    local smoke = Instance.new("Smoke")
    smoke.Size = 6
    smoke.Opacity = 0.2
    smoke.RiseVelocity = 6
    smoke.Color = Color3.fromRGB(110, 112, 118)
    smoke.Parent = smokePart
end

-- ─────────────────────────────────────────
-- LIGHTS: two hanging lamps per row, two by the door
-- ─────────────────────────────────────────

local function buildLights(root)
    local f = folder(root, "Lights")
    local rodTop = H
    for _, row in ipairs(CONFIG.ROWS) do
        local z = row.z - 1
        for _, x in ipairs({ -18, 18 }) do
            box(f, "LampRod", x, 19.5, z, 0.2, rodTop - 19.5, 0.2, Enum.Material.Metal, C.girder, NO_COLLIDE)
            box(f, "LampShade", x, 18.8, z, 2.6, 0.7, 2.6, Enum.Material.Metal, C.soot, NO_COLLIDE)
            local bulb = box(f, "LampBulb", x, 18.3, z, 1, 0.5, 1, Enum.Material.Neon, C.lamp, NO_COLLIDE)
            light(bulb, 30, 1.5)
        end
    end
    for _, s in ipairs({ -1, 1 }) do
        local sconce = box(f, "DoorLamp", s * (CONFIG.DOOR_W / 2 + 3.5), 11, FRONT + 1.5, 1, 1.4, 1,
            Enum.Material.Neon, C.lamp, NO_COLLIDE)
        light(sconce, 20, 1.3)
    end
end

-- ─────────────────────────────────────────
-- EXHIBITS: plinths, trims, placards, signs (filled by MuseumService)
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

        -- row sign hung high from the girders so it does not hide the rows behind
        local sign = partAt(f, "RowSign", Vector3.new(20, 2.6, 0.3),
            CFrame.new(0, 16, row.z + 4), Enum.Material.Metal, C.soot, NO_COLLIDE)
        sign:SetAttribute("MachineType", row.machine)
        for _, x in ipairs({ -8, 8 }) do
            box(f, "SignChain", x, 17.3, row.z + 4, 0.15, H - 17.3, 0.15, Enum.Material.Metal, C.girder, NO_COLLIDE)
        end
    end

    -- intro board on the inside of the west wall, just past the door, facing
    -- into the hall with open floor in front of it (yaw 90 turns its +Z face to +X)
    partAt(f, "IntroSign", Vector3.new(14, 6, 0.3),
        CFrame.new(-HW + 0.2, 7, HD - 10) * CFrame.Angles(0, math.rad(90), 0),
        Enum.Material.Metal, C.soot)
end

-- ─────────────────────────────────────────
-- OUTSIDE: path from the street, signpost, props
-- ─────────────────────────────────────────

local function buildOutside(root)
    local f = folder(root, "Outside")

    -- cobbled path (or a short apron) from the road to the door, with curbs
    local streetLocalZ = CONFIG.STREET_Z - CONFIG.CENTER.Z
    local pathLen = streetLocalZ - FRONT
    local pathZ = FRONT + pathLen / 2
    box(f, "Path", 0, -1, pathZ, CONFIG.DOOR_W + 2, 1, pathLen, Enum.Material.Cobblestone, C.cobble)
    for _, s in ipairs({ -1, 1 }) do
        box(f, "Curb", s * (CONFIG.DOOR_W / 2 + 1.5), GROUND, pathZ, 1, 0.8, pathLen, Enum.Material.Concrete, C.trimStone)
    end

    -- two lamp posts along the path, only when the path is long enough for them
    for i, z in ipairs(pathLen >= 16 and { FRONT + pathLen * 0.35, FRONT + pathLen * 0.8 } or {}) do
        local x = (i % 2 == 0 and 1 or -1) * (CONFIG.DOOR_W / 2 + 3)
        cyl(f, "LampPost", x, GROUND, z, 0.6, 11, Enum.Material.Metal, C.girder)
        local head = box(f, "LampHead", x, GROUND + 11, z, 1.4, 1.2, 1.4, Enum.Material.Neon, C.lamp, NO_COLLIDE)
        light(head, 22, 1.4)
    end

    -- signpost at the street so passers-by see where the path goes
    local postX = CONFIG.SIGNPOST.X - CONFIG.CENTER.X
    local postZ = CONFIG.SIGNPOST.Y - CONFIG.CENTER.Z
    box(f, "SignPost", postX, GROUND, postZ, 0.5, 9, 0.5, Enum.Material.Metal, C.girder)
    local board = box(f, "StreetSign", postX + 0.4, GROUND + 7, postZ - 0.25, 0.3, 2.6, 10, Enum.Material.Metal, C.soot)
    staticSign(board, Enum.NormalId.Left, "MACHINE MUSEUM", "THIS WAY: SEE EVERY UPGRADE", 50)
    staticSign(board, Enum.NormalId.Right, "MACHINE MUSEUM", "THIS WAY: SEE EVERY UPGRADE", 50)

    -- entrance props
    fireBarrel(f, -CONFIG.DOOR_W / 2 - 4, FRONT + 4)
    for i = 0, 3 do
        box(f, "Sandbag", CONFIG.DOOR_W / 2 + 4 + i * 1.9, GROUND, FRONT + 3, 1.8, 1, 1.2, Enum.Material.Fabric, C.sand)
    end
    for i = 0, 2 do
        box(f, "Sandbag", CONFIG.DOOR_W / 2 + 5 + i * 1.9, GROUND + 1, FRONT + 3, 1.8, 1, 1.2, Enum.Material.Fabric, C.sand)
    end
    for i, x in ipairs({ -HW + 4, -HW + 7.5, -HW + 5.5 }) do
        box(f, "Crate", x, GROUND + (i == 3 and 3 or 0), FRONT + 3, 3, 3, 3, Enum.Material.WoodPlanks, C.crate)
    end

    -- rubble where the east corner broke, spilling in and out of the gap
    for _ = 1, 9 do
        local s = 1 + rng:NextNumber() * 2.4
        local p = box(f, "Rubble", HW - 3 + rng:NextNumber() * 5, GROUND, HD + 4 - rng:NextNumber() * 12,
            s, s * 0.6, s, Enum.Material.Brick, pickBrick())
        p.CFrame = p.CFrame * CFrame.Angles(0, rng:NextNumber() * math.pi, rng:NextNumber() * 0.4)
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
    local size = Vector3.new(W + 2 * T + 6, H, D + 2 * T + 6)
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
buildFacade(root)
buildLights(root)
buildExhibits(root)
buildOutside(root)

root.Parent = workspace

if recording then
    ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

print(string.format("BuildMuseum: built %d parts and %d lights in workspace.MuseumScenery",
    partCount, lightCount))

-- Rojo syncs this file to ServerStorage.Generators as a ModuleScript, so it can be
-- run from the command bar with: require(game.ServerStorage.Generators.BuildMuseum:Clone())
-- (Clone, because require caches a module and would not run it a second time.)
return true

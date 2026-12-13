-- BuildStatueHall.lua
-- Run from the Studio command bar: require(game.ServerStorage.Generators.BuildStatueHall:Clone())
-- Builds the Statue Hall into workspace.StatueHallScenery. Safe to re-run: it
-- removes and rebuilds StatueHallScenery each time. Touches nothing outside it.
-- Plan: docs/MAP_LAYOUT.md
--
-- This builds geometry and empty markers only. StatueHallService fills them at
-- server start from StatueConfig, so statues are never baked into the place:
--   Exhibits/Slot<n> folders (attribute Slot = n, or Featured = true for the
--     dais), each with Pedestal, Trim and Placard parts. A Pedestal's front
--     (-Z) faces the aisle; a Placard's +Z (SurfaceGui Face Back) faces visitors.
--   Exhibits/BackSign, Exhibits/CounterSign, Exhibits/ShopCounter
--
-- Style: a gallery, unlike the museum's workshop. Pale limestone, marble floor
-- with a red runner, a columned portico, and warm spotlights on every pedestal.
-- Placement: south side of the ring road at the top of the east corridor,
-- mirroring the Machine Museum; the door faces north toward the road.
-- Local frame: +Z points out of the door; y = 0 is the hall floor top.

local ChangeHistoryService = game:GetService("ChangeHistoryService")

local CONFIG = {
    CENTER = Vector3.new(244, 0.5, 199),   -- floor top center; portico steps end on the road at z 156
    YAW    = 180,                          -- degrees; 180 = door faces -Z (north)
    WIDTH  = 48,                           -- inside, along local X
    DEPTH  = 64,                           -- inside, along local Z
    HEIGHT = 22,
    WALL   = 2,
    DOOR_W = 14, DOOR_H = 14,
    SKYLIGHT_W = 10,
    -- wall pedestals: one on each side at each of these z values (door end first)
    SLOT_Z = { 22, 11, 0, -11, -22 },
    SLOT_X = 17,                           -- pedestal center distance from the middle
    PLACARD_X = 12.6,                      -- lectern distance from the middle
}

local C = {
    stone    = Color3.fromRGB(168, 158, 140),
    marble   = Color3.fromRGB(214, 208, 198),
    floor    = Color3.fromRGB(66, 62, 62),
    dark     = Color3.fromRGB(46, 42, 40),
    runner   = Color3.fromRGB(112, 32, 30),
    wood     = Color3.fromRGB(78, 54, 38),
    metal    = Color3.fromRGB(52, 50, 48),
    brass    = Color3.fromRGB(214, 170, 90),
    glass    = Color3.fromRGB(150, 170, 180),
    lamp     = Color3.fromRGB(255, 214, 160),
    fire     = Color3.fromRGB(255, 150, 60),
}

local FRAME = CFrame.new(CONFIG.CENTER) * CFrame.Angles(0, math.rad(CONFIG.YAW), 0)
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

-- A part in the hall's local frame, by bottom-center point. turn rotates it
-- about its own center (for facing and tilting).
local function part(parent, name, x, y0, z, sx, sy, sz, material, color, props, class, turn)
    local p = Instance.new(class or "Part")
    p.Name = name
    p.Anchored = true
    p.Size = Vector3.new(sx, sy, sz)
    local cf = FRAME * CFrame.new(x, y0 + sy / 2, z)
    if turn then cf = cf * turn end
    p.CFrame = cf
    p.Material = material
    p.Color = color
    p.TopSurface = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    if props then for k, v in pairs(props) do p[k] = v end end
    p.Parent = parent
    partCount += 1
    return p
end

-- Upright cylinder (cylinders lie along X, so roll them up)
local function column(parent, name, x, y0, z, diameter, height, material, color)
    local p = part(parent, name, x, y0, z, height, diameter, diameter, material, color, nil, nil,
        CFrame.Angles(0, 0, math.rad(90)))
    p.Shape = Enum.PartType.Cylinder
    return p
end

local function yaw(deg)
    return CFrame.Angles(0, math.rad(deg), 0)
end

local function spot(parent, x, z, brightness)
    local fixture = part(parent, "Spot", x, CONFIG.HEIGHT - 1.4, z, 1.2, 0.6, 1.2,
        Enum.Material.Metal, C.metal, NO_COLLIDE)
    local l = Instance.new("SpotLight")
    l.Face = Enum.NormalId.Bottom
    l.Angle = 60
    l.Range = 22
    l.Brightness = brightness
    l.Color = C.lamp
    l.Shadows = false
    l.Parent = fixture
    lightCount += 1
end

-- ─────────────────────────────────────────
-- SHELL
-- ─────────────────────────────────────────

local function buildShell(root)
    local f = folder(root, "Shell")
    local W, D, H, T = CONFIG.WIDTH, CONFIG.DEPTH, CONFIG.HEIGHT, CONFIG.WALL
    local DW, DH = CONFIG.DOOR_W, CONFIG.DOOR_H

    part(f, "Floor", 0, -1, 0, W + 2 * T, 1, D + 2 * T, Enum.Material.Marble, C.floor)
    -- red runner from the door to the dais
    part(f, "Runner", 0, 0, 6.5, 8, 0.05, 51, Enum.Material.Carpet, C.runner, NO_COLLIDE)

    -- walls
    part(f, "WallBack", 0, 0, -(D / 2 + T / 2), W + 2 * T, H, T, Enum.Material.Limestone, C.stone)
    for _, s in ipairs({ -1, 1 }) do
        part(f, "WallSide", s * (W / 2 + T / 2), 0, 0, T, H, D, Enum.Material.Limestone, C.stone)
        local pieceW = (W + 2 * T - DW) / 2
        part(f, "WallFront", s * (DW / 2 + pieceW / 2), 0, D / 2 + T / 2, pieceW, H, T,
            Enum.Material.Limestone, C.stone)
        -- dark wood panelling along the lower walls inside
        part(f, "Dado", s * (W / 2 - 0.15), 0, 0, 0.3, 3, D, Enum.Material.WoodPlanks, C.wood)
        -- marble ledge under the ceiling and pilasters between the pedestals
        part(f, "Ledge", s * (W / 2 - 0.6), H - 2, 0, 1.2, 1, D, Enum.Material.Marble, C.marble)
        for _, z in ipairs({ 27.5, 16.5, 5.5, -5.5, -16.5, -27.5 }) do
            part(f, "Pilaster", s * (W / 2 - 0.8), 0, z, 1.6, H - 2, 2, Enum.Material.Marble, C.marble)
        end
    end
    part(f, "Dado", 0, 0, -(D / 2 - 0.15), W, 3, 0.3, Enum.Material.WoodPlanks, C.wood)
    part(f, "Lintel", 0, DH, D / 2 + T / 2, DW, H - DH, T, Enum.Material.Limestone, C.stone)

    -- roof: two slabs with a glass skylight down the middle
    local SW = CONFIG.SKYLIGHT_W
    local slabW = (W + 2 * T - SW) / 2
    for _, s in ipairs({ -1, 1 }) do
        part(f, "Roof", s * (SW / 2 + slabW / 2), H, 0, slabW, 1, D + 2 * T, Enum.Material.Concrete, C.dark)
        part(f, "Cornice", s * (W / 2 + T + 0.3), H - 1.5, 0, 0.8, 1.5, D + 2 * T + 1.6,
            Enum.Material.Marble, C.marble)
    end
    part(f, "Skylight", 0, H + 0.3, 0, SW, 0.4, D + 2 * T, Enum.Material.Glass, C.glass,
        { Transparency = 0.45 })
    for _, z in ipairs({ -22, 0, 22 }) do
        part(f, "SkylightRib", 0, H + 0.2, z, SW, 0.8, 0.6, Enum.Material.Metal, C.metal)
    end
    part(f, "Cornice", 0, H - 1.5, -(D / 2 + T + 0.3), W + 2 * T + 1.6, 1.5, 0.8, Enum.Material.Marble, C.marble)
end

-- ─────────────────────────────────────────
-- EXHIBITS (empty markers; StatueHallService fills them)
-- ─────────────────────────────────────────

local function lectern(slotFolder, x, z, facing)
    part(slotFolder, "LecternPost", x, 0, z, 0.4, 2.6, 0.4, Enum.Material.Metal, C.metal)
    -- tilted back so it reads from standing height; +Z (Face Back) toward visitors
    part(slotFolder, "Placard", x, 2.2, z, 4.4, 2.8, 0.2, Enum.Material.SmoothPlastic, C.dark, nil, nil,
        yaw(facing) * CFrame.Angles(math.rad(-22), 0, 0))
end

local function buildExhibits(root, lights)
    local f = folder(root, "Exhibits")
    local idx = 0
    for _, z in ipairs(CONFIG.SLOT_Z) do
        for _, s in ipairs({ -1, 1 }) do   -- west wall first, then east
            idx += 1
            local slot = folder(f, "Slot" .. idx)
            slot:SetAttribute("Slot", idx)
            -- pedestal front (-Z) toward the aisle; yaw +90 sends -Z to -X
            part(slot, "Pedestal", s * CONFIG.SLOT_X, 0, z, 6, 3, 6, Enum.Material.Marble, C.marble,
                nil, nil, yaw(s * 90))
            part(slot, "Trim", s * CONFIG.SLOT_X, 3, z, 6.4, 0.3, 6.4, Enum.Material.Metal, C.metal,
                nil, nil, yaw(s * 90))
            lectern(slot, s * CONFIG.PLACARD_X, z, -s * 90)
            spot(lights, s * (CONFIG.SLOT_X - 2), z, 2.5)
        end
    end

    -- the dais at the back holds the rarest statue
    local dz = -(CONFIG.DEPTH / 2) + 7
    part(f, "Dais", 0, 0, dz + 1, 16, 1.6, 12, Enum.Material.Marble, C.dark)
    part(f, "DaisEdge", 0, 1.6, dz + 6.85, 16, 0.2, 0.3, Enum.Material.Neon, C.brass, NO_COLLIDE)
    local featured = folder(f, "SlotFeatured")
    featured:SetAttribute("Featured", true)
    part(featured, "Pedestal", 0, 1.6, dz, 7, 3.4, 7, Enum.Material.Marble, C.marble, nil, nil, yaw(180))
    part(featured, "Trim", 0, 5, dz, 7.4, 0.3, 7.4, Enum.Material.Metal, C.metal, nil, nil, yaw(180))
    lectern(featured, -6, dz + 9.5, 0)
    spot(lights, -3, dz, 3)
    spot(lights, 3, dz, 3)

    -- shop counter beside the dais; the prompt goes on ShopCounter
    part(f, "ShopCounter", 7, 0, dz + 9.5, 8, 3.4, 3, Enum.Material.WoodPlanks, C.wood)
    part(f, "CounterTop", 7, 3.4, dz + 9.5, 8.4, 0.3, 3.4, Enum.Material.Marble, C.marble)
    part(f, "CounterSign", 7, 3.7, dz + 8.4, 7, 2.2, 0.3, Enum.Material.SmoothPlastic, C.dark)

    -- big sign on the back wall, above the dais statue
    part(f, "BackSign", 0, 16, -(CONFIG.DEPTH / 2) + 0.3, 26, 5, 0.4, Enum.Material.SmoothPlastic, C.dark)
end

-- ─────────────────────────────────────────
-- FACADE (columned portico facing the road)
-- ─────────────────────────────────────────

local function facadeSign(p, text)
    local g = Instance.new("SurfaceGui")
    g.Face = Enum.NormalId.Back
    g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    g.PixelsPerStud = 40
    g.LightInfluence = 0
    g.Parent = p
    local t = Instance.new("TextLabel")
    t.Size = UDim2.fromScale(1, 1)
    t.BackgroundColor3 = C.dark
    t.TextColor3 = C.brass
    t.Font = Enum.Font.Oswald
    t.TextScaled = true
    t.Text = text
    t.Parent = g
end

local function buildFacade(root, lights)
    local f = folder(root, "Facade")
    local D, T = CONFIG.DEPTH, CONFIG.WALL
    local front = D / 2 + T          -- outer face of the front wall
    local pz = front + 3.5           -- portico center

    part(f, "PorticoFloor", 0, -1, pz, 44, 1, 7, Enum.Material.Marble, C.floor)
    part(f, "Step", 0, -1, front + 8, 44, 0.75, 2, Enum.Material.Marble, C.floor)
    for _, x in ipairs({ -17, -7, 7, 17 }) do
        part(f, "ColumnBase", x, 0, pz + 1.5, 3, 1, 3, Enum.Material.Marble, C.marble)
        column(f, "Column", x, 1, pz + 1.5, 2.2, 16.2, Enum.Material.Marble, C.marble)
        part(f, "ColumnCap", x, 17.2, pz + 1.5, 3, 0.8, 3, Enum.Material.Marble, C.marble)
    end
    part(f, "Entablature", 0, 18, pz, 44, 3, 7, Enum.Material.Limestone, C.stone)
    local sign = part(f, "FacadeSign", 0, 18.4, pz + 3.55, 24, 2.2, 0.1, Enum.Material.SmoothPlastic, C.dark)
    facadeSign(sign, "STATUE HALL")
    -- triangular pediment from two wedges meeting in the middle. A wedge is
    -- tall at its +Z end, so each is turned to point +Z at x = 0.
    part(f, "Pediment", -11, 21, pz, 7, 5, 22, Enum.Material.Limestone, C.stone, nil, "WedgePart", yaw(90))
    part(f, "Pediment", 11, 21, pz, 7, 5, 22, Enum.Material.Limestone, C.stone, nil, "WedgePart", yaw(-90))

    -- door frame and red banners on the front wall
    for _, s in ipairs({ -1, 1 }) do
        part(f, "DoorJamb", s * (CONFIG.DOOR_W / 2 + 0.5), 0, front - 0.8, 1, CONFIG.DOOR_H, 2.4,
            Enum.Material.Marble, C.marble)
        part(f, "Banner", s * 15, 5, front + 0.1, 4, 10, 0.2, Enum.Material.Fabric, C.runner, NO_COLLIDE)
        part(f, "BannerRod", s * 15, 15, front + 0.25, 5, 0.3, 0.3, Enum.Material.Metal, C.brass, NO_COLLIDE)
    end

    -- fire braziers either side of the steps
    for _, s in ipairs({ -1, 1 }) do
        column(f, "Brazier", s * 24, -0.5, front + 6, 2.2, 3.5, Enum.Material.CorrodedMetal, C.metal)
        local coals = part(f, "Coals", s * 24, 3, front + 6, 1.8, 0.4, 1.8, Enum.Material.Neon, C.fire, NO_COLLIDE)
        local fire = Instance.new("Fire")
        fire.Size = 3
        fire.Heat = 6
        fire.Parent = coals
        local l = Instance.new("PointLight")
        l.Range = 18
        l.Brightness = 1.6
        l.Color = C.fire
        l.Shadows = false
        l.Parent = coals
        lightCount += 1
    end
end

-- ─────────────────────────────────────────
-- RUN
-- ─────────────────────────────────────────

local recording = ChangeHistoryService:TryBeginRecording("BuildStatueHall")

-- Unparent instead of Destroy so Ctrl+Z can bring the old build back
local old = workspace:FindFirstChild("StatueHallScenery")
if old then old.Parent = nil end

local root = Instance.new("Folder")
root.Name = "StatueHallScenery"
local lights = folder(root, "Lights")
buildShell(root)
buildExhibits(root, lights)
buildFacade(root, lights)
root.Parent = workspace

if recording then
    ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

print(string.format("BuildStatueHall: built %d parts and %d lights in workspace.StatueHallScenery",
    partCount, lightCount))

-- Rojo syncs this file to ServerStorage.Generators as a ModuleScript (see CLAUDE.md).
return true

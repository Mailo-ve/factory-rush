-- BuildConstruction.lua
-- Run from the Studio command bar: require(game.ServerStorage.Generators.BuildConstruction:Clone())
-- Builds fenced construction and repair sites on the empty lots around the
-- field into workspace.ConstructionScenery, until the real buildings and city
-- blocks go there. Safe to re-run: it removes and rebuilds
-- ConstructionScenery each time. Touches nothing outside it.
-- Plan: docs/MAP_LAYOUT.md (the lots are the dashed shapes on the blueprint)
--
-- Two site designs built from one kit of pieces:
--   construction  (future feature buildings): tower crane, site office,
--                 mixer, dirt mound, materials, "UNDER CONSTRUCTION" sign
--   repair        (future city blocks): scaffolding, materials,
--                 "UNDER REPAIR" sign
-- Every site: a dirt lot, plywood hoarding with a hazard stripe, an open
-- gate facing the ring road (players can walk in), cones and a work light.
-- Each site is drawn in its own frame: x along the gate side, z toward the
-- road (the gate is at +z), y up from the ground.

local ChangeHistoryService = game:GetService("ChangeHistoryService")

local SITES = {
    -- feature buildings (MAP_LAYOUT.md)
    { kind = "construction", title = "DISASTER LAB", pos = Vector2.new(-122, -230), w = 84,  d = 64, yaw = 0 },
    { kind = "construction", title = "SCRAPYARD",    pos = Vector2.new(-122, 230),  w = 84,  d = 64, yaw = 180 },
    { kind = "construction", title = "GRANDSTAND",   pos = Vector2.new(-294, 0),    w = 100, d = 72, yaw = 90 },
    -- city blocks
    { kind = "repair", title = "CITY BLOCK", pos = Vector2.new(-280, -230), w = 110, d = 64, yaw = 0 },
    { kind = "repair", title = "CITY BLOCK", pos = Vector2.new(20, -230),   w = 110, d = 64, yaw = 0 },
    { kind = "repair", title = "CITY BLOCK", pos = Vector2.new(150, -230),  w = 70,  d = 64, yaw = 0 },
    { kind = "repair", title = "CITY BLOCK", pos = Vector2.new(-280, 230),  w = 110, d = 64, yaw = 180 },
    { kind = "repair", title = "CITY BLOCK", pos = Vector2.new(20, 230),    w = 110, d = 64, yaw = 180 },
    { kind = "repair", title = "CITY BLOCK", pos = Vector2.new(150, 230),   w = 70,  d = 64, yaw = 180 },
    { kind = "repair", title = "CITY BLOCK", pos = Vector2.new(-304, -125), w = 80,  d = 64, yaw = 90 },
    { kind = "repair", title = "CITY BLOCK", pos = Vector2.new(-304, 125),  w = 80,  d = 64, yaw = 90 },
}

local CONFIG = {
    HOARDING_H = 8,
    GATE_W     = 16,
    CRANE_H    = 62,
    SEED       = 31,
}

local C = {
    dirt     = Color3.fromRGB(98, 78, 58),
    plywood  = Color3.fromRGB(156, 124, 84),
    stripe   = Color3.fromRGB(230, 180, 30),
    stripe2  = Color3.fromRGB(30, 30, 32),
    metal    = Color3.fromRGB(70, 72, 76),
    crane    = Color3.fromRGB(226, 176, 34),
    cone     = Color3.fromRGB(240, 110, 30),
    white    = Color3.fromRGB(230, 230, 225),
    wood     = Color3.fromRGB(130, 96, 60),
    rust     = Color3.fromRGB(116, 72, 52),
    bag      = Color3.fromRGB(176, 168, 150),
    cabin    = Color3.fromRGB(70, 110, 140),
    glass    = Color3.fromRGB(30, 38, 44),
    sign     = Color3.fromRGB(24, 24, 28),
    lamp     = Color3.fromRGB(255, 214, 160),
    red      = Color3.fromRGB(255, 50, 40),
}

local rng = Random.new(CONFIG.SEED)
local partCount, lightCount = 0, 0
local NO_COLLIDE = { CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }

-- ─────────────────────────────────────────
-- HELPERS
-- ─────────────────────────────────────────

local function makePart(parent, name, cframe, size, material, color, props, class)
    local p = Instance.new(class or "Part")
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

-- A box in frame f, by its bottom-center point; turn rotates it in place
local function box(parent, f, name, x, y0, z, sx, sy, sz, material, color, props, turn)
    local cf = f * CFrame.new(x, y0 + sy / 2, z)
    if turn then cf = cf * turn end
    return makePart(parent, name, cf, Vector3.new(sx, sy, sz), material, color, props)
end

-- An upright cylinder in frame f, by its bottom-center point
local function cyl(parent, f, name, x, y0, z, diameter, height, material, color, props)
    local p = makePart(parent, name, f * CFrame.new(x, y0 + height / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
        Vector3.new(height, diameter, diameter), material, color, props)
    p.Shape = Enum.PartType.Cylinder
    return p
end

-- A thin beam from point a to point b (both in frame f)
local function beam(parent, f, name, a : Vector3, b : Vector3, thickness, color)
    local wa, wb = f * a, f * b
    return makePart(parent, name, CFrame.lookAt((wa + wb) / 2, wb),
        Vector3.new(thickness, thickness, (wb - wa).Magnitude), Enum.Material.Metal, color)
end

-- Diagonal hazard stripes painted on a face of a board that is length x
-- height studs. One gradient stretched over a long board bunches its stripes
-- together, so the face is tiled with square cells, each a 45-degree
-- gradient with hard edges (two yellow and two black bands).
local STRIPE_KEYS = ColorSequence.new({
    ColorSequenceKeypoint.new(0, C.stripe),     ColorSequenceKeypoint.new(0.249, C.stripe),
    ColorSequenceKeypoint.new(0.25, C.stripe2), ColorSequenceKeypoint.new(0.499, C.stripe2),
    ColorSequenceKeypoint.new(0.5, C.stripe),   ColorSequenceKeypoint.new(0.749, C.stripe),
    ColorSequenceKeypoint.new(0.75, C.stripe2), ColorSequenceKeypoint.new(1, C.stripe2),
})
local function stripes(part, face, length, height)
    local g = Instance.new("SurfaceGui")
    g.Face = face
    g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    g.PixelsPerStud = 20
    g.Parent = part
    local cells = math.max(1, math.round(length / height))
    for i = 0, cells - 1 do
        local cell = Instance.new("Frame")
        cell.Position = UDim2.fromScale(i / cells, 0)
        cell.Size = UDim2.fromScale(1 / cells, 1)
        cell.BorderSizePixel = 0
        cell.BackgroundColor3 = Color3.new(1, 1, 1)
        cell.Parent = g
        local grad = Instance.new("UIGradient")
        grad.Color = STRIPE_KEYS
        grad.Rotation = 45
        grad.Parent = cell
    end
end

local function signText(part, lines)
    local g = Instance.new("SurfaceGui")
    g.Face = Enum.NormalId.Back       -- the part's +Z, which faces the road
    g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    g.PixelsPerStud = 40
    g.LightInfluence = 0
    g.Brightness = 1.2
    g.Parent = part
    local fr = Instance.new("Frame")
    fr.Size = UDim2.fromScale(1, 1)
    fr.BackgroundColor3 = C.sign
    fr.BorderSizePixel = 0
    fr.Parent = g
    local stroke = Instance.new("UIStroke")
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Color = C.stripe
    stroke.Thickness = 8
    stroke.Parent = fr
    local y = 0.06
    for _, line in ipairs(lines) do
        local t = Instance.new("TextLabel")
        t.BackgroundTransparency = 1
        t.Position = UDim2.fromScale(0.05, y)
        t.Size = UDim2.fromScale(0.9, line.h)
        t.Font = Enum.Font.Oswald
        t.TextScaled = true
        t.Text = line.text
        t.TextColor3 = line.color
        t.Parent = fr
        y += line.h + 0.03
    end
end

-- ─────────────────────────────────────────
-- KIT PIECES (all in a site's frame)
-- ─────────────────────────────────────────

local function hoarding(m, f, w, d)
    local H, G = CONFIG.HOARDING_H, CONFIG.GATE_W
    local function wall(x, z, len, alongX)
        local sx, sz = alongX and len or 0.5, alongX and 0.5 or len
        box(m, f, "Hoarding", x, 0, z, sx, H, sz, Enum.Material.WoodPlanks, C.plywood)
        box(m, f, "HoardingStripe", x, H - 1.2, z, sx + 0.1, 1, sz + 0.1, Enum.Material.SmoothPlastic, C.stripe)
    end
    wall(0, -d / 2, w, true)                                  -- back
    wall(-w / 2, 0, d, false)                                 -- sides
    wall(w / 2, 0, d, false)
    local piece = (w - G) / 2
    wall(-(G / 2 + piece / 2), d / 2, piece, true)            -- front, either side of the gate
    wall(G / 2 + piece / 2, d / 2, piece, true)
    for _, sx in ipairs({ -1, 1 }) do
        for _, sz in ipairs({ -1, 1 }) do
            box(m, f, "Post", sx * w / 2, 0, sz * d / 2, 0.9, H + 0.6, 0.9, Enum.Material.Metal, C.metal)
        end
    end
end

-- Striped sawhorse barrier; turn = yaw in degrees
local function barrier(m, f, x, z, turn)
    local t = CFrame.Angles(0, math.rad(turn), 0)
    local bf = f * CFrame.new(x, 0, z) * t
    local board = box(m, bf, "Barrier", 0, 2.2, 0, 6, 1, 0.3, Enum.Material.SmoothPlastic, C.white)
    stripes(board, Enum.NormalId.Front, 6, 1)
    stripes(board, Enum.NormalId.Back, 6, 1)
    for _, s in ipairs({ -1, 1 }) do
        box(m, bf, "BarrierLeg", s * 2.6, 0, 0, 0.3, 2.2, 1.6, Enum.Material.Metal, C.metal)
    end
end

local function cone(m, f, x, z)
    cyl(m, f, "Cone", x, 0, z, 1.4, 0.3, Enum.Material.SmoothPlastic, C.stripe2)
    cyl(m, f, "Cone", x, 0.3, z, 0.9, 2.2, Enum.Material.SmoothPlastic, C.cone)
end

local function sign(m, f, x, z, title, status)
    for _, s in ipairs({ -1, 1 }) do
        box(m, f, "SignPost", x + s * 6, 0, z, 0.5, 9, 0.5, Enum.Material.Metal, C.metal)
    end
    local board = box(m, f, "Sign", x, 3.5, z + 0.3, 14, 6, 0.3, Enum.Material.SmoothPlastic, C.sign)
    signText(board, {
        { text = title,         color = C.white,  h = 0.36 },
        { text = status,        color = C.stripe, h = 0.25 },
        { text = "COMING SOON", color = C.cone,   h = 0.2 },
    })
end

local function workLight(m, f, x, z)
    box(m, f, "LightPole", x, 0, z, 0.5, 12, 0.5, Enum.Material.Metal, C.metal)
    local head = box(m, f, "LightHead", x, 12, z, 2.4, 1.2, 1, Enum.Material.Neon, C.lamp, NO_COLLIDE)
    local l = Instance.new("PointLight")
    l.Range = 30
    l.Brightness = 1.4
    l.Color = C.lamp
    l.Shadows = false
    l.Parent = head
    lightCount += 1
end

local function materials(m, f, x, z)
    local mf = f * CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(rng:NextNumber(-20, 20)), 0)
    for i = 0, 2 do      -- plank stack
        box(m, mf, "Planks", -5, i * 0.6, 0, 3, 0.6, 10, Enum.Material.WoodPlanks, C.wood)
    end
    for i, px in ipairs({ -0.8, 0.8, 0 }) do   -- pipes, two below and one on top
        local p = makePart(m, "Pipe", mf * CFrame.new(1 + px, (i == 3 and 1.9 or 0.6), 0) * CFrame.Angles(0, math.rad(90), 0),
            Vector3.new(11, 1.2, 1.2), Enum.Material.CorrodedMetal, C.rust)
        p.Shape = Enum.PartType.Cylinder
    end
    box(m, mf, "Pallet", 6, 0, 0, 4, 0.5, 4, Enum.Material.WoodPlanks, C.wood)
    for i, off in ipairs({ { -0.9, -0.9 }, { 0.9, -0.9 }, { -0.9, 0.9 }, { 0.9, 0.9 } }) do
        box(m, mf, "CementBag", 6 + off[1], 0.5 + (i > 2 and 0 or 0), off[2], 1.7, 0.9, 1.7,
            Enum.Material.Fabric, C.bag)
    end
end

local function mound(m, f, x, z)
    local mf = f * CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(rng:NextNumber(0, 180)), 0)
    box(m, mf, "Mound", 0, 0, -3, 14, 5, 6, Enum.Material.Ground, C.dirt, nil, nil)
    -- a wedge on each side of a flat top makes a rough pile. A wedge is
    -- tall at its +Z end, so the front one is turned to face the block.
    makePart(m, "Mound", mf * CFrame.new(0, 2.5, 2.5) * CFrame.Angles(0, math.rad(180), 0), Vector3.new(14, 5, 5),
        Enum.Material.Ground, C.dirt, nil, "WedgePart")
    makePart(m, "Mound", mf * CFrame.new(0, 2.5, -8.5), Vector3.new(14, 5, 5), Enum.Material.Ground, C.dirt, nil, "WedgePart")
end

local function mixer(m, f, x, z)
    box(m, f, "MixerStand", x, 0, z, 3, 2, 4, Enum.Material.Metal, C.metal)
    local drum = makePart(m, "MixerDrum", f * CFrame.new(x, 3.8, z) * CFrame.Angles(0, math.rad(90), math.rad(25)),
        Vector3.new(5, 3.6, 3.6), Enum.Material.Metal, C.cone)
    drum.Shape = Enum.PartType.Cylinder
end

local function cabin(m, f, x, z)
    box(m, f, "SiteOffice", x, 0, z, 14, 7, 6, Enum.Material.Metal, C.cabin)
    box(m, f, "OfficeWindow", x - 3, 3, z + 3.05, 5, 2.2, 0.1, Enum.Material.Glass, C.glass)
    box(m, f, "OfficeDoor", x + 4, 0, z + 3.05, 2.4, 5.5, 0.1, Enum.Material.Metal, C.metal)
end

local function scaffold(m, f, x, z, w)
    -- a two-level frame against the back hoarding
    local H = 14
    for _, sx in ipairs({ -w / 2, 0, w / 2 }) do
        for _, sz in ipairs({ -2, 2 }) do
            box(m, f, "ScaffoldPole", x + sx, 0, z + sz, 0.35, H, 0.35, Enum.Material.Metal, C.metal)
        end
    end
    for _, y in ipairs({ 6, 12 }) do
        box(m, f, "ScaffoldDeck", x, y, z, w + 0.6, 0.3, 4.4, Enum.Material.WoodPlanks, C.wood)
        box(m, f, "ScaffoldRail", x, y + 2.6, z + 2, w, 0.25, 0.25, Enum.Material.Metal, C.stripe)
    end
end

-- Tower crane; jibYaw turns the jib (degrees)
local function crane(m, f, x, z, jibYaw)
    local H = CONFIG.CRANE_H
    local cf = f * CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(jibYaw), 0)
    box(m, cf, "CraneBase", 0, 0, 0, 6, 1.2, 6, Enum.Material.Concrete, C.bag)
    for _, sx in ipairs({ -1.5, 1.5 }) do
        for _, sz in ipairs({ -1.5, 1.5 }) do
            box(m, cf, "MastLeg", sx, 1.2, sz, 0.45, H - 1.2, 0.45, Enum.Material.Metal, C.crane)
        end
    end
    for y = 8, H - 6, 9 do
        box(m, cf, "MastRing", 0, y, 0, 3.4, 0.35, 3.4, Enum.Material.Metal, C.crane)
    end
    box(m, cf, "Cab", 2.6, H, 0, 3, 3, 3, Enum.Material.Metal, C.white)
    box(m, cf, "Slew", 0, H, 0, 4, 1, 4, Enum.Material.Metal, C.metal)
    -- jib out along local -x, counter-jib along +x
    box(m, cf, "Jib", -20, H + 1, 0, 40, 1.2, 1.6, Enum.Material.Metal, C.crane)
    box(m, cf, "JibChord", -18, H + 3, 0, 34, 0.4, 0.4, Enum.Material.Metal, C.crane)
    box(m, cf, "CounterJib", 7, H + 1, 0, 14, 1, 2.4, Enum.Material.Metal, C.crane)
    box(m, cf, "Counterweight", 12, H - 2, 0, 3, 3, 3, Enum.Material.Concrete, C.bag)
    box(m, cf, "Apex", 0, H + 1, 0, 1, 9, 1, Enum.Material.Metal, C.crane)
    beam(m, cf, "Tie", Vector3.new(0, H + 10, 0), Vector3.new(-30, H + 2.2, 0), 0.25, C.metal)
    beam(m, cf, "Tie", Vector3.new(0, H + 10, 0), Vector3.new(12, H + 1.5, 0), 0.25, C.metal)
    local light = makePart(m, "CraneBeacon", cf * CFrame.new(0, H + 10.6, 0), Vector3.new(1.2, 1.2, 1.2),
        Enum.Material.Neon, C.red, NO_COLLIDE)
    light.Shape = Enum.PartType.Ball
    -- hook hanging from the trolley
    local hookY = rng:NextNumber(14, 30)
    box(m, cf, "Trolley", -26, H, 0, 2, 0.8, 2, Enum.Material.Metal, C.metal)
    box(m, cf, "Cable", -26, hookY + 1.5, 0, 0.15, H - hookY - 1.5, 0.15, Enum.Material.Metal, C.metal, NO_COLLIDE)
    box(m, cf, "HookBlock", -26, hookY, 0, 1.4, 1.6, 0.9, Enum.Material.Metal, C.crane)
end

-- ─────────────────────────────────────────
-- SITES
-- ─────────────────────────────────────────

-- The ground height at a point (the baseplate top), so lots sit on it
local function groundY(x, z)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Include
    params.FilterDescendantsInstances = { workspace:FindFirstChild("Baseplate") or workspace.Terrain }
    local hit = workspace:Raycast(Vector3.new(x, 100, z), Vector3.new(0, -200, 0), params)
    return hit and hit.Position.Y or 0
end

local function buildSite(root, site, index)
    local m = Instance.new("Model")
    m.Name = string.format("Site%02d_%s", index, site.title:gsub(" ", ""))
    local f = CFrame.new(site.pos.X, groundY(site.pos.X, site.pos.Y), site.pos.Y)
        * CFrame.Angles(0, math.rad(site.yaw), 0)
    local w, d = site.w, site.d

    box(m, f, "Dirt", 0, 0, 0, w, 0.12, d, Enum.Material.Ground, C.dirt)
    hoarding(m, f, w, d)

    -- gate: barriers pushed aside, cones out front, sign to the left
    barrier(m, f, -CONFIG.GATE_W / 2 + 3, d / 2 + 2.5, 15)
    barrier(m, f, CONFIG.GATE_W / 2 - 3, d / 2 + 2.5, -15)
    for _, cx in ipairs({ -6, -2, 2, 6 }) do
        cone(m, f, cx, d / 2 + 6 + rng:NextNumber(-0.6, 0.6))
    end
    local status = site.kind == "construction" and "UNDER CONSTRUCTION" or "UNDER REPAIR"
    sign(m, f, -(CONFIG.GATE_W / 2 + 10), d / 2 + 1.5, site.title, status)
    workLight(m, f, w / 2 - 6, d / 2 - 6)

    if site.kind == "construction" then
        crane(m, f, w / 2 - 12, -d / 2 + 12, rng:NextNumber(150, 210))
        cabin(m, f, -w / 2 + 11, -d / 2 + 7)
        mound(m, f, -w / 4, 2)
        mixer(m, f, 8, 6)
        materials(m, f, w / 5, -4)
    else
        scaffold(m, f, -w / 6, -d / 2 + 4, math.min(24, w / 3))
        materials(m, f, w / 5, 0)
        mound(m, f, -w / 4, 8)
        cone(m, f, w / 5 + 8, 8)
    end
    m.Parent = root
end

-- ─────────────────────────────────────────
-- RUN
-- ─────────────────────────────────────────

local recording = ChangeHistoryService:TryBeginRecording("BuildConstruction")

-- Unparent instead of Destroy so Ctrl+Z can bring the old build back
local old = workspace:FindFirstChild("ConstructionScenery")
if old then old.Parent = nil end

local root = Instance.new("Folder")
root.Name = "ConstructionScenery"
for i, site in ipairs(SITES) do
    buildSite(root, site, i)
end
root.Parent = workspace

if recording then
    ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

print(string.format("BuildConstruction: built %d parts and %d lights in %d sites in workspace.ConstructionScenery",
    partCount, lightCount, #SITES))

-- Rojo syncs this file to ServerStorage.Generators as a ModuleScript (see CLAUDE.md).
return true

-- BuildScrapVendor.lua
-- Run from the Studio command bar: require(game.ServerStorage.Generators.BuildScrapVendor:Clone())
-- Builds the scrap dealer's pitch into workspace.ScrapVendorScenery, on the
-- south sidewalk just outside the lobby's west arch: a cardboard box someone
-- lives in (dark inside), a shopping cart full of scrap, a crate counter with
-- a cardboard sign, a lantern, and optionally Rusty himself (CONFIG.SHOW_NPC).
-- Safe to re-run: it removes and rebuilds ScrapVendorScenery. Touches nothing else.
--
-- ScrapVendorService puts the "Buy Scrap" prompt on the VendorCounter part,
-- so keep that name.

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local Players = game:GetService("Players")

local CONFIG = {
    -- ground point in front of the box; the pitch faces -Z (the street)
    ORIGIN   = Vector3.new(254, 0, 18),
    SHOW_NPC = true,   -- false: nobody visible, just the box with the dark inside
    SEED     = 11,
}

local C = {
    cardboard  = Color3.fromRGB(176, 136, 88),
    cardDark   = Color3.fromRGB(140, 104, 64),
    inside     = Color3.fromRGB(14, 11, 9),
    tape       = Color3.fromRGB(196, 176, 140),
    wood       = Color3.fromRGB(122, 88, 56),
    metal      = Color3.fromRGB(96, 100, 106),
    rust       = Color3.fromRGB(124, 74, 48),
    tyre       = Color3.fromRGB(28, 28, 30),
    blanket    = Color3.fromRGB(70, 84, 64),
    lamp       = Color3.fromRGB(255, 190, 110),
    skin       = Color3.fromRGB(196, 150, 112),
    coat       = Color3.fromRGB(78, 84, 58),    -- olive army coat, so he does not blend into the box
    trousers   = Color3.fromRGB(52, 54, 58),
    beanie     = Color3.fromRGB(150, 44, 36),
    beard      = Color3.fromRGB(110, 106, 100),
}

local rng = Random.new(CONFIG.SEED)
local partCount = 0

-- ─────────────────────────────────────────
-- HELPERS (same style as the other generators)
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

local function deco(p)
    p.CanCollide = false
    p.CanQuery = false
    p.CanTouch = false
    return p
end

-- Handwritten text on one face of a part
local function scrawl(part, face, text, color, ppsd)
    local g = Instance.new("SurfaceGui")
    g.Face = face
    g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    g.PixelsPerStud = ppsd or 40
    g.LightInfluence = 0.6
    g.Parent = part
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Size = UDim2.fromScale(1, 1)
    t.Font = Enum.Font.PermanentMarker
    t.TextScaled = true
    t.TextColor3 = color
    t.Text = text
    t.Parent = g
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0.06, 0)
    pad.PaddingRight = UDim.new(0.06, 0)
    pad.PaddingTop = UDim.new(0.08, 0)
    pad.PaddingBottom = UDim.new(0.08, 0)
    pad.Parent = t
end

-- ─────────────────────────────────────────
-- PIECES
-- ─────────────────────────────────────────

-- A big appliance box lying on its side, open toward the street. Every wall
-- has a black inner skin, so the opening reads as a dark hole.
local function cardboardHome(root, f)
    local m = Instance.new("Model")
    m.Name = "CardboardBox"
    m.Parent = root
    local W, H, D, T = 7, 5, 7, 0.2   -- width, height, depth, wall thickness
    local cx, cz = 0, D / 2           -- opening at z = 0, back at z = D

    box(m, f, "Floor", cx, 0, cz, W, T, D, Enum.Material.Cardboard, C.cardboard)
    box(m, f, "Roof", cx, H - T, cz, W, T, D, Enum.Material.Cardboard, C.cardboard)
    box(m, f, "Left", cx - W / 2 + T / 2, 0, cz, T, H, D, Enum.Material.Cardboard, C.cardboard)
    box(m, f, "Right", cx + W / 2 - T / 2, 0, cz, T, H, D, Enum.Material.Cardboard, C.cardboard)
    box(m, f, "Back", cx, 0, D - T / 2, W, H, T, Enum.Material.Cardboard, C.cardboard)

    -- the dark inside: a thin black skin on each inner wall
    local i = 0.05
    box(m, f, "InFloor", cx, T, cz + 0.1, W - 2 * T, i, D - T - 0.2, Enum.Material.Fabric, C.inside)
    box(m, f, "InRoof", cx, H - T - i, cz + 0.1, W - 2 * T, i, D - T - 0.2, Enum.Material.Fabric, C.inside)
    box(m, f, "InLeft", cx - W / 2 + T + i / 2, T, cz + 0.1, i, H - 2 * T, D - T - 0.2, Enum.Material.Fabric, C.inside)
    box(m, f, "InRight", cx + W / 2 - T - i / 2, T, cz + 0.1, i, H - 2 * T, D - T - 0.2, Enum.Material.Fabric, C.inside)
    box(m, f, "InBack", cx, T, D - T - i / 2, W - 2 * T, H - 2 * T, i, Enum.Material.Fabric, C.inside)

    -- flaps: the top one sags over the opening, the side ones hang open
    local flapTop = makePart(m, "FlapTop",
        f * CFrame.new(cx, H - 0.15, -1.1) * CFrame.Angles(math.rad(-28), 0, 0),
        Vector3.new(W, T, 2.4), Enum.Material.Cardboard, C.cardDark)
    deco(flapTop)
    for _, side in ipairs({ -1, 1 }) do
        local flap = makePart(m, "FlapSide",
            f * CFrame.new(cx + side * (W / 2 + 0.6), H / 2, -0.4) * CFrame.Angles(0, math.rad(side * 55), 0),
            Vector3.new(T, H - 0.6, 2.2), Enum.Material.Cardboard, C.cardDark)
        deco(flap)
    end

    -- packing tape and a "THIS SIDE UP" printed the wrong way round
    box(m, f, "Tape", cx, H - 0.02, cz, 0.9, 0.04, D, Enum.Material.SmoothPlastic, C.tape)
    local label = box(m, f, "PrintedSide", cx + W / 2 + 0.01, 1.2, cz + 1, 0.02, 2.4, 4, Enum.Material.Cardboard, C.cardboard)
    deco(label)
    scrawl(label, Enum.NormalId.Right, "THIS SIDE UP", Color3.fromRGB(70, 50, 34), 30)
    label.Orientation = label.Orientation + Vector3.new(180, 0, 0)

    -- a blanket spilling out of the opening
    local blanket = box(m, f, "Blanket", cx - 1, T, 0.6, 3.4, 0.25, 3, Enum.Material.Fabric, C.blanket,
        CFrame.Angles(0, math.rad(12), 0))
    deco(blanket)
end

-- A shopping cart heaped with scrap
local function cart(root, f)
    local m = Instance.new("Model")
    m.Name = "ShoppingCart"
    m.Parent = root
    local turn = CFrame.Angles(0, math.rad(-20), 0)
    local cf = f * CFrame.new(-6.5, 0, 1.5) * turn

    for _, x in ipairs({ -1.1, 1.1 }) do
        for _, z in ipairs({ -1.6, 1.6 }) do
            local w = makePart(m, "Wheel", cf * CFrame.new(x, 0.35, z) * CFrame.Angles(0, 0, math.rad(90)),
                Vector3.new(0.3, 0.7, 0.7), Enum.Material.Rubber, C.tyre, "Part")
            w.Shape = Enum.PartType.Cylinder
        end
    end
    local function bar(name, offset, size)
        makePart(m, name, cf * CFrame.new(offset), size, Enum.Material.Metal, C.metal)
    end
    bar("Base", Vector3.new(0, 1.2, 0), Vector3.new(2.6, 0.15, 3.6))
    for _, x in ipairs({ -1.3, 1.3 }) do
        bar("Side", Vector3.new(x, 2.1, 0), Vector3.new(0.12, 1.8, 3.6))
        bar("Leg", Vector3.new(x, 0.75, 1.4), Vector3.new(0.12, 0.9, 0.12))
        bar("Leg", Vector3.new(x, 0.75, -1.4), Vector3.new(0.12, 0.9, 0.12))
    end
    bar("Front", Vector3.new(0, 2.1, -1.8), Vector3.new(2.6, 1.8, 0.12))
    bar("Back", Vector3.new(0, 2.1, 1.8), Vector3.new(2.6, 1.8, 0.12))
    bar("Handle", Vector3.new(0, 3.2, 2.2), Vector3.new(2.8, 0.15, 0.15))
    for _, side in ipairs({ -1, 1 }) do
        local wire = makePart(m, "Wire", cf * CFrame.new(side * 1.31, 2.1, 0), Vector3.new(0.04, 1.6, 3.4),
            Enum.Material.Metal, C.metal)
        wire.Transparency = 0.75
    end

    -- the heap: pipes, plates and gears in rust and steel
    for _ = 1, 14 do
        local size = Vector3.new(rng:NextNumber(0.4, 1.4), rng:NextNumber(0.2, 0.9), rng:NextNumber(0.4, 1.6))
        local spot = Vector3.new(rng:NextNumber(-0.9, 0.9), rng:NextNumber(1.5, 3.4), rng:NextNumber(-1.3, 1.3))
        local tilt = CFrame.Angles(rng:NextNumber(-0.8, 0.8), rng:NextNumber(0, 6.2), rng:NextNumber(-0.8, 0.8))
        local color = rng:NextNumber() < 0.6 and C.rust or C.metal
        local material = color == C.rust and Enum.Material.CorrodedMetal or Enum.Material.DiamondPlate
        deco(makePart(m, "Scrap", cf * CFrame.new(spot) * tilt, size, material, color))
    end
    local gear = makePart(m, "Gear", cf * CFrame.new(0.3, 3.7, 0.2) * CFrame.Angles(math.rad(70), 0, 0),
        Vector3.new(0.35, 1.6, 1.6), Enum.Material.CorrodedMetal, C.rust)
    gear.Shape = Enum.PartType.Cylinder
    deco(gear)
end

-- The counter: an upturned crate with the sign and a lantern on it.
-- The shop prompt goes on this part.
local function counter(root, f)
    local m = Instance.new("Model")
    m.Name = "Counter"
    m.Parent = root

    local crate = box(m, f, "VendorCounter", -1.5, 0, -2.6, 4, 2.6, 2.6, Enum.Material.WoodPlanks, C.wood,
        CFrame.Angles(0, math.rad(8), 0))

    -- cardboard sign leaning against the crate, facing the street
    local sign = makePart(m, "Sign",
        f * CFrame.new(-1.5, 1.4, -4.05) * CFrame.Angles(math.rad(-12), math.rad(8), 0),
        Vector3.new(3.6, 2.4, 0.08), Enum.Material.Cardboard, C.cardboard)
    deco(sign)
    scrawl(sign, Enum.NormalId.Front, "SCRAP\n4 SALE", Color3.fromRGB(30, 24, 20))

    -- a second sign on a stick, readable from down the street
    box(m, f, "Stick", 3.9, 0, -0.6, 0.2, 7.2, 0.2, Enum.Material.Wood, C.wood)
    local board = box(m, f, "StickSign", 3.9, 5.4, -0.75, 4.2, 2, 0.1, Enum.Material.Cardboard, C.cardboard,
        CFrame.Angles(0, 0, math.rad(-4)))
    deco(board)
    scrawl(board, Enum.NormalId.Front, "RUSTY'S\nSCRAP STASH", Color3.fromRGB(150, 40, 30))

    -- lantern
    local lantern = box(m, f, "Lantern", -2.6, 2.6, -2.4, 0.6, 0.9, 0.6, Enum.Material.Neon, C.lamp)
    deco(lantern)
    local light = Instance.new("PointLight")
    light.Color = C.lamp
    light.Range = 16
    light.Brightness = 1.6
    light.Shadows = true
    light.Parent = lantern

    -- a few things for sale on the crate
    for i = 1, 3 do
        local piece = box(m, f, "Wares", -1 + (i - 2) * 0.9, 2.6, -2.7, 0.6, 0.35, 0.8,
            Enum.Material.CorrodedMetal, C.rust, CFrame.Angles(0, rng:NextNumber(0, 6.2), 0))
        deco(piece)
    end
end

-- Rusty: a plain rig in a coat and beanie, anchored, no name tag.
-- Built from a HumanoidDescription (body colors only, no catalog items).
local function npc(root, f)
    local desc = Instance.new("HumanoidDescription")
    desc.HeadColor = C.skin
    desc.LeftArmColor = C.coat
    desc.RightArmColor = C.coat
    desc.TorsoColor = C.coat
    desc.LeftLegColor = C.trousers
    desc.RightLegColor = C.trousers

    local ok, rig = pcall(function()
        return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
    end)
    if not ok or not rig then
        warn("BuildScrapVendor: could not build the NPC (" .. tostring(rig) .. "); the box stands alone")
        return
    end

    rig.Name = "Rusty"
    local humanoid = rig:FindFirstChildOfClass("Humanoid")
    if humanoid then
        humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
        humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
    end
    for _, d in ipairs(rig:GetDescendants()) do
        if d:IsA("BasePart") then
            d.Anchored = true
            partCount += 1
        elseif d:IsA("Script") or d:IsA("LocalScript") then
            d:Destroy()
        end
    end

    -- stands beside the counter (clear of the box flaps) facing the street
    local hipHeight = humanoid and humanoid.HipHeight or 2
    local rootPart = rig:FindFirstChild("HumanoidRootPart")
    local rootHalf = rootPart and rootPart.Size.Y / 2 or 1
    rig:PivotTo(f * CFrame.new(-4.4, hipHeight + rootHalf, -2.4) * CFrame.Angles(0, math.rad(-15), 0))
    rig.Parent = root

    local head = rig:FindFirstChild("Head")
    if head then
        -- Roblox's built-in default face (ships with the client, no catalog item)
        if not head:FindFirstChildOfClass("Decal") then
            local face = Instance.new("Decal")
            face.Name = "face"
            face.Face = Enum.NormalId.Front
            face.Texture = "rbxasset://textures/face.png"
            face.Parent = head
        end
        local hat = makePart(rig, "Beanie", head.CFrame * CFrame.new(0, head.Size.Y * 0.42, 0),
            Vector3.new(head.Size.X * 1.08, head.Size.Y * 0.5, head.Size.Z * 1.08), Enum.Material.Fabric, C.beanie)
        deco(hat)
        local fold = makePart(rig, "BeanieFold", head.CFrame * CFrame.new(0, head.Size.Y * 0.2, 0),
            Vector3.new(head.Size.X * 1.14, head.Size.Y * 0.16, head.Size.Z * 1.14), Enum.Material.Fabric, C.beanie)
        deco(fold)
        local beard = makePart(rig, "Beard", head.CFrame * CFrame.new(0, -head.Size.Y * 0.38, -head.Size.Z * 0.45),
            Vector3.new(head.Size.X * 0.7, head.Size.Y * 0.26, 0.2), Enum.Material.Fabric, C.beard)
        deco(beard)
    end
end

-- ─────────────────────────────────────────
-- BUILD
-- ─────────────────────────────────────────

local recording = ChangeHistoryService:TryBeginRecording("BuildScrapVendor")

local old = workspace:FindFirstChild("ScrapVendorScenery")
if old then old:Destroy() end

local root = Instance.new("Folder")
root.Name = "ScrapVendorScenery"

local f = CFrame.new(CONFIG.ORIGIN)   -- default orientation: -Z faces the street

cardboardHome(root, f)
cart(root, f)
counter(root, f)
if CONFIG.SHOW_NPC then
    npc(root, f)
end

-- flattened cardboard around the pitch
for _ = 1, 5 do
    local mat = box(root, f, "FlatCardboard", rng:NextNumber(-6, 5), 0, rng:NextNumber(-3, 6),
        rng:NextNumber(1.6, 3), 0.06, rng:NextNumber(1.2, 2.4), Enum.Material.Cardboard, C.cardDark,
        CFrame.Angles(0, rng:NextNumber(0, 6.2), 0))
    deco(mat)
end

root.Parent = workspace

if recording then
    ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

print(string.format("BuildScrapVendor: %d parts in workspace.ScrapVendorScenery (NPC %s)",
    partCount, CONFIG.SHOW_NPC and "on" or "off"))

-- Rojo syncs this file to ServerStorage.Generators as a ModuleScript (see CLAUDE.md).
return true

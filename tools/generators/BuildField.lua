-- BuildField.lua
-- Run from the Studio command bar: require(game.ServerStorage.Generators.BuildField:Clone())
-- Builds the match
-- field's decoration into workspace.FieldScenery and restyles the floors.
-- Safe to re-run: it deletes and rebuilds FieldScenery each time.
--
-- What it touches outside FieldScenery (properties only, never size,
-- position or name, because gameplay code reads these parts):
--   workspace.Baseplate            ground of the whole world
--   workspace.SafeZone             Factory Evacuation zone (center strip)
--   workspace.PlotTemplate.Platform  the floor of every plot
--
-- Layout facts this relies on (see PlotConfig and CLAUDE.md):
--   fence at x +-203.5, z +-123.5; plots are 64 x 64 at x +-40, +-120 and
--   z +-40, so the gaps between plot columns are at x = -80, 0, 80; the
--   SafeZone is the 20-wide strip along z = 0.
-- Decor stays out of plots, the SafeZone, resource spawn points and the
-- power supplies, and every floor detail is non-colliding so nothing
-- trips players or bots.

local ChangeHistoryService = game:GetService("ChangeHistoryService")

local CONFIG = {
    floor = {
        world  = { material = Enum.Material.Ground,      color = Color3.fromRGB(122, 98, 70) },
        field  = { material = Enum.Material.Pavement,    color = Color3.fromRGB(186, 156, 116) },
        plot   = { material = Enum.Material.Brick,       color = Color3.fromRGB(128, 74, 56) },
        safe   = { material = Enum.Material.DiamondPlate, color = Color3.fromRGB(118, 122, 128) },
    },
    fieldSize   = Vector3.new(406, 1, 246),
    road        = { width = 12, material = Enum.Material.Asphalt, color = Color3.fromRGB(58, 56, 54) },
    roadLine    = Color3.fromRGB(214, 170, 40),
    stripeColor = Color3.fromRGB(230, 180, 30),
    stripeDark  = Color3.fromRGB(28, 28, 30),
    stripeStep  = 6,       -- length of each yellow (and each black) stripe
    columnsX    = { -80, 0, 80 },
    ringZ       = 88,      -- ring road centerline, north and south
    ringX       = 170,     -- ring road centerline, east and west
    lampZ       = 98,
    lampXs      = { -120, 0, 120 },
    junkPiles   = {
        Vector3.new(188, 0, -110), Vector3.new(-188, 0, -110),
        Vector3.new(188, 0, 110),  Vector3.new(-192, 0, 100),
        Vector3.new(-60, 0, -110), Vector3.new(60, 0, 112),
    },
    trucks = {
        { pos = Vector3.new(187, 0, 50),  yaw = 8 },
        { pos = Vector3.new(-187, 0, -55), yaw = 172 },
    },
    seed = 7,
}

local rng = Random.new(CONFIG.seed)

-- ─────────────────────────────────────────
-- HELPERS
-- ─────────────────────────────────────────

local function part(parent, name, size, cframe, material, color, props)
    local p = Instance.new("Part")
    p.Name = name
    p.Anchored = true
    p.Size = size
    p.CFrame = cframe
    p.Material = material
    p.Color = color
    p.TopSurface = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    if props then
        for k, v in pairs(props) do p[k] = v end
    end
    p.Parent = parent
    return p
end

-- Flat, non-colliding detail lying on the ground
local NO_COLLIDE = { CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }

local function decal(parent, name, sizeXZ : Vector2, topY : number, x, z, material, color, yaw, props)
    local thickness = 0.02
    local p = part(parent, name, Vector3.new(sizeXZ.X, thickness, sizeXZ.Y),
        CFrame.new(x, topY - thickness / 2, z) * CFrame.Angles(0, math.rad(yaw or 0), 0),
        material, color, NO_COLLIDE)
    if props then for k, v in pairs(props) do p[k] = v end end
    return p
end

-- A flat disc (cylinders lie along X, so roll them onto their side)
local function disc(parent, name, diameter, topY, x, z, material, color, props)
    local thickness = 0.02
    local p = part(parent, name, Vector3.new(thickness, diameter, diameter),
        CFrame.new(x, topY - thickness / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
        material, color, NO_COLLIDE)
    p.Shape = Enum.PartType.Cylinder
    if props then for k, v in pairs(props) do p[k] = v end end
    return p
end

local function folder(parent, name)
    local f = Instance.new("Folder")
    f.Name = name
    f.Parent = parent
    return f
end

-- Heights (Baseplate top is y = 0)
local FIELD_TOP = 0.05
local ROAD_TOP  = 0.11
local LINE_TOP  = 0.13
local PATCH_TOP = 0.07

-- ─────────────────────────────────────────
-- FLOORS
-- ─────────────────────────────────────────

local function restyle(target, style)
    if target and target:IsA("BasePart") then
        target.Material = style.material
        target.Color = style.color
    else
        warn("BuildField: missing part to restyle")
    end
end

local function buildFloors(root)
    restyle(workspace:FindFirstChild("Baseplate"), CONFIG.floor.world)
    restyle(workspace:FindFirstChild("SafeZone"), CONFIG.floor.safe)
    local template = workspace:FindFirstChild("PlotTemplate")
    restyle(template and template:FindFirstChild("Platform"), CONFIG.floor.plot)

    local size = CONFIG.fieldSize
    part(root, "FieldFloor", size, CFrame.new(0, FIELD_TOP - size.Y / 2, 0),
        CONFIG.floor.field.material, CONFIG.floor.field.color)

    -- ground detail: mud and gravel patches so the yard is not one color
    local patches = folder(root, "Patches")
    local kinds = {
        { Enum.Material.Mud,    Color3.fromRGB(78, 62, 48) },
        { Enum.Material.Pebble, Color3.fromRGB(120, 112, 100) },
        { Enum.Material.Ground, Color3.fromRGB(104, 88, 68) },
    }
    local spots = {
        Vector2.new(-185, -30), Vector2.new(185, 25), Vector2.new(-120, -108),
        Vector2.new(100, -105), Vector2.new(-100, 106), Vector2.new(140, 104),
        Vector2.new(-30, -104), Vector2.new(25, 102), Vector2.new(-185, 60),
        Vector2.new(185, -70),
    }
    for i, spot in ipairs(spots) do
        local kind = kinds[(i - 1) % #kinds + 1]
        decal(patches, "Patch", Vector2.new(rng:NextNumber(10, 18), rng:NextNumber(7, 12)),
            PATCH_TOP, spot.X, spot.Y, kind[1], kind[2], rng:NextNumber(0, 180))
    end
end

-- ─────────────────────────────────────────
-- SAFE ZONE HAZARD EDGES
-- ─────────────────────────────────────────

local function buildSafeZoneEdges(root)
    local zone = workspace:FindFirstChild("SafeZone")
    if not zone then return end
    local edges = folder(root, "SafeZoneEdges")
    local length = zone.Size.X
    local top = zone.Position.Y + zone.Size.Y / 2
    local stripeW = 1.5
    local step = CONFIG.stripeStep

    for _, side in ipairs({ -1, 1 }) do
        local z = zone.Position.Z + side * (zone.Size.Z / 2 - stripeW / 2)
        local base = zone.CFrame * CFrame.new(0, 0, z - zone.Position.Z)
        -- black base strip along the whole edge
        part(edges, "EdgeBase", Vector3.new(length, 0.02, stripeW),
            base + Vector3.new(0, top + 0.01 - zone.Position.Y, 0),
            Enum.Material.SmoothPlastic, CONFIG.stripeDark, NO_COLLIDE)
        -- yellow blocks every other step: yellow, black, yellow, black...
        local count = math.floor(length / (step * 2))
        for i = 0, count - 1 do
            local x = -length / 2 + step * 2 * i + step / 2
            part(edges, "Stripe", Vector3.new(step, 0.02, stripeW),
                base * CFrame.new(x, top + 0.03 - zone.Position.Y, 0),
                Enum.Material.SmoothPlastic, CONFIG.stripeColor, NO_COLLIDE)
        end
    end
end

-- ─────────────────────────────────────────
-- WALKWAYS (idea 1)
-- ─────────────────────────────────────────

local function road(parent, center : Vector3, alongX : boolean, length : number)
    local w = CONFIG.road.width
    local size = alongX and Vector3.new(length, 0.06, w) or Vector3.new(w, 0.06, length)
    part(parent, "Road", size, CFrame.new(center.X, ROAD_TOP - 0.03, center.Z),
        CONFIG.road.material, CONFIG.road.color, NO_COLLIDE)
    -- yellow edge lines
    for _, side in ipairs({ -1, 1 }) do
        local offset = side * (w / 2 - 0.5)
        local lineSize = alongX and Vector3.new(length, 0.02, 0.4) or Vector3.new(0.4, 0.02, length)
        local pos = alongX and Vector3.new(center.X, LINE_TOP - 0.01, center.Z + offset)
            or Vector3.new(center.X + offset, LINE_TOP - 0.01, center.Z)
        part(parent, "EdgeLine", lineSize, CFrame.new(pos), Enum.Material.SmoothPlastic, CONFIG.roadLine, NO_COLLIDE)
    end
end

local function buildWalkways(root)
    local roads = folder(root, "Walkways")
    local w = CONFIG.road.width
    local ringZ, ringX = CONFIG.ringZ, CONFIG.ringX

    -- ring road: north and south across the field, east and west sides
    -- split around the SafeZone (z -10..10) so they do not cover it
    for _, side in ipairs({ -1, 1 }) do
        road(roads, Vector3.new(0, 0, side * ringZ), true, ringX * 2 + w)
        local sideLength = ringZ - w / 2 - 10
        local sideCenter = 10 + sideLength / 2
        for _, zSign in ipairs({ -1, 1 }) do
            road(roads, Vector3.new(side * ringX, 0, zSign * sideCenter), false, sideLength)
        end
    end

    -- the three lanes between plot columns, from the SafeZone to the ring
    for _, x in ipairs(CONFIG.columnsX) do
        local length = ringZ - w / 2 - 10
        local center = 10 + length / 2
        for _, zSign in ipairs({ -1, 1 }) do
            road(roads, Vector3.new(x, 0, zSign * center), false, length)
        end
    end

    -- manholes, puddles and oil stains on the asphalt
    local details = folder(root, "RoadDetails")
    local top = LINE_TOP + 0.005
    local manholes = { {-80, -88}, {80, 88}, {0, -50}, {170, -40}, {-170, 40}, {-80, 50} }
    for _, m in ipairs(manholes) do
        disc(details, "Manhole", 4, top, m[1], m[2], Enum.Material.DiamondPlate, Color3.fromRGB(88, 70, 56))
    end
    local puddles = { {40, -88}, {-130, 88}, {80, -40}, {-170, -60}, {170, 70} }
    for _, p in ipairs(puddles) do
        decal(details, "Puddle", Vector2.new(rng:NextNumber(5, 8), rng:NextNumber(3, 5)), top, p[1], p[2],
            Enum.Material.Glass, Color3.fromRGB(46, 56, 66), rng:NextNumber(0, 180),
            { Transparency = 0.25, Reflectance = 0.25 })
    end
    local oil = { {-40, 88}, {120, -88}, {0, 60}, {-80, -30}, {170, 20}, {-120, -88} }
    for _, o in ipairs(oil) do
        disc(details, "OilStain", rng:NextNumber(2.5, 4.5), top, o[1], o[2],
            Enum.Material.SmoothPlastic, Color3.fromRGB(24, 22, 22), { Transparency = 0.35 })
    end
end

-- ─────────────────────────────────────────
-- FIRE BARREL (light source, part of idea 5)
-- ─────────────────────────────────────────

local function fireBarrel(parent, position : Vector3)
    local barrel = part(parent, "FireBarrel", Vector3.new(3.4, 2.6, 2.6),
        CFrame.new(position + Vector3.new(0, 1.7, 0)) * CFrame.Angles(0, 0, math.rad(90)),
        Enum.Material.CorrodedMetal, Color3.fromRGB(96, 58, 40))
    barrel.Shape = Enum.PartType.Cylinder

    local fire = Instance.new("Fire")
    fire.Size = 4
    fire.Heat = 7
    fire.Color = Color3.fromRGB(255, 130, 40)
    fire.SecondaryColor = Color3.fromRGB(255, 60, 20)
    fire.Parent = barrel

    local light = Instance.new("PointLight")
    light.Color = Color3.fromRGB(255, 150, 70)
    light.Range = 22
    light.Brightness = 2
    light.Shadows = false
    light.Parent = barrel
    return barrel
end

-- ─────────────────────────────────────────
-- JUNK PILES (idea 3)
-- ─────────────────────────────────────────

local RUST   = { Color3.fromRGB(110, 62, 40), Color3.fromRGB(86, 70, 58), Color3.fromRGB(70, 74, 70) }
local WOOD   = Color3.fromRGB(110, 84, 58)

local function junkPile(parent, center : Vector3)
    local pile = Instance.new("Model")
    pile.Name = "JunkPile"
    pile.Parent = parent

    local function spot(radius)
        local a = rng:NextNumber(0, math.pi * 2)
        local r = rng:NextNumber(0, radius)
        return center + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
    end

    -- scrap heap: a few tilted wedges and sheets
    for _ = 1, 3 do
        local p = spot(2.5)
        part(pile, "Scrap", Vector3.new(rng:NextNumber(4, 7), rng:NextNumber(2, 4), rng:NextNumber(4, 7)),
            CFrame.new(p + Vector3.new(0, 1, 0)) * CFrame.Angles(math.rad(rng:NextNumber(-20, 20)),
                math.rad(rng:NextNumber(0, 360)), math.rad(rng:NextNumber(-20, 20))),
            Enum.Material.CorrodedMetal, RUST[rng:NextInteger(1, #RUST)])
    end
    for _ = 1, 2 do
        local p = spot(4)
        part(pile, "Sheet", Vector3.new(6, 0.3, 4),
            CFrame.new(p + Vector3.new(0, 1.6, 0)) * CFrame.Angles(math.rad(rng:NextNumber(25, 55)),
                math.rad(rng:NextNumber(0, 360)), 0),
            Enum.Material.CorrodedMetal, RUST[rng:NextInteger(1, #RUST)])
    end
    -- barrels, one knocked over
    for i = 1, 3 do
        local p = spot(5)
        local standing = i < 3
        local cf = standing
            and CFrame.new(p + Vector3.new(0, 1.6, 0)) * CFrame.Angles(0, 0, math.rad(90))
            or CFrame.new(p + Vector3.new(0, 1.2, 0)) * CFrame.Angles(0, math.rad(rng:NextNumber(0, 360)), 0)
        local barrel = part(pile, "Barrel", Vector3.new(3.2, 2.4, 2.4), cf,
            Enum.Material.Metal, RUST[rng:NextInteger(1, #RUST)])
        barrel.Shape = Enum.PartType.Cylinder
    end
    -- crates
    for _ = 1, 2 do
        local p = spot(5)
        local s = rng:NextNumber(2.5, 3.5)
        part(pile, "Crate", Vector3.new(s, s, s),
            CFrame.new(p + Vector3.new(0, s / 2, 0)) * CFrame.Angles(0, math.rad(rng:NextNumber(0, 90)), 0),
            Enum.Material.WoodPlanks, WOOD)
    end
    -- tires lying flat
    for _ = 1, 2 do
        local p = spot(5)
        local tire = part(pile, "Tire", Vector3.new(0.9, 3, 3),
            CFrame.new(p + Vector3.new(0, 0.45, 0)) * CFrame.Angles(0, 0, math.rad(90)),
            Enum.Material.Rubber, Color3.fromRGB(30, 30, 32))
        tire.Shape = Enum.PartType.Cylinder
    end

    -- the fire barrel sits on the side facing the field
    local inward = Vector3.new(-math.sign(center.X), 0, -math.sign(center.Z)) * 6
    fireBarrel(pile, center + inward)
end

local function burntTruck(parent, position : Vector3, yaw : number)
    local truck = Instance.new("Model")
    truck.Name = "BurntTruck"
    truck.Parent = parent
    local base = CFrame.new(position) * CFrame.Angles(0, math.rad(yaw), 0)
    local burnt = Color3.fromRGB(46, 40, 36)
    local rust  = Color3.fromRGB(96, 56, 38)

    part(truck, "Chassis", Vector3.new(7, 1, 18), base * CFrame.new(0, 1.6, 0), Enum.Material.CorrodedMetal, burnt)
    part(truck, "Cab", Vector3.new(7, 5, 5), base * CFrame.new(0, 4.6, -6) * CFrame.Angles(0, 0, math.rad(3)),
        Enum.Material.CorrodedMetal, rust)
    part(truck, "Windshield", Vector3.new(6, 2, 0.2), base * CFrame.new(0, 6, -8.6),
        Enum.Material.Glass, Color3.fromRGB(20, 20, 22), { Transparency = 0.4 })
    part(truck, "Bed", Vector3.new(7, 2.4, 11), base * CFrame.new(0, 3.3, 2.5) * CFrame.Angles(math.rad(-4), 0, 0),
        Enum.Material.CorrodedMetal, burnt)
    for _, w in ipairs({ { -3.6, -6 }, { 3.6, -6 }, { -3.6, 5 }, { 3.6, 5 } }) do
        local wheel = part(truck, "Wheel", Vector3.new(1.2, 3, 3), base * CFrame.new(w[1], 1.3, w[2]),
            Enum.Material.Rubber, Color3.fromRGB(26, 26, 28))
        wheel.Shape = Enum.PartType.Cylinder
    end
    -- one wheel missing: the truck sags on that corner
    truck:FindFirstChild("Wheel"):Destroy()
end

local function buildJunk(root)
    local junk = folder(root, "Junk")
    for _, center in ipairs(CONFIG.junkPiles) do
        junkPile(junk, center)
    end
    for _, t in ipairs(CONFIG.trucks) do
        burntTruck(junk, t.pos, t.yaw)
    end
end

-- ─────────────────────────────────────────
-- STREET LAMPS (idea 5)
-- ─────────────────────────────────────────

local function streetLamp(parent, base : Vector3, facing : number)
    local lamp = Instance.new("Model")
    lamp.Name = "StreetLamp"
    lamp.Parent = parent
    local iron = Color3.fromRGB(40, 42, 46)

    part(lamp, "Foot", Vector3.new(1.6, 1, 1.6), CFrame.new(base + Vector3.new(0, 0.5, 0)), Enum.Material.Metal, iron)
    part(lamp, "Pole", Vector3.new(0.6, 14, 0.6), CFrame.new(base + Vector3.new(0, 7.5, 0)), Enum.Material.Metal, iron)
    -- arm reaches out over the road (facing = -1 or 1 along z)
    part(lamp, "Arm", Vector3.new(0.4, 0.4, 4), CFrame.new(base + Vector3.new(0, 14.2, facing * 2)), Enum.Material.Metal, iron)
    local head = part(lamp, "Head", Vector3.new(1.4, 0.8, 1.4), CFrame.new(base + Vector3.new(0, 13.6, facing * 3.8)),
        Enum.Material.Neon, Color3.fromRGB(255, 196, 130))

    local light = Instance.new("SpotLight")
    light.Face = Enum.NormalId.Bottom
    light.Angle = 110
    light.Range = 32
    light.Brightness = 2
    light.Color = Color3.fromRGB(255, 196, 130)
    light.Shadows = false
    light.Parent = head
end

local function buildLamps(root)
    local lamps = folder(root, "Lamps")
    for _, side in ipairs({ -1, 1 }) do
        for _, x in ipairs(CONFIG.lampXs) do
            -- lamps stand on the outer side of the ring road, arm toward it
            streetLamp(lamps, Vector3.new(x, FIELD_TOP, side * CONFIG.lampZ), -side)
        end
    end
end

-- ─────────────────────────────────────────
-- RUN
-- ─────────────────────────────────────────

local recording = ChangeHistoryService:TryBeginRecording("BuildField")

local old = workspace:FindFirstChild("FieldScenery")
if old then old:Destroy() end

local root = Instance.new("Folder")
root.Name = "FieldScenery"

buildFloors(root)
buildSafeZoneEdges(root)
buildWalkways(root)
buildJunk(root)
buildLamps(root)

root.Parent = workspace

if recording then
    ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

local count = 0
for _, d in ipairs(root:GetDescendants()) do
    if d:IsA("BasePart") then count += 1 end
end
print("BuildField: built " .. count .. " parts in workspace.FieldScenery")

-- Rojo syncs this file to ServerStorage.Generators as a ModuleScript, so it can be
-- run from the command bar with: require(game.ServerStorage.Generators.BuildField:Clone())
-- (Clone, because require caches a module and would not run it a second time.)
return true

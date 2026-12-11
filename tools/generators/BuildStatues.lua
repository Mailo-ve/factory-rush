--[[
    BuildStatues.lua  (run from the Studio command bar, Edit mode)

    Generates placeholder statue models into ReplicatedStorage.StatueModels,
    one per entry in StatueConfig (names must match each statue's `model`).
    Built from plain parts so they cost nothing to make and load fast; swap
    in nicer models later by dropping a Model with the same name into the
    folder (the script leaves any model it did not generate alone).

    WHAT IT TOUCHES
      Creates : ReplicatedStorage.StatueModels (if missing)
      Replaces: only models in that folder tagged with the attribute
                GeneratedBy = "BuildStatues"
      Never deletes anything it did not create.

    Each model: built at the origin, faces -Z (the plot's front), base on
    y = 0, PrimaryPart = "Base". StatueSpawnService places it by its
    bounding box, so exact origins do not matter.
]]

local ReplicatedStorage    = game:GetService("ReplicatedStorage")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local TAG = "BuildStatues"

----------------------------------------------------------------------
-- PALETTE
----------------------------------------------------------------------
local C = {
    steel     = Color3.fromRGB(112, 114, 120),
    darkSteel = Color3.fromRGB(58, 60, 66),
    soot      = Color3.fromRGB(38, 36, 35),
    rust      = Color3.fromRGB(138, 78, 44),
    copper    = Color3.fromRGB(184, 115, 51),
    brass     = Color3.fromRGB(190, 150, 70),
    gold      = Color3.fromRGB(255, 196, 60),
    brick     = Color3.fromRGB(112, 56, 40),
    slate     = Color3.fromRGB(78, 80, 88),
    ember     = Color3.fromRGB(255, 120, 40),
    green     = Color3.fromRGB(90, 230, 120),
    blue      = Color3.fromRGB(120, 200, 255),
}
local M = Enum.Material

----------------------------------------------------------------------
-- HELPERS
----------------------------------------------------------------------
local function part(model, name, size, cf, color, material, shape)
    local p = Instance.new("Part")
    p.Name          = name
    p.Size          = size
    p.CFrame        = cf
    p.Color         = color
    p.Material      = material or M.Metal
    p.Anchored      = true
    p.TopSurface    = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    if shape then p.Shape = shape end
    p.Parent = model
    return p
end

local function at(x, y, z) return CFrame.new(x, y, z) end

-- Roblox cylinders run along their local X axis; these turn that axis
local UP    = CFrame.Angles(0, 0, math.rad(90))   -- axis along Y (a disc lying flat)
local FRONT = CFrame.Angles(0, math.rad(90), 0)   -- axis along Z (a wheel facing the front)

local function ball(model, name, d, cf, color, material)
    return part(model, name, Vector3.new(d, d, d), cf, color, material, Enum.PartType.Ball)
end

local function cyl(model, name, length, d, cf, color, material)
    return part(model, name, Vector3.new(length, d, d), cf, color, material, Enum.PartType.Cylinder)
end

-- A beam between two points
local function segment(model, name, from, to, thick, color, material)
    local len = (to - from).Magnitude
    return part(model, name, Vector3.new(thick, thick, len), CFrame.lookAt((from + to) / 2, to), color, material)
end

-- A gear: a disc plus teeth around its rim. cf's local X axis is the axle.
local function gear(model, name, cf, radius, thickness, teeth, color, material)
    cyl(model, name, thickness, radius * 2, cf, color, material)
    for i = 1, teeth do
        local a = (i / teeth) * math.pi * 2
        part(model, name .. "Tooth", Vector3.new(thickness, 0.7, 0.7),
            cf * CFrame.Angles(a, 0, 0) * CFrame.new(0, radius + 0.25, 0), color, material)
    end
end

local function newModel(name)
    local m = Instance.new("Model")
    m.Name = name
    m:SetAttribute("GeneratedBy", TAG)
    local base = part(m, "Base", Vector3.new(5, 0.8, 5), at(0, 0.4, 0), C.darkSteel, M.DiamondPlate)
    m.PrimaryPart = base
    return m
end

----------------------------------------------------------------------
-- STATUES
----------------------------------------------------------------------
local builders = {}

-- Common: a riveted worker robot
builders.RivetRob = function(m)
    part(m, "LegL", Vector3.new(1.1, 2.4, 1.2), at(-0.75, 2.0, 0), C.rust)
    part(m, "LegR", Vector3.new(1.1, 2.4, 1.2), at(0.75, 2.0, 0), C.rust)
    part(m, "Torso", Vector3.new(3, 2.6, 1.8), at(0, 4.5, 0), C.rust, M.CorrodedMetal)
    for _, x in ipairs({ -1.15, 1.15 }) do
        for _, y in ipairs({ 3.5, 5.5 }) do
            ball(m, "Rivet", 0.35, at(x, y, -0.92), C.steel)
        end
    end
    part(m, "ArmL", Vector3.new(0.9, 2.4, 0.9), at(-2.0, 4.3, 0), C.steel)
    part(m, "ArmR", Vector3.new(0.9, 2.4, 0.9), at(2.0, 4.3, 0), C.steel)
    part(m, "Head", Vector3.new(2, 1.6, 1.6), at(0, 6.6, 0), C.steel)
    part(m, "Visor", Vector3.new(1.6, 0.4, 0.1), at(0, 6.75, -0.82), C.ember, M.Neon)
    part(m, "Antenna", Vector3.new(0.2, 1, 0.2), at(0, 7.9, 0), C.darkSteel)
    ball(m, "AntennaTip", 0.4, at(0, 8.5, 0), C.ember, M.Neon)
end

-- Common: a gargoyle crouched on a smoking chimney
builders.ChimneyGargoyle = function(m)
    part(m, "Chimney", Vector3.new(2.6, 3.5, 2.6), at(0, 2.55, 0), C.brick, M.Brick)
    part(m, "ChimneyCap", Vector3.new(3.0, 0.4, 3.0), at(0, 4.5, 0), C.soot, M.Concrete)
    part(m, "Body", Vector3.new(1.8, 1.6, 2.0), at(0, 5.5, 0.1), C.slate, M.Slate)
    part(m, "Head", Vector3.new(1.3, 1.1, 1.2), at(0, 6.35, -0.9), C.slate, M.Slate)
    ball(m, "EyeL", 0.28, at(-0.3, 6.45, -1.52), C.ember, M.Neon)
    ball(m, "EyeR", 0.28, at(0.3, 6.45, -1.52), C.ember, M.Neon)
    part(m, "HornL", Vector3.new(0.2, 0.8, 0.2), at(-0.45, 7.1, -0.8) * CFrame.Angles(0, 0, 0.4), C.soot)
    part(m, "HornR", Vector3.new(0.2, 0.8, 0.2), at(0.45, 7.1, -0.8) * CFrame.Angles(0, 0, -0.4), C.soot)
    part(m, "WingL", Vector3.new(0.2, 2.2, 1.8), at(-1.3, 6.3, 0.3) * CFrame.Angles(0, 0, 0.45), C.soot, M.Slate)
    part(m, "WingR", Vector3.new(0.2, 2.2, 1.8), at(1.3, 6.3, 0.3) * CFrame.Angles(0, 0, -0.45), C.soot, M.Slate)
    part(m, "ClawL", Vector3.new(0.4, 0.4, 0.6), at(-0.6, 4.85, -1.1), C.soot)
    part(m, "ClawR", Vector3.new(0.4, 0.4, 0.6), at(0.6, 4.85, -1.1), C.soot)
end

-- Uncommon: a column with a harvester rotor and green fuel tanks
builders.HarvesterIdol = function(m)
    part(m, "Column", Vector3.new(1.8, 4.2, 1.8), at(0, 2.9, 0), C.darkSteel)
    cyl(m, "TankL", 2.6, 1, at(-1.45, 2.1, 0) * UP, C.green, M.Glass)
    cyl(m, "TankR", 2.6, 1, at(1.45, 2.1, 0) * UP, C.green, M.Glass)
    gear(m, "Rotor", at(0, 6.2, 0) * FRONT, 1.8, 0.6, 10, C.steel)
    ball(m, "Hub", 1.0, at(0, 6.2, -0.4), C.green, M.Neon)
    for i = 1, 3 do
        local a = (i / 3) * math.pi * 2
        segment(m, "Blade", Vector3.new(0, 6.2, -0.45),
            Vector3.new(math.cos(a) * 1.6, 6.2 + math.sin(a) * 1.6, -0.45), 0.35, C.copper)
    end
end

-- Uncommon: an assembly arm reaching forward with its claw
builders.AssemblerIdol = function(m)
    cyl(m, "Turret", 1.4, 3, at(0, 1.5, 0) * UP, C.darkSteel)
    local shoulder = Vector3.new(0, 2.6, 0.4)
    local elbow    = Vector3.new(0, 5.8, 0.9)
    local wrist    = Vector3.new(0, 6.6, -1.6)
    segment(m, "LowerArm", shoulder, elbow, 0.9, C.brass)
    segment(m, "UpperArm", elbow, wrist, 0.7, C.brass)
    ball(m, "Shoulder", 1.2, CFrame.new(shoulder), C.green, M.Neon)
    ball(m, "Elbow", 1.0, CFrame.new(elbow), C.steel)
    ball(m, "Wrist", 0.8, CFrame.new(wrist), C.green, M.Neon)
    segment(m, "FingerL", wrist, wrist + Vector3.new(-0.5, -0.9, -0.6), 0.3, C.steel)
    segment(m, "FingerR", wrist, wrist + Vector3.new(0.5, -0.9, -0.6), 0.3, C.steel)
end

-- Uncommon: an anvil under a glowing drop press
builders.FabricatorIdol = function(m)
    part(m, "AnvilFoot", Vector3.new(2.2, 0.6, 1.4), at(0, 1.1, 0), C.darkSteel)
    part(m, "AnvilWaist", Vector3.new(1.3, 1.0, 1.0), at(0, 1.9, 0), C.darkSteel)
    part(m, "AnvilTop", Vector3.new(2.8, 0.9, 1.4), at(0, 2.85, 0), C.steel)
    part(m, "AnvilHorn", Vector3.new(1.2, 0.5, 0.8), at(-1.9, 2.95, 0), C.steel)
    part(m, "PillarL", Vector3.new(0.5, 5.4, 0.5), at(-1.9, 3.5, 0.5), C.copper)
    part(m, "PillarR", Vector3.new(0.5, 5.4, 0.5), at(1.9, 3.5, 0.5), C.copper)
    part(m, "Crossbar", Vector3.new(4.3, 0.7, 0.9), at(0, 6.5, 0.5), C.copper)
    part(m, "Piston", Vector3.new(0.6, 1.6, 0.6), at(0, 5.4, 0.1), C.steel)
    part(m, "PressHead", Vector3.new(1.4, 0.5, 1.0), at(0, 4.5, 0.1), C.green, M.Neon)
    gear(m, "Flywheel", at(2.55, 5.6, 0.5), 0.9, 0.4, 8, C.brass)
end

-- Uncommon: the foreman, hard hat on, wrench in hand
builders.FoundryForeman = function(m)
    part(m, "LegL", Vector3.new(1.0, 2.4, 1.2), at(-0.65, 2.0, 0), C.darkSteel)
    part(m, "LegR", Vector3.new(1.0, 2.4, 1.2), at(0.65, 2.0, 0), C.darkSteel)
    part(m, "Torso", Vector3.new(2.8, 2.7, 1.6), at(0, 4.55, 0), C.copper)
    part(m, "Apron", Vector3.new(2.2, 2.6, 0.12), at(0, 4.2, -0.86), C.soot, M.Fabric)
    part(m, "ArmL", Vector3.new(0.9, 2.5, 0.9), at(-1.85, 4.45, 0), C.copper)
    part(m, "ArmR", Vector3.new(0.9, 2.5, 0.9), at(1.85, 4.45, -0.2), C.copper)
    ball(m, "Head", 1.5, at(0, 6.55, 0), C.copper)
    cyl(m, "HatDome", 0.7, 1.7, at(0, 7.2, 0) * UP, C.gold, M.SmoothPlastic)
    cyl(m, "HatBrim", 0.15, 2.4, at(0, 6.9, 0) * UP, C.gold, M.SmoothPlastic)
    part(m, "HatLamp", Vector3.new(0.4, 0.35, 0.15), at(0, 7.15, -0.85), C.ember, M.Neon)
    part(m, "WrenchHandle", Vector3.new(0.4, 4.2, 0.4), at(2.45, 4.6, -0.6), C.steel)
    part(m, "WrenchHeadL", Vector3.new(0.4, 0.9, 0.4), at(2.1, 7.0, -0.6), C.steel)
    part(m, "WrenchHeadR", Vector3.new(0.4, 0.9, 0.4), at(2.8, 7.0, -0.6), C.steel)
end

-- Rare: a giant upright cog on a stand
builders.LuckyCog = function(m)
    segment(m, "LegL", Vector3.new(-1.8, 0.8, 0.4), Vector3.new(-0.2, 4.4, 0.4), 0.6, C.darkSteel)
    segment(m, "LegR", Vector3.new(1.8, 0.8, 0.4), Vector3.new(0.2, 4.4, 0.4), 0.6, C.darkSteel)
    gear(m, "Cog", at(0, 4.6, 0) * FRONT, 2.4, 0.8, 12, C.brass)
    cyl(m, "Ring", 0.9, 3.0, at(0, 4.6, -0.05) * FRONT, C.darkSteel)
    ball(m, "Core", 1.4, at(0, 4.6, -0.4), C.blue, M.Neon)
end

-- Rare: a Tesla coil figure crowned with a charged orb
builders.TeslaSentinel = function(m)
    cyl(m, "Column", 5.2, 1.2, at(0, 3.4, 0) * UP, C.darkSteel)
    cyl(m, "Coil1", 0.3, 2.6, at(0, 2.2, 0) * UP, C.copper)
    cyl(m, "Coil2", 0.3, 2.2, at(0, 3.4, 0) * UP, C.copper)
    cyl(m, "Coil3", 0.3, 1.8, at(0, 4.6, 0) * UP, C.copper)
    cyl(m, "Collar", 0.6, 3.2, at(0, 6.1, 0) * UP, C.steel)
    ball(m, "Orb", 1.8, at(0, 7.3, 0), C.blue, M.Neon)
    for _, x in ipairs({ -1, 1 }) do
        segment(m, "Prong", Vector3.new(x * 0.6, 6.1, 0), Vector3.new(x * 2.0, 7.4, 0), 0.25, C.steel)
        ball(m, "ProngTip", 0.45, at(x * 2.0, 7.4, 0), C.blue, M.Neon)
    end
end

-- Legendary: stacked golden gears under a crown
builders.GildedGearIdol = function(m)
    gear(m, "LowerGear", at(0, 1.2, 0) * UP, 2.0, 0.6, 12, C.gold, M.Foil)
    gear(m, "MidGear", at(0, 1.9, 0) * UP, 1.4, 0.6, 9, C.brass, M.Foil)
    part(m, "Spine", Vector3.new(1.0, 2.0, 1.0), at(0, 3.0, 0), C.brass, M.Foil)
    gear(m, "FaceGear", at(0, 5.2, 0) * FRONT, 1.9, 0.7, 12, C.gold, M.Foil)
    ball(m, "Heart", 1.2, at(0, 5.2, -0.45), C.gold, M.Neon)
    for i = 1, 6 do
        local a = (i / 6) * math.pi * 2
        part(m, "CrownSpike", Vector3.new(0.35, 0.9, 0.35),
            at(math.cos(a) * 0.9, 7.85, math.sin(a) * 0.9), C.gold, M.Neon)
    end
    cyl(m, "CrownBand", 0.4, 2.2, at(0, 7.4, 0) * UP, C.gold, M.Foil)
end

-- Bot statue: a junk robot of mismatched scrap
builders.ScrapBot = function(m)
    cyl(m, "LegL", 2.2, 0.9, at(-0.7, 1.9, 0) * UP, C.rust, M.CorrodedMetal)
    part(m, "LegR", Vector3.new(0.9, 2.2, 1.0), at(0.7, 1.9, 0), C.steel)
    cyl(m, "Barrel", 2.6, 2.4, at(0, 4.3, 0) * UP, C.rust, M.CorrodedMetal)
    part(m, "Plate", Vector3.new(1.4, 1.0, 0.15), at(0.3, 4.4, -1.22) * CFrame.Angles(0, 0, 0.15), C.steel, M.DiamondPlate)
    part(m, "Head", Vector3.new(1.6, 1.2, 1.4), at(0.2, 6.25, 0) * CFrame.Angles(0, 0, -0.18), C.steel)
    ball(m, "Eye", 0.5, at(0.45, 6.35, -0.72), C.blue, M.Neon)
    part(m, "EyePatch", Vector3.new(0.5, 0.3, 0.1), at(-0.25, 6.4, -0.72), C.soot)
    segment(m, "Arm", Vector3.new(-1.2, 5.0, 0), Vector3.new(-2.0, 3.3, -0.6), 0.45, C.darkSteel)
    segment(m, "Claw", Vector3.new(-2.0, 3.3, -0.6), Vector3.new(-1.7, 2.9, -1.1), 0.3, C.steel)
    segment(m, "Antenna", Vector3.new(0.2, 6.85, 0), Vector3.new(0.8, 7.9, 0.2), 0.15, C.darkSteel)
    ball(m, "AntennaTip", 0.35, at(0.8, 7.9, 0.2), C.ember, M.Neon)
end

----------------------------------------------------------------------
-- RUN
----------------------------------------------------------------------
local recording = ChangeHistoryService:TryBeginRecording("BuildStatues")

local folder = ReplicatedStorage:FindFirstChild("StatueModels")
if not folder then
    folder = Instance.new("Folder")
    folder.Name = "StatueModels"
    folder.Parent = ReplicatedStorage
end

local built, skipped, parts = {}, {}, 0
for name, build in pairs(builders) do
    local existing = folder:FindFirstChild(name)
    if existing and existing:GetAttribute("GeneratedBy") ~= TAG then
        table.insert(skipped, name)   -- a hand-made model: leave it
    else
        if existing then existing:Destroy() end
        local m = newModel(name)
        build(m)
        m.Parent = folder
        parts += #m:GetChildren()
        table.insert(built, name)
    end
end

if recording then
    ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

table.sort(built)
print("BuildStatues: built " .. #built .. " models (" .. parts .. " parts): " .. table.concat(built, ", "))
if #skipped > 0 then
    print("BuildStatues: kept hand-made models: " .. table.concat(skipped, ", "))
end

-- Rojo syncs this file to ServerStorage.Generators as a ModuleScript, so it can be
-- run from the command bar with: require(game.ServerStorage.Generators.BuildStatues:Clone())
return true

-- MuseumService.lua
-- Owns: the Machine Museum exhibits (machine models on plinths and their placards)
-- At server start it clones every machine from ServerStorage.MachineModels onto
-- the museum's plinths in each stage (Stock, upgrade A, upgrade B) and writes
-- the placard text from MachineConfig and UpgradeConfig, so a balance change
-- updates the museum by itself.
-- Display only: no prompts, no income, nothing that grants value.
-- Does not: build the hall (tools/generators/BuildMuseum.lua does, into workspace.MuseumScenery)
--
-- What it reads from MuseumScenery.Exhibits (all made by BuildMuseum.lua):
--   Exhibit folders with attributes MachineType and Stage ("Stock", "A", "B"),
--     each holding parts named Plinth, Trim and Placard
--   RowSign parts with attribute MachineType
--   one IntroSign part

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage     = game:GetService("ServerStorage")

local MachineConfig     = require(ReplicatedStorage.Shared.Config.MachineConfig)
local UpgradeConfig     = require(ReplicatedStorage.Shared.Config.UpgradeConfig)
local MachineLookConfig = require(ReplicatedStorage.Shared.Config.MachineLookConfig)
local MachineLook       = require(ReplicatedStorage.Shared.Util.MachineLook)

local MuseumService = {}

-- ─────────────────────────────────────────
-- STYLE (visual only; matches the lobby signs)
-- ─────────────────────────────────────────

local FONT_TITLE = Enum.Font.Oswald
local FONT_BODY  = Enum.Font.GothamMedium

local PLATE_COLOR = Color3.fromRGB(24, 24, 28)
local TEXT_COLOR  = Color3.fromRGB(235, 228, 210)
local SUB_COLOR   = Color3.fromRGB(170, 165, 150)
local STOCK_COLOR = Color3.fromRGB(196, 120, 70)    -- rust, for the stock exhibit

local PIXELS_PER_STUD = 60

-- ─────────────────────────────────────────
-- TEXT (built from config)
-- ─────────────────────────────────────────

local function formatMoney(amount : number) : string
    local s = tostring(math.floor(amount))
    -- insert commas from the right: 10000 -> 10,000
    local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return "$" .. formatted:gsub("^,", "")
end

-- What a machine does before any upgrade, written from its MachineConfig entry
local function stockEffect(machineType : string) : string
    local def = MachineConfig[machineType]
    local lines = {}
    if def.baseIncome > 0 then
        table.insert(lines, "Earns " .. def.baseIncome .. " per tick.")
    else
        table.insert(lines, "Earns nothing on its own.")
    end
    if def.harvesterMultiplier then
        table.insert(lines, "All your Harvesters earn " .. def.harvesterMultiplier .. "x.")
    end
    if def.compoundRate then
        table.insert(lines, "Adds " .. math.floor(def.compoundRate * 100 + 0.5)
            .. "% of your income every tick.")
    end
    return table.concat(lines, " ")
end

local function otherBranch(branch : string) : string
    return if branch == "A" then "B" else "A"
end

-- { title, tag, body, footer, accent } for one exhibit
local function placardText(machineType : string, stage : string)
    local def = MachineConfig[machineType]
    if stage == "Stock" then
        return {
            title  = string.upper(machineType),
            tag    = "STOCK  |  " .. formatMoney(def.cost) .. "  |  MAX " .. def.maxCopies,
            body   = stockEffect(machineType),
            footer = "Upgrade it in a match: press F on the machine.",
            accent = STOCK_COLOR,
        }
    end

    local upgrade = UpgradeConfig[machineType]
    local branchDef = upgrade[stage]
    return {
        title  = string.upper(branchDef.name),
        tag    = "UPGRADE " .. stage .. "  |  " .. formatMoney(upgrade.cost) .. " PER MACHINE",
        body   = branchDef.description .. ".",
        footer = "Picking " .. stage .. " locks " .. otherBranch(stage)
            .. " for the rest of the match.",
        accent = MachineLookConfig.BRANCH_ACCENT[stage],
    }
end

-- ─────────────────────────────────────────
-- GUI HELPERS
-- ─────────────────────────────────────────

local function label(parent : Instance, name : string, text : string, font : Enum.Font,
    color : Color3, y : number, height : number, maxSize : number) : TextLabel
    local l = Instance.new("TextLabel")
    l.Name = name
    l.BackgroundTransparency = 1
    l.Position = UDim2.fromScale(0, y)
    l.Size = UDim2.fromScale(1, height)
    l.Font = font
    l.Text = text
    l.TextColor3 = color
    l.TextScaled = true
    l.TextWrapped = true
    l.Parent = parent
    -- TextScaled, but never larger than maxSize, so short lines don't balloon
    local cap = Instance.new("UITextSizeConstraint")
    cap.MaxTextSize = maxSize
    cap.Parent = l
    return l
end

-- A dark plate on the part's face, with an accent border.
-- LightInfluence 0 keeps it readable in the dusk fog (same as the lobby signs).
-- Face Back is the part's +Z side; BuildMuseum turns that side toward visitors.
local function plate(part : BasePart, accent : Color3) : Frame
    local old = part:FindFirstChild("MuseumText")
    if old then old:Destroy() end

    local gui = Instance.new("SurfaceGui")
    gui.Name = "MuseumText"
    gui.Face = Enum.NormalId.Back
    gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    gui.PixelsPerStud = PIXELS_PER_STUD
    gui.LightInfluence = 0
    gui.Brightness = 1.3
    gui.Parent = part

    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromScale(1, 1)
    frame.BackgroundColor3 = PLATE_COLOR
    frame.BorderSizePixel = 0
    frame.Parent = gui

    local stroke = Instance.new("UIStroke")
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Color = accent
    stroke.Thickness = 6
    stroke.Parent = frame

    local pad = Instance.new("UIPadding")
    pad.PaddingLeft, pad.PaddingRight = UDim.new(0.05, 0), UDim.new(0.05, 0)
    pad.PaddingTop, pad.PaddingBottom = UDim.new(0.07, 0), UDim.new(0.07, 0)
    pad.Parent = frame
    return frame
end

local function writePlacard(part : BasePart, t)
    local f = plate(part, t.accent)
    label(f, "Title",  t.title,  FONT_TITLE, t.accent,   0.00, 0.26, 60)
    label(f, "Tag",    t.tag,    FONT_BODY,  SUB_COLOR,  0.27, 0.13, 22)
    label(f, "Body",   t.body,   FONT_BODY,  TEXT_COLOR, 0.43, 0.38, 26)
    label(f, "Footer", t.footer, FONT_BODY,  SUB_COLOR,  0.84, 0.16, 18)
end

local function writeSign(part : BasePart, title : string, subtitle : string, accent : Color3)
    local f = plate(part, accent)
    label(f, "Title",    title,    FONT_TITLE, accent,    0.00, 0.62, 90)
    label(f, "Subtitle", subtitle, FONT_BODY,  SUB_COLOR, 0.66, 0.34, 30)
end

-- ─────────────────────────────────────────
-- EXHIBITS
-- ─────────────────────────────────────────

local function placeMachine(exhibit : Instance, machineType : string, stage : string)
    local plinth = exhibit:FindFirstChild("Plinth")
    local models = ServerStorage:FindFirstChild("MachineModels")
    local template = models and models:FindFirstChild(machineType)
    if not plinth or not template or not template.PrimaryPart then
        warn("MuseumService: cannot place " .. machineType .. " " .. stage
            .. " (missing plinth, model, or PrimaryPart)")
        return
    end

    local old = exhibit:FindFirstChild("Machine")
    if old then old:Destroy() end

    local model = template:Clone()
    model.Name = "Machine"
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") then
            d.Anchored = true
        elseif d:IsA("ProximityPrompt") or d:IsA("Script") then
            d:Destroy()
        end
    end

    -- Same placement rule as MachineSpawnService: PrimaryPart sits on top
    local yaw = math.rad(exhibit:GetAttribute("Yaw") or 0)
    local top = plinth.CFrame * CFrame.new(0, plinth.Size.Y / 2 + model.PrimaryPart.Size.Y / 2, 0)
    model:PivotTo(top * CFrame.Angles(0, yaw, 0))

    MachineLook.setEffectTierVisible(model, "Spark", false)
    MachineLook.setEffectTierVisible(model, "Damage", false)
    if stage ~= "Stock" then
        MachineLook.applyUpgrade(model, stage)
    end
    model.Parent = exhibit
end

local function setupExhibit(exhibit : Instance)
    local machineType = exhibit:GetAttribute("MachineType")
    local stage = exhibit:GetAttribute("Stage")
    if not MachineConfig[machineType] or not (stage == "Stock" or stage == "A" or stage == "B") then
        warn("MuseumService: bad exhibit attributes on " .. exhibit:GetFullName())
        return
    end

    placeMachine(exhibit, machineType, stage)

    local t = placardText(machineType, stage)
    local placard = exhibit:FindFirstChild("Placard")
    if placard then writePlacard(placard, t) end

    -- The thin strip around the plinth shows the stage color, like the machine
    local trim = exhibit:FindFirstChild("Trim")
    if trim then
        trim.Color = t.accent
        trim.Material = if stage == "Stock" then Enum.Material.CorrodedMetal else Enum.Material.Neon
    end
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

function MuseumService.init()
    local hall = workspace:FindFirstChild("MuseumScenery")
    local exhibits = hall and hall:FindFirstChild("Exhibits")
    if not exhibits then
        -- Not an error: the place may not have the museum built yet
        warn("MuseumService: workspace.MuseumScenery.Exhibits not found, museum skipped")
        return
    end

    for _, child in ipairs(exhibits:GetChildren()) do
        -- Only exhibits have a Stage; row signs also carry MachineType
        if child:GetAttribute("Stage") then
            setupExhibit(child)
        elseif child.Name == "RowSign" then
            local machineType = child:GetAttribute("MachineType")
            local def = MachineConfig[machineType]
            if def then
                writeSign(child, string.upper(machineType) .. " LINE",
                    "TIER " .. def.tier .. "  |  STOCK, UPGRADE A, UPGRADE B", TEXT_COLOR)
            end
        elseif child.Name == "IntroSign" then
            writeSign(child, "HOW MACHINES EVOLVE",
                "Each machine type gets one upgrade per match: A or B. Choose well.",
                STOCK_COLOR)
        end
    end
end

return MuseumService

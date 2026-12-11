-- StatueHallService.lua
-- Owns: the Statue Hall exhibits (statues on pedestals, their placards, the
--       hall's signs) and the shop prompt on the hall counter
-- At server start it places every statue players can buy (StatueConfig.STATUES
-- minus the bots' statue) on the hall's pedestals, rarest on the dais, and
-- writes the placards from the config, so a new statue shows up by itself.
-- Display only: the counter prompt opens the same shop as the lobby kiosk
-- (StatueService.attachShopPrompt); buying stays in StatueService.
-- Does not: build the hall (tools/generators/BuildStatueHall.lua does, into
--           workspace.StatueHallScenery)
--
-- What it reads from StatueHallScenery.Exhibits (all made by the generator):
--   Slot folders, each with Pedestal, Trim and Placard parts, and either the
--     attribute Slot (wall pedestals, filled in order) or Featured = true (dais)
--   BackSign, CounterSign and ShopCounter parts

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local StatueConfig = require(ReplicatedStorage.Shared.Config.StatueConfig)
local StatueModel  = require(ReplicatedStorage.Shared.Util.StatueModel)

local StatueService = require(ServerScriptService.Server.Services.StatueService)
local SignPlate     = require(ServerScriptService.Server.Util.SignPlate)

local StatueHallService = {}

local EMPTY_COLOR = Color3.fromRGB(90, 88, 84)
local SIGN_ACCENT = Color3.fromRGB(214, 170, 90)   -- warm brass, the hall's color

-- ─────────────────────────────────────────
-- ORDER
-- ─────────────────────────────────────────

-- Statues players can own, in rarity order (config order within a rarity)
local function displayList()
    local rank = {}
    for i, rarity in ipairs(StatueConfig.RARITY_ORDER) do rank[rarity] = i end
    local list = {}
    for i, def in ipairs(StatueConfig.STATUES) do
        if def.id ~= StatueConfig.BOT_STATUE_ID then
            table.insert(list, { def = def, order = i })
        end
    end
    table.sort(list, function(a, b)
        local ra, rb = rank[a.def.rarity] or 0, rank[b.def.rarity] or 0
        if ra ~= rb then return ra < rb end
        return a.order < b.order
    end)
    local defs = {}
    for _, entry in ipairs(list) do table.insert(defs, entry.def) end
    return defs
end

-- ─────────────────────────────────────────
-- SLOTS
-- ─────────────────────────────────────────

local function placeStatue(slot : Instance, def)
    local pedestal = slot:FindFirstChild("Pedestal")
    if not pedestal then
        warn("StatueHallService: slot without a Pedestal in " .. slot:GetFullName())
        return
    end

    local old = slot:FindFirstChild("Statue")
    if old then old:Destroy() end

    local model = StatueModel.create(def)
    model.Name = "Statue"
    -- ScaleTo resizes every part, offset and effect in the model together
    model:ScaleTo(StatueConfig.HALL_SCALE)
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") then
            d.Anchored = true
        elseif d:IsA("ProximityPrompt") or d:IsA("Script") then
            d:Destroy()
        end
    end

    -- Same rule as StatueSpawnService: the bounding box sits on the pedestal
    -- top, facing the pedestal's front (-Z, which the generator turns to the aisle)
    local boxCFrame, boxSize = model:GetBoundingBox()
    local pivotFromBox = boxCFrame:ToObjectSpace(model:GetPivot())
    local targetBox = pedestal.CFrame * CFrame.new(0, pedestal.Size.Y / 2 + boxSize.Y / 2, 0)
    model:PivotTo(targetBox * pivotFromBox)
    model.Parent = slot
end

local function fillSlot(slot : Instance, def)
    local placard = slot:FindFirstChild("Placard")
    local trim = slot:FindFirstChild("Trim")
    if not def then
        -- Spare pedestal: room for statues added later
        if placard then
            SignPlate.writePlacard(placard, {
                title = "COMING SOON", tag = "", accent = EMPTY_COLOR,
                body = "A new statue will stand here.", footer = "",
            })
        end
        return
    end

    placeStatue(slot, def)
    local style = StatueModel.getStyle(def)
    if placard then
        SignPlate.writePlacard(placard, {
            title  = string.upper(def.name),
            tag    = string.upper(def.rarity) .. "  |  " .. def.cost .. " " .. string.upper(StatueConfig.CURRENCY_ID),
            body   = def.description .. ".",
            footer = "Buy it at the counter or the lobby kiosk.",
            accent = style.color,
        })
    end
    if trim then
        trim.Color = style.color
        trim.Material = if style.glow then Enum.Material.Neon else Enum.Material.Metal
    end
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

function StatueHallService.init()
    local hall = workspace:FindFirstChild("StatueHallScenery")
    local exhibits = hall and hall:FindFirstChild("Exhibits")
    if not exhibits then
        -- Not an error: the place may not have the hall built yet
        warn("StatueHallService: workspace.StatueHallScenery.Exhibits not found, hall skipped")
        return
    end

    local wallSlots, featuredSlots = {}, {}
    for _, child in ipairs(exhibits:GetChildren()) do
        if child:GetAttribute("Featured") then
            table.insert(featuredSlots, child)
        elseif child:GetAttribute("Slot") then
            table.insert(wallSlots, child)
        end
    end
    table.sort(wallSlots, function(a, b) return a:GetAttribute("Slot") < b:GetAttribute("Slot") end)

    -- The rarest statues go on the dais, the rest along the walls in order
    local defs = displayList()
    local featuredDefs = {}
    for _ = 1, math.min(#featuredSlots, #defs) do
        table.insert(featuredDefs, 1, table.remove(defs))
    end
    for i, slot in ipairs(featuredSlots) do fillSlot(slot, featuredDefs[i]) end
    for i, slot in ipairs(wallSlots) do fillSlot(slot, defs[i]) end
    if #defs > #wallSlots then
        warn(string.format("StatueHallService: %d statues but only %d wall pedestals; add pedestals in BuildStatueHall",
            #defs, #wallSlots))
    end

    local backSign = exhibits:FindFirstChild("BackSign")
    if backSign then
        SignPlate.writeSign(backSign, "THE STATUE HALL",
            "One statue stands on your plot each match and gives a small bonus. Buy them with Scrap.",
            SIGN_ACCENT)
    end
    local counterSign = exhibits:FindFirstChild("CounterSign")
    if counterSign then
        SignPlate.writeSign(counterSign, "STATUE SHOP", "Browse and buy with Scrap", SIGN_ACCENT)
    end
    local counter = exhibits:FindFirstChild("ShopCounter")
    if counter and counter:IsA("BasePart") then
        StatueService.attachShopPrompt(counter, StatueConfig.HALL_SHOP_TEXT)
    end
end

return StatueHallService

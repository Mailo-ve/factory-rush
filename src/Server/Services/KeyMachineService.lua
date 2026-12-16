-- KeyMachineService.lua
-- Owns: each plot's key machine — the in-world device players use keys
--       on — including its prompt text and what using it does
-- Exposes: init, setupForPlayer, removePlayer
-- Doesn't know what any key does — ItemConfig's effect field says that.
-- Any ItemConfig entry with usedAt = "KeyMachine" works here.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ItemConfig = require(ReplicatedStorage.Shared.Config.ItemConfig)
local PlotConfig  = require(ReplicatedStorage.Shared.Config.PlotConfig)
local AnalyticsLogger = require(ServerScriptService.Server.Services.AnalyticsLogger)
local PlayerMilestones = require(ServerScriptService.Server.Services.PlayerMilestones)

local function getInventoryService()
    return require(ServerScriptService.Server.Services.InventoryService)
end
local function getNotificationService()
    return require(ServerScriptService.Server.Services.NotificationService)
end
local function getEventManager()
    return require(ServerScriptService.Server.Managers.EventManager)
end

local KeyMachineService = {}

local KEY_MACHINE_PART = "KeyMachine"   -- the Part inside PlotTemplate
local KEY_MACHINE_USE   = "KeyMachine"   -- matches ItemConfig's usedAt

local NUMBER_WORDS = { "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten" }

local machines = {}   -- [userId] = { prompt = ProximityPrompt }

-- effect.type → function(effect) returning true if it worked
local EFFECT_HANDLERS = {
    triggerRandomEvent = function()
        return getEventManager().triggerRandomEvent()
    end,
    triggerEvent = function(effect)
        return getEventManager().triggerEvent(effect.eventId)
    end,
}

local function formatKeyCount(count : number) : string
    if count <= 0 then return "No Keys" end
    local word = NUMBER_WORDS[count] or tostring(count)
    return word .. (count == 1 and " Key" or " Keys")
end

-- Item names usable at the key machine, in the order they get consumed
local function getKeyItems() : {string}
    local names = {}
    for itemName, item in pairs(ItemConfig) do
        if item.usedAt == KEY_MACHINE_USE then
            table.insert(names, itemName)
        end
    end
    table.sort(names, function(a, b)
        local orderA, orderB = ItemConfig[a].sortOrder, ItemConfig[b].sortOrder
        if orderA ~= orderB then return orderA < orderB end
        return a < b
    end)
    return names
end

local function getTotalKeys(player : Player) : number
    local Inventory = getInventoryService()
    local total      = 0
    for _, itemName in ipairs(getKeyItems()) do
        total += Inventory.getItemCount(player, itemName)
    end
    return total
end

local function refresh(player : Player)
    local machine = machines[player.UserId]
    if machine and machine.prompt.Parent then
        machine.prompt.ObjectText = formatKeyCount(getTotalKeys(player))
    end
end

local function onTriggered(triggeringPlayer : Player, owner : Player)
    local Notify = getNotificationService()

    if triggeringPlayer ~= owner then
        Notify.notify(triggeringPlayer, "This isn't your key machine.", "error")
        return
    end

    local Inventory = getInventoryService()

    local itemName = nil
    for _, name in ipairs(getKeyItems()) do
        if Inventory.getItemCount(owner, name) > 0 then
            itemName = name
            break
        end
    end

    if not itemName then
        Notify.notify(owner, "You have no Keys!", "error")
        return
    end

    local effect  = ItemConfig[itemName].effect
    local handler = EFFECT_HANDLERS[effect.type]
    if not handler then
        warn("KeyMachineService: no handler for effect type: " .. tostring(effect.type))
        return
    end

    -- Consume first so a double-trigger can't spend one key twice,
    -- then refund if the effect couldn't actually happen
    if not Inventory.consumeItem(owner, itemName) then return end

    if handler(effect) then
        AnalyticsLogger.keyUsed(owner, effect.type)
        PlayerMilestones.fire("keyUsed", owner)
    else
        Inventory.grantItem(owner, itemName, 1)
        Notify.notify(owner, "The key machine isn't responding right now.", "error")
    end
end

-- Where the prompt sits. The machine may be a single part or a Model. A Model
-- has no position of its own unless it has a PrimaryPart, and a prompt
-- parented to one without it never shows, so the prompt goes on an
-- Attachment (an invisible point on a part) in the middle of the machine.
local function createPromptHost(machine : Instance) : Attachment?
    local part, center = nil, nil
    if machine:IsA("BasePart") then
        part, center = machine, machine.CFrame
    elseif machine:IsA("Model") then
        part = machine.PrimaryPart or machine:FindFirstChildWhichIsA("BasePart", true)
        center = machine:GetBoundingBox()
    end
    if not part then return nil end

    local host = Instance.new("Attachment")
    host.Name   = "PromptPoint"
    host.CFrame = part.CFrame:ToObjectSpace(center)
    host.Parent = part
    return host
end

-- Creates the key machine's prompt on a freshly spawned plot
function KeyMachineService.setupForPlayer(player : Player, plotModel : Model)
    local part = plotModel:FindFirstChild(KEY_MACHINE_PART)
    if not part then
        warn("KeyMachineService: no " .. KEY_MACHINE_PART .. " found in plot for " .. player.DisplayName)
        return
    end

    local host = createPromptHost(part)
    if not host then
        warn("KeyMachineService: " .. KEY_MACHINE_PART .. " has no parts to put the prompt on")
        return
    end

    local prompt                 = Instance.new("ProximityPrompt")
    prompt.Name                   = "KeyMachinePrompt"
    prompt.ActionText              = "Insert Key"
    prompt.ObjectText               = formatKeyCount(getTotalKeys(player))
    prompt.KeyboardKeyCode           = Enum.KeyCode.E
    prompt.MaxActivationDistance      = PlotConfig.KEY_MACHINE_PROMPT_DISTANCE
    prompt.HoldDuration                = PlotConfig.KEY_MACHINE_HOLD_DURATION
    prompt.RequiresLineOfSight          = false
    prompt.Parent                         = host

    prompt.Triggered:Connect(function(triggeringPlayer : Player)
        onTriggered(triggeringPlayer, player)
    end)

    machines[player.UserId] = { prompt = prompt }
end

function KeyMachineService.removePlayer(player : Player)
    machines[player.UserId] = nil
end

-- Registers the listener that keeps prompt text current. Call once at boot.
function KeyMachineService.init()
    getInventoryService().onChanged(function(player : Player)
        refresh(player)
    end)
end

return KeyMachineService
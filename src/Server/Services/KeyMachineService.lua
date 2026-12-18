-- KeyMachineService.lua
-- Owns: each plot's key machine — the in-world device players use keys
--       on — including its prompt text and what using it does
-- Exposes: init, setupForPlayer, removePlayer, sendState, useKey,
--          useKeyFromWindow, freeze, overclock
-- With PvP on (SabotageConfig.ENABLED) the prompt opens the Key Machine
-- window (ChaosConsoleController); requests come back through
-- KeyMachineEventHandler. With PvP off it uses the next key straight away.
-- Doesn't know what any key does — ItemConfig's effect field says that.
-- Any ItemConfig entry with usedAt = "KeyMachine" works here.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ItemConfig = require(ReplicatedStorage.Shared.Config.ItemConfig)
local PlotConfig  = require(ReplicatedStorage.Shared.Config.PlotConfig)
local SabotageConfig = require(ReplicatedStorage.Shared.Config.SabotageConfig)
local KeyMachineEvent = ReplicatedStorage.Shared.RemoteEvents.KeyMachineEvent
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
local function getSabotageService()
    return require(ServerScriptService.Server.Services.SabotageService)
end
local function getOverclockService()
    return require(ServerScriptService.Server.Services.OverclockService)
end

local KeyMachineService = {}

local KEY_MACHINE_PART = "KeyMachine"   -- the Part inside PlotTemplate
local KEY_MACHINE_USE   = "KeyMachine"   -- matches ItemConfig's usedAt

local NUMBER_WORDS = { "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten" }

local machines = {}   -- [userId] = { prompt = ProximityPrompt, host = Attachment }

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
    if machine and machine.prompt.Parent and not SabotageConfig.ENABLED then
        machine.prompt.ObjectText = formatKeyCount(getTotalKeys(player))
    end
end

-- Uses one key. itemName picks which; nil uses the first one they own.
-- Returns true if a key was used.
function KeyMachineService.useKey(owner : Player, itemName : string?) : boolean
    local Notify    = getNotificationService()
    local Inventory = getInventoryService()

    if itemName == nil then
        for _, name in ipairs(getKeyItems()) do
            if Inventory.getItemCount(owner, name) > 0 then
                itemName = name
                break
            end
        end
    end

    if not itemName or Inventory.getItemCount(owner, itemName) <= 0 then
        Notify.notify(owner, "You have no Keys!", "error")
        return false
    end

    local effect  = ItemConfig[itemName].effect
    local handler = EFFECT_HANDLERS[effect.type]
    if not handler then
        warn("KeyMachineService: no handler for effect type: " .. tostring(effect.type))
        return false
    end

    -- Consume first so a double-trigger can't spend one key twice,
    -- then refund if the effect couldn't actually happen
    if not Inventory.consumeItem(owner, itemName) then return false end

    if handler(effect) then
        AnalyticsLogger.keyUsed(owner, effect.type)
        PlayerMilestones.fire("keyUsed", owner)
        return true
    end
    Inventory.grantItem(owner, itemName, 1)
    Notify.notify(owner, "The key machine isn't responding right now.", "error")
    return false
end

-- True when the player stands at their own key machine. Window requests
-- check this, so the window only works where the prompt is.
local function isAtMachine(player : Player) : boolean
    local machine   = machines[player.UserId]
    local character = player.Character
    local root      = character and character:FindFirstChild("HumanoidRootPart")
    if not machine or not machine.host.Parent or not root then return false end
    return (root.Position - machine.host.WorldPosition).Magnitude <= SabotageConfig.KEY_MACHINE_RANGE
end

-- Sends the window everything it shows. open: also open the window.
function KeyMachineService.sendState(player : Player, open : boolean?)
    if not machines[player.UserId] then return end
    local Inventory = getInventoryService()
    local Sabotage  = getSabotageService()

    local keys = {}
    for _, itemName in ipairs(getKeyItems()) do
        local item = ItemConfig[itemName]
        table.insert(keys, {
            id          = itemName,
            name        = item.name,
            description = item.description,
            count       = Inventory.getItemCount(player, itemName),
        })
    end

    KeyMachineEvent:FireClient(player, {
        action   = "STATE",
        open     = open == true,
        keys     = keys,
        cooldown = Sabotage.getCooldownLeft(player),
        breakCooldown = Sabotage.getCooldownLeft(player, "BREAK"),
        lock     = Sabotage.getLockLeft(),
        targets  = Sabotage.getTargets(player),
        overclock = getOverclockService().getState(player),
    })
end

-- A USE_KEY request from the window
function KeyMachineService.useKeyFromWindow(player : Player, itemName : string)
    if not isAtMachine(player) then
        getNotificationService().notify(player, "Stand at your " .. SabotageConfig.CONSOLE_NAME .. " to use it.", "error")
        return
    end
    if KeyMachineService.useKey(player, itemName) then
        getNotificationService().notify(player, "Key used. Brace yourself!", "info")
    end
    KeyMachineService.sendState(player)
end

-- A FREEZE request from the window
function KeyMachineService.freeze(player : Player, targetUserId : number, machineType : string)
    if not SabotageConfig.ENABLED then return end
    if not isAtMachine(player) then
        getNotificationService().notify(player, "Stand at your " .. SabotageConfig.CONSOLE_NAME .. " to use it.", "error")
        return
    end
    local ok, reason = getSabotageService().freeze(player, targetUserId, machineType)
    if not ok then
        getNotificationService().notify(player, reason or "Can't freeze right now", "error")
    end
    KeyMachineService.sendState(player)
end

-- An OVERCLOCK request from the window (one of their own machine types)
function KeyMachineService.overclock(player : Player, machineType : string)
    if not SabotageConfig.ENABLED then return end
    if not isAtMachine(player) then
        getNotificationService().notify(player, "Stand at your " .. SabotageConfig.CONSOLE_NAME .. " to use it.", "error")
        return
    end
    local ok, reason = getOverclockService().start(player, machineType)
    if not ok then
        getNotificationService().notify(player, reason or "Can't overclock right now", "error")
    end
    KeyMachineService.sendState(player)
end

local function onTriggered(triggeringPlayer : Player, owner : Player)
    if triggeringPlayer ~= owner then
        getNotificationService().notify(triggeringPlayer, "This isn't your key machine.", "error")
        return
    end
    if SabotageConfig.ENABLED then
        KeyMachineService.sendState(owner, true)
    else
        KeyMachineService.useKey(owner)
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
    prompt.ActionText              = SabotageConfig.ENABLED and "Open" or "Insert Key"
    -- with PvP on it is the Chaos Console (keys, Freeze); the key count moves into its window
    prompt.ObjectText               = SabotageConfig.ENABLED and SabotageConfig.CONSOLE_NAME
        or formatKeyCount(getTotalKeys(player))
    prompt.KeyboardKeyCode           = Enum.KeyCode.E
    prompt.MaxActivationDistance      = PlotConfig.KEY_MACHINE_PROMPT_DISTANCE
    prompt.HoldDuration                = PlotConfig.KEY_MACHINE_HOLD_DURATION
    prompt.RequiresLineOfSight          = false
    prompt.Parent                         = host

    prompt.Triggered:Connect(function(triggeringPlayer : Player)
        onTriggered(triggeringPlayer, player)
    end)

    machines[player.UserId] = { prompt = prompt, host = host }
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
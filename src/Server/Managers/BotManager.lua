-- BotManager.lua
-- Owns: the bot roster for the current match and every decision bots make
-- Exposes: getFillCount, createBots, startBots, stopBots, clearBots, getBots,
--          beginEvacuation, endEvacuation
-- Coordinates: MachineService (the same build/upgrade/service calls a
--              player's RemoteEvent ends up in), BotAvatarService (bodies),
--              ParticipantService (so other services can look bots up)
-- Does not: start or end matches, touch GameState, save data, or change
--           money directly. A bot can only do what a player can do.
--
-- How a bot plays: every few seconds (its strategy's thinkInterval) it
-- picks ONE action: repair a worn machine, or the next affordable step of
-- its build order. Its body walks to that pad, then the action runs
-- through MachineService, which re-checks money and pad state exactly as
-- it does for a player's request.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BotConfig         = require(ReplicatedStorage.Shared.Config.BotConfig)
local MatchConfig       = require(ReplicatedStorage.Shared.Config.MatchConfig)
local MachineConfig     = require(ReplicatedStorage.Shared.Config.MachineConfig)
local MaintenanceConfig = require(ReplicatedStorage.Shared.Config.MaintenanceConfig)
local OverdriveConfig   = require(ReplicatedStorage.Shared.Config.OverdriveConfig)
local PadState          = require(ReplicatedStorage.Shared.State.PadState)

local ParticipantService = require(ServerScriptService.Server.Services.ParticipantService)
local BotAvatarService   = require(ServerScriptService.Server.Services.BotAvatarService)

-- Lazy getters: these modules (indirectly) require MatchManager, which
-- requires BotManager, so a top-level require here would be circular
local function getMachineService()
    return require(ServerScriptService.Server.Services.MachineService)
end
local function getEconomyService()
    return require(ServerScriptService.Server.Services.EconomyService)
end
local function getPadService()
    return require(ServerScriptService.Server.Services.PadService)
end
local function getPlotManager()
    return require(ServerScriptService.Server.Managers.PlotManager)
end
local function getOverdriveService()
    return require(ServerScriptService.Server.Services.OverdriveService)
end
local function getPlotSetup()
    return require(ServerScriptService.Server.Services.PlotSetup)
end

local BotManager = {}

-- ─────────────────────────────────────────
-- PRIVATE STATE
-- ─────────────────────────────────────────

local bots       = {}   -- array of bot tables in the current match
local loopThread = nil
local nextBotId  = 0    -- counts down: -1, -2, ... unique for the whole server session
local rng        = Random.new()

-- ─────────────────────────────────────────
-- PRIVATE HELPERS
-- ─────────────────────────────────────────

-- Turns { {"BUILD", "Harvester", 3}, ... } into one step per action
local function expandBuildOrder(order)
    local steps = {}
    for _, entry in ipairs(order) do
        for _ = 1, entry[3] or 1 do
            table.insert(steps, { action = entry[1], machineType = entry[2] })
        end
    end
    return steps
end

local function newBot(index : number)
    nextBotId -= 1
    local names        = BotConfig.NAMES
    local name         = names[((index - 1) % #names) + 1]
    local rotation     = BotConfig.STRATEGY_ROTATION
    local strategyName = rotation[((index - 1) % #rotation) + 1]
    local strategy     = BotConfig.STRATEGIES[strategyName]

    return {
        UserId       = nextBotId,
        Name         = name,
        DisplayName  = BotConfig.NAME_PREFIX .. name,
        IsBot        = true,

        strategyName = strategyName,
        strategy     = strategy,
        steps        = expandBuildOrder(strategy.buildOrder),
        stepIndex    = 1,
        active       = false,
        busy         = false,   -- true while walking to / acting on a pad
        evacuating   = false,   -- true during Factory Evacuation; no building meanwhile
        nextThinkAt  = 0,
    }
end

local function scheduleNextThink(bot)
    local range = bot.strategy.thinkInterval
    bot.nextThinkAt = os.clock() + rng:NextNumber(range[1], range[2])
end

local function getPadPart(bot, padId : string) : BasePart?
    local plotId    = getPlotManager().getPlotForPlayer(bot)
    local plotModel = plotId and getPlotSetup().getPlotModel(plotId)
    return plotModel and plotModel:FindFirstChild(padId)
end

-- Lowest-efficiency ACTIVE pad that is due for servicing, or nil
local function findRepair(bot)
    local pads = getPadService().getPlayerPads(bot)
    if not pads then return nil end

    local worstId, worstEff = nil, math.huge
    for padId, record in pairs(pads) do
        if record.state == PadState.ACTIVE then
            local broken = record.efficiency <= MaintenanceConfig.BREAKDOWN_EFFICIENCY
            if (broken or record.efficiency < bot.strategy.repairBelow) and record.efficiency < worstEff then
                worstId, worstEff = padId, record.efficiency
            end
        end
    end
    if worstId then
        return { action = "SERVICE", padId = worstId }
    end
    return nil
end

-- First EMPTY pad for a machine type, or nil
local function findEmptyPad(bot, machineType : string) : string?
    local pads = getPadService().getPlayerPads(bot)
    if not pads then return nil end
    for i = 1, MachineConfig[machineType].maxCopies do
        local padId = machineType .. "Pad" .. i
        if pads[padId] and pads[padId].state == PadState.EMPTY then
            return padId
        end
    end
    return nil
end

-- Returns:
--   "ready", padId  : an ACTIVE, not-yet-upgraded copy exists
--   "wait"          : a copy is still under construction, try again soon
--   "never"         : nothing left of this type to upgrade
local function findUpgradePad(bot, machineType : string)
    local pads = getPadService().getPlayerPads(bot)
    if not pads then return "never" end
    local waiting = false
    for padId, record in pairs(pads) do
        if record.machineType == machineType and not record.upgraded then
            if record.state == PadState.ACTIVE then
                return "ready", padId
            elseif record.state == PadState.UNDER_CONSTRUCTION then
                waiting = true
            end
        end
    end
    return waiting and "wait" or "never"
end

local function getBranch(bot, machineType : string) : string
    local machines = getMachineService().getPlayerMachines(bot)
    local machine  = machines and machines[machineType]
    -- once a type is locked into a branch, only that branch is allowed
    return (machine and machine.upgradeBranch) or bot.strategy.branches[machineType]
end

-- Resolves one build-order step into a concrete action.
-- Returns action, or nil plus "skip" (impossible) / "wait" (not yet)
local function resolveStep(bot, step)
    local Economy = getEconomyService()

    if step.action == "BUILD" then
        local padId = findEmptyPad(bot, step.machineType)
        if not padId then return nil, "skip" end
        if not Economy.canAfford(bot, MachineConfig[step.machineType].cost) then return nil, "wait" end
        return { action = "BUILD", machineType = step.machineType, padId = padId }
    end

    if step.action == "UPGRADE" then
        local status, padId = findUpgradePad(bot, step.machineType)
        if status == "never" then return nil, "skip" end
        if status == "wait" then return nil, "wait" end
        local machines = getMachineService().getPlayerMachines(bot)
        local machine  = machines and machines[step.machineType]
        if not machine or not Economy.canAfford(bot, machine:getUpgradeCost()) then return nil, "wait" end
        return {
            action      = "UPGRADE",
            machineType = step.machineType,
            branch      = getBranch(bot, step.machineType),
            padId       = padId,
        }
    end

    return nil, "skip"
end

-- After the build order: cheapest affordable build, then cheapest upgrade
local function findFallback(bot)
    local best, bestCost = nil, math.huge
    for machineType, config in pairs(MachineConfig) do
        local step = { action = "BUILD", machineType = machineType }
        local act = resolveStep(bot, step)
        if act and config.cost < bestCost then
            best, bestCost = act, config.cost
        end
    end
    if best then return best end

    for machineType in pairs(MachineConfig) do
        local act = resolveStep(bot, { action = "UPGRADE", machineType = machineType })
        if act then return act end
    end
    return nil
end

-- Buys Overdrive only while it reaches the win amount sooner. With
-- income i, money m, win W and relative gain g, banking takes (W-m)/i
-- and buying takes (W-m+cost)/(i*(1+g)); buying wins when
-- cost < (W-m)*g. So bots invest early and bank near the end.
local function findOverdrive(bot)
    local OverdriveService = getOverdriveService()
    local cost = OverdriveService.getNextCost(bot)
    local money = getEconomyService().getMoney(bot)
    if not cost or money < cost then return nil end

    local bonus = OverdriveConfig.INCOME_BONUS_PER_LEVEL
    local gain  = bonus / (1 + bonus * OverdriveService.getLevel(bot))
    if cost < (MatchConfig.WIN_CONDITION - money) * gain * OverdriveConfig.BOT_EAGERNESS then
        return { action = "OVERDRIVE" }
    end
    return nil
end

local function decide(bot)
    local repair = findRepair(bot)
    if repair then return repair end

    while bot.stepIndex <= #bot.steps do
        local act, reason = resolveStep(bot, bot.steps[bot.stepIndex])
        if act then
            return act
        elseif reason == "skip" then
            bot.stepIndex += 1
        else
            return nil -- saving up for this step
        end
    end

    -- build order done: machines first (cheaper per income), then Overdrive
    return findFallback(bot) or findOverdrive(bot)
end

-- Runs the chosen action through the same MachineService calls a
-- player's request uses. MachineService re-validates everything, so a
-- stale decision (money spent meanwhile) simply fails harmlessly.
local function perform(bot, act)
    local MachineService = getMachineService()
    local ok = false
    if act.action == "BUILD" then
        ok = MachineService.purchaseMachine(bot, act.machineType, act.padId)
    elseif act.action == "UPGRADE" then
        ok = MachineService.purchaseUpgrade(bot, act.machineType, act.branch, act.padId)
    elseif act.action == "SERVICE" then
        ok = MachineService.serviceMachine(bot, act.padId)
    elseif act.action == "OVERDRIVE" then
        ok = getOverdriveService().purchase(bot)
    end

    -- advance the build order only when the planned step actually happened
    local step = bot.steps[bot.stepIndex]
    if ok and step and act.action == step.action and act.machineType == step.machineType then
        bot.stepIndex += 1
    end
end

local function think(bot)
    local act = decide(bot)
    if not act then
        scheduleNextThink(bot)
        return
    end

    bot.busy = true
    -- Overdrive has no pad, so the bot just pauses briefly and buys
    local pad = act.padId and getPadPart(bot, act.padId)
    local function onArrive()
        -- the match may have ended, or an evacuation started, while walking
        if bot.active and not bot.evacuating then
            perform(bot, act)
        end
        bot.busy = false
        scheduleNextThink(bot)
    end

    if pad then
        BotAvatarService.walkTo(bot, pad, onArrive)
    else
        task.delay(BotConfig.NO_AVATAR_ACTION_DELAY, onArrive)
    end
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- How many bots to add for a match with this many humans.
-- Never fills a match with no humans, and never exceeds MAX_PLAYERS
-- or the number of plots.
function BotManager.getFillCount(humanCount : number) : number
    if not BotConfig.ENABLED or humanCount < 1 then return 0 end
    local cap = math.min(MatchConfig.MAX_PLAYERS, #MatchConfig.PLOT_IDS)
    local target = math.min(BotConfig.TARGET_MATCH_SIZE, cap)
    return math.max(0, target - humanCount)
end

-- Creates and registers the bots for a new match. They do nothing until
-- startBots is called.
function BotManager.createBots(count : number) : {any}
    BotManager.clearBots()
    for i = 1, count do
        local bot = newBot(i)
        table.insert(bots, bot)
        ParticipantService.registerBot(bot)
    end
    return table.clone(bots)
end

-- Called by MatchManager once plots exist and the match is PLAYING
function BotManager.startBots()
    for i, bot in ipairs(bots) do
        local plotId    = getPlotManager().getPlotForPlayer(bot)
        local plotModel = plotId and getPlotSetup().getPlotModel(plotId)
        if plotModel then
            local colors = BotConfig.BODY_COLORS
            BotAvatarService.spawnAvatar(bot, plotModel, colors[((i - 1) % #colors) + 1])
        end
        bot.active = true
        scheduleNextThink(bot)
    end

    if loopThread or #bots == 0 then return end
    loopThread = task.spawn(function()
        while true do
            task.wait(BotConfig.LOOP_INTERVAL)
            local now = os.clock()
            for _, bot in ipairs(bots) do
                if bot.active and not bot.busy and not bot.evacuating and now >= bot.nextThinkAt then
                    -- pcall so one bot hitting an error never stops the others
                    local ok, err = pcall(think, bot)
                    if not ok then
                        bot.busy = false
                        scheduleNextThink(bot)
                        warn("BotManager: " .. bot.DisplayName .. " error: " .. tostring(err))
                    end
                end
            end
        end
    end)
end

-- The bots in the current match (a copy, so callers cannot change the roster)
function BotManager.getBots() : {any}
    return table.clone(bots)
end

-- Random standing spot inside the safe zone, on its top surface, kept
-- SAFE_ZONE_MARGIN away from the edges so bots do not stop on the line
local function pickSafeZonePoint(safeZone : BasePart) : Vector3
    local margin = BotConfig.SAFE_ZONE_MARGIN
    local halfX  = math.max(0, safeZone.Size.X / 2 - margin)
    local halfZ  = math.max(0, safeZone.Size.Z / 2 - margin)
    local localPoint = Vector3.new(
        rng:NextNumber(-halfX, halfX),
        safeZone.Size.Y / 2,
        rng:NextNumber(-halfZ, halfZ)
    )
    return safeZone.CFrame:PointToWorldSpace(localPoint)
end

-- Called by EventManager when Factory Evacuation starts: the bot version
-- of a player reading the EVACUATE banner. Each bot drops what it is
-- doing and, after a short human-like reaction time, runs for the zone.
function BotManager.beginEvacuation(safeZone : BasePart, timeout : number)
    for _, bot in ipairs(bots) do
        if bot.active then
            bot.evacuating = true
            local reaction = BotConfig.EVACUATION_REACTION
            task.delay(rng:NextNumber(reaction[1], reaction[2]), function()
                if not bot.evacuating then return end
                BotAvatarService.walkToPosition(bot, pickSafeZonePoint(safeZone), timeout, function() end)
            end)
        end
    end
end

-- Called by EventManager when the evacuation ends: back to work
function BotManager.endEvacuation()
    for _, bot in ipairs(bots) do
        if bot.evacuating then
            bot.evacuating = false
            scheduleNextThink(bot)
        end
    end
end

-- Stops all decisions. Called at match end BEFORE the services drop the
-- bots' data, so no bot acts on a player record that no longer exists.
function BotManager.stopBots()
    for _, bot in ipairs(bots) do
        bot.active     = false
        bot.evacuating = false
    end
    if loopThread and coroutine.running() ~= loopThread then
        task.cancel(loopThread)
    end
    loopThread = nil
end

-- Removes bodies and unregisters every bot. Called after match cleanup.
function BotManager.clearBots()
    BotManager.stopBots()
    for _, bot in ipairs(bots) do
        ParticipantService.unregisterBot(bot)
    end
    BotAvatarService.removeAll()
    bots = {}
end

return BotManager

-- BotManager.lua
-- Owns: the bot roster for the current match and every decision bots make
-- Exposes: getFillCount, createBots, startBots, stopBots, clearBots, getBots,
--          beginEvacuation, endEvacuation, beginFloorIsLava, endFloorIsLava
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
-- With PvP on, Hard bots also Freeze and Break (SabotageService checks the
-- same rules as for players) and thaw their own frozen machines.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BotConfig         = require(ReplicatedStorage.Shared.Config.BotConfig)
local MatchConfig       = require(ReplicatedStorage.Shared.Config.MatchConfig)
local MachineConfig     = require(ReplicatedStorage.Shared.Config.MachineConfig)
local MaintenanceConfig = require(ReplicatedStorage.Shared.Config.MaintenanceConfig)
local PadState          = require(ReplicatedStorage.Shared.State.PadState)
local SabotageConfig    = require(ReplicatedStorage.Shared.Config.SabotageConfig)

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
local function getPlayerDataService()
    return require(ServerScriptService.Server.Services.PlayerDataService)
end
local function getSabotageService()
    return require(ServerScriptService.Server.Services.SabotageService)
end

local BotManager = {}

-- ─────────────────────────────────────────
-- PRIVATE STATE
-- ─────────────────────────────────────────

local bots       = {}   -- array of bot tables in the current match
local loopThread = nil
local nextBotId  = 0    -- counts down: -1, -2, ... unique for the whole server session
local rng        = Random.new()
local difficulty = BotConfig.DIFFICULTIES[1]   -- for the current match, see pickDifficulty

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
        -- world events the bot is reacting to, { [eventId] = true }.
        -- While any is set the bot stops building and only takes cover.
        hazards      = {},
        coverPending = false,   -- Floor Is Lava: walking to cover right now
        coverRoot    = nil,     -- Floor Is Lava: the body that already found cover
        nextThinkAt  = 0,
        -- PvP (only for difficulties in SabotageConfig.BOT_ATTACK_DIFFICULTIES)
        nextAttackAt = math.huge,   -- set when the match starts
        thawAt       = nil,         -- when this bot reacts to its own frozen machines
    }
end

local function scheduleNextThink(bot)
    local range = bot.strategy.thinkInterval
    bot.nextThinkAt = os.clock() + rng:NextNumber(range[1], range[2]) * difficulty.thinkTimeMultiplier
end

-- The hardest level that the human with the fewest wins has reached. A save
-- that is not loaded counts as 0 wins, so a problem there means easier bots.
local function pickDifficulty(humans)
    local fewestWins = math.huge
    for _, player in ipairs(humans) do
        local data = getPlayerDataService().get(player)
        fewestWins = math.min(fewestWins, data and data.savedWins or 0)
    end

    local picked = BotConfig.DIFFICULTIES[1]
    for _, level in ipairs(BotConfig.DIFFICULTIES) do
        if fewestWins >= level.minWins then picked = level end
    end
    return picked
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

-- Buys Overdrive whenever the bot can afford it. The win is on money EARNED,
-- so spending never sets a bot back, and by now its machines and upgrades are
-- done and repairs are free: cash it keeps does nothing. Stopping at the
-- difficulty's maxOverdrive is a deliberate weakness, so bots can be beaten.
local function findOverdrive(bot)
    if getOverdriveService().getLevel(bot) >= difficulty.maxOverdrive then return nil end
    local cost = getOverdriveService().getNextCost(bot)
    if cost and getEconomyService().canAfford(bot, cost) then
        return { action = "OVERDRIVE" }
    end
    return nil
end

-- ─────────────────────────────────────────
-- PVP (Freeze and Break, see docs/PVP_SPEC.md)
-- ─────────────────────────────────────────

local function botAttacks() : boolean
    return SabotageConfig.ENABLED and SabotageConfig.BOT_ATTACK_DIFFICULTIES[difficulty.name] == true
end

local function scheduleNextAttack(bot, fromNow : number?)
    local range = SabotageConfig.BOT_ATTACK_INTERVAL
    bot.nextAttackAt = os.clock() + (fromNow or rng:NextNumber(range[1], range[2]))
end

-- A frozen machine type of its own: thaw it after a short, human-like delay.
-- Thawing is the same SERVICE a player's hold sends (MachineService).
local function findThaw(bot)
    local frozenTypes = getSabotageService().getFrozenTypes(bot)
    if #frozenTypes == 0 then
        bot.thawAt = nil
        return nil
    end
    if not bot.thawAt then
        local range = SabotageConfig.BOT_THAW_DELAY
        bot.thawAt = os.clock() + rng:NextNumber(range[1], range[2])
    end
    if os.clock() < bot.thawAt then return nil end

    local pads = getPadService().getPlayerPads(bot)
    for padId, record in pairs(pads or {}) do
        if record.state == PadState.ACTIVE and record.machineType == frozenTypes[1] then
            bot.thawAt = nil
            return { action = "SERVICE", padId = padId }
        end
    end
    return nil
end

-- A running machine of this type on someone's plot, to walk up to
local function findRivalPad(target, machineType : string) : BasePart?
    local plotId    = getPlotManager().getPlotForPlayer(target)
    local plotModel = plotId and getPlotSetup().getPlotModel(plotId)
    local pads      = getPadService().getPlayerPads(target)
    if not plotModel or not pads then return nil end
    for padId, record in pairs(pads) do
        if record.state == PadState.ACTIVE and record.machineType == machineType then
            return plotModel:FindFirstChild(padId)
        end
    end
    return nil
end

-- Picks a move against the leader it is allowed to hit. Freeze is used from
-- its own console; Break means walking over to the rival's machine.
local function findAttack(bot)
    if not botAttacks() or os.clock() < bot.nextAttackAt then return nil end
    local Sabotage = getSabotageService()

    local targets = Sabotage.getTargets(bot)
    table.sort(targets, function(a, b) return a.earned > b.earned end)
    local move = rng:NextNumber() < SabotageConfig.BOT_BREAK_SHARE and "BREAK" or "FREEZE"

    for _, target in ipairs(targets) do
        local types = {}
        for machineType in pairs(target.machines) do table.insert(types, machineType) end
        -- a random type, so a bot does not always pick the same one
        for i = #types, 2, -1 do
            local j = rng:NextInteger(1, i)
            types[i], types[j] = types[j], types[i]
        end
        for _, machineType in ipairs(types) do
            if Sabotage.checkMove(bot, target.userId, machineType, move) then
                local act = { action = move, targetUserId = target.userId, machineType = machineType }
                if move == "FREEZE" then
                    local plotId    = getPlotManager().getPlotForPlayer(bot)
                    local plotModel = plotId and getPlotSetup().getPlotModel(plotId)
                    -- the console can be a Model (no Position of its own): walk to one of its parts
                    local console = plotModel and plotModel:FindFirstChild("KeyMachine")
                    if console and console:IsA("Model") then
                        console = console.PrimaryPart or console:FindFirstChildWhichIsA("BasePart", true)
                    end
                    act.walkTo = console
                else
                    act.walkTo = findRivalPad(ParticipantService.getByUserId(target.userId), machineType)
                    act.walkTimeout = SabotageConfig.BOT_BREAK_WALK_TIMEOUT
                    if not act.walkTo then continue end
                end
                return act
            end
        end
        -- the leader is shielded or protected: only then look further down
    end
    scheduleNextAttack(bot, 5)   -- nobody to hit right now; look again soon
    return nil
end

-- Runs a Freeze or Break. A Break is held like a player holds it: the owner
-- gets the same warning and the same few seconds to react.
local function performAttack(bot, act) : boolean
    local Sabotage = getSabotageService()
    scheduleNextAttack(bot)
    if act.action == "FREEZE" then
        return Sabotage.freeze(bot, act.targetUserId, act.machineType)
    end

    local root = BotAvatarService.getRootPart(bot)
    if root and act.walkTo
        and (root.Position - act.walkTo.Position).Magnitude > SabotageConfig.BOT_BREAK_REACH
    then
        return false   -- never got there; a Break needs to be at the machine
    end
    local owner = ParticipantService.getByUserId(act.targetUserId)
    if not owner then return false end
    Sabotage.alarmOwner(bot, owner, act.machineType)
    task.wait(SabotageConfig.BREAK_HOLD_SECONDS)
    return Sabotage.breakMachines(bot, act.targetUserId, act.machineType)
end

local function decide(bot)
    local thaw = findThaw(bot)
    if thaw then return thaw end

    local repair = findRepair(bot)
    if repair then return repair end

    local attack = findAttack(bot)
    if attack then return attack end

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
    elseif act.action == "FREEZE" or act.action == "BREAK" then
        ok = performAttack(bot, act)
    end

    -- advance the build order only when the planned step actually happened
    local step = bot.steps[bot.stepIndex]
    if ok and step and act.action == step.action and act.machineType == step.machineType then
        bot.stepIndex += 1
    end
end

-- ─────────────────────────────────────────
-- HAZARDS (world events bots react to)
-- ─────────────────────────────────────────

local function isTakingCover(bot) : boolean
    return next(bot.hazards) ~= nil
end

-- Seconds before a bot reacts to a hazard, so they do not all move at once
local function reactionDelay() : number
    local range = BotConfig.HAZARD_REACTION
    return rng:NextNumber(range[1], range[2])
end

-- Floor Is Lava cover on the bot's own plot. An empty pad is easiest (a
-- one-stud step); otherwise the bot has to jump onto a machine, like a
-- player would. Returns the pad part and whether a jump is needed.
local function pickLavaCover(bot, fromPosition : Vector3) : (BasePart?, boolean)
    local pads = getPadService().getPlayerPads(bot)
    if not pads then return nil, false end

    local bestPad, bestJump, bestScore = nil, false, math.huge
    for padId, record in pairs(pads) do
        local part = getPadPart(bot, padId)
        if part then
            local needsJump = record.state ~= PadState.EMPTY
            local distance  = (part.Position - fromPosition).Magnitude
            -- any reachable empty pad beats any machine
            local score = distance + (needsJump and 1e6 or 0)
            if score < bestScore then
                bestPad, bestJump, bestScore = part, needsJump, score
            end
        end
    end
    return bestPad, bestJump
end

-- Runs every loop pass during Floor Is Lava. Sends the bot to cover once
-- per body: a respawned bot has a new root part, so it goes looking again.
local function seekLavaCover(bot)
    if bot.coverPending then return end
    local root = BotAvatarService.getRootPart(bot)
    if not root or root == bot.coverRoot then return end

    bot.coverPending = true
    task.delay(reactionDelay(), function()
        if not bot.hazards.FloorIsLava then
            bot.coverPending = false
            return
        end
        local pad, needsJump = pickLavaCover(bot, root.Position)
        if not pad then
            bot.coverPending = false
            bot.coverRoot    = root  -- nowhere to go; do not retry for this body
            return
        end
        local target = pad.Position + Vector3.new(0, pad.Size.Y / 2, 0)
        BotAvatarService.walkToPosition(bot, target, BotConfig.COVER_WALK_TIMEOUT, function()
            bot.coverPending = false
            bot.coverRoot    = root
        end, needsJump)
    end)
end

local function think(bot)
    local act = decide(bot)
    if not act then
        scheduleNextThink(bot)
        return
    end

    bot.busy = true
    -- Overdrive has no pad, so the bot just pauses briefly and buys.
    -- PvP moves walk to their own spot: its console, or the rival's machine.
    local pad = act.walkTo or (act.padId and getPadPart(bot, act.padId))
    local function onArrive()
        -- the match may have ended, or a hazard started, while walking
        if bot.active and not isTakingCover(bot) then
            perform(bot, act)
        end
        bot.busy = false
        scheduleNextThink(bot)
    end

    if pad and act.walkTimeout then
        -- a rival's plot is far: a longer walk, stopping beside the machine
        local root = BotAvatarService.getRootPart(bot)
        local away = root and Vector3.new(root.Position.X - pad.Position.X, 0, root.Position.Z - pad.Position.Z)
        local side = (away and away.Magnitude > 0.1) and away.Unit or Vector3.zAxis
        BotAvatarService.walkToPosition(bot, pad.Position + side * BotConfig.STAND_OFF_DISTANCE,
            act.walkTimeout, onArrive)
    elseif pad then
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

-- Creates and registers the bots for a new match against these humans (their
-- wins set the difficulty). The bots do nothing until startBots is called.
function BotManager.createBots(count : number, humans : {Player}) : {any}
    BotManager.clearBots()
    difficulty = pickDifficulty(humans)
    if count > 0 then print("BotManager: " .. count .. " bots, difficulty " .. difficulty.name) end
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
        -- the first attack comes some time after PvP opens, not the moment it does
        scheduleNextAttack(bot, SabotageConfig.MATCH_LOCK_SECONDS
            + rng:NextNumber(SabotageConfig.BOT_ATTACK_INTERVAL[1], SabotageConfig.BOT_ATTACK_INTERVAL[2]))
    end

    if loopThread or #bots == 0 then return end
    loopThread = task.spawn(function()
        while true do
            task.wait(BotConfig.LOOP_INTERVAL)
            local now = os.clock()
            for _, bot in ipairs(bots) do
                -- pcall so one bot hitting an error never stops the others
                if not bot.active then
                    continue
                elseif bot.hazards.FloorIsLava and not bot.hazards.FactoryEvacuation then
                    -- (the safe zone is not Platform, so evacuating covers lava too)
                    local ok, err = pcall(seekLavaCover, bot)
                    if not ok then
                        bot.coverPending = false
                        warn("BotManager: " .. bot.DisplayName .. " cover error: " .. tostring(err))
                    end
                elseif not bot.busy and not isTakingCover(bot) and now >= bot.nextThinkAt then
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

-- Clears one hazard; the bot goes back to work once none are left
local function endHazard(hazardId : string)
    for _, bot in ipairs(bots) do
        if bot.hazards[hazardId] then
            bot.hazards[hazardId] = nil
            if not isTakingCover(bot) then
                scheduleNextThink(bot)
            end
        end
    end
end

-- Called by EventManager when Factory Evacuation is announced: the bot
-- version of a player reading the banner. Each bot drops what it is
-- doing and, after a short human-like reaction time, runs for the zone.
function BotManager.beginEvacuation(safeZone : BasePart, timeout : number)
    for _, bot in ipairs(bots) do
        if bot.active then
            bot.hazards.FactoryEvacuation = true
            task.delay(reactionDelay(), function()
                if not bot.hazards.FactoryEvacuation then return end
                BotAvatarService.walkToPosition(bot, pickSafeZonePoint(safeZone), timeout, function() end)
            end)
        end
    end
end

function BotManager.endEvacuation()
    endHazard("FactoryEvacuation")
end

-- Called by EventManager when Floor Is Lava is announced. The loop then
-- keeps each bot off the Platform (see seekLavaCover), including after
-- it respawns, until endFloorIsLava.
function BotManager.beginFloorIsLava()
    for _, bot in ipairs(bots) do
        if bot.active then
            bot.hazards.FloorIsLava = true
            bot.coverRoot = nil
        end
    end
end

function BotManager.endFloorIsLava()
    endHazard("FloorIsLava")
end

-- Stops all decisions. Called at match end BEFORE the services drop the
-- bots' data, so no bot acts on a player record that no longer exists.
function BotManager.stopBots()
    for _, bot in ipairs(bots) do
        bot.active  = false
        bot.hazards = {}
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

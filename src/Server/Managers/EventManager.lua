-- EventManager.lua
-- Owns: the mid-match event timer, announcing events, and tracking
--       which events are currently active
-- Exposes: startEvents, stopEvents, triggerRandomEvent, triggerEvent
-- Different event types overlap freely. Re-triggering an event that is
-- already active EXTENDS it by its duration instead of starting a second
-- copy (two Blackouts would corrupt the lighting restore).
-- Each handler has: announce(event)         — optional, runs at the warning
--                                             (lets bots react when players do)
--                   start(instance, event)  — return false to abort
--                   tick(instance)           — optional, runs every TICK_INTERVAL
--                   stop(instance, forced)   — optional; forced = match ended
-- Events with duration 0 are instantaneous: start runs and nothing is tracked.

local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Players              = game:GetService("Players")
local Lighting             = game:GetService("Lighting")

local EventConfig = require(ReplicatedStorage.Shared.Config.EventConfig)
local MatchConfig  = require(ReplicatedStorage.Shared.Config.MatchConfig)
local PlotConfig    = require(ReplicatedStorage.Shared.Config.PlotConfig)
local BotConfig      = require(ReplicatedStorage.Shared.Config.BotConfig)
local MatchEvent      = ReplicatedStorage.Shared.RemoteEvents.MatchEvent

-- Bot bodies only; this service requires nothing but config, so no cycle
local BotAvatarService = require(ServerScriptService.Server.Services.BotAvatarService)
local PlayerMilestones = require(ServerScriptService.Server.Services.PlayerMilestones)   -- requires nothing

local function getPadService()
    return require(ServerScriptService.Server.Services.PadService)
end
local function getResourceService()
    return require(ServerScriptService.Server.Services.ResourceService)
end
local function getEconomyService()
    return require(ServerScriptService.Server.Services.EconomyService)
end
local function getPlotSetup()
    return require(ServerScriptService.Server.Services.PlotSetup)
end
local function getMatchManager()
    return require(ServerScriptService.Server.Managers.MatchManager)
end
local function getBotManager()
    return require(ServerScriptService.Server.Managers.BotManager)
end

local EventManager = {}

local TICK_INTERVAL = 0.25

local activeEvents   = {}   -- [eventId] = instance
local pendingThreads  = {}   -- announcement countdowns still waiting to fire
local timerThread      = nil
local heartbeatThread   = nil
local running            = false

local endInstance  -- forward declaration, assigned below

-- ─────────────────────────────────────────
-- SHARED HELPERS
-- ─────────────────────────────────────────

local function formatMoney(amount : number) : string
    local formatted = tostring(amount):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (formatted:gsub("^,", ""))
end

local function getMatchPlayers() : {Player}
    local MatchManager = getMatchManager()
    local result         = {}
    for _, player in ipairs(Players:GetPlayers()) do
        if MatchManager.isPlayerInMatch(player) then
            table.insert(result, player)
        end
    end
    return result
end

-- True if this body is standing directly on the Platform part
-- specifically — pads and machines don't count, by design
local function isOnPlatform(rootPart : BasePart) : boolean
    local params = RaycastParams.new()
    params.FilterType                = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { rootPart.Parent }   -- the whole character

    local result = workspace:Raycast(rootPart.Position, Vector3.new(0, -10, 0), params)
    return result ~= nil and result.Instance.Name == "Platform"
end

-- Everyone a hazard event can catch: players and bot bodies alike, each
-- with its own way to die and how long it takes to come back
local function getHazardTargets() : {any}
    local targets   = {}
    local PlotSetup = getPlotSetup()

    for _, player in ipairs(getMatchPlayers()) do
        local character = player.Character
        local rootPart  = character and character:FindFirstChild("HumanoidRootPart")
        if rootPart then
            table.insert(targets, {
                userId      = player.UserId,
                rootPart    = rootPart,
                respawnTime = Players.RespawnTime,
                kill        = function() PlotSetup.killAndRespawnAtPlot(player) end,
            })
        end
    end

    for _, bot in ipairs(getBotManager().getBots()) do
        local rootPart = BotAvatarService.getRootPart(bot)
        if rootPart then
            table.insert(targets, {
                userId      = bot.UserId,
                rootPart    = rootPart,
                respawnTime = BotConfig.RESPAWN_DELAY,
                kill        = function() BotAvatarService.kill(bot) end,
            })
        end
    end

    return targets
end

-- ─────────────────────────────────────────
-- EVENT HANDLERS
-- ─────────────────────────────────────────

local EVENT_HANDLERS = {}

EVENT_HANDLERS.AllMachinesBreak = {
    start = function()
        getPadService().breakAllActiveMachines()
    end,
}

EVENT_HANDLERS.ResourceSurge = {
    start = function()
        getResourceService().beginSurge()
    end,
    stop = function()
        getResourceService().endSurge()
    end,
}

-- Two generators (PowerSupplyA / PowerSupplyB) in Studio. Fixing either
-- pays the fixer; one player fixing both naturally earns double.
-- Ends early the moment both are fixed.
EVENT_HANDLERS.Blackout = {
    start = function(instance, event)
        local supplyA = workspace:FindFirstChild("PowerSupplyA")
        local supplyB = workspace:FindFirstChild("PowerSupplyB")

        if not supplyA or not supplyB then
            warn("EventManager: PowerSupplyA/PowerSupplyB not found in workspace")
            return false
        end

        local data = instance.data
        data.savedBrightness     = Lighting.Brightness
        data.savedAmbient         = Lighting.Ambient
        data.savedOutdoorAmbient   = Lighting.OutdoorAmbient
        data.fixedCount             = 0
        data.connections             = {}
        data.prompts                  = {}
        data.glows                    = {}

        Lighting.Brightness     = 0.05
        Lighting.Ambient         = Color3.fromRGB(5, 5, 5)
        Lighting.OutdoorAmbient   = Color3.fromRGB(5, 5, 5)

        MatchEvent:FireAllClients({ action = "BLACKOUT_START" })

        local EconomyService = getEconomyService()

        local function connectGenerator(supply : Instance, key : string)
            local prompt = supply:FindFirstChildOfClass("ProximityPrompt")
            if not prompt then
                prompt = Instance.new("ProximityPrompt")
                prompt.Parent = supply
            end
            prompt.ActionText            = "Restore Power"
            prompt.ObjectText            = "Generator " .. key
            prompt.HoldDuration           = event.generatorHoldDuration
            prompt.MaxActivationDistance  = PlotConfig.PROMPT_DISTANCE
            prompt.RequiresLineOfSight     = false
            prompt.Enabled                  = true
            table.insert(data.prompts, prompt)

            -- A Highlight draws an outline (and a faint fill) around its
            -- Adornee. AlwaysOnTop shows it through walls, so players can find
            -- the generators in the dark. Removed once that one is fixed.
            local glow = Instance.new("Highlight")
            glow.Name                = "OutageGlow"
            glow.Adornee             = supply
            glow.OutlineColor        = event.generatorGlowColor
            glow.FillColor           = event.generatorGlowColor
            glow.FillTransparency    = 0.75
            glow.OutlineTransparency = 0
            glow.DepthMode           = Enum.HighlightDepthMode.AlwaysOnTop
            glow.Parent              = supply
            table.insert(data.glows, glow)

            local claimed = false
            local connection = prompt.Triggered:Connect(function(player : Player)
                if claimed then return end
                claimed = true
                prompt.Enabled = false
                glow:Destroy()

                EconomyService.addMoney(player, event.generatorReward, true)
                MatchEvent:FireAllClients({
                    action     = "BLACKOUT_SUPPLY_FIXED",
                    playerName = player.DisplayName,
                    supply     = key,
                    rewardText = "$" .. formatMoney(event.generatorReward),
                })

                data.fixedCount += 1
                if data.fixedCount >= 2 then
                    endInstance(instance, false)
                end
            end)
            table.insert(data.connections, connection)
        end

        connectGenerator(supplyA, "A")
        connectGenerator(supplyB, "B")
    end,

    stop = function(instance)
        local data = instance.data

        Lighting.Brightness     = data.savedBrightness
        Lighting.Ambient         = data.savedAmbient
        Lighting.OutdoorAmbient   = data.savedOutdoorAmbient

        for _, connection in ipairs(data.connections) do
            connection:Disconnect()
        end
        for _, prompt in ipairs(data.prompts) do
            prompt.Enabled = false
        end
        for _, glow in ipairs(data.glows) do
            glow:Destroy()   -- already gone if that generator was fixed; Destroy twice is harmless
        end

        MatchEvent:FireAllClients({ action = "BLACKOUT_END" })
    end,
}

-- Touching Platform kills instantly. Respawning puts you back on the
-- platform, so a killed player gets a short grace period afterwards
-- (respawn time + event.respawnGrace) to reach a pad or machine.
-- Bots count too; they start looking for cover at the announcement.
EVENT_HANDLERS.FloorIsLava = {
    announce = function()
        getBotManager().beginFloorIsLava()
    end,

    start = function(instance)
        instance.data.immuneUntil = {}
        MatchEvent:FireAllClients({ action = "FLOOR_IS_LAVA_START" })
    end,

    tick = function(instance)
        local immuneUntil = instance.data.immuneUntil
        local now         = os.clock()

        for _, target in ipairs(getHazardTargets()) do
            local protectedUntil = immuneUntil[target.userId]
            if (not protectedUntil or now >= protectedUntil) and isOnPlatform(target.rootPart) then
                immuneUntil[target.userId] = now + target.respawnTime + instance.event.respawnGrace
                target.kill()
            end
        end
    end,

    stop = function()
        MatchEvent:FireAllClients({ action = "FLOOR_IS_LAVA_END" })
        getBotManager().endFloorIsLava()
    end,
}

-- True if a position is inside the safe zone's footprint. Uses the part's
-- local space, so a rotated zone still works.
local function isInSafeZone(safeZone : BasePart, height : number, position : Vector3) : boolean
    local rel = safeZone.CFrame:PointToObjectSpace(position)
    return math.abs(rel.X) <= safeZone.Size.X / 2
        and math.abs(rel.Z) <= safeZone.Size.Z / 2
        and math.abs(rel.Y) <= height
end

-- Two phases. Evacuate: evacuateTime seconds to reach the zone, nothing
-- happens yet. Lockdown: until the event ends, anyone outside the zone
-- is killed on every tick. Respawning puts you back on your plot, so a
-- killed participant gets a grace period like Floor Is Lava.
EVENT_HANDLERS.FactoryEvacuation = {
    -- bots start running when players see the warning, not 5s later
    announce = function(event)
        local safeZone = workspace:FindFirstChild("SafeZone")
        if safeZone then
            getBotManager().beginEvacuation(safeZone, MatchConfig.EVENT_WARNING_DURATION + event.duration)
        end
    end,

    start = function(instance, event)
        local safeZone = workspace:FindFirstChild("SafeZone")
        if not safeZone then
            warn("EventManager: no SafeZone found in workspace")
            return false
        end

        instance.data.safeZone    = safeZone
        instance.data.lockAt      = os.clock() + event.evacuateTime
        instance.data.locked      = false
        instance.data.immuneUntil = {}

        MatchEvent:FireAllClients({
            action        = "EVACUATION_START",
            evacuateTime  = event.evacuateTime,
            blinkInterval = event.blinkInterval,
        })
    end,

    tick = function(instance)
        local data = instance.data
        local now  = os.clock()
        if now < data.lockAt then return end

        if not data.locked then
            data.locked = true
            MatchEvent:FireAllClients({
                action    = "EVACUATION_LOCKDOWN",
                remaining = math.max(1, math.ceil(instance.endTime - now)),
            })
        end

        local event = instance.event
        for _, target in ipairs(getHazardTargets()) do
            local protectedUntil = data.immuneUntil[target.userId]
            if (not protectedUntil or now >= protectedUntil)
                and not isInSafeZone(data.safeZone, event.safeZoneHeight, target.rootPart.Position) then
                data.immuneUntil[target.userId] = now + target.respawnTime + event.respawnGrace
                target.kill()
            end
        end
    end,

    stop = function()
        MatchEvent:FireAllClients({ action = "EVACUATION_END" })
        getBotManager().endEvacuation()
    end,
}

-- ─────────────────────────────────────────
-- ACTIVATION / LIFECYCLE
-- ─────────────────────────────────────────

local function activateEvent(event)
    local handler = EVENT_HANDLERS[event.id]
    if not handler then
        warn("EventManager: no handler registered for event id: " .. event.id)
        return
    end

    -- Instantaneous: run it, nothing to track or extend
    if event.duration <= 0 then
        handler.start(nil, event)
        return
    end

    -- Already active: add the new duration on top of what's left
    local existing = activeEvents[event.id]
    if existing then
        existing.endTime += event.duration
        return
    end

    local instance = {
        id      = event.id,
        event   = event,
        endTime = os.clock() + event.duration,
        data    = {},
    }
    activeEvents[event.id] = instance

    if handler.start(instance, event) == false then
        activeEvents[event.id] = nil
    end
end

function endInstance(instance, forced)
    if activeEvents[instance.id] ~= instance then return end
    activeEvents[instance.id] = nil

    local handler = EVENT_HANDLERS[instance.id]
    if handler and handler.stop then
        handler.stop(instance, forced)
    end
end

local function heartbeat()
    while true do
        task.wait(TICK_INTERVAL)

        local now = os.clock()
        for id, instance in pairs(activeEvents) do
            if now >= instance.endTime then
                endInstance(instance, false)
            else
                local handler = EVENT_HANDLERS[id]
                if handler and handler.tick then
                    handler.tick(instance)
                end
            end
        end
    end
end

-- Every event follows the same announce → wait → activate flow, whether
-- the timer or a player's key started it
local function announceAndActivate(event)
    MatchEvent:FireAllClients({
        action      = "EVENT_ANNOUNCE",
        eventId     = event.id,
        eventName   = event.name,
        description = event.description,
        countdown   = MatchConfig.EVENT_WARNING_DURATION,
    })
    for _, player in ipairs(getMatchPlayers()) do
        PlayerMilestones.fire("eventAnnounced", player, { eventName = event.name })
    end

    local handler = EVENT_HANDLERS[event.id]
    if handler and handler.announce then
        handler.announce(event)
    end

    local thread
    thread = task.spawn(function()
        task.wait(MatchConfig.EVENT_WARNING_DURATION)
        pendingThreads[thread] = nil
        activateEvent(event)
        -- the moment it hits (clients play the event's own sound)
        MatchEvent:FireAllClients({ action = "EVENT_STARTED", eventId = event.id })
    end)
    pendingThreads[thread] = event   -- the event, so isHazardNear can see what is coming
end

-- ─────────────────────────────────────────
-- PUBLIC API
-- ─────────────────────────────────────────

-- Starts the recurring event timer and the active-event heartbeat
-- Called by MatchManager when a match starts
function EventManager.startEvents()
    if running then
        warn("EventManager.startEvents: already running, ignoring")
        return
    end
    running = true

    heartbeatThread = task.spawn(heartbeat)

    timerThread = task.spawn(function()
        while true do
            task.wait(MatchConfig.EVENT_INTERVAL)
            EventManager.triggerRandomEvent()
        end
    end)
end

-- Called by MatchManager when a match ends. Cancels pending
-- announcements and force-ends anything still active so nothing
-- (like Blackout's darkness) outlives the match.
function EventManager.stopEvents()
    running = false

    if timerThread then
        task.cancel(timerThread)
        timerThread = nil
    end
    if heartbeatThread then
        task.cancel(heartbeatThread)
        heartbeatThread = nil
    end

    for thread in pairs(pendingThreads) do
        task.cancel(thread)
    end
    pendingThreads = {}

    for _, instance in pairs(activeEvents) do
        endInstance(instance, true)
    end
end

-- True while an event that can kill (EventConfig hazard) is announced or
-- running. PvP checks this so a character freeze never causes a death.
function EventManager.isHazardNear() : boolean
    for _, event in pairs(pendingThreads) do
        if event.hazard then return true end
    end
    for _, instance in pairs(activeEvents) do
        if instance.event.hazard then return true end
    end
    return false
end

-- Triggers one specific event by id. Returns false if events aren't
-- running or the id is unknown. Used by keys for specific events.
function EventManager.triggerEvent(eventId : string) : boolean
    if not running then return false end

    for _, event in ipairs(EventConfig) do
        if event.id == eventId then
            announceAndActivate(event)
            return true
        end
    end

    warn("EventManager.triggerEvent: unknown event id: " .. tostring(eventId))
    return false
end

-- Triggers a random event from the pool, same as the timer does
-- Every event must stay equally likely: the key shop shows players these
-- odds (KeyShopController), which Roblox requires for a Robux item.
function EventManager.triggerRandomEvent() : boolean
    if not running then return false end
    announceAndActivate(EventConfig[math.random(1, #EventConfig)])
    return true
end

return EventManager
-- MachineGearController.lua
-- Owns: turning the gears of working machines, on this player's screen only
-- Exposes: init, restOf, speedOf, pause, resume
-- Does not: animate breakdowns, repairs, building or upgrades.
--           MachineAnimationController does, and pauses a machine here first.
--
-- The toolbox models used to spin their gears with server scripts, so every
-- turn of every gear was sent to every player. Now the server's gears stand
-- still and each client turns its own copy, only for machines near its camera.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")

local Config            = require(ReplicatedStorage.Shared.Config.MachineAnimConfig)
local MaintenanceConfig = require(ReplicatedStorage.Shared.Config.MaintenanceConfig)
local SabotageConfig    = require(ReplicatedStorage.Shared.Config.SabotageConfig)
local OverclockConfig   = require(ReplicatedStorage.Shared.Config.OverclockConfig)

local MachineGearController = {}

local REFRESH_SECONDS = 0.5   -- how often to look for machines coming near

local machines = {}      -- model -> { angle, paused, gears }
local nearby   = {}      -- the machines turning right now
local sinceRefresh = REFRESH_SECONDS

-- Where each gear sits when it is not turned. Weak keys ("k"): an entry
-- disappears by itself once its part is gone.
local restCFrames = setmetatable({}, { __mode = "k" })

-- ─────────────────────────────────────────
-- SHARED WITH MachineAnimationController
-- ─────────────────────────────────────────

-- The server's CFrame for a part, even while this client has it turned
function MachineGearController.restOf(part : BasePart) : CFrame
    return restCFrames[part] or part.CFrame
end

-- How fast this part turns (radians a second, negative = the other way), or
-- nil if it is not a gear
function MachineGearController.speedOf(machineType : string, part : BasePart) : number?
    local machine = Config.MACHINES[machineType] or Config.MACHINES.Default
    local widest = math.max(part.Size.X, part.Size.Y, part.Size.Z)
    for _, gear in ipairs(machine.gears) do
        if part.Name == gear.name and widest >= (gear.minSize or 0) then
            return gear.speed
        end
    end
    return nil
end

-- The axis a gear turns around is its thinnest one
function MachineGearController.axisOf(size : Vector3) : Vector3
    if size.X <= size.Y and size.X <= size.Z then return Vector3.xAxis end
    if size.Y <= size.Z then return Vector3.yAxis end
    return Vector3.zAxis
end

local function entryFor(model : Model)
    local machine = machines[model]
    if not machine then
        machine = { angle = 0, paused = false, gears = {} }
        machines[model] = machine
    end
    return machine
end

-- Gears go back to their rest position and wait there
function MachineGearController.pause(model : Model)
    local machine = entryFor(model)
    machine.paused = true
    machine.angle = 0
    for _, gear in ipairs(machine.gears) do
        gear.part.CFrame = gear.rest
    end
end

function MachineGearController.resume(model : Model)
    entryFor(model).paused = false
end

-- ─────────────────────────────────────────
-- TURNING
-- ─────────────────────────────────────────

-- Collected again on every refresh, because parts can stream in late or be
-- replaced by new copies after the player walked away and came back
local function collectGears(model : Model)
    local gears = {}
    for _, part in ipairs(model:GetDescendants()) do
        local speed = part:IsA("BasePart") and MachineGearController.speedOf(model.Name, part)
        if speed then
            restCFrames[part] = restCFrames[part] or part.CFrame
            table.insert(gears, {
                part = part, speed = speed, rest = restCFrames[part],
                axis = MachineGearController.axisOf(part.Size),
            })
        end
    end
    return gears
end

local function refresh()
    table.clear(nearby)
    local camera = workspace.CurrentCamera
    if not camera then return end
    for model, machine in pairs(machines) do
        local near = model:IsDescendantOf(workspace) and model.PrimaryPart ~= nil
            and (model.PrimaryPart.Position - camera.CFrame.Position).Magnitude < Config.GEAR_DISTANCE
        if near and not machine.paused and not model:GetAttribute(Config.BROKEN_ATTRIBUTE)
            and not model:HasTag(SabotageConfig.FROZEN_TAG)   -- PvP freeze: gears stop dead
        then
            machine.gears = collectGears(model)
            -- a worn machine visibly struggles
            local efficiency = model:GetAttribute(Config.EFFICIENCY_ATTRIBUTE) or MaintenanceConfig.STARTING_EFFICIENCY
            local health = math.clamp(efficiency / MaintenanceConfig.STARTING_EFFICIENCY, 0, 1)
            machine.rate = Config.WORN_GEAR_SPEED + (1 - Config.WORN_GEAR_SPEED) * health
            if model:HasTag(OverclockConfig.TAG) then
                machine.rate *= OverclockConfig.GEAR_SPEED   -- overclocked: gears race
            end
            table.insert(nearby, machine)
        end
    end
end

local function onRender(dt : number)
    sinceRefresh += dt
    if sinceRefresh >= REFRESH_SECONDS then
        sinceRefresh = 0
        refresh()
    end

    local parts, cframes = {}, {}
    for _, machine in ipairs(nearby) do
        if not machine.paused then   -- it may have been paused since the refresh
            machine.angle += dt * machine.rate
            for _, gear in ipairs(machine.gears) do
                table.insert(parts, gear.part)
                table.insert(cframes, gear.rest * CFrame.fromAxisAngle(gear.axis, machine.angle * gear.speed))
            end
        end
    end
    if #parts > 0 then
        workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
    end
end

function MachineGearController.init()
    if not Config.ENABLED then return end
    CollectionService:GetInstanceAddedSignal(Config.TAG):Connect(entryFor)
    CollectionService:GetInstanceRemovedSignal(Config.TAG):Connect(function(model)
        machines[model] = nil
    end)
    for _, model in ipairs(CollectionService:GetTagged(Config.TAG)) do
        entryFor(model)
    end
    RunService.PreRender:Connect(onRender)
end

return MachineGearController

-- MachineAnimationController.lua
-- Owns: the build, upgrade, breakdown and repair animations of every machine on
--       the field, and the sounds of breaking and repairing
-- Exposes: init
-- Does not: decide when a machine breaks or is repaired. The server sets the
--           attributes in MachineAnimConfig; this only draws what they say.
--           Gears turning on a working machine are MachineGearController's.
--
-- Machines are anchored toolbox models without joints, so nothing here is an
-- Animation asset. Each frame, every part's CFrame is worked out from the
-- machine's rest position. Only this client's copy moves: the server's parts
-- never do, so nothing is replicated and the game rules cannot be affected.
--
-- Building:  the parts fly in from all around and lock together, bottom first
-- Upgrading: a frame of light in the branch color scans up the machine
-- Breaking:  overload (shakes harder and harder, gears race) -> bang (hop, gears
--            fly off and land around it) -> broken (leaning, coughing smoke)
-- Repairing: driven by one number, progress (0 to 1). Pieces fly home in turn as
--            it rises. Letting go runs it backwards, so they drop off again.

local CollectionService = game:GetService("CollectionService")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local TweenService      = game:GetService("TweenService")

local Config            = require(ReplicatedStorage.Shared.Config.MachineAnimConfig)
local MaintenanceConfig = require(ReplicatedStorage.Shared.Config.MaintenanceConfig)
local MachineLookConfig = require(ReplicatedStorage.Shared.Config.MachineLookConfig)
local SoundConfig       = require(ReplicatedStorage.Shared.Config.SoundConfig)
local SoundPlayer       = require(ReplicatedStorage.Shared.Util.SoundPlayer)
local Gears             = require(script.Parent.MachineGearController)

local MachineAnimationController = {}

-- Cosmetic shape of the motion; timing and limits live in MachineAnimConfig
local SMOKE_TEXTURE   = "rbxasset://textures/particles/smoke_main.dds"
local SPARKLE_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local IGNORED_PART    = "Hitbox"  -- invisible collision box: never moves
local SHAKE_START, SHAKE_END = 0.03, 0.24   -- studs
local HOP_HEIGHT      = 1.3
local LEAN            = math.rad(6)
local LOOSE           = 0.1       -- how far a broken machine's parts sit out of place
local BURST           = 0.55      -- the same, at the moment of the bang
local DROP_SPEED      = 2.5       -- progress lost per second after letting go
local PIECE_WINDOW    = 0.32      -- share of the repair one piece spends flying home
local HELD_LIMIT      = 0.97      -- holding alone never finishes it; the server does
local ALL_SEATED_AT   = 0.96      -- progress at which the last piece is in place
local RELEASE_GRACE   = 0.5       -- wait for the server's answer after a full hold
local BIG_PART        = 3         -- studs; parts this big drop from above instead of swirling in
local DROP_HEIGHT     = 10
local ARRIVAL_TIMEOUT = 1         -- seconds to wait for a new machine's parts to replicate
local WAVE_WIDTH      = 0.9       -- studs of machine the upgrade scan pushes out at once
local WAVE_PUSH       = 0.45

local rng = Random.new()
local records = {}        -- model -> record
local folder : Folder
local renderConnection = nil
local recentSounds = {}   -- os.clock() of the latest breakdown sounds

-- ─────────────────────────────────────────
-- SMALL HELPERS
-- ─────────────────────────────────────────

local function smooth(x : number) : number
    x = math.clamp(x, 0, 1)
    return x * x * (3 - 2 * x)
end

local function jitter(amount : number) : Vector3
    return Vector3.new(rng:NextNumber(-amount, amount), rng:NextNumber(-amount, amount), rng:NextNumber(-amount, amount))
end

local function thinnest(size : Vector3) : number
    return math.min(size.X, size.Y, size.Z)
end

-- A rotation that lays a part flat on the floor, turned a random way
local function lyingFlat(size : Vector3) : CFrame
    local axis = Gears.axisOf(size)
    local flat = CFrame.identity
    if axis == Vector3.xAxis then
        flat = CFrame.Angles(0, 0, math.rad(90))
    elseif axis == Vector3.zAxis then
        flat = CFrame.Angles(math.rad(90), 0, 0)
    end
    return CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0) * flat
end

local function isNear(rec) : boolean
    local camera = workspace.CurrentCamera
    return camera ~= nil and (camera.CFrame.Position - rec.rest.Position).Magnitude < Config.MAX_DISTANCE
end

-- Someone standing on top (cover from the lava floor) must not be thrown off,
-- so the body stays almost still under this player
local function bodyMotion(rec) : number
    local character = Players.LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then return 1 end
    local offset = root.Position - rec.rest.Position
    local onTop = offset.Y > rec.height * 0.7 and Vector3.new(offset.X, 0, offset.Z).Magnitude < 7
    return if onTop then 0.05 else 1
end

-- ─────────────────────────────────────────
-- PARTICLES AND LIGHT
-- ─────────────────────────────────────────

local function newEmitter(parent : Instance, props) : ParticleEmitter
    local emitter = Instance.new("ParticleEmitter")
    emitter.Enabled = false
    for key, value in pairs(props) do
        emitter[key] = value
    end
    emitter.Parent = parent
    return emitter
end

local function buildEffects(rec)
    local anchor = Instance.new("Part")
    anchor.Name         = "Effects"
    anchor.Anchored     = true
    anchor.CanCollide   = false
    anchor.CanTouch     = false
    anchor.CanQuery     = false
    anchor.Transparency = 1
    anchor.Size         = Vector3.new(3, 1, 3)
    anchor.CFrame       = CFrame.new(rec.rest.Position + Vector3.new(0, rec.height * 0.55, 0))
    anchor.Parent       = folder

    local theme = rec.theme
    rec.anchor = anchor
    rec.sparks = newEmitter(anchor, {
        Texture = SPARKLE_TEXTURE, Color = ColorSequence.new(theme.spark), LightEmission = 1, Brightness = 3,
        Lifetime = NumberRange.new(0.35, 0.9), Speed = NumberRange.new(14, 34), Drag = 1.5,
        SpreadAngle = Vector2.new(75, 75), Acceleration = Vector3.new(0, -55, 0),
        Size = NumberSequence.new(0.7, 0), EmissionDirection = Enum.NormalId.Top,
    })
    rec.smoke = newEmitter(anchor, {
        Texture = SMOKE_TEXTURE, Color = ColorSequence.new(theme.smoke), LightEmission = 0,
        Lifetime = NumberRange.new(0.8, 1.6), Speed = NumberRange.new(5, 12), Drag = 2,
        SpreadAngle = Vector2.new(55, 55), Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-60, 60),
        Size = NumberSequence.new(1.5, 6), EmissionDirection = Enum.NormalId.Top,
        Transparency = NumberSequence.new(0.35, 1),
    })
    rec.light = Instance.new("PointLight")
    rec.light.Color      = theme.glow
    rec.light.Range      = 12
    rec.light.Brightness = 0
    rec.light.Parent     = anchor
end

local function flash(rec, brightness : number, seconds : number)
    rec.light.Brightness = brightness
    TweenService:Create(rec.light, TweenInfo.new(seconds), { Brightness = 0 }):Play()
end

-- Sparks (and the light) at one spot, where a piece snaps into place
local function sparkAt(rec, position : Vector3, count : number)
    rec.anchor.CFrame = CFrame.new(position)
    rec.sparks:Emit(count)
end

-- ─────────────────────────────────────────
-- SOUND
-- ─────────────────────────────────────────

local function playBreakdown(model : Model)
    local now = os.clock()
    for i = #recentSounds, 1, -1 do
        if now - recentSounds[i] > Config.SOUND_WINDOW then
            table.remove(recentSounds, i)
        end
    end
    if #recentSounds >= Config.SOUNDS_PER_WINDOW then return end
    table.insert(recentSounds, now)
    SoundPlayer.playAtMachine("breakdown", model.Name, model.PrimaryPart)
end

-- The tool noise lasts exactly as long as the work does
local function startRepairSound(rec)
    if rec.repairSound then return end
    local name = SoundConfig.REPAIR_SOUNDS[rec.model.Name] or "repair"
    rec.repairSound = SoundPlayer.playAtMachine(name, rec.model.Name, rec.model.PrimaryPart)
end

local function stopRepairSound(rec)
    if rec.repairSound then
        rec.repairSound:Destroy()
        rec.repairSound = nil
    end
end

-- ─────────────────────────────────────────
-- POSING THE MACHINE
-- ─────────────────────────────────────────

-- offset moves the whole body. loosen pushes every part away from the middle,
-- each by its own amount, so the machine looks like it is coming apart.
-- spin turns the gears that are still attached. waveY (optional) is a height:
-- parts near it are pushed out, so a moving waveY ripples up the machine.
local function pose(rec, offset : CFrame, loosen : number, spin : number, waveY : number?)
    local base = rec.rest * offset
    local cframes = rec.cframes
    for i, entry in ipairs(rec.entries) do
        local rel = entry.rel
        local push = loosen
        if waveY then
            local distance = (entry.rel.Y - waveY) / WAVE_WIDTH
            push += WAVE_PUSH * math.exp(-distance * distance)
        end
        if push ~= 0 then
            rel += entry.outward * push
        end
        if entry.spinAxis and spin ~= 0 then
            rel *= CFrame.fromAxisAngle(entry.spinAxis, spin * entry.spinSign)
        end
        cframes[i] = base * rel
    end
    -- one call for all parts is much cheaper than setting each CFrame
    workspace:BulkMoveTo(rec.parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
    rec.offset = offset
end

local function leanOffset(rec, amount : number) : CFrame
    return CFrame.fromAxisAngle(rec.leanAxis, LEAN * amount)
end

-- ─────────────────────────────────────────
-- LOOSE PIECES
-- ─────────────────────────────────────────

-- Where a piece belongs on the machine right now
local function homeOf(rec, piece) : CFrame
    return rec.rest * rec.offset * piece.rel
end

local function showPiece(piece, loose : boolean)
    piece.loose = loose
    piece.part.Transparency = if loose then piece.transparency else 1
    if piece.source then
        -- LocalTransparencyModifier hides it on this screen only, and leaves
        -- the real Transparency (which the server owns) alone
        piece.source.LocalTransparencyModifier = if loose then 1 else 0
    end
end

-- Picks a landing spot around the machine and finds the floor under it
local function landingSpot(rec, index : number, count : number, size : Vector3) : CFrame
    local angle    = rec.firstAngle + (index - 1) / count * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
    local distance = rng:NextNumber(4.5, 6.5)
    local spot = rec.rest.Position + Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Include
    params.FilterDescendantsInstances = { rec.plot }
    local hit = workspace:Raycast(spot + Vector3.new(0, 2.5, 0), Vector3.new(0, -8, 0), params)
    local floorY = if hit then hit.Position.Y else spot.Y
    return CFrame.new(spot.X, floorY + thinnest(size) / 2 + 0.03, spot.Z) * lyingFlat(size)
end

local function addPiece(rec, entry, scale : number, isCopy : boolean)
    local part = entry.part:Clone()
    for _, child in ipairs(part:GetChildren()) do
        child:Destroy()   -- toolbox scripts, emitters
    end
    part.Name       = "LoosePiece"
    part.CanCollide = false
    part.CanTouch   = false
    part.CanQuery   = false
    part.CastShadow = false
    part.LocalTransparencyModifier = 0
    part.Size      *= scale
    table.insert(rec.pieces, {
        part         = part,
        source       = if isCopy then nil else entry.part,
        transparency = entry.part.Transparency,
        rel          = entry.rel,
        axis         = Gears.axisOf(part.Size),
        tumble       = Vector3.new(rng:NextNumber(-14, 14), rng:NextNumber(-8, 8), rng:NextNumber(-14, 14)),
        arc          = rng:NextNumber(4, 7.5),
        loose        = false,
    })
end

-- Makes the loose pieces, lying where they will land
local function buildPieces(rec)
    for _, def in ipairs(rec.theme.pieces) do
        local scale = def.scale or 1
        for _, entry in ipairs(rec.entries) do
            if entry.part.Name == def.name
                and thinnest(entry.part.Size) * scale <= Config.MAX_PIECE_THICKNESS then
                for _ = 1, def.copies or 1 do
                    addPiece(rec, entry, scale, def.copies ~= nil)
                end
            end
        end
    end
    for i, piece in ipairs(rec.pieces) do
        piece.landing = landingSpot(rec, i, #rec.pieces, piece.part.Size)
        piece.part.CFrame = piece.landing
        showPiece(piece, true)
        piece.part.Parent = folder
    end
end

-- Thrown: a parabola from the machine to the landing spot, then one low bounce
local function flyOut(piece, elapsed : number)
    local flight = math.clamp(elapsed / Config.FLIGHT_TIME, 0, 1)
    local height = piece.arc * 4 * flight * (1 - flight)
    if flight >= 1 then
        local bounce = math.clamp((elapsed - Config.FLIGHT_TIME) / Config.BOUNCE_TIME, 0, 1)
        height = 1.1 * 4 * bounce * (1 - bounce)
    end
    local position = piece.launch.Position:Lerp(piece.landing.Position, flight) + Vector3.new(0, height, 0)
    -- the tumble runs out exactly when the piece comes to rest
    local left = 1 - math.clamp(elapsed / (Config.FLIGHT_TIME + Config.BOUNCE_TIME), 0, 1)
    local turn = piece.tumble * left
    piece.part.CFrame = CFrame.new(position) * CFrame.Angles(turn.X, turn.Y, turn.Z) * piece.landing.Rotation
end

-- Coming home: k is 0 on the floor and 1 in place. It lifts off, swings over
-- the machine and spins into its seat.
local function flyHome(rec, piece, k : number)
    local eased = smooth(k)
    local home  = homeOf(rec, piece)
    local from  = piece.landing.Position
    local above = from:Lerp(home.Position, 0.35) + Vector3.new(0, piece.arc, 0)
    -- quadratic Bezier curve: blends from -> above -> home
    local position = from:Lerp(above, eased):Lerp(above:Lerp(home.Position, eased), eased)
    local turn = piece.landing.Rotation:Lerp(home.Rotation, smooth(k * 1.3))
    local spin = CFrame.fromAxisAngle(piece.axis, (1 - eased) * eased * math.pi * 5)
    piece.part.CFrame = CFrame.new(position) * turn * spin
end

-- ─────────────────────────────────────────
-- RECORDS: one per machine being animated
-- ─────────────────────────────────────────

-- nil when the machine's parts are not on this client (StreamingEnabled only
-- sends what is near the player)
local function createRecord(model : Model)
    local pad = model.Parent
    if not model.PrimaryPart or not (pad and pad:IsA("BasePart")) then return nil end

    local bounds, size = model:GetBoundingBox()
    local rec = {
        model      = model,
        theme      = Config.MACHINES[model.Name] or Config.MACHINES.Default,
        plot       = pad.Parent,
        height     = size.Y,
        width      = size.X + 0.8,
        depth      = size.Z + 0.8,
        rest       = CFrame.new(bounds.X, pad.Position.Y + pad.Size.Y / 2, bounds.Z),
        offset     = CFrame.identity,
        leanAxis   = CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0).LookVector,
        firstAngle = rng:NextNumber(0, math.pi * 2),
        entries    = {},
        parts      = {},
        cframes    = {},
        pieces     = {},
        progress   = 0,
        kick       = 0,   -- fades to 0; a jolt from a cough or a piece snapping in
        spin       = 0,
    }

    Gears.pause(model)   -- this controller moves the gears until it is done
    for _, part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") and part.Name ~= IGNORED_PART then
            local rel = rec.rest:ToObjectSpace(Gears.restOf(part))
            local fromMiddle = rel.Position - Vector3.new(0, size.Y * 0.4, 0)
            local speed = Gears.speedOf(model.Name, part)
            table.insert(rec.parts, part)
            table.insert(rec.entries, {
                part     = part,
                rel      = rel,
                outward  = if fromMiddle.Magnitude > 0.05
                    then fromMiddle.Unit * rng:NextNumber(0.2, 1) + jitter(0.25) else Vector3.zero,
                spinAxis = if speed then Gears.axisOf(part.Size) else nil,
                spinSign = if speed then math.sign(speed) else 1,
            })
        end
    end
    buildEffects(rec)
    return rec
end

-- Four thin neon bars that fit around the machine
local function buildScanner(rec, color : Color3)
    rec.scanner = {}
    local thick = 0.25
    for side = -1, 1, 2 do
        local bars = {
            { Vector3.new(rec.width, thick, thick), CFrame.new(0, 0, side * rec.depth / 2) },
            { Vector3.new(thick, thick, rec.depth), CFrame.new(side * rec.width / 2, 0, 0) },
        }
        for _, bar in ipairs(bars) do
            local part = Instance.new("Part")
            part.Name       = "Scanner"
            part.Material   = Enum.Material.Neon
            part.Color      = color
            part.Anchored   = true
            part.CanCollide = false
            part.CanTouch   = false
            part.CanQuery   = false
            part.CastShadow = false
            part.Size       = bar[1]
            part.CFrame     = rec.rest * bar[2]
            part.Parent     = folder
            table.insert(rec.scanner, { part = part, offset = bar[2] })
        end
    end
end

local function removeScanner(rec)
    for _, bar in ipairs(rec.scanner or {}) do
        bar.part:Destroy()
    end
    rec.scanner = nil
end

-- Shows every part again, makes them solid and lets them glow, after a build
local function revealAll(rec)
    if not rec.solidParts then return end
    for _, entry in ipairs(rec.entries) do
        entry.part.LocalTransparencyModifier = 0
    end
    for _, part in ipairs(rec.solidParts) do
        part.CanCollide = true
    end
    for _, effect in ipairs(rec.pausedEffects) do
        effect.Enabled = true
    end
    rec.solidParts = nil
end

-- Puts everything back exactly how the server has it
local function destroyRecord(rec)
    records[rec.model] = nil
    stopRepairSound(rec)
    revealAll(rec)
    removeScanner(rec)
    for _, piece in ipairs(rec.pieces) do
        showPiece(piece, false)
        piece.part:Destroy()
    end
    if rec.model.Parent then
        pose(rec, CFrame.identity, 0, 0)
    end
    Gears.resume(rec.model)
    rec.anchor:Destroy()
end

local function setState(rec, state : string)
    rec.state = state
    rec.since = os.clock()
end

local function planNextCough(rec)
    rec.nextCough = os.clock() + rng:NextNumber(Config.COUGH_EVERY.Min, Config.COUGH_EVERY.Max)
end

local function settleBroken(rec)
    setState(rec, "broken")
    planNextCough(rec)
    pose(rec, leanOffset(rec, bodyMotion(rec)), LOOSE, 0)
end

local function bang(rec)
    buildPieces(rec)
    for _, piece in ipairs(rec.pieces) do
        piece.launch = homeOf(rec, piece)
        piece.part.CFrame = piece.launch
    end
    rec.sparks:Emit(45)
    rec.smoke:Emit(14)
    flash(rec, 2.5, 0.5)
    setState(rec, "bursting")
end

-- ─────────────────────────────────────────
-- EACH FRAME, PER STATE: function(rec, elapsed, dt)
-- ─────────────────────────────────────────

local STEP = {}

-- a short random delay, so a mass breakdown ripples across the plot
function STEP.waiting(rec, elapsed)
    if elapsed >= rec.delay then
        playBreakdown(rec.model)
        setState(rec, "overload")
    end
end

function STEP.overload(rec, elapsed, dt)
    local k = math.clamp(elapsed / Config.OVERLOAD_TIME, 0, 1)
    local shake = (SHAKE_START + (SHAKE_END - SHAKE_START) * k * k) * bodyMotion(rec)
    local twist = jitter(shake * 0.16)
    rec.spin += dt * (6 + 40 * k)   -- the gears race before they let go
    pose(rec, CFrame.new(jitter(shake)) * CFrame.Angles(twist.X, twist.Y, twist.Z), shake * 0.5, rec.spin)
    rec.light.Brightness = 1.2 * k
    if rng:NextNumber() < k * 0.35 then
        rec.sparks:Emit(2)
    end
    if k >= 1 then bang(rec) end
end

function STEP.bursting(rec, elapsed)
    local motion = bodyMotion(rec)
    -- a hop and one smaller rebound, rocking until it settles on its lean
    local hop = 0
    if elapsed < 0.4 then
        local k = elapsed / 0.4
        hop = HOP_HEIGHT * 4 * k * (1 - k)
    elseif elapsed < 0.6 then
        local k = (elapsed - 0.4) / 0.2
        hop = HOP_HEIGHT * 0.25 * 4 * k * (1 - k)
    end
    local settle = math.exp(-4 * elapsed)
    local rock = 1 + 1.6 * settle * math.sin(elapsed * 17)
    pose(rec, CFrame.new(0, hop * motion, 0) * leanOffset(rec, rock * smooth(elapsed / 0.25) * motion),
        LOOSE + (BURST - LOOSE) * settle, 0)

    for _, piece in ipairs(rec.pieces) do
        flyOut(piece, elapsed)
    end
    if elapsed >= Config.FLIGHT_TIME + Config.BOUNCE_TIME then
        settleBroken(rec)
    end
end

function STEP.broken(rec, _, dt)
    if os.clock() >= rec.nextCough then
        planNextCough(rec)
        if isNear(rec) then
            rec.kick = 1
            rec.smoke:Emit(5)
            rec.sparks:Emit(8)
            flash(rec, 1, 0.3)
        end
    end
    if rec.kick == 0 then return end   -- standing still costs nothing
    rec.kick = math.max(rec.kick - dt * 3, 0)
    local twist = jitter(0.03 * rec.kick)
    local motion = bodyMotion(rec)
    pose(rec, CFrame.new(0, 0.3 * rec.kick * motion, 0) * leanOffset(rec, (1 + rec.kick) * motion)
        * CFrame.Angles(twist.X * motion, 0, twist.Z * motion), LOOSE + 0.12 * rec.kick, 0)
end

-- progress rises while the prompt is held, runs to the end once the server
-- says the machine is fixed, and falls back when the player lets go
local function advanceRepair(rec, dt : number)
    if rec.fixed then
        rec.progress += dt / Config.QUICK_REPAIR_TIME
    elseif rec.held then
        rec.progress = math.min(rec.progress + dt / MaintenanceConfig.BROKEN_HOLD_DURATION, HELD_LIMIT)
    elseif rec.progress < 0.9 or os.clock() - rec.releasedAt > RELEASE_GRACE then
        rec.progress -= dt * DROP_SPEED
    end
    rec.progress = math.clamp(rec.progress, 0, 1)
end

local function movePiecesHome(rec)
    local count = #rec.pieces
    for i, piece in ipairs(rec.pieces) do
        local start = if count > 1 then (i - 1) / (count - 1) * (1 - PIECE_WINDOW) else 0
        local k = math.clamp((rec.progress / ALL_SEATED_AT - start) / PIECE_WINDOW, 0, 1)
        if k < 0.999 then
            if not piece.loose then showPiece(piece, true) end
            flyHome(rec, piece, k)
        elseif piece.loose then
            showPiece(piece, false)
            rec.kick = 1
            sparkAt(rec, homeOf(rec, piece).Position, 14)
            flash(rec, 1.2, 0.25)
        end
    end
end

function STEP.repairing(rec, _, dt)
    advanceRepair(rec, dt)
    rec.kick = math.max(rec.kick - dt * 5, 0)

    local motion = bodyMotion(rec)
    local left   = 1 - smooth(rec.progress)
    local rattle = jitter((0.02 + 0.05 * rec.kick) * motion) - Vector3.new(0, 0.12 * rec.kick * motion, 0)
    rec.spin += dt * 14 * rec.progress   -- seated gears start turning again
    pose(rec, CFrame.new(rattle) * leanOffset(rec, left * motion), LOOSE * left + 0.06 * rec.kick, rec.spin)
    movePiecesHome(rec)

    if rec.progress >= 1 then
        stopRepairSound(rec)
        sparkAt(rec, rec.rest.Position + Vector3.new(0, rec.height * 0.6, 0), 30)
        flash(rec, 2, 0.6)
        rec.spinFrom = rec.spin % (math.pi * 2)
        setState(rec, "finishing")
    elseif rec.progress <= 0 and not rec.held and not rec.fixed then
        settleBroken(rec)
    end
end

function STEP.finishing(rec, elapsed)
    local k = math.clamp(elapsed / Config.FINISH_TIME, 0, 1)
    local motion = bodyMotion(rec)
    -- a happy little jump, then a springy wobble that dies out
    local hop    = 0.7 * math.abs(math.sin(k * math.pi * 2)) * (1 - k) ^ 1.5
    local wobble = 0.07 * math.sin(k * math.pi * 6) * (1 - k) ^ 2
    -- gears wind down to exactly zero, where the server's copy is
    local spin = (rec.spinFrom - math.pi * 4) * (1 - k) ^ 2
    pose(rec, CFrame.new(0, hop * motion, 0) * CFrame.Angles(wobble * motion, 0, wobble * 0.6 * motion), 0, spin)
    if k >= 1 then destroyRecord(rec) end
end

-- Gives every part a start time (low parts first) and a place to fly in from
local function planBuild(rec)
    rec.solidParts = {}
    rec.pausedEffects = {}
    for _, descendant in ipairs(rec.model:GetDescendants()) do
        if descendant:IsA("BasePart") then
            -- a half-built machine must not push the player who is building it
            if descendant.CanCollide then
                descendant.CanCollide = false
                table.insert(rec.solidParts, descendant)
            end
        elseif (descendant:IsA("ParticleEmitter") or descendant:IsA("Fire") or descendant:IsA("Smoke"))
            and descendant.Enabled then
            -- a hidden part would still give off its plasma or smoke
            descendant.Enabled = false
            table.insert(rec.pausedEffects, descendant)
        end
    end
    for _, entry in ipairs(rec.entries) do
        local size = entry.part.Size
        entry.big = math.max(size.X, size.Y, size.Z) >= BIG_PART
        entry.order = if entry.big then -1 + rng:NextNumber() * 0.5 else entry.rel.Y + rng:NextNumber(0, 1.5)
        if entry.big then
            entry.from = Vector3.new(0, DROP_HEIGHT, 0)
            entry.turn = CFrame.identity
        else
            local angle = math.atan2(entry.rel.Z, entry.rel.X) + rng:NextNumber(-0.7, 0.7)
            local distance = rng:NextNumber(4, 8)
            entry.from = Vector3.new(math.cos(angle) * distance, rng:NextNumber(1, 6), math.sin(angle) * distance)
            entry.turn = CFrame.Angles(rng:NextNumber(-3, 3), rng:NextNumber(-3, 3), rng:NextNumber(-3, 3))
        end
        entry.part.LocalTransparencyModifier = 1
    end
    local sorted = table.clone(rec.entries)
    table.sort(sorted, function(a, b) return a.order < b.order end)
    for i, entry in ipairs(sorted) do
        entry.start = (i - 1) / math.max(#sorted - 1, 1) * (1 - Config.PART_FLIGHT)
    end
end

function STEP.building(rec, elapsed, dt)
    local progress = math.clamp(elapsed / rec.buildTime, 0, 1)
    rec.kick = math.max(rec.kick - dt * 6, 0)
    local base = rec.rest * CFrame.new(0, -0.1 * rec.kick, 0)
    for i, entry in ipairs(rec.entries) do
        local k = math.clamp((progress - entry.start) / Config.PART_FLIGHT, 0, 1)
        -- 1 is far away, 0 is in place. It speeds up on the way, so parts slam in.
        local away = 1 - k * k
        if k > 0 and not entry.shown then
            entry.shown = true
            entry.part.LocalTransparencyModifier = 0
        end
        if k >= 1 and not entry.landed then
            entry.landed = true
            if entry.big then
                rec.kick = 1
                rec.smoke:Emit(3)
            elseif rng:NextNumber() < 0.15 then
                sparkAt(rec, (rec.rest * entry.rel).Position, 4)
            end
        end
        rec.cframes[i] = base * (entry.rel + entry.from * away) * CFrame.identity:Lerp(entry.turn, away)
    end
    workspace:BulkMoveTo(rec.parts, rec.cframes, Enum.BulkMoveMode.FireCFrameChanged)

    if progress >= 1 then
        revealAll(rec)
        sparkAt(rec, rec.rest.Position + Vector3.new(0, rec.height * 0.6, 0), 24)
        flash(rec, 2, 0.5)
        rec.spinFrom = 0
        setState(rec, "finishing")
    end
end

function STEP.upgrading(rec, elapsed, dt)
    local k = math.clamp(elapsed / Config.UPGRADE_TIME, 0, 1)
    local y = rec.height * 1.15 * smooth(k)
    rec.spin += dt * 25 * k
    pose(rec, CFrame.identity, 0, rec.spin, y)
    for _, bar in ipairs(rec.scanner) do
        bar.part.CFrame = rec.rest * CFrame.new(0, y, 0) * bar.offset
        bar.part.Transparency = k ^ 4   -- fades at the very top
    end
    rec.light.Brightness = 1.5 * math.sin(k * math.pi)
    if rng:NextNumber() < 0.4 then
        sparkAt(rec, rec.rest.Position + Vector3.new(0, y, 0), 2)
    end
    if k >= 1 then
        removeScanner(rec)
        rec.sparks:Emit(25)
        rec.spinFrom = rec.spin % (math.pi * 2)
        setState(rec, "finishing")
    end
end

local function onRender(dt : number)
    for _, rec in pairs(records) do
        -- the match ended, or the machine streamed out
        if not rec.parts[1]:IsDescendantOf(workspace) then
            destroyRecord(rec)
        else
            STEP[rec.state](rec, os.clock() - rec.since, dt)
        end
    end
    if next(records) == nil then
        renderConnection:Disconnect()
        renderConnection = nil
    end
end

local function countMoving() : number
    local moving = 0
    for _, rec in pairs(records) do
        if rec.state ~= "broken" then moving += 1 end
    end
    return moving
end

-- ─────────────────────────────────────────
-- REACTING TO THE SERVER'S ATTRIBUTES
-- ─────────────────────────────────────────

local function startRecord(rec)
    records[rec.model] = rec
    if not renderConnection then
        renderConnection = RunService.PreRender:Connect(onRender)
    end
end

-- withMotion = false puts it straight into the broken pose (it was already
-- broken when this player first saw it)
local function onBroken(model : Model, withMotion : boolean)
    if records[model] then destroyRecord(records[model]) end   -- broke again mid-finish
    local rec = createRecord(model)
    if not rec then return end

    if withMotion and isNear(rec) and countMoving() < Config.MAX_ANIMATED then
        rec.delay = rng:NextNumber(0, Config.MAX_STAGGER)
        setState(rec, "waiting")
    else
        if withMotion then playBreakdown(model) end
        buildPieces(rec)
        settleBroken(rec)
    end
    startRecord(rec)
end

-- A new machine's parts arrive over several frames. They stay hidden until all
-- are here, or it would flash finished before it is built. Returns whether the
-- whole model made it in time.
local function waitForParts(model : Model) : boolean
    local expected = model:GetAttribute(Config.PART_COUNT_ATTRIBUTE) or 1
    local deadline = os.clock() + ARRIVAL_TIMEOUT
    while model.Parent and os.clock() < deadline do
        local count = 0
        for _, descendant in ipairs(model:GetDescendants()) do
            if descendant:IsA("BasePart") then
                count += 1
                if descendant.Name ~= IGNORED_PART then
                    descendant.LocalTransparencyModifier = 1
                end
            end
        end
        if count >= expected then return true end
        RunService.PreRender:Wait()
    end
    return false
end

-- The record of a machine that is about to be built, or nil when it should
-- simply appear (far away, or too much is moving already)
local function createBuildRecord(model : Model)
    if not waitForParts(model) or records[model] or countMoving() >= Config.MAX_ANIMATED then return nil end
    local rec = createRecord(model)
    if rec and not isNear(rec) then
        destroyRecord(rec)
        return nil
    end
    return rec
end

-- Runs in its own thread (it may wait for parts)
local function onBuilding(model : Model, buildTime : number)
    local seenAt = os.clock()
    local rec = createBuildRecord(model)
    if not rec then
        for _, descendant in ipairs(model:GetDescendants()) do
            if descendant:IsA("BasePart") then descendant.LocalTransparencyModifier = 0 end
        end
        return
    end
    planBuild(rec)
    rec.buildTime = math.max(buildTime - (os.clock() - seenAt), 0.3)
    setState(rec, "building")
    startRecord(rec)
end

local function onUpgraded(model : Model)
    local color = MachineLookConfig.BRANCH_ACCENT[model:GetAttribute(Config.BRANCH_ATTRIBUTE)]
    -- a machine that is broken or still bouncing from a repair keeps doing that
    if not color or records[model] or countMoving() >= Config.MAX_ANIMATED then return end
    local rec = createRecord(model)
    if not rec then return end
    if not isNear(rec) then
        destroyRecord(rec)
        return
    end
    rec.sparks.Color = ColorSequence.new(color)
    rec.light.Color  = color
    buildScanner(rec, color)
    setState(rec, "upgrading")
    startRecord(rec)
end

-- Jumps past whatever is left of the breakdown so the repair can start
local function beginRepair(rec)
    if rec.state == "repairing" then return end
    if #rec.pieces == 0 then buildPieces(rec) end
    rec.progress = 0
    setState(rec, "repairing")
end

local function onRepairingChanged(model : Model)
    local held = model:GetAttribute(Config.REPAIRING_ATTRIBUTE) == true
    if held and not records[model] then
        onBroken(model, false)   -- its parts streamed in after it broke
    end
    local rec = records[model]
    if not rec or rec.fixed then return end
    rec.held = held
    if held then
        beginRepair(rec)
        startRepairSound(rec)
    else
        rec.releasedAt = os.clock()
        stopRepairSound(rec)
    end
end

local function onFixed(model : Model)
    local rec = records[model]
    if not rec then return end
    if not isNear(rec) then
        destroyRecord(rec)
        return
    end
    beginRepair(rec)
    rec.fixed = true
    -- after a full hold only the last instant is left, already in silence.
    -- A bot repairs without holding, so its whole repair plays now, quickly.
    if rec.progress < 0.5 then startRepairSound(rec) end
end

local function watchMachine(model : Instance)
    if not model:IsA("Model") then return end
    model:GetAttributeChangedSignal(Config.BROKEN_ATTRIBUTE):Connect(function()
        if model:GetAttribute(Config.BROKEN_ATTRIBUTE) then
            onBroken(model, true)
        else
            onFixed(model)
        end
    end)
    model:GetAttributeChangedSignal(Config.REPAIRING_ATTRIBUTE):Connect(function()
        onRepairingChanged(model)
    end)
    model:GetAttributeChangedSignal(Config.BRANCH_ATTRIBUTE):Connect(function()
        onUpgraded(model)
    end)
    local buildTime = model:GetAttribute(Config.BUILD_TIME_ATTRIBUTE)
    if buildTime then
        task.spawn(onBuilding, model, buildTime)
    elseif model:GetAttribute(Config.BROKEN_ATTRIBUTE) then
        onBroken(model, false)
    end
end

function MachineAnimationController.init()
    if not Config.ENABLED then return end
    folder = Instance.new("Folder")
    folder.Name = "MachineAnimations"
    folder.Parent = workspace

    CollectionService:GetInstanceAddedSignal(Config.TAG):Connect(watchMachine)
    for _, model in ipairs(CollectionService:GetTagged(Config.TAG)) do
        watchMachine(model)
    end
end

return MachineAnimationController

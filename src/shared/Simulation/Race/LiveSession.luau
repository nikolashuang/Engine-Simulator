--!strict

--[[----------------------------------------------------------------------------------------

LIVE SESSION

One rider live: time trials on a circuit, a drag pass, or a top speed run. The player sends
controls (throttle, brake, clutch, shifts, lean); the server steps this session at the fixed step
and owns every time it reports. The client runs the same module with the same controls to predict
what the server will say, then corrects towards the server's snapshots.

The motorcycle moves on the map plane with BikeDynamics: A/D (or the stick) asks for a lean, the
rider counter-steers into it, and the lean and the tyres decide the line. Progress is measured by
projecting the bike onto the centreline, so laps still count by distance. AI races, roll races and
the drag comparison keep the one-dimensional VehicleSimulator. Riders do not collide.

Track surface: tarmac, then a kerb, then grass (gravel on the outside of corners) with less grip and
more drag, then a barrier. Riding with the bike's centre past the kerb for OFF_TRACK_TIME makes the
lap invalid (it still counts towards the session but cannot be a best lap or a record).

Rider aids (both on unless the settings turn them off):
- Steering assist: the bike follows the track by itself, leaning for each corner (the curve a
  moment ahead, plus a damped pull back onto its line). A/D move that line across the track
  instead of leaning directly. Off: A/D ask for a share of the bike's maximum lean.
- Braking assist: the bike brakes for corners it would arrive at too fast (corner speeds planned at
  ASSIST_GRIP of the tyres' grip, as RaceDriver plans them) and holds the throttle back until then.
  The player's own brake still works on top.

Crashes: a lowside, highside, loop, endo or the barrier puts the bike down. It slides to a stop,
and after CRASH_RESET_TIME it is put back upright on the centreline where it fell, in first gear
with the clutch in. The clock keeps running and that lap is invalid.

]]------------------------------------------------------------------------------------------

local RaceTypes = require("./RaceTypes")
local TrackTypes = require("./TrackTypes")
local Track = require("./Track")
local DragRace = require("./DragRace")
local RaceDriver = require("./RaceDriver")
local TrackConfig = require("../../Race/TrackConfig")
local EngineTypes = require("../Engine/EngineTypes")
local EngineSimulator = require("../Engine/EngineSimulator")
local VehicleTypes = require("../Vehicle/VehicleTypes")
local VehicleSimulator = require("../Vehicle/VehicleSimulator")
local DynamicsTypes = require("../Dynamics/DynamicsTypes")
local BikeSetup = require("../Dynamics/BikeSetup")
local BikeDynamics = require("../Dynamics/BikeDynamics")

type Entrant = RaceTypes.Entrant

export type LiveMode = "TimeTrial" | "Drag" | "TopSpeed"
export type LivePhase = "Countdown" | "Running" | "Finished"
export type TransmissionMode = "Automatic" | "Sequential" | "Manual"

-- What the player is doing right now. Shift counters only ever go up, so a lost or repeated packet
-- cannot drop or double a gear change: the session shifts by the difference since the last packet.
export type LiveControls = {
    Throttle: number, -- 0 to 1
    Brake: number, -- 0 to 1
    Clutch: number, -- Pedal 0 (released) to 1 (pressed)
    ShiftUps: number,
    ShiftDowns: number,
    Steer: number, -- -1 (left) to 1 (right): with steering assist, moves the line across the track; without, a share of the bike's maximum lean
}

export type LiveSettings = {
    Mode: LiveMode,
    TrackId: string, -- Circuit id for TimeTrial; ignored by Drag and TopSpeed
    Laps: number, -- TimeTrial only
    Transmission: TransmissionMode,
    SteeringAssist: boolean?, -- nil = on
    BrakingAssist: boolean?, -- nil = on
}

export type LapRecord = {
    Lap: number,
    Time: number, -- s
    Valid: boolean,
}

export type LiveEvent = {
    Kind: "Green" | "Lap" | "Finish" | "Fail" | "Crash",
    Time: number, -- s since green
    Lap: LapRecord?,
    Reason: string?, -- Fail: why; Crash: the kind (Lowside, Highside, Looped, Endo, Barrier)
}

-- What the server sends every snapshot (and the client uses for the HUD and the 3D view)
export type LiveSnapshot = {
    Time: number, -- s since the session started (countdown included)
    Phase: LivePhase,
    Distance: number, -- m along the centreline since green (0 on the grid)
    Speed: number, -- m/s
    Rpm: number,
    Gear: number,
    Lap: number, -- Lap being driven, from 1
    LapTime: number, -- s into the current lap
    LapValid: boolean,
    BestLap: number?,
    Throttle: number,
    Brake: number,
    -- Pose on the map plane
    X: number, -- m
    Y: number,
    Heading: number, -- rad, 0 = +X, counter-clockwise
    Lean: number, -- rad, positive left (the bike's own lean, crashed: lying on its side)
    HangOff: number, -- -1 (right) to 1 (left)
    Pitch: number, -- rad on the suspension, nose down
    Wheelie: number, -- rad, front up positive, rear up negative
    SteerAngle: number, -- rad at the front wheel, positive left
    FrontTravel: number, -- m of fork compression
    RearTravel: number, -- m of shock compression (at the wheel)
    FrontSpin: number, -- rad/s
    RearSpin: number,
    Offset: number, -- m from the centreline, positive left
    Surface: TrackTypes.SurfaceKind,
    Sliding: boolean, -- A tyre is past its grip (smoke, skid marks)
    Crashed: boolean,
}

export type LiveSession = {
    Settings: LiveSettings,
    Track: TrackTypes.Track,
    Length: number, -- m: one lap, or the run distance for Drag and TopSpeed
    Vehicle: VehicleTypes.VehicleConfiguration,
    Engine: EngineTypes.EngineConfiguration,
    Setup: DynamicsTypes.BikeSetup,
    LaunchRpm: number,
    Bike: DynamicsTypes.BikeState,
    State: VehicleTypes.VehicleState, -- The bike's powertrain (engine, clutch, gearbox; Distance = path ridden)
    Input: DynamicsTypes.BikeInput,
    Road: VehicleTypes.RoadConditions,
    Controls: LiveControls,
    ShiftUpsSeen: number,
    ShiftDownsSeen: number,

    Phase: LivePhase,
    Clock: number, -- s since the session started
    Accumulator: number, -- s carried between Advance calls
    Countdown: number, -- s left before green
    LaunchStep: number, -- Steps since the clutch started coming out (green, or back up after a crash)
    StartTime: number, -- Bike.Time at green
    Progress: number, -- m along the centreline since green
    LapDistance: number, -- m along the lap where the bike is (projection hint)
    StartLapDistance: number, -- LapDistance on the grid (straights)
    Offset: number, -- m from the centreline, positive left
    TrackHeading: number, -- rad, the centreline's heading beside the bike
    Surface: TrackTypes.SurfaceKind,
    LineOffset: number, -- m from the centreline the steering assist follows, positive left
    SpeedProfile: RaceDriver.SpeedProfile?, -- Corner speeds for the braking assist
    CrashTimer: number?, -- s until the bike is put back up; nil while riding
    Crashes: number,

    LapTimes: { LapRecord },
    LapStart: number, -- s since green
    LapValid: boolean,
    OffTrackTime: number, -- s with the bike past the kerb in a row
    BestLap: number?,
    TopSpeed: number, -- m/s
    TrapEntry: { Distance: number, Time: number }?, -- Where the drag trap was entered
    TrapSpeed: number?, -- m/s over the last part of a drag pass
    SixtyFoot: number?, -- s
    FinishTime: number?, -- s since green
    Failure: string?,
    Events: { LiveEvent },
}

local LiveSession = {}

LiveSession.COUNTDOWN = 3 -- s from spawning on the grid to green
LiveSession.MAX_LAPS = 20
LiveSession.MAX_LAP_TIME = 600 -- s; a lap slower than this ends the session
LiveSession.OFF_TRACK_TIME = 0.5 -- s with the bike's centre past the kerb before the lap is invalid
LiveSession.CRASH_RESET_TIME = 2 -- s from going down to being put back on the track
LiveSession.CRASH_DECELERATION = 6 -- m/s^2 of a bike and rider sliding on their sides (estimate)
LiveSession.CRASH_FALL_RATE = 6 -- rad/s the bike falls onto its side
LiveSession.DRAG_DISTANCE = DragRace.QUARTER_MILE
LiveSession.DRAG_LANE_OFFSET = 2.24 -- m left of the strip's centreline: the left lane
LiveSession.TRAP_LENGTH = 20 -- m before the finish over which trap speed is averaged
LiveSession.SIXTY_FEET = 60 * 0.3048 -- m
LiveSession.TOP_SPEED_TRACK = "TOP_SPEED_STRAIGHT"
LiveSession.LINE_RATE = 5 -- m/s the steering assist's line moves across the track at full A/D
LiveSession.LINE_EDGE = 1 -- m the line stays inside the tarmac's edge
LiveSession.ASSIST_PREVIEW = 0.45 -- s ahead the steering assist reads the curve (about how long the lean takes)
LiveSession.ASSIST_LINE_GAIN = 1.4 -- m/s^2 of side acceleration per m off the line (calibration)
LiveSession.ASSIST_DAMPING = 2.2 -- m/s^2 per m/s of sideways speed across the track (calibration)
LiveSession.ASSIST_PULL_LIMIT = 4 -- m/s^2, most the assist adds to get back onto the line
LiveSession.ASSIST_GRIP = 0.72 -- Share of the 1D grip the braking assist plans corners with (lean assist holds about this much)
LiveSession.ASSIST_DECELERATION = 5 -- m/s^2 the braking assist plans with: braking done mostly upright, before the turn-in (estimate)
LiveSession.ASSIST_REVERSAL = 0.85 -- Share of the corner speed the braking assist allows through a left-right flick (calibration)
LiveSession.ASSIST_BRAKE_GAIN = 0.4 -- Brake per m/s over the planned speed
LiveSession.MAX_STEPS_PER_ADVANCE = VehicleSimulator.MAX_STEPS_PER_ADVANCE

-- Both lanes of the strip, walled in a metre past the tarmac
local STRAIGHT_DRAG: TrackTypes.TrackDefinition = {
    Id = "DRAG_STRIP",
    Name = "Drag strip",
    Kind = "Straight",
    DefaultLaps = 1,
    Segments = { { Length = DragRace.QUARTER_MILE + 200 } },
    Width = 9,
    KerbWidth = 0,
    RunOff = 1,
}

function LiveSession.NewControls(): LiveControls
    return { Throttle = 0, Brake = 0, Clutch = 0, ShiftUps = 0, ShiftDowns = 0, Steer = 0 }
end

-- The track a mode drives on, or nil when the id is not a circuit
function LiveSession.GetTrack(settings: LiveSettings): TrackTypes.Track?
    if settings.Mode == "Drag" then return Track.Build(STRAIGHT_DRAG) end
    if settings.Mode == "TopSpeed" then
        local definition = TrackConfig.Get(LiveSession.TOP_SPEED_TRACK)
        return if definition then Track.Build(definition) else nil
    end

    local definition = TrackConfig.Get(settings.TrackId)
    if not definition or definition.Kind ~= "Circuit" then return nil end
    return Track.Build(definition)
end

-- Where the bike starts: distance along the track and offset (positive left)
function LiveSession.GetGrid(settings: LiveSettings): (number, number)
    if settings.Mode == "Drag" then return 0, LiveSession.DRAG_LANE_OFFSET end
    return 0, 0
end

-- Ready on the grid: engine running, first gear, pedal in, on launch control. Nil and the reason
-- when the build cannot start.
function LiveSession.New(entrant: Entrant, settings: LiveSettings): (LiveSession?, string?)
    local track = LiveSession.GetTrack(settings)
    if not track then return nil, "That track is not a circuit." end

    local prepared, _, _, problem = DragRace.Prepare(entrant)
    if not prepared then return nil, problem or "The vehicle could not start." end

    local length = if settings.Mode == "Drag" then LiveSession.DRAG_DISTANCE else track.Length
    local road: VehicleTypes.RoadConditions = { SurfaceFriction = 1, SurfaceDrag = 0 }
    local setup = BikeSetup.FromVehicle(prepared.Vehicle)
    local bike = BikeDynamics.NewState(prepared.State)
    local gridDistance, gridOffset = LiveSession.GetGrid(settings)
    local x, y, heading = Track.GetPoint(track, gridDistance, gridOffset)
    BikeDynamics.Place(bike, x, y, heading)

    local input = BikeDynamics.NewInput()
    for key, value in prepared.Input :: any do
        (input :: any)[key] = value
    end
    input.LeanTarget = 0
    input.Road = road

    return {
        Settings = settings,
        Track = track,
        Length = length,
        Vehicle = prepared.Vehicle,
        Engine = prepared.Engine,
        Setup = setup,
        LaunchRpm = prepared.LaunchRpm,
        Bike = bike,
        State = bike.Powertrain,
        Input = input,
        Road = road,
        Controls = LiveSession.NewControls(),
        ShiftUpsSeen = 0,
        ShiftDownsSeen = 0,

        Phase = "Countdown",
        Clock = 0,
        Accumulator = 0,
        Countdown = LiveSession.COUNTDOWN,
        LaunchStep = 0,
        StartTime = bike.Time,
        Progress = 0,
        LapDistance = gridDistance,
        StartLapDistance = gridDistance,
        Offset = gridOffset,
        TrackHeading = heading,
        Surface = "Tarmac",
        LineOffset = gridOffset,
        SpeedProfile = if settings.BrakingAssist ~= false then RaceDriver.BuildProfile(prepared.Vehicle, track, LiveSession.ASSIST_GRIP, LiveSession.ASSIST_DECELERATION, LiveSession.ASSIST_REVERSAL) else nil,
        CrashTimer = nil,
        Crashes = 0,

        LapTimes = {},
        LapStart = 0,
        LapValid = true,
        OffTrackTime = 0,
        BestLap = nil,
        TopSpeed = 0,
        TrapEntry = nil,
        TrapSpeed = nil,
        SixtyFoot = nil,
        FinishTime = nil,
        Failure = nil,
        Events = {},
    }, nil
end

-- Takes the player's latest controls. Shift counters are compared against what was already applied.
function LiveSession.SetControls(session: LiveSession, controls: LiveControls)
    session.Controls = controls
end

local function Elapsed(session: LiveSession): number
    return session.Bike.Time - session.StartTime
end

local function Finish(session: LiveSession, time: number)
    session.Phase = "Finished"
    session.FinishTime = time
    table.insert(session.Events, { Kind = "Finish", Time = time })
end

local function Fail(session: LiveSession, reason: string)
    session.Phase = "Finished"
    session.Failure = reason
    table.insert(session.Events, { Kind = "Fail", Time = Elapsed(session), Reason = reason })
end

-- Gear changes the controls ask for, at most one per step
local function ApplyShifts(session: LiveSession)
    local controls = session.Controls
    local vehicle = session.Vehicle
    local state = session.State
    local mode = session.Settings.Transmission

    -- Counters that go backwards (a new client, a reset) are taken as the new baseline
    if controls.ShiftUps < session.ShiftUpsSeen then session.ShiftUpsSeen = controls.ShiftUps end
    if controls.ShiftDowns < session.ShiftDownsSeen then session.ShiftDownsSeen = controls.ShiftDowns end

    if mode == "Automatic" then
        session.ShiftUpsSeen = controls.ShiftUps
        session.ShiftDownsSeen = controls.ShiftDowns
        local direction = VehicleSimulator.GetAutomaticShiftDirection(vehicle, session.Engine, state, controls.Throttle)
        if direction ~= 0 then VehicleSimulator.Shift(vehicle, state, direction) end
        return
    end

    local wanted = 0
    if controls.ShiftUps > session.ShiftUpsSeen then
        wanted = 1
    elseif controls.ShiftDowns > session.ShiftDownsSeen then
        wanted = -1
    end
    if wanted == 0 or state.ShiftTimer > 0 then return end

    if not VehicleSimulator.CanShiftByHand(mode, controls.Clutch) then
        -- Refused (clutch not down): the request is used up so it does not fire later by surprise
        if wanted > 0 then session.ShiftUpsSeen += 1 else session.ShiftDownsSeen += 1 end
        return
    end
    -- Never into neutral by hand while moving under drive; first gear is the bottom of the box
    if wanted < 0 and state.Gear <= 1 then
        session.ShiftDownsSeen += 1
        return
    end
    VehicleSimulator.Shift(vehicle, state, wanted)
    if wanted > 0 then session.ShiftUpsSeen += 1 else session.ShiftDownsSeen += 1 end
end

local function StepCountdown(session: LiveSession, dt: number)
    local controls = session.Controls
    local input = session.Input
    local state = session.State

    -- Held on the line, pedal in, launch control caps the revs
    input.ClutchPedal = 1
    input.Brake = 1
    input.Throttle = controls.Throttle
    input.LeanTarget = 0
    input.IgnitionOn = state.Engine.Rpm < session.LaunchRpm
    BikeDynamics.Step(session.Vehicle, session.Setup, session.Engine, session.Bike, input, dt)
    input.IgnitionOn = true

    session.Countdown -= dt
    if session.Countdown <= 1e-9 then
        session.Phase = "Running"
        session.StartTime = session.Bike.Time
        session.LapStart = 0
        table.insert(session.Events, { Kind = "Green", Time = 0 })
    end
end

-- Steering assist: the side acceleration the track's curve needs a moment ahead (the lean takes
-- that long to build), plus a well-damped pull back onto the line, turned into a lean
local function GetAssistedLean(session: LiveSession): number
    local bike = session.Bike
    local speed = math.max(bike.VelocityX, 0)
    local track = session.Track
    local segment = Track.GetSegment(track, session.LapDistance + speed * LiveSession.ASSIST_PREVIEW)
    local curvature = 0
    if segment.Radius then
        curvature = segment.Turn / math.max(segment.Radius - segment.Turn * session.LineOffset, 1)
    end
    local driftAngle = (bike.Heading - session.TrackHeading + math.pi) % (2 * math.pi) - math.pi
    local sideways = speed * math.sin(driftAngle) -- m/s toward the left of the track
    local pull = math.clamp(LiveSession.ASSIST_LINE_GAIN * (session.LineOffset - session.Offset), -LiveSession.ASSIST_PULL_LIMIT, LiveSession.ASSIST_PULL_LIMIT)
    local lateral = speed * speed * curvature + pull - LiveSession.ASSIST_DAMPING * sideways
    local lean = BikeDynamics.GetLeanForLateralAcceleration(session.Setup, lateral, 0)
    return math.clamp(lean, -session.Setup.MaxLean, session.Setup.MaxLean)
end

local function SetDriveInputs(session: LiveSession, dt: number)
    local controls = session.Controls
    local input = session.Input
    local settings = session.Settings
    local mode = settings.Transmission
    local steer = math.clamp(controls.Steer, -1, 1)

    session.LaunchStep += 1
    input.Throttle = controls.Throttle
    input.Brake = controls.Brake
    if settings.SteeringAssist ~= false then
        local edge = math.max(session.Track.Width / 2 - LiveSession.LINE_EDGE, 0)
        session.LineOffset = math.clamp(session.LineOffset - steer * LiveSession.LINE_RATE * dt, -edge, edge)
        input.LeanTarget = GetAssistedLean(session)
    else
        input.LeanTarget = -steer * session.Setup.MaxLean
    end
    local profile = session.SpeedProfile
    if profile then
        local speed = session.Bike.VelocityX
        -- With the steering assist on, the lean builds ASSIST_PREVIEW ahead of the curve, so the
        -- braking finishes that much earlier too: a lean reversal never starts on the brakes
        local lead = if settings.SteeringAssist ~= false then speed * LiveSession.ASSIST_PREVIEW else 0
        local over = speed - RaceDriver.GetTarget(profile, session.LapDistance + lead, speed)
        if over > 0 then
            input.Brake = math.max(input.Brake, math.clamp(over * LiveSession.ASSIST_BRAKE_GAIN, 0, 1))
            input.Throttle = 0
        end
    end
    if mode == "Manual" then
        input.ClutchPedal = VehicleSimulator.GetPedalForMode(mode, controls.Clutch)
        return
    end

    -- Automatic and Sequential: the pedal comes out like a standardized launch, then the automatic
    -- clutch takes over. Holding the clutch key still presses the pedal.
    local launch = DragRace.GetLaunchPedal(session.LaunchStep)
    local pedal = math.max(launch, controls.Clutch)
    input.ClutchPedal = if pedal > 0 then pedal else nil
end

-- Where the bike is on the track now: progress along the centreline, offset and surface
local function Locate(session: LiveSession)
    local track = session.Track
    local bike = session.Bike
    local point = Track.Project(track, bike.X, bike.Y, session.LapDistance)
    local delta = point.Distance - session.LapDistance
    if track.Kind == "Circuit" then
        delta = (delta + track.Length / 2) % track.Length - track.Length / 2
    end
    session.Progress += delta
    session.LapDistance = point.Distance
    session.Offset = point.Offset
    session.TrackHeading = point.Heading
    session.Surface = Track.GetSurface(track, point.Segment, point.Offset)
end

local function SetSurface(session: LiveSession)
    local surface = Track.SURFACES[session.Surface]
    session.Road.SurfaceFriction = surface.Friction
    session.Road.SurfaceDrag = surface.Drag
end

local function CheckLapLine(session: LiveSession, previousDistance: number, previousTime: number)
    local distance = session.Progress
    local time = Elapsed(session)
    local mode = session.Settings.Mode

    if mode ~= "TimeTrial" then
        if mode == "Drag" then
            if not session.SixtyFoot and distance >= LiveSession.SIXTY_FEET then
                local fraction = (LiveSession.SIXTY_FEET - previousDistance) / math.max(distance - previousDistance, 1e-9)
                session.SixtyFoot = previousTime + fraction * (time - previousTime)
            end
        end
        if distance >= session.Length then
            local fraction = (session.Length - previousDistance) / math.max(distance - previousDistance, 1e-9)
            Finish(session, previousTime + fraction * (time - previousTime))
        end
        return
    end

    local lapLine = (#session.LapTimes + 1) * session.Length
    if distance < lapLine then return end

    local fraction = (lapLine - previousDistance) / math.max(distance - previousDistance, 1e-9)
    local crossTime = previousTime + fraction * (time - previousTime)
    local record: LapRecord = { Lap = #session.LapTimes + 1, Time = crossTime - session.LapStart, Valid = session.LapValid }
    table.insert(session.LapTimes, record)
    table.insert(session.Events, { Kind = "Lap", Time = crossTime, Lap = record })
    if record.Valid and (session.BestLap == nil or record.Time < (session.BestLap :: number)) then
        session.BestLap = record.Time
    end
    session.LapStart = crossTime
    session.LapValid = true
    session.OffTrackTime = 0

    if #session.LapTimes >= session.Settings.Laps then Finish(session, crossTime) end
end

-- Down: the bike slides to a stop on its side (a barrier stops it dead) and the engine idles
local function StepCrashed(session: LiveSession, dt: number)
    local bike = session.Bike
    local powertrain = session.State
    BikeDynamics.Step(session.Vehicle, session.Setup, session.Engine, bike, session.Input, dt) -- clock only

    local speed = math.sqrt(bike.VelocityX ^ 2 + bike.VelocityY ^ 2)
    local slowed = math.max(speed - LiveSession.CRASH_DECELERATION * dt, 0)
    local scale = if speed > 1e-6 then slowed / speed else 0
    bike.VelocityX *= scale
    bike.VelocityY *= scale
    local cosine, sine = math.cos(bike.Heading), math.sin(bike.Heading)
    bike.X += (bike.VelocityX * cosine - bike.VelocityY * sine) * dt
    bike.Y += (bike.VelocityX * sine + bike.VelocityY * cosine) * dt
    bike.YawRate *= math.max(1 - 3 * dt, 0)
    bike.Heading += bike.YawRate * dt
    local side = if bike.Lean ~= 0 then math.sign(bike.Lean) else 1
    bike.Lean = side * math.min(math.abs(bike.Lean) + LiveSession.CRASH_FALL_RATE * dt, math.pi / 2)
    bike.Wheelie *= math.max(1 - 4 * dt, 0)
    bike.Front.AngularVelocity *= math.max(1 - 2 * dt, 0)
    bike.Rear.AngularVelocity *= math.max(1 - 2 * dt, 0)
    powertrain.Speed = slowed
    powertrain.Distance += slowed * dt
    powertrain.Time += dt

    -- Tip-over: the clutch is in and the engine drops to idle
    EngineSimulator.Step(session.Engine, powertrain.Engine, {
        Throttle = 0,
        IgnitionOn = true,
        StarterEngaged = false,
        LoadTorque = 0,
        CoolingAirSpeed = 0,
        RadiatorConductance = session.Vehicle.RadiatorConductance,
    }, dt)

    session.CrashTimer = (session.CrashTimer :: number) - dt
    if (session.CrashTimer :: number) > 1e-9 then return end

    -- Back up on the centreline where it went down, first gear, the clutch comes out again
    session.CrashTimer = nil
    local track = session.Track
    local distance = session.LapDistance
    local x, y, heading = Track.GetPoint(track, distance, 0)
    BikeDynamics.Respawn(bike, x, y, heading)
    powertrain.Gear = 1
    powertrain.TargetGear = 1
    powertrain.ShiftTimer = 0
    powertrain.ShiftElapsed = 0
    powertrain.ClutchHeld = false
    powertrain.ClutchLaunch = 0
    powertrain.RiderThrottleCut = 0
    session.LaunchStep = 0
    session.Offset = 0
    session.LineOffset = 0
    session.Surface = "Tarmac"
end

local function StepRunning(session: LiveSession, dt: number)
    local state = session.State
    local bike = session.Bike
    local previousDistance = session.Progress
    local previousTime = Elapsed(session)

    if session.CrashTimer then
        StepCrashed(session, dt)
        Locate(session)
    else
        ApplyShifts(session)
        SetDriveInputs(session, dt)
        SetSurface(session)
        BikeDynamics.Step(session.Vehicle, session.Setup, session.Engine, bike, session.Input, dt)
        Locate(session)
        if session.Surface == "Barrier" and not bike.Crash then
            bike.Crash = "Barrier"
            bike.VelocityX = 0
            bike.VelocityY = 0
            bike.YawRate = 0
        end
        if bike.Crash then
            session.CrashTimer = LiveSession.CRASH_RESET_TIME
            session.Crashes += 1
            session.LapValid = false
            table.insert(session.Events, { Kind = "Crash", Time = Elapsed(session), Reason = bike.Crash })
        end
    end
    session.TopSpeed = math.max(session.TopSpeed, state.Speed)

    local offRoad = math.abs(session.Offset) > session.Track.Width / 2 + session.Track.KerbWidth
    if offRoad then
        session.OffTrackTime += dt
        if session.OffTrackTime >= LiveSession.OFF_TRACK_TIME then session.LapValid = false end
    else
        session.OffTrackTime = 0
    end

    if session.Settings.Mode == "Drag" then
        local trapStart = session.Length - LiveSession.TRAP_LENGTH
        local now = session.Progress
        if now >= trapStart and not session.TrapEntry then
            session.TrapEntry = { Distance = now, Time = Elapsed(session) }
        end
    end

    CheckLapLine(session, previousDistance, previousTime)
    if session.Phase == "Finished" then
        -- Trap speed: average over the last TRAP_LENGTH, as timing beams measure it
        local entry = session.TrapEntry
        local finish = session.FinishTime
        if session.Settings.Mode == "Drag" and entry and finish then
            session.TrapSpeed = (session.Length - entry.Distance) / math.max(finish - entry.Time, 1e-6)
        end
        return
    end

    if state.Engine.Failure then
        Fail(session, `Engine failure: {state.Engine.Failure}.`)
    elseif Elapsed(session) - session.LapStart > LiveSession.MAX_LAP_TIME then
        Fail(session, "Ran out of time.")
    end
end

-- One fixed step. Does nothing once the session has finished.
function LiveSession.Step(session: LiveSession)
    if session.Phase == "Finished" then return end

    local dt = VehicleSimulator.FIXED_DT
    session.Clock += dt
    if session.Phase == "Countdown" then
        StepCountdown(session, dt)
    else
        StepRunning(session, dt)
    end
end

-- Runs as many fixed steps as fit in elapsed seconds (carrying the remainder) and returns how many
-- ran. Never more than MAX_STEPS_PER_ADVANCE, so a server hitch cannot stall the frame.
function LiveSession.Advance(session: LiveSession, elapsed: number): number
    local dt = VehicleSimulator.FIXED_DT
    session.Accumulator += math.max(elapsed, 0)
    local steps = 0
    while session.Accumulator >= dt - 1e-9 and steps < LiveSession.MAX_STEPS_PER_ADVANCE do
        LiveSession.Step(session)
        session.Accumulator = math.max(session.Accumulator - dt, 0)
        steps += 1
    end
    if steps == LiveSession.MAX_STEPS_PER_ADVANCE then session.Accumulator = 0 end
    return steps
end

-- Events since the last call, oldest first
function LiveSession.TakeEvents(session: LiveSession): { LiveEvent }
    local events = session.Events
    session.Events = {}
    return events
end

function LiveSession.GetSnapshot(session: LiveSession): LiveSnapshot
    local state = session.State
    local bike = session.Bike
    local running = session.Phase ~= "Countdown"
    local time = if running then Elapsed(session) else 0
    return {
        Time = session.Clock,
        Phase = session.Phase,
        Distance = if running then session.Progress else 0,
        Speed = state.Speed,
        Rpm = state.Engine.Rpm,
        Gear = state.Gear,
        Lap = math.min(#session.LapTimes + 1, session.Settings.Laps),
        LapTime = if session.Phase == "Finished" then 0 else time - session.LapStart,
        LapValid = session.LapValid,
        BestLap = session.BestLap,
        Throttle = session.Input.Throttle,
        Brake = session.Input.Brake,
        X = bike.X,
        Y = bike.Y,
        Heading = bike.Heading,
        Lean = bike.Lean,
        HangOff = bike.HangOff,
        Pitch = bike.Pitch,
        Wheelie = bike.Wheelie,
        SteerAngle = bike.SteerAngle,
        FrontTravel = bike.Front.Compression,
        RearTravel = bike.Rear.Compression,
        FrontSpin = bike.Front.AngularVelocity,
        RearSpin = bike.Rear.AngularVelocity,
        Offset = session.Offset,
        Surface = session.Surface,
        Sliding = bike.Front.Sliding or bike.Rear.Sliding,
        Crashed = session.CrashTimer ~= nil,
    }
end

-- Snapshots go to every client several times a second, so they travel as a flat list of rounded
-- numbers. PACK_LAYOUT is the order; UnpackSnapshot reads it back (missing values read as 0).
LiveSession.PACK_LAYOUT = table.freeze({
    "Time", "Distance", "Speed", "Rpm", "Gear", "Phase", "Throttle", "Brake",
    "X", "Y", "Heading", "Lean", "HangOff", "Pitch", "Wheelie", "SteerAngle",
    "FrontTravel", "RearTravel", "FrontSpin", "RearSpin", "Offset", "Sliding", "Crashed",
})
local PACK_PRECISION: { [string]: number } = {
    Time = 1000, Distance = 100, Speed = 100, Rpm = 1, Throttle = 100, Brake = 100,
    X = 1000, Y = 1000, Heading = 10000, Lean = 10000, HangOff = 100, Pitch = 10000, Wheelie = 10000,
    SteerAngle = 10000, FrontTravel = 10000, RearTravel = 10000, FrontSpin = 10, RearSpin = 10, Offset = 100,
}
local PHASES: { LivePhase } = { "Countdown", "Running", "Finished" }

function LiveSession.PackSnapshot(snapshot: LiveSnapshot): { number }
    local packed = table.create(#LiveSession.PACK_LAYOUT)
    for index, key in LiveSession.PACK_LAYOUT do
        local value: any = (snapshot :: any)[key]
        if key == "Phase" then
            value = table.find(PHASES, value) or 1
        elseif type(value) == "boolean" then
            value = if value then 1 else 0
        else
            local precision = PACK_PRECISION[key]
            value = if precision then math.floor(value * precision + 0.5) / precision else value
        end
        packed[index] = value
    end
    return packed
end

-- The fields of a packed snapshot (what other riders' bikes and the prediction need)
export type PackedPose = {
    Time: number, Distance: number, Speed: number, Rpm: number, Gear: number, Phase: LivePhase,
    Throttle: number, Brake: number, X: number, Y: number, Heading: number, Lean: number, HangOff: number,
    Pitch: number, Wheelie: number, SteerAngle: number, FrontTravel: number, RearTravel: number,
    FrontSpin: number, RearSpin: number, Offset: number, Sliding: boolean, Crashed: boolean,
}

-- Nil when the list is not a packed snapshot
function LiveSession.UnpackSnapshot(packed: any): PackedPose?
    if type(packed) ~= "table" then return nil end
    local pose: any = {}
    for index, key in LiveSession.PACK_LAYOUT do
        local value = packed[index]
        if type(value) ~= "number" or value ~= value then value = 0 end
        if key == "Phase" then
            pose.Phase = PHASES[value] or "Countdown"
        elseif key == "Sliding" or key == "Crashed" then
            pose[key] = value == 1
        else
            pose[key] = value
        end
    end
    return pose :: PackedPose
end

-- Client prediction: moves the predicted bike by a correction (the server's pose minus what the
-- prediction had at the same moment): position, heading, lean and forward speed. Progress is
-- measured again from the new position.
function LiveSession.Nudge(session: LiveSession, dx: number, dy: number, dHeading: number, dLean: number, dSpeed: number)
    local bike = session.Bike
    bike.X += dx
    bike.Y += dy
    bike.Heading += dHeading
    if not session.CrashTimer then
        bike.Lean = math.clamp(bike.Lean + dLean, -session.Setup.MaxLean, session.Setup.MaxLean)
        bike.LeanCommand += dLean
        local speed = math.max(bike.VelocityX + dSpeed, 0)
        local change = speed - bike.VelocityX
        bike.VelocityX = speed
        bike.Front.AngularVelocity += change / session.Setup.WheelRadius
        bike.Rear.AngularVelocity += change / session.Setup.WheelRadius
        session.State.Speed = speed
    end
    Locate(session)
end

-- Client prediction: the server says the bike is down (or back up) and the prediction disagrees
function LiveSession.SetCrashed(session: LiveSession, crashed: boolean)
    if session.Phase ~= "Running" or crashed == (session.CrashTimer ~= nil) then return end
    if crashed then
        session.Bike.Crash = session.Bike.Crash or "Lowside"
        session.CrashTimer = LiveSession.CRASH_RESET_TIME
        session.LapValid = false
    else
        session.CrashTimer = 1e-9 -- Puts it back up on the next step
    end
end

return LiveSession

--!strict

--[[----------------------------------------------------------------------------------------

LIVE SESSION

One player driving live: time trials on a circuit, a drag pass, or a top speed run. The player
sends controls (throttle, brake, clutch, shifts, lane); the server steps this session at the fixed
step and owns every time it reports. The client runs the same module with the same controls to
predict what the server will say, then corrects towards the server's snapshots.

The vehicle model is the one-dimensional VehicleSimulator along the track centreline, exactly as
in CircuitRace, so a live lap and an AI lap obey the same physics. The lane is presentation only:
a sideways offset from the centreline that the 3D view uses. Vehicles do not collide.

Track limits: holding a corner past the tyres' grip (GripUsage above OFF_TRACK_GRIP for
OFF_TRACK_TIME) means the vehicle has left the road; that lap still counts towards the session
but cannot be a best lap or a record.

]]------------------------------------------------------------------------------------------

local RaceTypes = require("./RaceTypes")
local TrackTypes = require("./TrackTypes")
local Track = require("./Track")
local DragRace = require("./DragRace")
local TrackConfig = require("../../Race/TrackConfig")
local EngineTypes = require("../Engine/EngineTypes")
local VehicleTypes = require("../Vehicle/VehicleTypes")
local VehicleSimulator = require("../Vehicle/VehicleSimulator")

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
    Steer: number, -- -1 (left) to 1 (right): moves the lane, presentation only
}

export type LiveSettings = {
    Mode: LiveMode,
    TrackId: string, -- Circuit id for TimeTrial; ignored by Drag and TopSpeed
    Laps: number, -- TimeTrial only
    Transmission: TransmissionMode,
}

export type LapRecord = {
    Lap: number,
    Time: number, -- s
    Valid: boolean,
}

export type LiveEvent = {
    Kind: "Green" | "Lap" | "Finish" | "Fail",
    Time: number, -- s since green
    Lap: LapRecord?,
    Reason: string?,
}

-- What the server sends every snapshot (and the client uses for the HUD and the 3D view)
export type LiveSnapshot = {
    Time: number, -- s since the session started (countdown included)
    Phase: LivePhase,
    Distance: number, -- m since green (negative never; 0 on the grid)
    Speed: number, -- m/s
    Rpm: number,
    Gear: number,
    Lane: number, -- -1 to 1
    Lap: number, -- Lap being driven, from 1
    LapTime: number, -- s into the current lap
    LapValid: boolean,
    BestLap: number?,
    Throttle: number,
    Brake: number,
}

export type LiveSession = {
    Settings: LiveSettings,
    Track: TrackTypes.Track,
    Length: number, -- m: one lap, or the run distance for Drag and TopSpeed
    Vehicle: VehicleTypes.VehicleConfiguration,
    Engine: EngineTypes.EngineConfiguration,
    LaunchRpm: number,
    State: VehicleTypes.VehicleState,
    Input: VehicleTypes.VehicleInput,
    Road: VehicleTypes.RoadConditions,
    Controls: LiveControls,
    ShiftUpsSeen: number,
    ShiftDownsSeen: number,

    Phase: LivePhase,
    Clock: number, -- s since the session started
    Accumulator: number, -- s carried between Advance calls
    Countdown: number, -- s left before green
    LaunchStep: number, -- Steps since green (automatic launch)
    StartTime: number, -- state.Time at green
    StartDistance: number, -- state.Distance at green
    Lane: number,

    LapTimes: { LapRecord },
    LapStart: number, -- s since green
    LapValid: boolean,
    OffTrackTime: number, -- s spent past the grip limit in a row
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
LiveSession.OFF_TRACK_GRIP = 1.2 -- GripUsage above this has left the road
LiveSession.OFF_TRACK_TIME = 0.3 -- s past OFF_TRACK_GRIP before the lap is invalid
LiveSession.LANE_RATE = 1.2 -- Lane change per s at full steer
LiveSession.DRAG_DISTANCE = DragRace.QUARTER_MILE
LiveSession.TRAP_LENGTH = 20 -- m before the finish over which trap speed is averaged
LiveSession.SIXTY_FEET = 60 * 0.3048 -- m
LiveSession.TOP_SPEED_TRACK = "TOP_SPEED_STRAIGHT"
LiveSession.MAX_STEPS_PER_ADVANCE = VehicleSimulator.MAX_STEPS_PER_ADVANCE

local STRAIGHT_DRAG: TrackTypes.TrackDefinition = {
    Id = "DRAG_STRIP",
    Name = "Drag strip",
    Kind = "Straight",
    DefaultLaps = 1,
    Segments = { { Length = DragRace.QUARTER_MILE + 200 } },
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

-- Ready on the grid: engine running, first gear, pedal in, on launch control. Nil and the reason
-- when the build cannot start.
function LiveSession.New(entrant: Entrant, settings: LiveSettings): (LiveSession?, string?)
    local track = LiveSession.GetTrack(settings)
    if not track then return nil, "That track is not a circuit." end

    local prepared, _, _, problem = DragRace.Prepare(entrant)
    if not prepared then return nil, problem or "The vehicle could not start." end

    local length = if settings.Mode == "Drag" then LiveSession.DRAG_DISTANCE else track.Length
    local road: VehicleTypes.RoadConditions = { CornerRadius = 0, SurfaceFriction = 1 }
    prepared.Input.Road = road
    local state = prepared.State

    return {
        Settings = settings,
        Track = track,
        Length = length,
        Vehicle = prepared.Vehicle,
        Engine = prepared.Engine,
        LaunchRpm = prepared.LaunchRpm,
        State = state,
        Input = prepared.Input,
        Road = road,
        Controls = LiveSession.NewControls(),
        ShiftUpsSeen = 0,
        ShiftDownsSeen = 0,

        Phase = "Countdown",
        Clock = 0,
        Accumulator = 0,
        Countdown = LiveSession.COUNTDOWN,
        LaunchStep = 0,
        StartTime = state.Time,
        StartDistance = state.Distance,
        Lane = 0,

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
    return session.State.Time - session.StartTime
end

local function Travelled(session: LiveSession): number
    return session.State.Distance - session.StartDistance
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
    input.IgnitionOn = state.Engine.Rpm < session.LaunchRpm
    session.Road.CornerRadius = 0
    VehicleSimulator.Step(session.Vehicle, session.Engine, state, input, dt)
    input.IgnitionOn = true

    session.Countdown -= dt
    if session.Countdown <= 1e-9 then
        session.Phase = "Running"
        session.StartTime = state.Time
        session.StartDistance = state.Distance
        session.LapStart = 0
        table.insert(session.Events, { Kind = "Green", Time = 0 })
    end
end

local function SetDriveInputs(session: LiveSession)
    local controls = session.Controls
    local input = session.Input
    local mode = session.Settings.Transmission

    session.LaunchStep += 1
    input.Throttle = controls.Throttle
    input.Brake = controls.Brake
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

local function CheckLapLine(session: LiveSession, previousDistance: number, previousTime: number)
    local distance = Travelled(session)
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

local function StepRunning(session: LiveSession, dt: number)
    local state = session.State
    local controls = session.Controls

    ApplyShifts(session)
    SetDriveInputs(session)
    local distance = Travelled(session)
    session.Road.CornerRadius = Track.GetRadius(session.Track, distance) or 0

    local previousDistance = distance
    local previousTime = Elapsed(session)
    VehicleSimulator.Step(session.Vehicle, session.Engine, state, session.Input, dt)

    session.Lane = math.clamp(session.Lane + math.clamp(controls.Steer, -1, 1) * LiveSession.LANE_RATE * dt, -1, 1)
    session.TopSpeed = math.max(session.TopSpeed, state.Speed)

    if state.GripUsage > LiveSession.OFF_TRACK_GRIP then
        session.OffTrackTime += dt
        if session.OffTrackTime >= LiveSession.OFF_TRACK_TIME then session.LapValid = false end
    else
        session.OffTrackTime = 0
    end

    if session.Settings.Mode == "Drag" then
        local trapStart = session.Length - LiveSession.TRAP_LENGTH
        local now = Travelled(session)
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
    local running = session.Phase ~= "Countdown"
    local distance = if running then Travelled(session) else 0
    local time = if running then Elapsed(session) else 0
    return {
        Time = session.Clock,
        Phase = session.Phase,
        Distance = distance,
        Speed = state.Speed,
        Rpm = state.Engine.Rpm,
        Gear = state.Gear,
        Lane = session.Lane,
        Lap = math.min(#session.LapTimes + 1, session.Settings.Laps),
        LapTime = if session.Phase == "Finished" then 0 else time - session.LapStart,
        LapValid = session.LapValid,
        BestLap = session.BestLap,
        Throttle = session.Input.Throttle,
        Brake = session.Input.Brake,
    }
end

-- Map position along the centreline with the lane offset: x, y (m) and heading (rad, 0 = +X).
-- halfWidth is how far the lane may move from the centreline.
function LiveSession.GetPose(track: TrackTypes.Track, distance: number, lane: number, halfWidth: number): (number, number, number)
    local x, y, heading = Track.GetPosition(track, distance)
    local offset = math.clamp(lane, -1, 1) * halfWidth
    -- +lane is to the driver's right
    return x + math.sin(heading) * offset, y - math.cos(heading) * offset, heading
end

return LiveSession

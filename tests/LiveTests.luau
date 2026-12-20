--!strict

local TestRunner = require("./TestRunner")
local LiveSession = require("../src/shared/Simulation/Race/LiveSession")
local LiveRequest = require("../src/shared/Simulation/Race/LiveRequest")
local RaceDriver = require("../src/shared/Simulation/Race/RaceDriver")
local CircuitRace = require("../src/shared/Simulation/Race/CircuitRace")
local DragRace = require("../src/shared/Simulation/Race/DragRace")
local DragRequest = require("../src/shared/Simulation/Race/DragRequest")
local RaceTypes = require("../src/shared/Simulation/Race/RaceTypes")
local VehicleSimulator = require("../src/shared/Simulation/Vehicle/VehicleSimulator")
local Track = require("../src/shared/Simulation/Race/Track")
local TrackConfig = require("../src/shared/Race/TrackConfig")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local VehicleAssemblyConfig = require("../src/shared/Vehicle/VehicleAssemblyConfig")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local function Entrant(engine: string, vehicle: string): RaceTypes.Entrant
    return DragRace.NewEntrant(engine, (AssemblyConfig.Presets :: any)[engine], (VehicleAssemblyConfig.Presets :: any)[vehicle])
end

-- Rider aids are off unless asked for, so the physics tests see the bike as it is
local function Settings(mode: LiveSession.LiveMode, transmission: LiveSession.TransmissionMode?, laps: number?, aids: boolean?): LiveSession.LiveSettings
    return {
        Mode = mode, TrackId = "CLUB_CIRCUIT", Laps = laps or 1, Transmission = transmission or "Sequential",
        SteeringAssist = aids == true, BrakingAssist = aids == true,
    }
end

local function New(entrant: RaceTypes.Entrant, settings: LiveSession.LiveSettings): LiveSession.LiveSession
    local session, problem = LiveSession.New(entrant, settings)
    assert(session, problem)
    return session
end

local function StepSeconds(session: LiveSession.LiveSession, seconds: number)
    for _ = 1, math.floor(seconds / VehicleSimulator.FIXED_DT + 0.5) do
        LiveSession.Step(session)
    end
end

local GRAVITY = 9.80665

-- Lean that follows the centreline: aim at a point ahead (pure pursuit) and lean for the turn
-- that reaches it
local function SteerAlongLine(session: LiveSession.LiveSession, aimOffset: number?): number
    local bike = session.Bike
    local speed = math.max(bike.VelocityX, 1)
    local lookAhead = math.max(8, speed * 0.7)
    local x, y = Track.GetPoint(session.Track, session.LapDistance + lookAhead, aimOffset or 0)
    local angle = math.atan2(y - bike.Y, x - bike.X) - bike.Heading
    angle = (angle + math.pi) % (2 * math.pi) - math.pi
    local lateral = 2 * speed * speed * math.sin(angle) / lookAhead
    local lean = math.atan(lateral / GRAVITY)
    return math.clamp(-lean / session.Setup.MaxLean, -1, 1)
end

-- A "player" that rides like the AI: RaceDriver decides pedals and shifts, sent as controls, and
-- the lean follows the centreline
-- RaceDriver plans corner speeds with the one-dimensional grip, which is more than a leaned bike
-- with lean assist holds, so the test rider plans with this share of it
local RIDER_GRIP = 0.75

local function DriveLikeAi(session: LiveSession.LiveSession, maxSeconds: number, speedShare: number?)
    local profile = RaceDriver.BuildProfile(session.Vehicle, session.Track, RIDER_GRIP)
    local scratch = VehicleSimulator.NewInput()
    local controls = LiveSession.NewControls()
    local shiftRpm = select(2, DragRace.GetLaunchPoints(Entrant("Bike", "Supersport"), session.Engine))
    local steps = 0
    while session.Phase ~= "Finished" and steps < maxSeconds / VehicleSimulator.FIXED_DT do
        steps += 1
        if session.Phase == "Countdown" then
            controls.Throttle = 1
        else
            local snapshot = LiveSession.GetSnapshot(session)
            local target = RaceDriver.GetTarget(profile, snapshot.Distance, session.State.Speed) * (speedShare or 1)
            -- RaceDriver shifts the state itself; take the gear it wanted and send it as a counter instead
            local gear = session.State.Gear
            local probe = table.clone(session.State)
            RaceDriver.Control(session.Vehicle, probe, scratch, target, shiftRpm)
            if probe.TargetGear > gear and probe.ShiftTimer > 0 and session.State.ShiftTimer <= 0 then controls.ShiftUps += 1 end
            if probe.TargetGear < gear and probe.ShiftTimer > 0 and session.State.ShiftTimer <= 0 then controls.ShiftDowns += 1 end
            controls.Throttle = scratch.Throttle
            controls.Brake = scratch.Brake
            controls.Steer = SteerAlongLine(session)
        end
        LiveSession.SetControls(session, table.clone(controls))
        LiveSession.Step(session)
    end
end

return function(test: TestRunner.TestContext)
    test.Case("countdown: held on the line on launch control, green after COUNTDOWN", function()
        local session = New(Entrant("Bike", "Supersport"), Settings("TimeTrial"))
        local controls = LiveSession.NewControls()
        controls.Throttle = 1
        LiveSession.SetControls(session, controls)
        StepSeconds(session, LiveSession.COUNTDOWN - 0.1)
        ExpectEqual(session.Phase, "Countdown")
        ExpectNear(session.State.Speed, 0, 1e-9, "does not creep")
        ExpectTrue(session.State.Engine.Rpm < session.LaunchRpm + 600, `launch control {session.State.Engine.Rpm} vs {session.LaunchRpm}`)
        StepSeconds(session, 0.2)
        ExpectEqual(session.Phase, "Running")
        local events = LiveSession.TakeEvents(session)
        ExpectEqual(events[1].Kind, "Green")
        ExpectEqual(#LiveSession.TakeEvents(session), 0, "events are taken once")
    end)

    test.Case("a live lap ridden on the centreline stays on the road, close to the AI's lap", function()
        local entrant = Entrant("Bike", "Supersport")
        local session = New(entrant, Settings("TimeTrial"))
        DriveLikeAi(session, 400)
        ExpectEqual(session.Phase, "Finished")
        ExpectEqual(session.Failure, nil)
        ExpectEqual(session.Crashes, 0)
        ExpectEqual(#session.LapTimes, 1)
        local lap = session.LapTimes[1]
        ExpectTrue(lap.Valid, "the line stays on the road")
        ExpectEqual(session.BestLap, lap.Time)

        -- The 1D AI corners on more grip than lean allows, so the live lap is a little slower
        local race = CircuitRace.Run({ entrant }, { TrackId = "CLUB_CIRCUIT", Laps = 1, MaxLapTime = 300 }) :: CircuitRace.CircuitResult
        local aiLap = race.Lanes[1].LapTimes[1]
        ExpectTrue(lap.Time > aiLap * 0.97 and lap.Time < aiLap * 1.15, `live {lap.Time} vs AI {aiLap}`)
    end)

    test.Case("leaning: Steer left leans left and turns left, Steer right the other way", function()
        for _, steer in { -1, 1 } do
            local session = New(Entrant("Bike", "Supersport"), Settings("TopSpeed", "Automatic"))
            local controls = LiveSession.NewControls()
            controls.Throttle = 0.6
            LiveSession.SetControls(session, table.clone(controls))
            StepSeconds(session, LiveSession.COUNTDOWN + 4)
            controls.Throttle = 0.3
            controls.Steer = steer * 0.4
            LiveSession.SetControls(session, table.clone(controls))
            StepSeconds(session, 1.5)
            ExpectTrue(session.Bike.Lean * -steer > math.rad(10), `lean {math.deg(session.Bike.Lean)} for steer {steer}`)
            ExpectTrue(session.Bike.Heading * -steer > 0.05, `heading {session.Bike.Heading} for steer {steer}`)
            ExpectTrue(session.Offset * -steer > 0, "moved to that side")
            ExpectEqual(session.Crashes, 0)
        end
    end)

    test.Case("flat out without turning: off the road at the first corner, down at the barrier, back up after 2 s", function()
        local session = New(Entrant("LiterCP4", "Superbike"), Settings("TimeTrial", "Automatic"))
        local controls = LiveSession.NewControls()
        controls.Throttle = 1
        LiveSession.SetControls(session, controls)
        local crash = nil
        local seconds = 0
        while not crash and seconds < 60 do
            StepSeconds(session, 0.05)
            seconds += 0.05
            for _, event in LiveSession.TakeEvents(session) do
                if event.Kind == "Crash" then crash = event end
            end
        end
        ExpectTrue(crash ~= nil, "crashed")
        ExpectEqual((crash :: any).Reason, "Barrier")
        ExpectTrue(not session.LapValid, "that lap cannot count")
        ExpectTrue(session.State.Gear > 1, "the automatic gearbox upshifted on the way")
        ExpectTrue(LiveSession.GetSnapshot(session).Crashed)

        StepSeconds(session, LiveSession.CRASH_RESET_TIME + 0.05)
        local snapshot = LiveSession.GetSnapshot(session)
        ExpectEqual(snapshot.Crashed, false)
        ExpectEqual(session.Bike.Crash, nil)
        ExpectNear(session.Offset, 0, 0.5, "back on the centreline")
        ExpectEqual(session.State.Gear, 1)
        ExpectTrue(session.Phase == "Running", "the session goes on")
        StepSeconds(session, 3)
        ExpectTrue(session.State.Speed > 5, "and rides away")
    end)

    test.Case("rider aids: full throttle and no hands gets a clean lap on every circuit", function()
        for _, id in TrackConfig.CIRCUIT_ORDER do
            for _, entrant in { Entrant("Bike", "Supersport"), Entrant("LiterCP4", "Superbike") } do
                local settings = Settings("TimeTrial", "Automatic", 1, true)
                settings.TrackId = id
                local session = New(entrant, settings)
                local controls = LiveSession.NewControls()
                controls.Throttle = 1
                LiveSession.SetControls(session, controls)
                StepSeconds(session, 400)
                ExpectEqual(session.Phase, "Finished", id)
                ExpectEqual(session.Crashes, 0, `{id} {entrant.Name} crashes`)
                ExpectTrue(session.LapTimes[1] and session.LapTimes[1].Valid, `{id} {entrant.Name} valid lap`)
            end
        end
    end)

    test.Case("rider aids: fast left-right flicks are ridden without crashing, slowed for the flick", function()
        local getTrack = LiveSession.GetTrack
        local cases = {
            { 400, 250, 40, "Bike", "Supersport" },
            { 300, 300, 30, "LiterCP4", "Superbike" },
            { 500, 500, 60, "LiterCP4", "Superbike" },
        }
        for _, case in cases do
            local first, second, angle = case[1], case[2], math.rad(case[3])
            local track = Track.Build({
                Id = "ESS", Name = "Ess", Kind = "Straight", DefaultLaps = 1, Width = 14,
                Segments = {
                    { Length = 600 },
                    { Length = first * angle, Radius = first, Turn = 1 },
                    { Length = second * angle, Radius = second, Turn = -1 },
                    { Length = 600 },
                },
            } :: any)
            LiveSession.GetTrack = function() return track end
            local session = New(Entrant(case[4], case[5]), Settings("TopSpeed", "Automatic", 1, true))
            LiveSession.GetTrack = getTrack
            local controls = LiveSession.NewControls()
            controls.Throttle = 1
            LiveSession.SetControls(session, controls)
            local name = `{first}/{second} {case[5]}`
            local widest = 0
            for _ = 1, 50 * 240 do
                LiveSession.Step(session)
                if session.Phase == "Running" then widest = math.max(widest, math.abs(session.Offset)) end
                if session.Phase == "Finished" then break end
            end
            ExpectEqual(session.Phase, "Finished", name)
            ExpectEqual(session.Crashes, 0, `{name} crashes`)
            ExpectTrue(widest < 3, `{name} stays near the line ({widest} m)`)

            -- The flick is planned below the slower curve's own speed
            local profile = session.SpeedProfile :: RaceDriver.SpeedProfile
            local plain = RaceDriver.BuildProfile(session.Vehicle, track, LiveSession.ASSIST_GRIP, LiveSession.ASSIST_DECELERATION)
            local junction = 600 + first * angle
            ExpectTrue(RaceDriver.GetProfileSpeed(profile, junction) < RaceDriver.GetProfileSpeed(plain, junction + 5) * 0.9, `{name} slowed for the flick`)
        end
    end)

    test.Case("rider aids: A/D move the line across the track, and the bike follows it", function()
        local session = New(Entrant("Bike", "Supersport"), Settings("TopSpeed", "Automatic", 1, true))
        local controls = LiveSession.NewControls()
        controls.Throttle = 0.5
        LiveSession.SetControls(session, table.clone(controls))
        StepSeconds(session, LiveSession.COUNTDOWN + 4)
        controls.Steer = -1 -- left
        LiveSession.SetControls(session, table.clone(controls))
        StepSeconds(session, 0.8)
        controls.Steer = 0
        LiveSession.SetControls(session, table.clone(controls))
        StepSeconds(session, 4)
        ExpectNear(session.LineOffset, 4, 1e-6, "the line moved 4 m left and stays there")
        ExpectNear(session.Offset, 4, 0.5, "the bike rides on it")
        ExpectEqual(session.Crashes, 0)
        local edge = session.Track.Width / 2 - LiveSession.LINE_EDGE
        controls.Steer = 1
        LiveSession.SetControls(session, table.clone(controls))
        StepSeconds(session, 6)
        ExpectNear(session.LineOffset, -edge, 1e-6, "never past the tarmac")
    end)

    test.Case("shift counters: a repeated packet shifts once; Manual refuses without the clutch", function()
        local session = New(Entrant("Bike", "Supersport"), Settings("TimeTrial", "Sequential"))
        StepSeconds(session, LiveSession.COUNTDOWN + 0.05)
        local controls = LiveSession.NewControls()
        controls.Throttle = 1
        LiveSession.SetControls(session, controls)
        StepSeconds(session, 3)
        local gear = session.State.Gear
        controls.ShiftUps = 1
        LiveSession.SetControls(session, table.clone(controls))
        StepSeconds(session, 0.5)
        LiveSession.SetControls(session, table.clone(controls)) -- same packet again
        StepSeconds(session, 0.5)
        ExpectEqual(session.State.Gear, gear + 1)

        local manual = New(Entrant("Bike", "Supersport"), Settings("TimeTrial", "Manual"))
        StepSeconds(manual, LiveSession.COUNTDOWN + 0.05)
        local manualControls = LiveSession.NewControls()
        manualControls.Throttle = 0.6
        LiveSession.SetControls(manual, table.clone(manualControls))
        StepSeconds(manual, 3)
        local manualGear = manual.State.Gear
        manualControls.ShiftUps = 1
        LiveSession.SetControls(manual, table.clone(manualControls))
        StepSeconds(manual, 0.5)
        ExpectEqual(manual.State.Gear, manualGear, "no clutch, no shift")
        manualControls.Clutch = 1
        manualControls.ShiftUps = 2
        LiveSession.SetControls(manual, table.clone(manualControls))
        StepSeconds(manual, 0.5)
        ExpectEqual(manual.State.Gear, manualGear + 1, "clutch down, shift")
    end)

    test.Case("drag pass: finishes at the quarter mile with 60 ft and trap speed, close to the drag race", function()
        local entrant = Entrant("Bike", "Supersport")
        local session = New(entrant, Settings("Drag", "Automatic"))
        local controls = LiveSession.NewControls()
        controls.Throttle = 1
        LiveSession.SetControls(session, controls)
        StepSeconds(session, 40)
        ExpectEqual(session.Phase, "Finished")
        local finish = session.FinishTime :: number
        ExpectTrue(session.SixtyFoot ~= nil and (session.SixtyFoot :: number) < finish, "60 ft")
        ExpectTrue(session.TrapSpeed ~= nil and math.abs((session.TrapSpeed :: number) - session.State.Speed) < 3, "trap speed")
        local lane = DragRace.RunLane(entrant)
        local elapsed = lane.FinishTime :: number
        ExpectTrue(math.abs(finish - elapsed) / elapsed < 0.1, `live {finish} vs drag {elapsed}`)
    end)

    test.Case("Advance runs whole fixed steps, carries the rest and caps a hitch", function()
        local session = New(Entrant("Bike", "Supersport"), Settings("TimeTrial"))
        local dt = VehicleSimulator.FIXED_DT
        ExpectEqual(LiveSession.Advance(session, dt * 2.5), 2)
        ExpectEqual(LiveSession.Advance(session, dt * 0.5), 1)
        ExpectEqual(LiveSession.Advance(session, 10), LiveSession.MAX_STEPS_PER_ADVANCE)
        ExpectEqual(session.Accumulator, 0)
    end)

    test.Case("track: projecting a point gives back its distance and offset; surfaces by offset", function()
        for _, id in TrackConfig.CIRCUIT_ORDER do
            local track = Track.Build(TrackConfig.Get(id) :: any)
            for distance = 5, track.Length - 5, 37 do
                for _, offset in { -9, -2, 0, 3.5, 11 } do
                    local x, y = Track.GetPoint(track, distance, offset)
                    local point = Track.Project(track, x, y, distance)
                    ExpectNear(point.Distance, distance, 1e-6, `{id} at {distance}`)
                    ExpectNear(point.Offset, offset, 1e-6, `{id} offset at {distance}`)
                end
            end
        end
        local track = Track.Build(TrackConfig.Get("CLUB_CIRCUIT") :: any)
        local straight = track.Segments[1]
        local corner = track.Segments[2] -- a left turn
        ExpectEqual(Track.GetSurface(track, straight, 5.9), "Tarmac")
        ExpectEqual(Track.GetSurface(track, straight, -6.5), "Kerb")
        ExpectEqual(Track.GetSurface(track, straight, 10), "Grass")
        ExpectEqual(Track.GetSurface(track, corner, -10), "Gravel", "outside of a left turn")
        ExpectEqual(Track.GetSurface(track, corner, 10), "Grass", "inside")
        ExpectEqual(Track.GetSurface(track, straight, 6 + track.RunOff + 0.1), "Barrier")
        local x, y, heading = Track.GetPoint(track, 10, 4)
        ExpectNear(x, 10, 1e-9)
        ExpectNear(y, 4, 1e-9, "positive offset is to the left")
        ExpectNear(heading, 0, 1e-9)
    end)

    test.Case("snapshots pack into a flat list and back; a nudge moves the predicted bike", function()
        local session = New(Entrant("Bike", "Supersport"), Settings("TimeTrial"))
        local controls = LiveSession.NewControls()
        controls.Throttle = 0.5
        LiveSession.SetControls(session, controls)
        StepSeconds(session, LiveSession.COUNTDOWN + 2)
        local snapshot = LiveSession.GetSnapshot(session)
        local packed = LiveSession.PackSnapshot(snapshot)
        ExpectEqual(#packed, #LiveSession.PACK_LAYOUT)
        local pose = LiveSession.UnpackSnapshot(packed) :: LiveSession.PackedPose
        ExpectEqual(pose.Phase, "Running")
        ExpectEqual(pose.Gear, snapshot.Gear)
        ExpectNear(pose.X, snapshot.X, 1e-3)
        ExpectNear(pose.Speed, snapshot.Speed, 0.01)
        ExpectEqual(pose.Crashed, false)
        ExpectEqual(LiveSession.UnpackSnapshot("nope"), nil)
        ExpectEqual((LiveSession.UnpackSnapshot({}) :: any).Phase, "Countdown", "missing values read as defaults")

        local before = session.Progress
        LiveSession.Nudge(session, 2, 0, 0, 0, 1)
        ExpectNear(session.Progress, before + 2, 1e-6, "progress follows the new position")
        ExpectNear(session.Bike.VelocityX, snapshot.Speed + 1, 1e-6)
        LiveSession.SetCrashed(session, true)
        ExpectTrue(LiveSession.GetSnapshot(session).Crashed)
        LiveSession.SetCrashed(session, false)
        LiveSession.Step(session)
        ExpectEqual(LiveSession.GetSnapshot(session).Crashed, false)
    end)

    test.Case("requests: bad modes and counters are refused, pedals clamped, laps capped", function()
        local entrant = DragRequest.FromEntrant(Entrant("Bike", "Supersport"))
        local good = { Entrant = entrant, Mode = "TimeTrial", TrackId = "ROAD_COURSE", Laps = 99, Transmission = "Manual" }
        local start = LiveRequest.SanitizeStart(good)
        ExpectTrue(start ~= nil, "valid request")
        ExpectEqual((start :: any).Settings.Laps, LiveSession.MAX_LAPS)
        ExpectEqual((start :: any).Settings.SteeringAssist, true, "aids default on")
        local noAids = LiveRequest.SanitizeStart({ Entrant = entrant, Mode = "TimeTrial", TrackId = "ROAD_COURSE", Laps = 1, Transmission = "Manual", SteeringAssist = false, BrakingAssist = "yes" }) :: any
        ExpectEqual(noAids.Settings.SteeringAssist, false)
        ExpectEqual(noAids.Settings.BrakingAssist, true)
        ExpectEqual(LiveRequest.SanitizeStart({ Entrant = entrant, Mode = "Teleport", TrackId = "ROAD_COURSE", Laps = 1, Transmission = "Manual" }), nil)
        ExpectEqual(LiveRequest.SanitizeStart({ Entrant = entrant, Mode = "TimeTrial", TrackId = "TOP_SPEED_STRAIGHT", Laps = 1, Transmission = "Manual" }), nil)
        ExpectTrue(LiveRequest.SanitizeStart({ Entrant = entrant, Mode = "TopSpeed", TrackId = "", Laps = 0 / 0, Transmission = "Automatic" }) ~= nil, "laps ignored outside time trials")

        local controls = LiveRequest.SanitizeControls({ Throttle = 7, Brake = -1, Clutch = 0 / 0, ShiftUps = 3.7, ShiftDowns = 0, Steer = -9 }) :: LiveSession.LiveControls
        ExpectEqual(controls.Throttle, 1)
        ExpectEqual(controls.Brake, 0)
        ExpectEqual(controls.Clutch, 0)
        ExpectEqual(controls.ShiftUps, 3)
        ExpectEqual(controls.Steer, -1)
        ExpectEqual(LiveRequest.SanitizeControls({ Throttle = 1, Brake = 0, Clutch = 0, ShiftUps = -1, ShiftDowns = 0, Steer = 0 }), nil)
        ExpectEqual(LiveRequest.SanitizeControls("fast"), nil)
    end)
end

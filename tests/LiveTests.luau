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
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local VehicleAssemblyConfig = require("../src/shared/Vehicle/VehicleAssemblyConfig")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local function Entrant(engine: string, vehicle: string): RaceTypes.Entrant
    return DragRace.NewEntrant(engine, (AssemblyConfig.Presets :: any)[engine], (VehicleAssemblyConfig.Presets :: any)[vehicle])
end

local function Settings(mode: LiveSession.LiveMode, transmission: LiveSession.TransmissionMode?, laps: number?): LiveSession.LiveSettings
    return { Mode = mode, TrackId = "CLUB_CIRCUIT", Laps = laps or 1, Transmission = transmission or "Sequential" }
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

-- A "player" that drives like the AI: RaceDriver decides pedals and shifts, sent as controls
local function DriveLikeAi(session: LiveSession.LiveSession, maxSeconds: number)
    local profile = RaceDriver.BuildProfile(session.Vehicle, session.Track)
    local scratch = VehicleSimulator.NewInput()
    local controls = LiveSession.NewControls()
    local shiftRpm = select(2, DragRace.GetLaunchPoints(Entrant("Stock", "Hatchback"), session.Engine))
    local steps = 0
    while session.Phase ~= "Finished" and steps < maxSeconds / VehicleSimulator.FIXED_DT do
        steps += 1
        if session.Phase == "Countdown" then
            controls.Throttle = 1
        else
            local snapshot = LiveSession.GetSnapshot(session)
            local target = RaceDriver.GetTarget(profile, snapshot.Distance, session.State.Speed)
            -- RaceDriver shifts the state itself; take the gear it wanted and send it as a counter instead
            local gear = session.State.Gear
            local probe = table.clone(session.State)
            RaceDriver.Control(session.Vehicle, probe, scratch, target, shiftRpm)
            if probe.TargetGear > gear and probe.ShiftTimer > 0 and session.State.ShiftTimer <= 0 then controls.ShiftUps += 1 end
            if probe.TargetGear < gear and probe.ShiftTimer > 0 and session.State.ShiftTimer <= 0 then controls.ShiftDowns += 1 end
            controls.Throttle = scratch.Throttle
            controls.Brake = scratch.Brake
        end
        LiveSession.SetControls(session, table.clone(controls))
        LiveSession.Step(session)
    end
end

return function(test: TestRunner.TestContext)
    test.Case("countdown: held on the line on launch control, green after COUNTDOWN", function()
        local session = New(Entrant("Stock", "Hatchback"), Settings("TimeTrial"))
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

    test.Case("a live lap driven like the AI matches the AI's own lap within 3%", function()
        local entrant = Entrant("Stock", "Hatchback")
        local session = New(entrant, Settings("TimeTrial"))
        DriveLikeAi(session, 400)
        ExpectEqual(session.Phase, "Finished")
        ExpectEqual(session.Failure, nil)
        ExpectEqual(#session.LapTimes, 1)
        local lap = session.LapTimes[1]
        ExpectTrue(lap.Valid, "the AI's line stays on the road")
        ExpectEqual(session.BestLap, lap.Time)

        local race = CircuitRace.Run({ entrant }, { TrackId = "CLUB_CIRCUIT", Laps = 1, MaxLapTime = 300 }) :: CircuitRace.CircuitResult
        local aiLap = race.Lanes[1].LapTimes[1]
        ExpectTrue(math.abs(lap.Time - aiLap) / aiLap < 0.03, `live {lap.Time} vs AI {aiLap}`)
    end)

    test.Case("flat out into the first corner leaves the road: that lap cannot be a best lap", function()
        local session = New(Entrant("Turbo", "Coupe"), Settings("TimeTrial", "Automatic"))
        local controls = LiveSession.NewControls()
        controls.Throttle = 1
        LiveSession.SetControls(session, controls)
        local cornerStart = session.Track.Segments[2].Start
        local seconds = 0
        while LiveSession.GetSnapshot(session).Distance < cornerStart + 30 and seconds < 120 do
            StepSeconds(session, 0.1)
            seconds += 0.1
        end
        ExpectTrue(not session.LapValid, "off the road")
        ExpectTrue(session.State.Gear > 1, "the automatic gearbox upshifted")
    end)

    test.Case("shift counters: a repeated packet shifts once; Manual refuses without the clutch", function()
        local session = New(Entrant("Stock", "Hatchback"), Settings("TimeTrial", "Sequential"))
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

        local manual = New(Entrant("Stock", "Hatchback"), Settings("TimeTrial", "Manual"))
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
        local entrant = Entrant("Stock", "Hatchback")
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
        local session = New(Entrant("Stock", "Hatchback"), Settings("TimeTrial"))
        local dt = VehicleSimulator.FIXED_DT
        ExpectEqual(LiveSession.Advance(session, dt * 2.5), 2)
        ExpectEqual(LiveSession.Advance(session, dt * 0.5), 1)
        ExpectEqual(LiveSession.Advance(session, 10), LiveSession.MAX_STEPS_PER_ADVANCE)
        ExpectEqual(session.Accumulator, 0)
    end)

    test.Case("pose: a positive lane is to the driver's right", function()
        local session = New(Entrant("Stock", "Hatchback"), Settings("TimeTrial"))
        local x, y, heading = LiveSession.GetPose(session.Track, 10, 1, 4)
        ExpectNear(x, 10, 1e-9)
        ExpectNear(y, -4, 1e-9)
        ExpectNear(heading, 0, 1e-9)
    end)

    test.Case("requests: bad modes and counters are refused, pedals clamped, laps capped", function()
        local entrant = DragRequest.FromEntrant(Entrant("Stock", "Hatchback"))
        local good = { Entrant = entrant, Mode = "TimeTrial", TrackId = "ROAD_COURSE", Laps = 99, Transmission = "Manual" }
        local start = LiveRequest.SanitizeStart(good)
        ExpectTrue(start ~= nil, "valid request")
        ExpectEqual((start :: any).Settings.Laps, LiveSession.MAX_LAPS)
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

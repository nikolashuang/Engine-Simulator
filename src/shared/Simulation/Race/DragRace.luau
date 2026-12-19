--!strict

--[[----------------------------------------------------------------------------------------

DRAG RACE

Runs two (or more) independently configured vehicles down a straight at the shared fixed step.
Every lane gets the same standardized launch, so only the builds differ:

    1. start and settle at idle, clutch pedal in, first gear
    2. stage: launch control holds the engine at LaunchRpm (spark cut above it) for STAGE_TIME,
       which also lets a turbo build what boost it can against no load
    3. green: full throttle, the pedal comes out over CLUTCH_RELEASE_TIME, upshifts at ShiftRpm

Reaction time is zero for everyone. Timing follows the drag strip convention: the ET clock starts
when the vehicle has rolled ROLLOUT past the start line (leaving the stage beam); the race is won
by whoever reaches the finish line first after green. Lanes do not interact.

]]------------------------------------------------------------------------------------------

local RaceTypes = require("./RaceTypes")
local EngineTypes = require("../Engine/EngineTypes")
local EngineMileage = require("../Engine/EngineMileage")
local EngineAssembly = require("../Engine/EngineAssembly")
local VehicleTypes = require("../Vehicle/VehicleTypes")
local VehiclePartTypes = require("../Vehicle/VehiclePartTypes")
local VehicleSimulator = require("../Vehicle/VehicleSimulator")
local VehicleBuild = require("../Vehicle/VehicleBuild")
local Drivetrain = require("../Vehicle/Drivetrain")
local RunRecorder = require("../Vehicle/RunRecorder")

type Entrant = RaceTypes.Entrant
type LaneResult = RaceTypes.LaneResult
type RaceResult = RaceTypes.RaceResult
type RaceSettings = RaceTypes.RaceSettings

local FEET = 0.3048 -- m

local DragRace = {}

DragRace.QUARTER_MILE = 402.336 -- m
DragRace.EIGHTH_MILE = 201.168 -- m
DragRace.ROLLOUT = 11.5 * 0.0254 -- m from the start line to leaving the stage beam (typical strip setup)
DragRace.STARTER_TIME = 1.0 -- s, the ECU needs two crank turns before the first firing
DragRace.IDLE_TIME = 3 -- s
DragRace.STAGE_TIME = 2.5 -- s at the launch rpm before green
DragRace.CLUTCH_RELEASE_TIME = 0.2 -- s for the pedal to come fully out (standardized)
DragRace.TELEMETRY_INTERVAL = 1 / 20 -- s between telemetry samples sent for playback
DragRace.TIE_MARGIN = 1e-4 -- s
DragRace.MIN_LAUNCH_ABOVE_IDLE = 300 -- rpm
DragRace.DEFAULT_SETTINGS = table.freeze({
    Distance = DragRace.QUARTER_MILE,
    MaxTime = 40,
})

--SETUP--

-- The vehicle an entrant races (built around its engine), or nil and why
function DragRace.GetVehicle(entrant: Entrant): (VehicleTypes.VehicleConfiguration?, string?, VehiclePartTypes.VehicleBuildResult)
    local result = VehicleBuild.Build(entrant.Vehicle, entrant.Assembly)
    if not result.Vehicle then
        local first = result.Issues[1]
        return nil, if first then first.Message else "The vehicle cannot be built.", result
    end
    return result.Vehicle, nil, result
end

-- Launch and shift rpm limited to what the engine can do: launch between idle and the limiter, shift above launch
function DragRace.GetLaunchPoints(entrant: Entrant, engine: EngineTypes.EngineConfiguration): (number, number)
    local limits = engine.Limits
    local launch = math.clamp(entrant.LaunchRpm, limits.IdleRpm + DragRace.MIN_LAUNCH_ABOVE_IDLE, limits.RevLimitRpm - 100)
    local shift = math.clamp(entrant.ShiftRpm, launch, limits.RevLimitRpm)
    return launch, shift
end

-- Default entrant: launch at 60% of the rev limit and shift 200 rpm under it
function DragRace.NewEntrant(name: string, assembly: EngineTypes.EngineAssembly, vehicle: VehiclePartTypes.VehicleAssembly): Entrant
    local revLimit = assembly.Settings.RevLimitRpm
    return {
        Name = name,
        Assembly = assembly,
        Vehicle = vehicle,
        LaunchRpm = math.floor(revLimit * 0.6 / 100) * 100,
        ShiftRpm = revLimit - 200,
    }
end

--LANE--

local function Dnf(entrant: Entrant, vehicleName: string, outcome: EngineTypes.AssemblyOutcome, reason: string): LaneResult
    return {
        Name = entrant.Name,
        VehicleName = vehicleName,
        VehicleKind = "Motorcycle",
        Outcome = outcome,
        Finished = false,
        DidNotFinish = reason,
        FinishTime = nil,
        Slip = {},
        PeakSpeed = 0,
        WheelspinTime = 0,
        ClutchTemperature = Drivetrain.AMBIENT_TEMPERATURE,
        Shifts = 0,
        Telemetry = {},
    }
end

local function StepFor(vehicle: VehicleTypes.VehicleConfiguration, engine: EngineTypes.EngineConfiguration, state: VehicleTypes.VehicleState, input: VehicleTypes.VehicleInput, seconds: number, control: (() -> ())?)
    local dt = VehicleSimulator.FIXED_DT
    for _ = 1, math.floor(seconds / dt + 0.5) do
        if control then control() end
        VehicleSimulator.Step(vehicle, engine, state, input, dt)
    end
end

-- A vehicle ready on the line: started, in first with the pedal in, held on launch control
export type PreparedLane = {
    Vehicle: VehicleTypes.VehicleConfiguration,
    Engine: EngineTypes.EngineConfiguration,
    Outcome: EngineTypes.AssemblyOutcome,
    State: VehicleTypes.VehicleState,
    Input: VehicleTypes.VehicleInput,
    LaunchRpm: number,
    ShiftRpm: number,
}

-- The standardized start every event uses. Returns nil, the vehicle name, outcome and reason if it cannot start.
function DragRace.Prepare(entrant: Entrant): (PreparedLane?, string, EngineTypes.AssemblyOutcome, string?)
    local vehicle, vehicleProblem = DragRace.GetVehicle(entrant)
    if not vehicle then return nil, entrant.Vehicle.Name, "CannotAssemble", vehicleProblem or "No vehicle." end

    local build = EngineAssembly.Build(entrant.Assembly)
    local engine = build.Config
    if not engine then return nil, vehicle.Name, build.Outcome, "The engine cannot be assembled." end

    local launchRpm, shiftRpm = DragRace.GetLaunchPoints(entrant, engine)
    local state = VehicleSimulator.NewState(engine)
    if entrant.Condition then
        state.Engine.Condition = table.clone(entrant.Condition)
    end
    local input = VehicleSimulator.NewInput()

    -- Start, idle, pedal in, first gear
    input.IgnitionOn = true
    input.StarterEngaged = true
    StepFor(vehicle, engine, state, input, DragRace.STARTER_TIME)
    input.StarterEngaged = false
    StepFor(vehicle, engine, state, input, DragRace.IDLE_TIME)
    input.ClutchPedal = 1
    VehicleSimulator.Shift(vehicle, state, 1)
    StepFor(vehicle, engine, state, input, vehicle.Drivetrain.ShiftTime + 0.1)

    -- Stage on launch control (spark cut above the launch rpm)
    StepFor(vehicle, engine, state, input, DragRace.STAGE_TIME, function()
        local below = state.Engine.Rpm < launchRpm
        input.Throttle = 1
        input.IgnitionOn = below
    end)
    input.IgnitionOn = true
    if not state.Engine.IsRunning and state.Engine.Rpm < engine.Limits.IdleRpm * 0.5 then
        return nil, vehicle.Name, build.Outcome, "The engine would not run on the line."
    end

    return {
        Vehicle = vehicle,
        Engine = engine,
        Outcome = build.Outcome,
        State = state,
        Input = input,
        LaunchRpm = launchRpm,
        ShiftRpm = shiftRpm,
    }, vehicle.Name, build.Outcome, nil
end

-- Pedal position after green: comes fully out over CLUTCH_RELEASE_TIME and stays out through every shift
function DragRace.GetLaunchPedal(step: number): number
    local releaseSteps = math.max(math.floor(DragRace.CLUTCH_RELEASE_TIME / VehicleSimulator.FIXED_DT + 0.5), 1)
    return if step <= releaseSteps then 1 - step / releaseSteps else 0
end

function DragRace.RunLane(entrant: Entrant, settings: RaceSettings?): LaneResult
    local raceSettings = settings or DragRace.DEFAULT_SETTINGS
    local prepared, vehicleName, outcome, problem = DragRace.Prepare(entrant)
    if not prepared then return Dnf(entrant, vehicleName, outcome, problem or "Could not start.") end

    local vehicle = prepared.Vehicle
    local engine = prepared.Engine
    local state = prepared.State
    local input = prepared.Input
    local shiftRpm = prepared.ShiftRpm
    local dt = VehicleSimulator.FIXED_DT

    -- Green
    local greenTime = state.Time
    local startDistance = state.Distance
    local recorder = RunRecorder.New(state, 0)
    local telemetry: { RaceTypes.TelemetrySample } = {}
    local nextTelemetry = 0
    local wheelspin = 0
    local shifts = 0
    local peakSpeed = 0
    local step = 0
    local finishTime: number? = nil
    local failure: string? = nil

    local function AddTelemetry(time: number)
        table.insert(telemetry, {
            Time = time,
            Distance = state.Distance - startDistance,
            Speed = state.Speed,
            Rpm = state.Engine.Rpm,
            Gear = state.Gear,
            Boost = state.Engine.ManifoldPressure - 101325,
            SlipRatio = state.SlipRatio,
        })
    end
    AddTelemetry(0)
    nextTelemetry = DragRace.TELEMETRY_INTERVAL

    while true do
        local time = state.Time - greenTime
        if time >= raceSettings.MaxTime then
            failure = "Ran out of time."
            break
        end

        step += 1
        input.Throttle = 1
        -- Pedal fully out after the release: the clutch stays engaged through every shift
        input.ClutchPedal = DragRace.GetLaunchPedal(step)
        -- Riders hold the gear while the tyre is spinning; shifting mid-spin only bogs the engine
        if not state.TyreSliding and VehicleSimulator.GetAutoShiftDirection(vehicle, state, shiftRpm) > 0 then
            if VehicleSimulator.Shift(vehicle, state, 1) then shifts += 1 end
        end

        local previousDistance = state.Distance - startDistance
        local previousTime = time
        VehicleSimulator.Step(vehicle, engine, state, input, dt)
        RunRecorder.Record(recorder, state)
        time = state.Time - greenTime
        local distance = state.Distance - startDistance

        if state.TyreSliding then wheelspin += dt end
        peakSpeed = math.max(peakSpeed, state.Speed)
        if time >= nextTelemetry - 1e-9 then
            AddTelemetry(time)
            nextTelemetry += DragRace.TELEMETRY_INTERVAL
        end

        if distance >= raceSettings.Distance then
            local fraction = (raceSettings.Distance - previousDistance) / math.max(distance - previousDistance, 1e-9)
            finishTime = previousTime + fraction * (time - previousTime)
            AddTelemetry(time)
            break
        end
        if state.Engine.Failure then
            failure = `Engine failure: {state.Engine.Failure}.`
            break
        end
        if state.Speed <= 0 and not state.Engine.IsRunning and time > 1 then
            failure = "Stalled on the line."
            break
        end
    end

    -- Timing from leaving the stage beam
    local rolloutTime = RunRecorder.GetTimeAtDistance(recorder, DragRace.ROLLOUT)
    local function Et(distance: number): number?
        local atDistance = RunRecorder.GetTimeAtDistance(recorder, distance)
        if not atDistance or not rolloutTime then return nil end
        return atDistance - rolloutTime
    end

    local slip: RaceTypes.TimingSlip = {
        SixtyFoot = Et(60 * FEET),
        ThreeThirtyFoot = Et(330 * FEET),
        EighthMile = Et(DragRace.EIGHTH_MILE),
        EighthMileSpeed = RunRecorder.GetSpeedAtDistance(recorder, DragRace.EIGHTH_MILE),
        ThousandFoot = Et(1000 * FEET),
        QuarterMile = Et(DragRace.QUARTER_MILE),
        QuarterMileSpeed = RunRecorder.GetSpeedAtDistance(recorder, DragRace.QUARTER_MILE),
    }

    return {
        Name = entrant.Name,
        VehicleName = vehicle.Name,
        VehicleKind = vehicle.Kind,
        Outcome = outcome,
        Finished = finishTime ~= nil,
        DidNotFinish = if finishTime then nil else failure,
        FinishTime = finishTime,
        Slip = slip,
        PeakSpeed = peakSpeed,
        WheelspinTime = wheelspin,
        ClutchTemperature = state.ClutchTemperature,
        Shifts = shifts,
        Telemetry = telemetry,
        EngineUse = EngineMileage.GetUse(state.Engine, state.Distance),
    }
end

--RACE--

function DragRace.Run(entrants: { Entrant }, settings: RaceSettings?): RaceResult
    local raceSettings = settings or DragRace.DEFAULT_SETTINGS
    local lanes: { LaneResult } = {}
    for _, entrant in entrants do
        table.insert(lanes, DragRace.RunLane(entrant, raceSettings))
    end

    -- First to the finish line after green wins
    local winner: number? = nil
    local best = math.huge
    local second = math.huge
    for index, lane in lanes do
        local finish = lane.FinishTime
        if finish then
            if finish < best then
                second = best
                best = finish
                winner = index
            elseif finish < second then
                second = finish
            end
        end
    end

    local margin: number? = nil
    if winner and second < math.huge then
        margin = second - best
        if margin < DragRace.TIE_MARGIN then winner = nil end
    end

    return {
        Distance = raceSettings.Distance,
        Lanes = lanes,
        Winner = winner,
        Margin = margin,
    }
end

return DragRace

--!strict

--[[----------------------------------------------------------------------------------------

CIRCUIT RACE

Laps of a circuit (Phase 13): circuit races, endurance runs and motorcycle road racing all use
this. Every entrant gets the standardized start from DragRace.Prepare, then the RaceDriver drives
the lap at the fixed step. The track gives the corner radius each step; VehicleSimulator turns
that into lateral load (friction circle), so grip, downforce, mass, power and gearing all decide
the lap time.

Lanes do not interact (no overtaking or blocking); positions come from finishing times. An
engine failure or running out of time ends a lane. Endurance runs report fuel, temperatures and
part condition at the end.

]]------------------------------------------------------------------------------------------

local RaceTypes = require("./RaceTypes")
local TrackTypes = require("./TrackTypes")
local Track = require("./Track")
local RaceDriver = require("./RaceDriver")
local DragRace = require("./DragRace")
local TrackConfig = require("../../Race/TrackConfig")
local EngineTypes = require("../Engine/EngineTypes")
local EngineMileage = require("../Engine/EngineMileage")
local VehicleSimulator = require("../Vehicle/VehicleSimulator")

type Entrant = RaceTypes.Entrant

export type CircuitSample = {
    Time: number, -- s from green
    Distance: number, -- m from the start line, all laps
    Speed: number, -- m/s
    Rpm: number,
    Gear: number,
}

export type CircuitLane = {
    Name: string,
    VehicleName: string,
    VehicleKind: "Car" | "Motorcycle",
    Outcome: EngineTypes.AssemblyOutcome,
    Finished: boolean,
    DidNotFinish: string?,
    FinishTime: number?, -- s from green to the end of the last lap
    LapTimes: { number },
    BestLap: number?,
    Distance: number, -- m covered
    TopSpeed: number, -- m/s
    MinCornerSpeed: number, -- m/s, slowest point after the first lap started
    FuelUsed: number, -- kg
    MaxCoolantTemperature: number, -- K
    MinCondition: number, -- Worst part condition at the end (1 = new)
    RanWide: number, -- Times the vehicle went past its grip in a corner
    Shifts: number,
    Telemetry: { CircuitSample },
    EngineUse: EngineTypes.EngineUse?, -- Miles and wear this run put on the engine (nil if it never started)
}

export type CircuitSettings = {
    TrackId: string,
    Laps: number,
    MaxLapTime: number, -- s per lap before a lane is called DNF
    Surface: number?, -- Tyre friction multiplier for the whole track
}

export type CircuitResult = {
    TrackId: string,
    TrackName: string,
    Laps: number,
    Lanes: { CircuitLane },
    Order: { number }, -- Lane indices, first to last (DNFs by distance covered)
    Winner: number?,
    Margin: number?, -- s between first and second
}

local CircuitRace = {}

CircuitRace.MAX_LAPS = 30
CircuitRace.DEFAULT_MAX_LAP_TIME = 300 -- s
CircuitRace.YIELD_STEPS = 2400 -- fixed steps between yields (10 s of simulated time)
CircuitRace.TIE_MARGIN = 1e-4 -- s

local function TelemetryInterval(laps: number): number
    return if laps > 5 then 1 else 0.25
end

local function WorstCondition(condition: EngineTypes.EngineCondition): number
    local worst = 1
    for _, value in condition :: any do
        worst = math.min(worst, value)
    end
    return worst
end

local function Dnf(entrant: Entrant, vehicleName: string, outcome: EngineTypes.AssemblyOutcome, reason: string): CircuitLane
    return {
        Name = entrant.Name,
        VehicleName = vehicleName,
        VehicleKind = "Motorcycle",
        Outcome = outcome,
        Finished = false,
        DidNotFinish = reason,
        LapTimes = {},
        Distance = 0,
        TopSpeed = 0,
        MinCornerSpeed = 0,
        FuelUsed = 0,
        MaxCoolantTemperature = 0,
        MinCondition = 1,
        RanWide = 0,
        Shifts = 0,
        Telemetry = {},
    }
end

function CircuitRace.GetTrack(trackId: string): TrackTypes.Track?
    local definition = TrackConfig.Get(trackId)
    if not definition or definition.Kind ~= "Circuit" then return nil end
    return Track.Build(definition)
end

-- yield, if given, is called every YIELD_STEPS fixed steps (the server passes task.wait)
function CircuitRace.RunLane(entrant: Entrant, track: TrackTypes.Track, settings: CircuitSettings, yield: (() -> ())?): CircuitLane
    local prepared, vehicleName, outcome, problem = DragRace.Prepare(entrant)
    if not prepared then return Dnf(entrant, vehicleName, outcome, problem or "Could not start.") end

    local vehicle = prepared.Vehicle
    local engine = prepared.Engine
    local state = prepared.State
    local input = prepared.Input
    local shiftRpm = prepared.ShiftRpm
    local dt = VehicleSimulator.FIXED_DT
    local profile = RaceDriver.BuildProfile(vehicle, track, settings.Surface)
    local road = { CornerRadius = 0, SurfaceFriction = settings.Surface or 1 }
    input.Road = road :: any

    local laps = settings.Laps
    local raceDistance = track.Length * laps
    local maxTime = settings.MaxLapTime * laps
    local greenTime = state.Time
    local startDistance = state.Distance
    local startFuel = state.Engine.FuelUsed
    local interval = TelemetryInterval(laps)
    local telemetry: { CircuitSample } = {}
    local nextTelemetry = 0
    local lapTimes: { number } = {}
    local lapStart = 0
    local topSpeed = 0
    local minCornerSpeed = math.huge
    local maxCoolant = state.Engine.CoolantTemperature
    local ranWide = 0
    local wasWide = false
    local shifts = 0
    local step = 0
    local finishTime: number? = nil
    local failure: string? = nil

    local function AddTelemetry(time: number, distance: number)
        table.insert(telemetry, { Time = time, Distance = distance, Speed = state.Speed, Rpm = state.Engine.Rpm, Gear = state.Gear })
    end

    while true do
        local time = state.Time - greenTime
        local distance = state.Distance - startDistance
        if time >= nextTelemetry - 1e-9 then
            AddTelemetry(time, distance)
            nextTelemetry += interval
        end
        if time >= maxTime then
            failure = "Ran out of time."
            break
        end

        step += 1
        road.CornerRadius = Track.GetRadius(track, distance) or 0
        local target = RaceDriver.GetTarget(profile, distance, state.Speed)
        if RaceDriver.Control(vehicle, state, input, target, shiftRpm) then shifts += 1 end
        -- Standing start: the pedal comes out like a drag launch, then the automatic clutch takes over
        local pedal = DragRace.GetLaunchPedal(step)
        input.ClutchPedal = if pedal > 0 then pedal else nil
        if pedal > 0 then
            input.Throttle = 1
            input.Brake = 0
        end

        local previousDistance = distance
        local previousTime = time
        VehicleSimulator.Step(vehicle, engine, state, input, dt)
        time = state.Time - greenTime
        distance = state.Distance - startDistance

        topSpeed = math.max(topSpeed, state.Speed)
        maxCoolant = math.max(maxCoolant, state.Engine.CoolantTemperature)
        if road.CornerRadius > 0 and distance > 50 then minCornerSpeed = math.min(minCornerSpeed, state.Speed) end
        local wide = state.GripUsage > 1
        if wide and not wasWide then ranWide += 1 end
        wasWide = wide

        -- Lap lines crossed this step (interpolated)
        local lapLine = (#lapTimes + 1) * track.Length
        if distance >= lapLine then
            local fraction = (lapLine - previousDistance) / math.max(distance - previousDistance, 1e-9)
            local crossTime = previousTime + fraction * (time - previousTime)
            table.insert(lapTimes, crossTime - lapStart)
            lapStart = crossTime
            if #lapTimes >= laps then
                finishTime = crossTime
                AddTelemetry(time, distance)
                break
            end
        end
        if state.Engine.Failure then
            failure = `Engine failure: {state.Engine.Failure}.`
            break
        end
        if state.Speed <= 0 and not state.Engine.IsRunning and time > 1 then
            failure = "Stalled."
            break
        end
        if yield and step % CircuitRace.YIELD_STEPS == 0 then yield() end
    end

    local best: number? = nil
    for _, lapTime in lapTimes do
        if best == nil or lapTime < (best :: number) then best = lapTime end
    end

    return {
        Name = entrant.Name,
        VehicleName = vehicle.Name,
        VehicleKind = vehicle.Kind,
        Outcome = prepared.Outcome,
        Finished = finishTime ~= nil,
        DidNotFinish = if finishTime then nil else failure,
        FinishTime = finishTime,
        LapTimes = lapTimes,
        BestLap = best,
        Distance = math.min(state.Distance - startDistance, raceDistance),
        TopSpeed = topSpeed,
        MinCornerSpeed = if minCornerSpeed < math.huge then minCornerSpeed else 0,
        FuelUsed = state.Engine.FuelUsed - startFuel,
        MaxCoolantTemperature = maxCoolant,
        MinCondition = WorstCondition(state.Engine.Condition),
        EngineUse = EngineMileage.GetUse(state.Engine, state.Distance),
        RanWide = ranWide,
        Shifts = shifts,
        Telemetry = telemetry,
    }
end

-- Finishers by time, then non-finishers by distance covered
function CircuitRace.GetOrder(lanes: { CircuitLane }): { number }
    local order: { number } = {}
    for index in lanes do
        table.insert(order, index)
    end
    table.sort(order, function(a: number, b: number): boolean
        local laneA, laneB = lanes[a], lanes[b]
        if laneA.Finished ~= laneB.Finished then return laneA.Finished end
        if laneA.Finished then
            if laneA.FinishTime ~= laneB.FinishTime then return (laneA.FinishTime :: number) < (laneB.FinishTime :: number) end
        elseif laneA.Distance ~= laneB.Distance then
            return laneA.Distance > laneB.Distance
        end
        return a < b
    end)
    return order
end

function CircuitRace.Run(entrants: { Entrant }, settings: CircuitSettings, yield: (() -> ())?): (CircuitResult?, string?)
    local track = CircuitRace.GetTrack(settings.TrackId)
    if not track then return nil, "Unknown circuit." end
    if settings.Laps < 1 or settings.Laps > CircuitRace.MAX_LAPS or settings.Laps % 1 ~= 0 then
        return nil, `Laps must be a whole number from 1 to {CircuitRace.MAX_LAPS}.`
    end

    local lanes: { CircuitLane } = {}
    for _, entrant in entrants do
        table.insert(lanes, CircuitRace.RunLane(entrant, track, settings, yield))
    end

    local order = CircuitRace.GetOrder(lanes)
    local first = lanes[order[1]]
    local winner: number? = if first and first.Finished then order[1] else nil
    local margin: number? = nil
    local second = lanes[order[2]]
    if winner and second and second.Finished then
        margin = (second.FinishTime :: number) - (first.FinishTime :: number)
        if (margin :: number) < CircuitRace.TIE_MARGIN then winner = nil end
    end

    return {
        TrackId = track.Id,
        TrackName = track.Name,
        Laps = settings.Laps,
        Lanes = lanes,
        Order = order,
        Winner = winner,
        Margin = margin,
    }, nil
end

return CircuitRace

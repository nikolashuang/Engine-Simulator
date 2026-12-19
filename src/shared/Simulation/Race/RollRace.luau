--!strict

--[[
    Roll racing (Phase 13). Each vehicle gets the standardized start, accelerates gently to the
    roll speed, holds it, picks the lowest gear that keeps the rpm below the shift point, and at
    green goes to full throttle. The race is from green to a distance; the starting speed takes
    launch traction out of it, so it rewards power, gearing and aero more than a drag race does.
]]

local RaceTypes = require("./RaceTypes")
local DragRace = require("./DragRace")
local RaceDriver = require("./RaceDriver")
local EngineTypes = require("../Engine/EngineTypes")
local VehicleTypes = require("../Vehicle/VehicleTypes")
local VehicleSimulator = require("../Vehicle/VehicleSimulator")

type Entrant = RaceTypes.Entrant

export type RollSettings = {
    RollSpeed: number, -- m/s at green
    Distance: number, -- m from the green position
    MaxTime: number, -- s after green
}

export type RollSample = {
    Time: number, -- s from green
    Distance: number, -- m from the green position
    Speed: number,
    Rpm: number,
    Gear: number,
}

export type RollLane = {
    Name: string,
    VehicleName: string,
    VehicleKind: "Car" | "Motorcycle",
    Outcome: EngineTypes.AssemblyOutcome,
    Finished: boolean,
    DidNotFinish: string?,
    FinishTime: number?, -- s from green
    TrapSpeed: number?, -- m/s at the finish
    GreenGear: number,
    Telemetry: { RollSample },
}

export type RollResult = {
    RollSpeed: number,
    Distance: number,
    Lanes: { RollLane },
    Winner: number?,
    Margin: number?,
}

local RAD_PER_S_TO_RPM = 60 / (2 * math.pi)

local RollRace = {}

RollRace.DEFAULT_SETTINGS = table.freeze({
    RollSpeed = 60 * 0.44704, -- 60 mph
    Distance = 804.672, -- half a mile
    MaxTime = 60,
})
RollRace.SPEED_RANGE = { MIN = 10, MAX = 70 } -- m/s
RollRace.DISTANCE_RANGE = { MIN = 100, MAX = 3000 } -- m
RollRace.MAX_ROLL_UP_TIME = 60 -- s to reach the roll speed
RollRace.HOLD_TIME = 3 -- s at the roll speed before green
RollRace.HOLD_TOLERANCE = 0.5 -- m/s
RollRace.GEAR_HEADROOM = 500 -- rpm the green gear must stay under the shift rpm
RollRace.TELEMETRY_INTERVAL = 1 / 10 -- s
RollRace.TIE_MARGIN = 1e-4

local function Dnf(entrant: Entrant, vehicleName: string, outcome: EngineTypes.AssemblyOutcome, reason: string): RollLane
    return { Name = entrant.Name, VehicleName = vehicleName, VehicleKind = "Motorcycle", Outcome = outcome, Finished = false, DidNotFinish = reason, GreenGear = 0, Telemetry = {} }
end

-- Lowest gear whose rpm at this speed stays under the shift point
function RollRace.GetGreenGear(vehicle: VehicleTypes.VehicleConfiguration, speed: number, shiftRpm: number): number
    local gears = #vehicle.Drivetrain.GearRatios
    for gear = 1, gears do
        local rpm = speed / vehicle.WheelRadius * VehicleSimulator.GetOverallRatio(vehicle, gear) * RAD_PER_S_TO_RPM
        if rpm < shiftRpm - RollRace.GEAR_HEADROOM then return gear end
    end
    return gears
end

function RollRace.RunLane(entrant: Entrant, settings: RollSettings): RollLane
    local prepared, vehicleName, outcome, problem = DragRace.Prepare(entrant)
    if not prepared then return Dnf(entrant, vehicleName, outcome, problem or "Could not start.") end

    local vehicle = prepared.Vehicle
    local engine = prepared.Engine
    local state = prepared.State
    local input = prepared.Input
    local shiftRpm = prepared.ShiftRpm
    local dt = VehicleSimulator.FIXED_DT

    -- Roll up to speed and hold it
    local step = 0
    local held = 0
    while held < RollRace.HOLD_TIME do
        step += 1
        RaceDriver.Control(vehicle, state, input, settings.RollSpeed, shiftRpm)
        local pedal = DragRace.GetLaunchPedal(step)
        input.ClutchPedal = if pedal > 0 then pedal else nil
        VehicleSimulator.Step(vehicle, engine, state, input, dt)
        if math.abs(state.Speed - settings.RollSpeed) < RollRace.HOLD_TOLERANCE then held += dt else held = 0 end
        if step * dt > RollRace.MAX_ROLL_UP_TIME then return Dnf(entrant, vehicle.Name, prepared.Outcome, "Could not reach the roll speed.") end
        if state.Engine.Failure then return Dnf(entrant, vehicle.Name, prepared.Outcome, `Engine failure: {state.Engine.Failure}.`) end
    end

    -- Drop to the green gear (rev-matched) while holding speed
    local greenGear = RollRace.GetGreenGear(vehicle, state.Speed, shiftRpm)
    local guard = 0
    while (state.Gear ~= greenGear or state.ShiftTimer > 0) and guard < 20 do
        guard += 1
        if state.ShiftTimer <= 0 then
            VehicleSimulator.Shift(vehicle, state, if greenGear < state.Gear then -1 else 1)
        end
        while state.ShiftTimer > 0 do
            input.Throttle = 0.2
            input.Brake = 0
            VehicleSimulator.Step(vehicle, engine, state, input, dt)
        end
    end

    -- Green
    local greenTime = state.Time
    local startDistance = state.Distance
    local telemetry: { RollSample } = {}
    local nextTelemetry = 0
    local finishTime: number? = nil
    local trapSpeed: number? = nil
    local failure: string? = nil
    while true do
        local time = state.Time - greenTime
        local distance = state.Distance - startDistance
        if time >= nextTelemetry - 1e-9 then
            table.insert(telemetry, { Time = time, Distance = distance, Speed = state.Speed, Rpm = state.Engine.Rpm, Gear = state.Gear })
            nextTelemetry += RollRace.TELEMETRY_INTERVAL
        end
        if time >= settings.MaxTime then
            failure = "Ran out of time."
            break
        end

        input.Throttle = 1
        input.Brake = 0
        if VehicleSimulator.GetAutoShiftDirection(vehicle, state, shiftRpm) > 0 then VehicleSimulator.Shift(vehicle, state, 1) end
        local previousSpeed = state.Speed
        VehicleSimulator.Step(vehicle, engine, state, input, dt)
        local newDistance = state.Distance - startDistance
        if newDistance >= settings.Distance then
            local fraction = (settings.Distance - distance) / math.max(newDistance - distance, 1e-9)
            finishTime = time + fraction * dt
            trapSpeed = previousSpeed + fraction * (state.Speed - previousSpeed)
            table.insert(telemetry, { Time = time + dt, Distance = newDistance, Speed = state.Speed, Rpm = state.Engine.Rpm, Gear = state.Gear })
            break
        end
        if state.Engine.Failure then
            failure = `Engine failure: {state.Engine.Failure}.`
            break
        end
    end

    return {
        Name = entrant.Name,
        VehicleName = vehicle.Name,
        VehicleKind = vehicle.Kind,
        Outcome = prepared.Outcome,
        Finished = finishTime ~= nil,
        DidNotFinish = if finishTime then nil else failure,
        FinishTime = finishTime,
        TrapSpeed = trapSpeed,
        GreenGear = greenGear,
        Telemetry = telemetry,
    }
end

function RollRace.Run(entrants: { Entrant }, settings: RollSettings?): RollResult
    local rollSettings = settings or RollRace.DEFAULT_SETTINGS
    local lanes: { RollLane } = {}
    for _, entrant in entrants do
        table.insert(lanes, RollRace.RunLane(entrant, rollSettings))
    end

    local winner: number? = nil
    local best, second = math.huge, math.huge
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
        if margin < RollRace.TIE_MARGIN then winner = nil end
    end

    return { RollSpeed = rollSettings.RollSpeed, Distance = rollSettings.Distance, Lanes = lanes, Winner = winner, Margin = margin }
end

return RollRace

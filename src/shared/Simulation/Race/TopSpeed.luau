--!strict

--[[
    Top speed runs (Phase 13). Standardized start, full throttle down a long straight until the
    speed stops rising. Reports the top speed and what limits it: drag (drive force equals drag
    and rolling resistance below the limiter in top gear) or gearing (the limiter in top gear).
]]

local RaceTypes = require("./RaceTypes")
local DragRace = require("./DragRace")
local EngineTypes = require("../Engine/EngineTypes")
local VehicleSimulator = require("../Vehicle/VehicleSimulator")
local RunRecorder = require("../Vehicle/RunRecorder")

type Entrant = RaceTypes.Entrant

export type TopSpeedSample = {
    Time: number,
    Distance: number,
    Speed: number,
    Rpm: number,
    Gear: number,
}

export type TopSpeedResult = {
    Name: string,
    VehicleName: string,
    VehicleKind: "Car" | "Motorcycle",
    Outcome: EngineTypes.AssemblyOutcome,
    Finished: boolean,
    DidNotFinish: string?,
    TopSpeed: number, -- m/s
    Limit: "Drag" | "Gearing" | "Distance", -- What stopped it going faster
    TimeTo100: number?, -- s to 100 km/h
    TimeTo200: number?, -- s to 200 km/h
    DistanceToTop: number, -- m to reach 99% of the top speed
    Gear: number, -- Gear at the top speed
    Rpm: number,
    Telemetry: { TopSpeedSample },
}

local TopSpeed = {}

TopSpeed.DISTANCE = 8000 -- m of straight
TopSpeed.MAX_TIME = 240 -- s
TopSpeed.SETTLE_WINDOW = 5 -- s over which the speed must stop rising
TopSpeed.SETTLE_GAIN = 0.05 -- m/s gained over the window counts as settled
TopSpeed.LIMITER_MARGIN = 150 -- rpm under the rev limit that counts as on the limiter
TopSpeed.TELEMETRY_INTERVAL = 0.5 -- s

function TopSpeed.Run(entrant: Entrant): TopSpeedResult
    local prepared, vehicleName, outcome, problem = DragRace.Prepare(entrant)
    local result: TopSpeedResult = {
        Name = entrant.Name,
        VehicleName = vehicleName,
        VehicleKind = "Motorcycle",
        Outcome = outcome,
        Finished = false,
        DidNotFinish = problem,
        TopSpeed = 0,
        Limit = "Distance",
        DistanceToTop = 0,
        Gear = 0,
        Rpm = 0,
        Telemetry = {},
    }
    if not prepared then return result end

    local vehicle = prepared.Vehicle
    local engine = prepared.Engine
    local state = prepared.State
    local input = prepared.Input
    local dt = VehicleSimulator.FIXED_DT
    result.VehicleKind = vehicle.Kind

    local greenTime = state.Time
    local startDistance = state.Distance
    local recorder = RunRecorder.New(state, 0.05)
    local windowSpeeds: { number } = {}
    local windowSteps = math.floor(TopSpeed.SETTLE_WINDOW / dt + 0.5)
    local nextTelemetry = 0
    local step = 0
    local topSpeed = 0
    local topDistance = 0
    local settled = false

    while true do
        local time = state.Time - greenTime
        local distance = state.Distance - startDistance
        if time >= nextTelemetry - 1e-9 then
            table.insert(result.Telemetry, { Time = time, Distance = distance, Speed = state.Speed, Rpm = state.Engine.Rpm, Gear = state.Gear })
            nextTelemetry += TopSpeed.TELEMETRY_INTERVAL
        end
        if distance >= TopSpeed.DISTANCE or time >= TopSpeed.MAX_TIME then break end -- Limit stays "Distance"

        step += 1
        input.Throttle = 1
        input.ClutchPedal = DragRace.GetLaunchPedal(step)
        if VehicleSimulator.GetAutoShiftDirection(vehicle, state, prepared.ShiftRpm) > 0 then VehicleSimulator.Shift(vehicle, state, 1) end
        VehicleSimulator.Step(vehicle, engine, state, input, dt)
        RunRecorder.Record(recorder, state)

        if state.Speed > topSpeed then
            topSpeed = state.Speed
            topDistance = state.Distance - startDistance
        end
        if state.Engine.Failure then
            result.DidNotFinish = `Engine failure: {state.Engine.Failure}.`
            break
        end

        -- Settled: no real gain over the window and not mid-shift. It can settle below top gear
        -- when drag stops it short of the shift rpm (a tall top gear is then slower, not faster).
        windowSpeeds[(step - 1) % windowSteps + 1] = state.Speed
        if step > windowSteps and state.ShiftTimer <= 0 then
            local oldest = windowSpeeds[step % windowSteps + 1]
            if state.Speed - oldest < TopSpeed.SETTLE_GAIN then
                settled = true
                break
            end
        end
    end

    -- Distance to 99% of the top speed
    for _, sample in recorder.Samples do
        if sample.Speed >= 0.99 * topSpeed then
            result.DistanceToTop = sample.Distance
            break
        end
    end

    result.Finished = result.DidNotFinish == nil
    result.TopSpeed = topSpeed
    result.Gear = state.Gear
    result.Rpm = state.Engine.Rpm
    result.TimeTo100 = RunRecorder.GetTimeAtSpeed(recorder, 100 / 3.6)
    result.TimeTo200 = RunRecorder.GetTimeAtSpeed(recorder, 200 / 3.6)
    if settled then
        local onLimiter = state.Engine.Rpm >= engine.Limits.RevLimitRpm - TopSpeed.LIMITER_MARGIN
        result.Limit = if onLimiter then "Gearing" else "Drag"
    end
    if topDistance <= 0 then result.DistanceToTop = 0 end
    return result
end

return TopSpeed

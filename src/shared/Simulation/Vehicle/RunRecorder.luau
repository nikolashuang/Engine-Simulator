--!strict

--[[
    Records a vehicle run (time, distance, speed, rpm, gear...) at a fixed sample interval and
    answers timing questions by linear interpolation between samples: time at a distance (60 ft,
    quarter mile), speed at a distance (trap speed), time at a speed (0-100 km/h). Pure data;
    the caller decides when to record.
]]

local VehicleTypes = require("./VehicleTypes")

type VehicleState = VehicleTypes.VehicleState
type RunRecorder = VehicleTypes.RunRecorder
type RunSample = VehicleTypes.RunSample

local RunRecorder = {}

RunRecorder.DEFAULT_INTERVAL = 1 / 60 -- s
RunRecorder.MAX_SAMPLES = 20000 -- Stops recording past this; about 5.5 minutes at the default interval

-- Starts recording from the vehicle's current time and distance; interval 0 records every call
function RunRecorder.New(state: VehicleState, interval: number?): RunRecorder
    local recorder: RunRecorder = {
        Interval = math.max(interval or RunRecorder.DEFAULT_INTERVAL, 0),
        StartTime = state.Time,
        StartDistance = state.Distance,
        NextSampleTime = state.Time,
        Samples = {},
    }
    RunRecorder.Record(recorder, state)
    return recorder
end

function RunRecorder.Record(recorder: RunRecorder, state: VehicleState)
    if state.Time < recorder.NextSampleTime - 1e-9 then return end
    if #recorder.Samples >= RunRecorder.MAX_SAMPLES then return end

    table.insert(recorder.Samples, {
        Time = state.Time - recorder.StartTime,
        Distance = state.Distance - recorder.StartDistance,
        Speed = state.Speed,
        Acceleration = state.Acceleration,
        Rpm = state.Engine.Rpm,
        Gear = state.Gear,
        ManifoldPressure = state.Engine.ManifoldPressure,
        SlipRatio = state.SlipRatio,
    })
    recorder.NextSampleTime = state.Time + recorder.Interval
end

-- Interpolates field `wanted` where field `key` first reaches `target` (key must not decrease); nil if never
local function Crossing(samples: { RunSample }, key: string, target: number, wanted: string): number?
    local previous: any = nil
    for _, sample in samples do
        local value = (sample :: any)[key]
        if value >= target then
            if not previous then return (sample :: any)[wanted] end
            local before = previous[key]
            local fraction = if value > before then (target - before) / (value - before) else 1
            return previous[wanted] + fraction * ((sample :: any)[wanted] - previous[wanted])
        end
        previous = sample
    end
    return nil
end

function RunRecorder.GetTimeAtDistance(recorder: RunRecorder, distance: number): number?
    return Crossing(recorder.Samples, "Distance", distance, "Time")
end

function RunRecorder.GetSpeedAtDistance(recorder: RunRecorder, distance: number): number?
    return Crossing(recorder.Samples, "Distance", distance, "Speed")
end

-- First time the speed reaches a value (speed can fall during shifts, so this is the first crossing)
function RunRecorder.GetTimeAtSpeed(recorder: RunRecorder, speed: number): number?
    local previous: RunSample? = nil
    for _, sample in recorder.Samples do
        if sample.Speed >= speed then
            local last = previous
            if not last then return sample.Time end
            local fraction = if sample.Speed > last.Speed then (speed - last.Speed) / (sample.Speed - last.Speed) else 1
            return last.Time + fraction * (sample.Time - last.Time)
        end
        previous = sample
    end
    return nil
end

function RunRecorder.GetLast(recorder: RunRecorder): RunSample?
    return recorder.Samples[#recorder.Samples]
end

function RunRecorder.GetMaxSpeed(recorder: RunRecorder): number
    local best = 0
    for _, sample in recorder.Samples do
        best = math.max(best, sample.Speed)
    end
    return best
end

return RunRecorder

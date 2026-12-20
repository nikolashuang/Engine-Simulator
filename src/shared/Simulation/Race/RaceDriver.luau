--!strict

--[[----------------------------------------------------------------------------------------

RACE DRIVER

A deterministic driver for circuit events. It knows the track ahead and plans a target speed
for every point, then drives the vehicle model towards it:

    corner limit   v_c = sqrt(mu m g / (m / R + mu q' L))   (VehicleSimulator.GetCornerSpeed)
    target         v_t(s) = min(margin * v_c(s), sqrt(v_t(s + ds)^2 + 2 a_brake ds))
    a_brake        = BRAKE_FRACTION * mu * g

Throttle and brake follow the speed error; upshifts at the shift rpm, downshifts when the rpm
falls low. Everyone gets the same driver, so lap times compare the vehicles.

]]------------------------------------------------------------------------------------------

local TrackTypes = require("./TrackTypes")
local Track = require("./Track")
local VehicleTypes = require("../Vehicle/VehicleTypes")
local VehicleSimulator = require("../Vehicle/VehicleSimulator")

type VehicleConfiguration = VehicleTypes.VehicleConfiguration
type VehicleState = VehicleTypes.VehicleState
type VehicleInput = VehicleTypes.VehicleInput

export type SpeedProfile = {
    Track: TrackTypes.Track,
    Step: number, -- m between points
    Speeds: { number }, -- m/s target at (index - 1) * Step
}

local GRAVITY = 9.80665
local RAD_PER_S_TO_RPM = 60 / (2 * math.pi)

local RaceDriver = {}

RaceDriver.PROFILE_STEP = 2 -- m
RaceDriver.CORNER_MARGIN = 0.97 -- (estimate) share of the corner limit the driver uses
RaceDriver.BRAKE_FRACTION = 0.8 -- (estimate) share of the tyre grip the driver plans braking with
RaceDriver.LOOKAHEAD_TIME = 0.25 -- s, (estimate) how far ahead the driver reacts
RaceDriver.THROTTLE_GAIN = 0.5 -- throttle per m/s below target (calibration)
RaceDriver.BRAKE_GAIN = 0.35 -- brake per m/s above target (calibration)
RaceDriver.MAX_TARGET = 150 -- m/s on straights (no limit in practice)
RaceDriver.DOWNSHIFT_FRACTION = 0.6 -- downshift when rpm falls below this share of the shift rpm
RaceDriver.DOWNSHIFT_HEADROOM = 400 -- rpm the lower gear must stay under the shift rpm
RaceDriver.REVERSAL_LINK = 60 -- m of straight between two opposite curves that still makes them one flick

-- deceleration: m/s^2 to plan braking with (default BRAKE_FRACTION of the grip)
-- reversalShare: share of the corner speed allowed where a turn flicks straight into one the other
-- way (a bike needs time to change its lean); nil = no limit
function RaceDriver.BuildProfile(vehicle: VehicleConfiguration, track: TrackTypes.Track, surface: number?, deceleration: number?, reversalShare: number?): SpeedProfile
    local step = RaceDriver.PROFILE_STEP
    local count = math.max(math.ceil(track.Length / step), 1)
    local speeds: { number } = {}
    for index = 1, count do
        local radius = Track.GetRadius(track, (index - 1) * step)
        local limit = if radius then VehicleSimulator.GetCornerSpeed(vehicle, radius, surface) * RaceDriver.CORNER_MARGIN else RaceDriver.MAX_TARGET
        speeds[index] = math.min(limit, RaceDriver.MAX_TARGET)
    end

    if reversalShare then
        -- Flicks: a curve followed (straight away or after a short link) by one the other way
        local segments = track.Segments
        local segmentCount = #segments
        local last = if track.Kind == "Circuit" then segmentCount else segmentCount - 1
        for index = 1, last do
            local first = segments[index]
            if not first.Radius then continue end
            local link = 0
            local nextIndex = index % segmentCount + 1
            local second = segments[nextIndex]
            if not second.Radius and second.Length <= RaceDriver.REVERSAL_LINK and nextIndex ~= index then
                link = second.Length
                nextIndex = nextIndex % segmentCount + 1
                second = segments[nextIndex]
            end
            if not second.Radius or second.Turn == first.Turn then continue end
            local cap = reversalShare * math.min(
                VehicleSimulator.GetCornerSpeed(vehicle, first.Radius, surface),
                VehicleSimulator.GetCornerSpeed(vehicle, second.Radius :: number, surface)
            ) * RaceDriver.CORNER_MARGIN
            local junction = first.Start + first.Length
            -- The whole first curve, so the braking is done upright before it (braking while
            -- leaned unloads the rear just when the flick needs it)
            local from = first.Start
            local to = second.Start + second.Length -- and the whole second, which starts with the bike running wide
            for distance = from, to, step do
                local lapDistance = if track.Kind == "Circuit" then Track.GetLapDistance(track, distance) else math.clamp(distance, 0, track.Length)
                local point = math.clamp(math.floor(lapDistance / step) + 1, 1, count)
                speeds[point] = math.min(speeds[point], cap)
            end
        end
    end

    -- Braking: walk backwards so every point can be slowed down for what follows. Circuits wrap,
    -- so the walk goes round twice to carry the first corner's braking onto the end of the lap.
    local braking = deceleration or RaceDriver.BRAKE_FRACTION * vehicle.TireFriction * (surface or 1) * GRAVITY
    local passes = if track.Kind == "Circuit" then 2 else 1
    for _ = 1, passes do
        for index = count, 1, -1 do
            local nextIndex = index + 1
            if nextIndex > count then
                if track.Kind ~= "Circuit" then continue end
                nextIndex = 1
            end
            local reachable = math.sqrt(speeds[nextIndex] ^ 2 + 2 * braking * step)
            if reachable < speeds[index] then speeds[index] = reachable end
        end
    end

    return { Track = track, Step = step, Speeds = speeds }
end

function RaceDriver.GetProfileSpeed(profile: SpeedProfile, distance: number): number
    local lapDistance = Track.GetLapDistance(profile.Track, distance)
    local position = lapDistance / profile.Step
    local index = math.floor(position) + 1
    local count = #profile.Speeds
    local fraction = position - (index - 1)
    local current = profile.Speeds[math.clamp(index, 1, count)]
    local nextIndex = index + 1
    if nextIndex > count then nextIndex = if profile.Track.Kind == "Circuit" then 1 else count end
    return current + (profile.Speeds[nextIndex] - current) * fraction
end

-- Target speed at a distance, looking a little ahead
function RaceDriver.GetTarget(profile: SpeedProfile, distance: number, speed: number): number
    local here = RaceDriver.GetProfileSpeed(profile, distance)
    local ahead = RaceDriver.GetProfileSpeed(profile, distance + speed * RaceDriver.LOOKAHEAD_TIME)
    return math.min(here, ahead)
end

local function GearRpm(vehicle: VehicleConfiguration, gear: number, speed: number): number
    return speed / vehicle.WheelRadius * VehicleSimulator.GetOverallRatio(vehicle, gear) * RAD_PER_S_TO_RPM
end

-- Sets throttle and brake toward the target and changes gear; returns true if it shifted
function RaceDriver.Control(vehicle: VehicleConfiguration, state: VehicleState, input: VehicleInput, target: number, shiftRpm: number): boolean
    local error = target - state.Speed
    if error >= 0 then
        input.Throttle = math.clamp(error * RaceDriver.THROTTLE_GAIN, 0, 1)
        input.Brake = 0
    else
        input.Throttle = 0
        input.Brake = math.clamp(-error * RaceDriver.BRAKE_GAIN, 0, 1)
    end

    if state.ShiftTimer > 0 then return false end
    if VehicleSimulator.GetAutoShiftDirection(vehicle, state, shiftRpm) > 0 then
        return VehicleSimulator.Shift(vehicle, state, 1)
    end
    local gear = state.Gear
    if gear > 1 and state.Engine.Rpm < shiftRpm * RaceDriver.DOWNSHIFT_FRACTION
        and GearRpm(vehicle, gear - 1, state.Speed) < shiftRpm - RaceDriver.DOWNSHIFT_HEADROOM then
        return VehicleSimulator.Shift(vehicle, state, -1)
    end
    return false
end

return RaceDriver

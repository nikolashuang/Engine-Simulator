--!strict

--[[----------------------------------------------------------------------------------------

LONGITUDINAL VEHICLE SIMULATION

Engine, clutch, gearbox and a point-mass vehicle on a flat road, at fixed steps.

    engine:   I_e * dw_e/dt = T_engine - T_clutch                   (EngineSimulator.Step)
    vehicle:  m_eff * dv/dt = T_clutch * G * eta / r - F_drag - F_roll - F_brake
              G = gear ratio x final drive, m_eff = m + I_wheels / r^2

The clutch is a friction coupling. Each step it carries the torque that would make engine and
gearbox input speeds equal at the end of the step (locked), unless that exceeds what it can
carry; then it slips at its limit. The limit is the smallest of clutch capacity, tyre grip
(with longitudinal weight transfer) and, on a motorcycle, the wheelie limit. Wheelspin is
represented as slip at that limit rather than with a separate spinning wheel.

The engine never knows a vehicle exists: it only sees EngineInput.LoadTorque.

]]------------------------------------------------------------------------------------------

local VehicleTypes = require("./VehicleTypes")
local EngineTypes = require("../Engine/EngineTypes")
local EngineSimulator = require("../Engine/EngineSimulator")

type VehicleConfiguration = VehicleTypes.VehicleConfiguration
type VehicleInput = VehicleTypes.VehicleInput
type VehicleState = VehicleTypes.VehicleState
type EngineConfiguration = EngineTypes.EngineConfiguration

local GRAVITY = 9.80665 -- m/s^2
local AIR_DENSITY = 1.184 -- kg/m^3 at 25 C, 101325 Pa
local RADIANS_PER_SECOND_PER_RPM = 2 * math.pi / 60
local STANDSTILL_SPEED = 1e-6 -- m/s
local REV_MATCH_TOLERANCE = 0.98 -- Blip until the engine is within 2% of the new gear's speed
local REV_MATCH_THROTTLE_BAND = 0.10 -- Blip eases off over the last 10% of the gap (the manifold lags)

local VehicleSimulator = {}

VehicleSimulator.FIXED_DT = EngineSimulator.FIXED_DT
VehicleSimulator.MAX_STEPS_PER_ADVANCE = EngineSimulator.MAX_STEPS_PER_ADVANCE

function VehicleSimulator.NewState(engineConfig: EngineConfiguration): VehicleState
    return {
        Engine = EngineSimulator.NewState(engineConfig),
        Time = 0,
        TimeAccumulator = 0,

        Gear = 0,
        TargetGear = 0,
        ShiftTimer = 0,
        ShiftElapsed = 0,
        RevMatching = false,

        Speed = 0,
        Distance = 0,
        Acceleration = 0,

        ClutchEngagement = 0,
        ClutchTorque = 0,
        ClutchLocked = false,
        ClutchHeld = false,
        DriveLimit = "None",
        DriveForce = 0,
        ResistanceForce = 0,
    }
end

function VehicleSimulator.NewInput(): VehicleInput
    return {
        Throttle = 0,
        Brake = 0,
        IgnitionOn = false,
        StarterEngaged = false,
        DynoLoadTorque = 0,
    }
end

--GEARS--

-- Total reduction from crank to wheel in a gear; 0 in neutral
function VehicleSimulator.GetOverallRatio(vehicle: VehicleConfiguration, gear: number): number
    local ratio = vehicle.Drivetrain.GearRatios[gear]
    if not ratio then return 0 end

    return ratio * vehicle.Drivetrain.FinalDriveRatio
end

-- Road speed for a given engine RPM in a gear (m/s)
function VehicleSimulator.GetSpeedAtRpm(vehicle: VehicleConfiguration, gear: number, rpm: number): number
    local ratio = VehicleSimulator.GetOverallRatio(vehicle, gear)
    if ratio <= 0 then return 0 end

    return rpm * RADIANS_PER_SECOND_PER_RPM / ratio * vehicle.WheelRadius
end

-- Starts a gear change: drive is interrupted for ShiftTime, then the new gear engages through the clutch.
-- Returns false when already shifting or at the end of the gearbox.
function VehicleSimulator.Shift(vehicle: VehicleConfiguration, state: VehicleState, direction: number): boolean
    if state.ShiftTimer > 0 then return false end

    local target = math.clamp(state.Gear + direction, 0, #vehicle.Drivetrain.GearRatios)
    if target == state.Gear then return false end

    state.TargetGear = target
    state.ShiftTimer = vehicle.Drivetrain.ShiftTime
    state.ShiftElapsed = 0
    return true
end

-- Throttle blip a downshift in progress needs to bring the engine up to the new gear's speed; nil when none
function VehicleSimulator.GetRevMatchThrottle(vehicle: VehicleConfiguration, state: VehicleState, input: VehicleInput): number?
    local drivetrain = vehicle.Drivetrain
    if not drivetrain.RevMatchDownshifts then return nil end
    if state.TargetGear <= 0 or state.TargetGear >= state.Gear then return nil end
    if not (input.IgnitionOn and state.Engine.IsRunning) then return nil end
    if state.Engine.RevLimiterActive then return nil end
    if state.ShiftElapsed >= drivetrain.RevMatchMaxTime then return nil end

    local targetSpeed = state.Speed / vehicle.WheelRadius * VehicleSimulator.GetOverallRatio(vehicle, state.TargetGear)
    local engineSpeed = state.Engine.AngularVelocity
    if engineSpeed >= targetSpeed * REV_MATCH_TOLERANCE then return nil end

    local gap = (targetSpeed - engineSpeed) / targetSpeed
    return math.clamp(gap / REV_MATCH_THROTTLE_BAND, 0, 1)
end

--FORCES--

-- Effective translating mass: the wheels' rotation adds I / r^2
function VehicleSimulator.GetEffectiveMass(vehicle: VehicleConfiguration): number
    return vehicle.Mass + vehicle.WheelInertia / (vehicle.WheelRadius * vehicle.WheelRadius)
end

-- Drag and rolling resistance (N); zero at standstill
function VehicleSimulator.GetRoadLoad(vehicle: VehicleConfiguration, speed: number): number
    if speed <= STANDSTILL_SPEED then return 0 end

    local drag = 0.5 * AIR_DENSITY * vehicle.DragArea * speed * speed
    local rolling = vehicle.RollingResistance * vehicle.Mass * GRAVITY

    return drag + rolling
end

-- Normal load on the driven axle with longitudinal weight transfer: dN_rear = m * a * h / L
function VehicleSimulator.GetDrivenAxleLoad(vehicle: VehicleConfiguration, acceleration: number): number
    local weight = vehicle.Mass * GRAVITY
    local transfer = vehicle.Mass * acceleration * vehicle.CgHeight / vehicle.Wheelbase
    local rear = math.clamp(weight * vehicle.StaticRearFraction + transfer, 0, weight)

    return if vehicle.DrivenAxle == "Rear" then rear else weight - rear
end

-- Acceleration at which the front wheel unloads: g * (1 - rear fraction) * L / h
function VehicleSimulator.GetWheelieAcceleration(vehicle: VehicleConfiguration): number
    return GRAVITY * (1 - vehicle.StaticRearFraction) * vehicle.Wheelbase / vehicle.CgHeight
end

function VehicleSimulator.GetClutchEngagement(vehicle: VehicleConfiguration, rpm: number, held: boolean): number
    local drivetrain = vehicle.Drivetrain
    if held and rpm >= drivetrain.ClutchReleaseRpm then return 1 end

    local span = drivetrain.ClutchEngageFullRpm - drivetrain.ClutchEngageStartRpm

    return math.clamp((rpm - drivetrain.ClutchEngageStartRpm) / span, 0, 1)
end

--STEP--

function VehicleSimulator.Step(vehicle: VehicleConfiguration, engineConfig: EngineConfiguration, state: VehicleState, input: VehicleInput, dt: number)
    if not (dt > 0 and dt <= 0.05) then
        error("dt must be in (0, 0.05] s; use Advance for frame-driven updates", 2)
    end

    local drivetrain = vehicle.Drivetrain
    local engine = state.Engine

    -- Gear change in progress: nothing is engaged. Upshifts cut combustion (driver lift / quickshifter);
    -- rev-matched downshifts blip the throttle and hold the clutch out until the engine is up to speed.
    local shifting = state.ShiftTimer > 0
    local downshifting = shifting and drivetrain.RevMatchDownshifts and state.TargetGear > 0 and state.TargetGear < state.Gear
    local blipThrottle: number? = nil
    if shifting then
        state.ShiftElapsed += dt
        blipThrottle = VehicleSimulator.GetRevMatchThrottle(vehicle, state, input)
        state.ShiftTimer = math.max(state.ShiftTimer - dt, 0)
        if state.ShiftTimer == 0 then
            if blipThrottle then
                state.ShiftTimer = dt -- Not up to speed yet: keep the clutch out one more step
            else
                state.Gear = state.TargetGear
            end
        end
    end
    state.RevMatching = blipThrottle ~= nil
    local engagedGear = if shifting then 0 else state.Gear

    local speed = state.Speed
    local effectiveMass = VehicleSimulator.GetEffectiveMass(vehicle)
    local radius = vehicle.WheelRadius
    local brakeForce = math.clamp(input.Brake, 0, 1) * vehicle.TireFriction * vehicle.Mass * GRAVITY
    local roadLoad = VehicleSimulator.GetRoadLoad(vehicle, speed)
    local resistance = roadLoad + (if speed > STANDSTILL_SPEED then brakeForce else 0)

    --CLUTCH--
    local ratio = VehicleSimulator.GetOverallRatio(vehicle, engagedGear)
    local clutchTorque = 0
    local locked = false
    local limit: VehicleTypes.DriveLimit = "None"
    local engagement = 0

    if ratio > 0 then
        local efficiency = drivetrain.Efficiency
        local engineInertia = EngineSimulator.GetRotationalInertia(engineConfig)
        local reflectedInertia = effectiveMass * radius * radius / (ratio * ratio)
        local engineSpeed = engine.AngularVelocity
        local inputSpeed = speed / radius * ratio
        local resistanceTorque = resistance * radius / ratio

        -- Torque that makes both sides reach the same speed at the end of this step
        local lockTorque = ((engineSpeed - inputSpeed) / dt + engine.BrakeTorque / engineInertia + resistanceTorque / reflectedInertia)
            / (1 / engineInertia + efficiency / reflectedInertia)

        if engine.Rpm < drivetrain.ClutchReleaseRpm then
            state.ClutchHeld = false
        end
        engagement = VehicleSimulator.GetClutchEngagement(vehicle, engine.Rpm, state.ClutchHeld)
        local clutchCapacity = drivetrain.ClutchMaxTorque * engagement
        local tractionForce = vehicle.TireFriction * VehicleSimulator.GetDrivenAxleLoad(vehicle, state.Acceleration)
        local tractionCapacity = tractionForce * radius / (ratio * efficiency)

        local capacity = clutchCapacity
        local capacityLimit: VehicleTypes.DriveLimit = "Clutch"
        if tractionCapacity < capacity then
            capacity = tractionCapacity
            capacityLimit = "Traction"
        end

        if vehicle.Kind == "Motorcycle" and lockTorque > 0 then
            -- Stands in for the rider holding the front down
            local wheelieForce = effectiveMass * VehicleSimulator.GetWheelieAcceleration(vehicle) + resistance
            local wheelieCapacity = wheelieForce * radius / (ratio * efficiency)
            if wheelieCapacity < capacity then
                capacity = wheelieCapacity
                capacityLimit = "Wheelie"
            end
        end

        if math.abs(lockTorque) <= capacity then
            clutchTorque = lockTorque
            locked = engagement > 0
            if locked and engine.Rpm >= drivetrain.ClutchReleaseRpm then
                state.ClutchHeld = true
            end
        else
            clutchTorque = math.sign(lockTorque) * capacity
            limit = capacityLimit
        end
    end

    --ENGINE--
    local engineInput: EngineTypes.EngineInput = {
        Throttle = if blipThrottle then math.max(blipThrottle, input.Throttle) else input.Throttle,
        IgnitionOn = input.IgnitionOn and (not shifting or downshifting),
        StarterEngaged = input.StarterEngaged,
        LoadTorque = clutchTorque + (if ratio > 0 then 0 else input.DynoLoadTorque),
        CoolingAirSpeed = speed,
        RadiatorConductance = vehicle.RadiatorConductance,
    }
    EngineSimulator.Step(engineConfig, engine, engineInput, dt)

    --VEHICLE--
    local driveForce = clutchTorque * ratio * drivetrain.Efficiency / radius
    local acceleration = 0
    if speed <= STANDSTILL_SPEED and driveForce <= brakeForce + roadLoad then
        -- Brakes and rolling resistance hold the vehicle; nothing pushes it backwards
        speed = 0
    else
        acceleration = (driveForce - resistance) / effectiveMass
        speed = math.max(speed + acceleration * dt, 0)
    end

    state.Speed = speed
    state.Distance += speed * dt
    state.Acceleration = acceleration
    state.Time += dt

    state.ClutchEngagement = engagement
    state.ClutchTorque = clutchTorque
    state.ClutchLocked = locked
    state.DriveLimit = limit
    state.DriveForce = driveForce
    state.ResistanceForce = resistance
end

function VehicleSimulator.Advance(vehicle: VehicleConfiguration, engineConfig: EngineConfiguration, state: VehicleState, input: VehicleInput, elapsed: number): number
    if not (elapsed >= 0) then return 0 end

    local dt = VehicleSimulator.FIXED_DT
    state.TimeAccumulator += elapsed

    local steps = 0
    while state.TimeAccumulator >= dt and steps < VehicleSimulator.MAX_STEPS_PER_ADVANCE do
        VehicleSimulator.Step(vehicle, engineConfig, state, input, dt)
        state.TimeAccumulator -= dt
        steps += 1
    end

    if steps == VehicleSimulator.MAX_STEPS_PER_ADVANCE then
        state.TimeAccumulator = math.min(state.TimeAccumulator, dt)
    end

    return steps
end

return VehicleSimulator

--!strict

--[[----------------------------------------------------------------------------------------

LONGITUDINAL VEHICLE SIMULATION

Engine, clutch, gearbox and a point-mass vehicle on a flat road, at fixed steps.

    engine:   I_e * dw_e/dt = T_engine - T_clutch                   (EngineSimulator.Step)
    vehicle:  m_eff * dv/dt = T_clutch * G * eta / r - F_drag - F_roll - F_grade - F_brake
              G = gear ratio x final drive, m_eff = m + I_wheels / r^2

The clutch and the driven tyre are friction couplings. Each step the drive carries the torque
that would make engine and road speeds equal at the end of the step (stuck), unless that
exceeds what it can carry; then it slips at its limit. The limit is the smallest of clutch
capacity, tyre grip and, on a motorcycle, the wheelie limit. Tyre grip uses the axle load
(static split, longitudinal and grade weight transfer, aero lift) and the slip curve: once the
tyre breaks away it spins with the engine and its friction falls with slip ratio, until the
drive torque falls back under it. Brakes are split front/rear and each axle locks (or ABS
holds it) at its own grip.

The clutch is automatic unless VehicleInput.ClutchPedal is set; then the pedal sets engagement
directly, so a careless release stalls the engine. Pulling away, the automatic clutch works like a
driver feeding the pedal out: it starts to bite at ClutchEngageStartRpm and closes over
AUTO_CLUTCH_ENGAGE_TIME, easing back only if the engine sags toward a stall, so the engine is pulled
down to road speed and locks within about a second, then climbs with the road. Slip heats the clutch (Drivetrain), and a hot
clutch fades.

The engine never knows a vehicle exists: it only sees EngineInput.LoadTorque.

]]------------------------------------------------------------------------------------------

local VehicleTypes = require("./VehicleTypes")
local EngineTypes = require("../Engine/EngineTypes")
local EngineSimulator = require("../Engine/EngineSimulator")
local Drivetrain = require("./Drivetrain")

type VehicleConfiguration = VehicleTypes.VehicleConfiguration
type VehicleInput = VehicleTypes.VehicleInput
type VehicleState = VehicleTypes.VehicleState
type EngineConfiguration = EngineTypes.EngineConfiguration
type TransmissionMode = VehicleTypes.TransmissionMode

local GRAVITY = 9.80665 -- m/s^2
local AIR_DENSITY = 1.184 -- kg/m^3 at 25 C, 101325 Pa
local CORNER_SCRUB_FACTOR = 0.3 -- (estimate) share of the lateral force past the grip limit that scrubs speed
local RADIANS_PER_SECOND_PER_RPM = 2 * math.pi / 60
local STANDSTILL_SPEED = 1e-6 -- m/s
local REV_MATCH_TOLERANCE = 0.98 -- Blip until the engine is within 2% of the new gear's speed
local SLIP_REFERENCE_SPEED = 0.5 -- m/s, keeps the slip ratio finite at standstill
local REV_MATCH_THROTTLE_BAND = 0.10 -- Blip eases off over the last 10% of the gap (the manifold lags)
local AUTO_CLUTCH_ENGAGE_TIME = 0.6 -- s from first bite to fully in when pulling away (estimate: a brisk driver)
local AUTO_CLUTCH_STALL_GUARD = 1.2 -- x ClutchReleaseRpm; below this the automatic clutch eases back out (estimate)
local MANUAL_SHIFT_PEDAL = 0.8 -- Manual gearbox: the pedal must be at least this far down to change gear
local AUTO_UPSHIFT_FRACTION_LIGHT = 0.45 -- x rev limit, automatic upshift with the throttle closed (estimate)
local AUTO_UPSHIFT_FRACTION_FULL = 0.94 -- x rev limit, automatic upshift at full throttle (estimate)
local AUTO_DOWNSHIFT_FRACTION_LIGHT = 0.22 -- x rev limit, automatic downshift with the throttle closed (estimate)
local AUTO_DOWNSHIFT_FRACTION_FULL = 0.5 -- x rev limit, automatic kickdown at full throttle (estimate)
local AUTO_DOWNSHIFT_MARGIN = 0.9 -- Never downshift into a gear that would land above this share of the upshift RPM
local AUTO_CLUTCH_GRIP_MARGIN = 0.95 -- While coming out, the automatic clutch carries at most this share of tyre grip (estimate)
local RIDER_CUT_RATE = 8 -- 1/s, how fast a bike's rider/electronics roll the throttle back while the drive is over the limit (estimate)
local RIDER_RECOVER_RATE = 4 -- 1/s, how fast they give it back once it is not (estimate)
local RIDER_MAX_CUT = 0.95 -- They keep the engine firing rather than shut the throttle (estimate)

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
        ClutchLaunch = 0,
        RiderThrottleCut = 0,
        DriveLimit = "None",
        DriveForce = 0,
        ResistanceForce = 0,
        ClutchTemperature = Drivetrain.AMBIENT_TEMPERATURE,
        ClutchSlipPower = 0,
        TyreSliding = false,
        WheelSpeed = 0,
        SlipRatio = 0,
        FrontLocked = false,
        RearLocked = false,
        FrontLoad = 0,
        RearLoad = 0,
        LateralAcceleration = 0,
        GripUsage = 0,
    }
end

function VehicleSimulator.NewInput(): VehicleInput
    return {
        Throttle = 0,
        Brake = 0,
        IgnitionOn = false,
        StarterEngaged = false,
        DynoLoadTorque = 0,
        ClutchPedal = nil,
        Road = nil,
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

-- Throttle blip a downshift in progress needs to bring the engine up to the new gear's speed; nil when none.
-- wheelSpeed is the driven tyre's surface speed (m/s); defaults to road speed.
function VehicleSimulator.GetRevMatchThrottle(vehicle: VehicleConfiguration, state: VehicleState, input: VehicleInput, wheelSpeed: number?): number?
    local drivetrain = vehicle.Drivetrain
    if not drivetrain.RevMatchDownshifts then return nil end
    if state.TargetGear <= 0 or state.TargetGear >= state.Gear then return nil end
    if not (input.IgnitionOn and state.Engine.IsRunning) then return nil end
    if state.Engine.RevLimiterActive then return nil end
    if state.ShiftElapsed >= drivetrain.RevMatchMaxTime then return nil end

    local targetSpeed = (wheelSpeed or state.Speed) / vehicle.WheelRadius * VehicleSimulator.GetOverallRatio(vehicle, state.TargetGear)
    local engineSpeed = state.Engine.AngularVelocity
    if engineSpeed >= targetSpeed * REV_MATCH_TOLERANCE then return nil end

    local gap = (targetSpeed - engineSpeed) / targetSpeed
    return math.clamp(gap / REV_MATCH_THROTTLE_BAND, 0, 1)
end

-- Shift behaviour for automated driving (drag launches, test scripts): +1 when the engine has
-- reached the upshift RPM in a gear below top and no shift is in progress, otherwise 0.
function VehicleSimulator.GetAutoShiftDirection(vehicle: VehicleConfiguration, state: VehicleState, upshiftRpm: number): number
    if state.ShiftTimer > 0 then return 0 end
    if state.Gear <= 0 or state.Gear >= #vehicle.Drivetrain.GearRatios then return 0 end
    if state.Engine.Rpm < upshiftRpm then return 0 end

    return 1
end

-- Gearbox modes in the order the player cycles through them
VehicleSimulator.TRANSMISSION_MODES = { "Automatic", "Sequential", "Manual" } :: { TransmissionMode }

-- Whether the player may change gear by hand: a Manual gearbox needs the clutch pedal down
function VehicleSimulator.CanShiftByHand(mode: TransmissionMode, pedal: number?): boolean
    if mode ~= "Manual" then return true end

    return (pedal or 0) >= MANUAL_SHIFT_PEDAL
end

-- Clutch pedal sent to the simulator: a Manual gearbox has no automatic clutch, so a released pedal is fully in
function VehicleSimulator.GetPedalForMode(mode: TransmissionMode, pedal: number?): number?
    if mode == "Manual" then return pedal or 0 end

    return pedal
end

-- Automatic gearbox: +1, -1 or 0. Shift points rise with throttle (short-shifts when cruising, holds
-- gears and kicks down when floored). Never leaves or selects neutral; that stays the player's choice.
function VehicleSimulator.GetAutomaticShiftDirection(vehicle: VehicleConfiguration, engineConfig: EngineConfiguration, state: VehicleState, throttle: number): number
    if state.ShiftTimer > 0 or state.Gear <= 0 then return 0 end

    local gears = vehicle.Drivetrain.GearRatios
    local load = math.clamp(throttle, 0, 1)
    local limit = engineConfig.Limits.RevLimitRpm
    local rpm = state.Engine.Rpm
    local upshiftRpm = limit * (AUTO_UPSHIFT_FRACTION_LIGHT + (AUTO_UPSHIFT_FRACTION_FULL - AUTO_UPSHIFT_FRACTION_LIGHT) * load)
    if state.Gear < #gears and rpm >= upshiftRpm then return 1 end

    if state.Gear > 1 then
        local downshiftRpm = limit * (AUTO_DOWNSHIFT_FRACTION_LIGHT + (AUTO_DOWNSHIFT_FRACTION_FULL - AUTO_DOWNSHIFT_FRACTION_LIGHT) * load)
        local lowerGearRpm = rpm * gears[state.Gear - 1] / gears[state.Gear]
        if rpm < downshiftRpm and lowerGearRpm < upshiftRpm * AUTO_DOWNSHIFT_MARGIN then return -1 end
    end

    return 0
end

-- Advances a gear change in progress by one step. While shifting nothing is engaged: upshifts cut
-- combustion (driver lift / quickshifter); rev-matched downshifts blip the throttle and hold the clutch
-- out until the engine is up to speed. Returns shifting, rev-matched downshift, and the blip throttle (nil when none).
function VehicleSimulator.StepShift(vehicle: VehicleConfiguration, state: VehicleState, input: VehicleInput, dt: number, wheelSpeed: number?): (boolean, boolean, number?)
    local drivetrain = vehicle.Drivetrain
    local shifting = state.ShiftTimer > 0
    local downshifting = shifting and drivetrain.RevMatchDownshifts and state.TargetGear > 0 and state.TargetGear < state.Gear
    local blipThrottle: number? = nil
    if shifting then
        state.ShiftElapsed += dt
        blipThrottle = VehicleSimulator.GetRevMatchThrottle(vehicle, state, input, wheelSpeed)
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
    return shifting, downshifting, blipThrottle
end

--FORCES--

-- Effective translating mass: the wheels' rotation adds I / r^2
function VehicleSimulator.GetEffectiveMass(vehicle: VehicleConfiguration): number
    return vehicle.Mass + vehicle.WheelInertia / (vehicle.WheelRadius * vehicle.WheelRadius)
end

-- cos and sin of the road angle for a grade (rise over run)
function VehicleSimulator.GetGradeAngle(grade: number): (number, number)
    local cosine = 1 / math.sqrt(1 + grade * grade)
    return cosine, grade * cosine
end

-- Aerodynamic drag and rolling resistance (N); zero at standstill. Drag uses air speed (road speed + head wind).
function VehicleSimulator.GetRoadLoad(vehicle: VehicleConfiguration, speed: number, headWind: number?, gradeCosine: number?): number
    if speed <= STANDSTILL_SPEED then return 0 end

    local airSpeed = speed + (headWind or 0)
    local drag = 0.5 * AIR_DENSITY * vehicle.DragArea * airSpeed * math.abs(airSpeed)
    local rolling = vehicle.RollingResistance * vehicle.Mass * GRAVITY * (gradeCosine or 1)

    return drag + rolling
end

-- Normal load on each axle (N): static split, longitudinal transfer m*(a + g*sin)*h/L, aero lift
function VehicleSimulator.GetAxleLoads(vehicle: VehicleConfiguration, acceleration: number, speed: number?, grade: number?): (number, number)
    local cosine, sine = VehicleSimulator.GetGradeAngle(grade or 0)
    local weight = vehicle.Mass * GRAVITY * cosine
    local transfer = vehicle.Mass * (acceleration + GRAVITY * sine) * vehicle.CgHeight / vehicle.Wheelbase
    local rear = math.clamp(weight * vehicle.StaticRearFraction + transfer, 0, weight)
    local front = weight - rear

    local airSpeed = speed or 0
    local dynamicPressure = 0.5 * AIR_DENSITY * airSpeed * airSpeed
    front = math.max(front - dynamicPressure * vehicle.LiftAreaFront, 0)
    rear = math.max(rear - dynamicPressure * vehicle.LiftAreaRear, 0)

    return front, rear
end

function VehicleSimulator.GetDrivenAxleLoad(vehicle: VehicleConfiguration, acceleration: number, speed: number?, grade: number?): number
    local front, rear = VehicleSimulator.GetAxleLoads(vehicle, acceleration, speed, grade)
    return if vehicle.DrivenAxle == "Rear" then rear else front
end

-- Acceleration at which the front wheel unloads: g * (1 - rear fraction) * L / h
function VehicleSimulator.GetWheelieAcceleration(vehicle: VehicleConfiguration): number
    return GRAVITY * (1 - vehicle.StaticRearFraction) * vehicle.Wheelbase / vehicle.CgHeight
end

-- Slip ratio bounded to [-1, 1]: (wheel - road) / max(|wheel|, |road|)
-- Fastest steady speed round a corner: m v^2 / R = mu (m g - q * lift area), lift area < 0 = downforce
function VehicleSimulator.GetCornerSpeed(vehicle: VehicleConfiguration, radius: number, surface: number?): number
    if radius <= 0 then return math.huge end
    local mu = vehicle.TireFriction * (surface or 1)
    local liftArea = vehicle.LiftAreaFront + vehicle.LiftAreaRear
    local denominator = vehicle.Mass / radius + mu * 0.5 * AIR_DENSITY * liftArea
    if denominator <= 0 then return math.huge end
    return math.sqrt(mu * vehicle.Mass * GRAVITY / denominator)
end

-- Friction circle: the share of tyre grip left for driving and braking when a corner uses some of it
function VehicleSimulator.GetLongitudinalGripFactor(gripUsage: number): number
    return math.sqrt(math.max(1 - gripUsage * gripUsage, 0))
end

function VehicleSimulator.GetSlipRatio(wheelSpeed: number, roadSpeed: number): number
    local reference = math.max(math.abs(wheelSpeed), math.abs(roadSpeed), SLIP_REFERENCE_SPEED)
    return (wheelSpeed - roadSpeed) / reference
end

-- Share of peak friction the tyre gives at a slip ratio: 1 up to the peak, then falling to the sliding factor
function VehicleSimulator.GetTyreFrictionFactor(vehicle: VehicleConfiguration, slipRatio: number): number
    local slip = math.abs(slipRatio)
    local peak = vehicle.TireSlipPeak
    if slip <= peak then return 1 end

    local fraction = math.min((slip - peak) / (1 - peak), 1)
    return 1 - fraction * (1 - vehicle.TireSlidingFactor)
end

-- Brake force each axle gives (N) and whether it locked. Demand above an axle's grip locks it
-- (sliding friction) unless ABS holds it at peak grip.
function VehicleSimulator.GetBrakeForces(vehicle: VehicleConfiguration, brake: number, frontLoad: number, rearLoad: number, surface: number): (number, number, boolean, boolean)
    local brakes = vehicle.Brakes
    local demand = math.clamp(brake, 0, 1) * brakes.MaxForce
    local peak = vehicle.TireFriction * surface
    local sliding = peak * vehicle.TireSlidingFactor

    local function Axle(axleDemand: number, load: number): (number, boolean)
        local grip = peak * load
        if axleDemand <= grip then return axleDemand, false end
        if brakes.Abs then return grip, false end
        return sliding * load, true
    end

    local front, frontLocked = Axle(demand * brakes.FrontFraction, frontLoad)
    local rear, rearLocked = Axle(demand * (1 - brakes.FrontFraction), rearLoad)
    return front, rear, frontLocked, rearLocked
end

function VehicleSimulator.GetClutchEngagement(vehicle: VehicleConfiguration, rpm: number, held: boolean, launch: number?): number
    local drivetrain = vehicle.Drivetrain
    if held and rpm >= drivetrain.ClutchReleaseRpm then return 1 end

    local span = drivetrain.ClutchEngageFullRpm - drivetrain.ClutchEngageStartRpm
    local byRpm = math.clamp((rpm - drivetrain.ClutchEngageStartRpm) / span, 0, 1)

    return math.max(byRpm, launch or 0)
end

-- Automatic clutch while pulling away: once the engine reaches the bite RPM the pedal comes out at a
-- steady rate; it holds if the engine sags and eases back out near a stall. Returns the new launch engagement.
function VehicleSimulator.StepClutchLaunch(vehicle: VehicleConfiguration, launch: number, rpm: number, throttle: number, dt: number): number
    local drivetrain = vehicle.Drivetrain
    local rate = dt / AUTO_CLUTCH_ENGAGE_TIME
    if rpm < drivetrain.ClutchReleaseRpm * AUTO_CLUTCH_STALL_GUARD then
        return math.max(launch - 2 * rate, 0)
    end
    if throttle <= 0 and launch <= 0 then return 0 end
    if rpm >= drivetrain.ClutchEngageStartRpm or launch > 0 then
        return math.min(launch + rate, 1)
    end

    return launch
end

--STEP--

function VehicleSimulator.Step(vehicle: VehicleConfiguration, engineConfig: EngineConfiguration, state: VehicleState, input: VehicleInput, dt: number)
    if not (dt > 0 and dt <= 0.05) then
        error("dt must be in (0, 0.05] s; use Advance for frame-driven updates", 2)
    end

    local drivetrain = vehicle.Drivetrain
    local engine = state.Engine

    local shifting, downshifting, blipThrottle = VehicleSimulator.StepShift(vehicle, state, input, dt)
    local engagedGear = if shifting then 0 else state.Gear

    --ROAD--
    local road = input.Road
    local grade = if road and road.Grade then road.Grade else 0
    local headWind = if road and road.HeadWind then road.HeadWind else 0
    local surface = if road and road.SurfaceFriction then road.SurfaceFriction else 1
    local gradeCosine, gradeSine = VehicleSimulator.GetGradeAngle(grade)

    local speed = state.Speed
    local effectiveMass = VehicleSimulator.GetEffectiveMass(vehicle)
    local radius = vehicle.WheelRadius
    local frontLoad, rearLoad = VehicleSimulator.GetAxleLoads(vehicle, state.Acceleration, speed, grade)

    -- Cornering takes grip first; driving and braking get what is left. Past the limit the tyres
    -- slide sideways, scrub speed and leave nothing for drive or brakes.
    local cornerRadius = if road and road.CornerRadius and road.CornerRadius > 0 then road.CornerRadius else nil
    local lateralAcceleration = if cornerRadius then speed * speed / cornerRadius else 0
    local lateralForce = vehicle.Mass * lateralAcceleration
    local totalGrip = vehicle.TireFriction * surface * (frontLoad + rearLoad)
    local gripUsage = if totalGrip > 0 then lateralForce / totalGrip else 0
    local scrubForce = if gripUsage > 1 then CORNER_SCRUB_FACTOR * (lateralForce - totalGrip) else 0
    local longitudinalSurface = surface * VehicleSimulator.GetLongitudinalGripFactor(gripUsage)

    local frontBrake, rearBrake, frontLocked, rearLocked = VehicleSimulator.GetBrakeForces(vehicle, input.Brake, frontLoad, rearLoad, longitudinalSurface)
    local brakeForce = frontBrake + rearBrake
    local roadLoad = VehicleSimulator.GetRoadLoad(vehicle, speed, headWind, gradeCosine)
    local gradeForce = vehicle.Mass * GRAVITY * gradeSine
    local moving = speed > STANDSTILL_SPEED
    local resistance = roadLoad + gradeForce + (if moving then brakeForce + scrubForce else 0)

    --CLUTCH AND TYRE--
    local ratio = VehicleSimulator.GetOverallRatio(vehicle, engagedGear)
    local clutchTorque = 0
    local locked = false
    local limit: VehicleTypes.DriveLimit = "None"
    local engagement = 0
    local slipPower = 0
    local tyreSliding = false
    local wheelSpeed = speed
    local gripCapped = false
    local engineSpeedBefore = engine.AngularVelocity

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
            state.ClutchLaunch = 0
        end
        local pedal = input.ClutchPedal
        if pedal then
            engagement = 1 - math.clamp(pedal, 0, 1)
            state.ClutchLaunch = engagement -- Letting go of the pedal hands over without a jolt
        else
            if not state.ClutchHeld then
                state.ClutchLaunch = VehicleSimulator.StepClutchLaunch(vehicle, state.ClutchLaunch, engine.Rpm, input.Throttle, dt)
            end
            engagement = VehicleSimulator.GetClutchEngagement(vehicle, engine.Rpm, state.ClutchHeld, state.ClutchLaunch)
        end
        local fade = Drivetrain.GetClutchFadeFactor(drivetrain, state.ClutchTemperature)
        local clutchCapacity = drivetrain.ClutchMaxTorque * engagement * fade

        -- A sliding tyre turns with the engine (clutch in), so its slip comes from engine speed
        local tyreFactor = 1
        if state.TyreSliding then
            tyreFactor = VehicleSimulator.GetTyreFrictionFactor(vehicle, VehicleSimulator.GetSlipRatio(engineSpeed / ratio * radius, speed))
        end
        local drivenLoad = if vehicle.DrivenAxle == "Rear" then rearLoad else frontLoad
        local tractionForce = vehicle.TireFriction * longitudinalSurface * tyreFactor * drivenLoad
        local tractionCapacity = tractionForce * radius / (ratio * efficiency)

        if not pedal and not state.ClutchHeld and tractionCapacity * AUTO_CLUTCH_GRIP_MARGIN < clutchCapacity then
            -- Feeding the clutch out, the driver does not dump the flywheel into the tyre
            clutchCapacity = tractionCapacity * AUTO_CLUTCH_GRIP_MARGIN
            gripCapped = true
        end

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
            if capacityLimit == "Clutch" then
                slipPower = math.abs(clutchTorque * (engineSpeed - inputSpeed))
            elseif capacityLimit == "Traction" then
                -- Wheelspin (or a skid on engine braking): the slip is at the tyre, not the clutch,
                -- so the clutch counts as engaged
                tyreSliding = true
                if engagement >= 1 and engine.Rpm >= drivetrain.ClutchReleaseRpm then
                    state.ClutchHeld = true
                end
            end
        end
    end
    state.ClutchSlipPower = slipPower
    state.ClutchTemperature = Drivetrain.StepClutchTemperature(drivetrain, state.ClutchTemperature, slipPower, dt)

    --ENGINE--
    local riderThrottle = input.Throttle * (1 - state.RiderThrottleCut)
    local engineInput: EngineTypes.EngineInput = {
        Throttle = if blipThrottle then math.max(blipThrottle, riderThrottle) else riderThrottle,
        IgnitionOn = input.IgnitionOn and (not shifting or downshifting),
        StarterEngaged = input.StarterEngaged,
        LoadTorque = clutchTorque + (if ratio > 0 then 0 else input.DynoLoadTorque),
        CoolingAirSpeed = speed,
        RadiatorConductance = vehicle.RadiatorConductance,
    }
    EngineSimulator.Step(engineConfig, engine, engineInput, dt)

    if tyreSliding then
        wheelSpeed = engine.AngularVelocity / ratio * radius
    end

    --VEHICLE--
    local driveForce = clutchTorque * ratio * drivetrain.Efficiency / radius
    local acceleration = 0
    if not moving and driveForce <= brakeForce + roadLoad + gradeForce then
        -- Brakes and rolling resistance hold the vehicle; it never rolls backwards (no reverse)
        speed = 0
    else
        acceleration = (driveForce - resistance) / effectiveMass
        speed = math.max(speed + acceleration * dt, 0)
    end

    -- A bike's rider (and its traction and wheelie control) rolls the throttle back while the drive is
    -- past what the tyre or the wheelie limit can take and the engine is still revving up,
    -- instead of letting it scream at the limiter while the clutch or tyre slips. Cars leave it to the driver.
    if vehicle.Kind == "Motorcycle" then
        local overLimit = limit == "Wheelie" or limit == "Traction" or (limit == "Clutch" and gripCapped)
        if overLimit and input.Throttle > 0 then
            -- Spinning past the tyre's peak slip, the engine still revving up against the slipping clutch,
            -- or the clutch all the way out and still slipping: ease off so the engine comes down to the wheel
            local spinning = tyreSliding and VehicleSimulator.GetSlipRatio(wheelSpeed, speed) > vehicle.TireSlipPeak
            local clutchOutSlipping = gripCapped and engagement >= 1
            if spinning or clutchOutSlipping or engine.AngularVelocity > engineSpeedBefore then
                state.RiderThrottleCut = math.min(state.RiderThrottleCut + RIDER_CUT_RATE * dt, RIDER_MAX_CUT)
            end
        else
            state.RiderThrottleCut = math.max(state.RiderThrottleCut - RIDER_RECOVER_RATE * dt, 0)
        end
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
    state.TyreSliding = tyreSliding
    state.WheelSpeed = if tyreSliding then wheelSpeed else speed
    state.SlipRatio = if tyreSliding then VehicleSimulator.GetSlipRatio(wheelSpeed, speed) else 0
    state.FrontLocked = moving and frontLocked
    state.RearLocked = moving and rearLocked
    state.FrontLoad = frontLoad
    state.RearLoad = rearLoad
    state.LateralAcceleration = lateralAcceleration
    state.GripUsage = gripUsage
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

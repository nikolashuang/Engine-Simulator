--!strict

--[[----------------------------------------------------------------------------------------

MOTORCYCLE DYNAMICS

A motorcycle on a flat plane: position, heading, forward and sideways speed, yaw rate, lean,
pitch on the fork and shock, wheelie or stoppie angle, and two wheels that spin and brake. The
engine, clutch and gearbox are VehicleSimulator's, coupled to the rear wheel's spin.

    body:     m (dvx/dt - r vy) = sum Fx      m (dvy/dt + r vx) = sum Fy      Iz dr/dt = sum Mz
    wheel:    Iw dw/dt = T_drive - T_brake - R Fx - T_rolling
    lean:     I d2(phi)/dt2 = m g S(phi) - m ay H(phi)
              S = (h - c) sin(phi) + hang-off offset,  H = c + (h - c) cos(phi)
              (moments about the contact patch, which rolls out onto the tyre's crown of radius c)
    pitch:    Iy d2(theta)/dt2 = -m ax h (1 - anti) - K theta - C dtheta/dt   (fork dive, squat)
    wheelie:  rotation about the rear contact patch once the front unloads (stoppie: about the front)

The rider is part of the model: the player asks for a lean, and the rider counter-steers to get
there, then holds the steer the turn needs. Cornering force comes from camber thrust (the leaned
tyres push toward the inside) plus slip angle, sharing one friction limit with drive and brakes
(Tyre). If the tyres cannot give the lateral force the lean needs, the bike falls into the corner:
the front tucks or the rear slides out (lowside); a rear spinning sideways under power that bites
again when the throttle is chopped flicks the bike over (highside). Lean assist (on by default)
keeps the asked lean within the grip there is, picks the bike up when a tyre passes its peak, and
squeezes the brake more gently when leaned over.

Electronics: cornering ABS per wheel (slip target from the side grip in use, a deceleration cap
that keeps the rear's share of the turn, rear-lift mitigation), lean-sensitive traction control and
wheelie control that cut the throttle (VehicleState.RiderThrottleCut), a slipper clutch and engine
brake control. Below walking pace the rider puts a foot down: the bike stays upright.

]]------------------------------------------------------------------------------------------

local DynamicsTypes = require("./DynamicsTypes")
local BikeSetup = require("./BikeSetup")
local Tyre = require("./Tyre")
local VehicleTypes = require("../Vehicle/VehicleTypes")
local VehicleSimulator = require("../Vehicle/VehicleSimulator")
local Drivetrain = require("../Vehicle/Drivetrain")
local EngineTypes = require("../Engine/EngineTypes")
local EngineSimulator = require("../Engine/EngineSimulator")

type BikeSetupData = DynamicsTypes.BikeSetup
type BikeInput = DynamicsTypes.BikeInput
type BikeState = DynamicsTypes.BikeState
type WheelState = DynamicsTypes.WheelState
type VehicleConfiguration = VehicleTypes.VehicleConfiguration
type EngineConfiguration = EngineTypes.EngineConfiguration

local GRAVITY = 9.80665
local AIR_DENSITY = 1.184 -- kg/m^3, as VehicleSimulator
local ROLLING_SMOOTH_SPEED = 0.5 -- m/s over which rolling resistance fades in
local ABS_MIN_SPEED = 2 -- m/s, ABS lets the wheels stop below this (estimate)
local LOCKED_SPEED = 0.5 -- m/s of road speed under a stopped wheel that counts as locked
local HOLD_SPEED = 0.15 -- m/s, brakes on and no drive below this: held still
local HOLD_DRIVE_TORQUE = 1 -- N*m at the rear wheel

-- Rider (calibration: a lean change of 30 degrees settles within 2 degrees in about 0.6 s, 8 to 75 m/s)
local UPRIGHT_SPEED = 3 -- m/s, below this the rider holds the bike upright with a foot
local FOOT_DOWN_RATE = 4 -- 1/s, how fast the foot brings it upright
local LEAN_FREQUENCY = 9 -- rad/s of the rider's lean response while the tyres keep up
local LEAN_DAMPING = 0.9 -- Damping ratio of that response
local YAW_GAIN = 4 -- Steer per unit of yaw rate error, as a share of the kinematic steer for it
local COUNTERSTEER_GAIN = 0.06 -- rad of steer per rad of lean still to come (estimate)
local SLIDE_GAIN = 1 -- Steer into a slide per radian of side slip: stands in for the front wheel's trail, which turns it to follow its path
local TRIM_GAIN = 8 -- 1/s, how hard the slow steering trim works on a side force shortfall
local TRIM_LIMIT = 10 -- m/s, most the trim can store
local TRIM_RELEASE_RATE = 8 -- 1/s, how fast lean assist lets the trim go while the front slides
local SAVE_MARGIN = math.rad(3) -- Lean assist: how far past the holdable lean the bike may go before the save
local SAVE_RATE = 6 -- 1/s, how fast the save brings the lean back
local LEAN_ASSIST_DRIVE_MARGIN = 0.95 -- Lean assist: the rider holds the throttle back once the lean needs this share of the side grip left
local LEAN_ASSIST_FRONT_SLIP = 1.1 -- Lean assist: the rider never steers the front past this many times its peak slip angle
local AUTHORITY_SLIP = 1.0 -- Combined slip at which the rider has no grip left to lean the bike with
local AUTHORITY_BAND = 0.25 -- ...fading in from this far below it
local BRAKE_SQUEEZE_RATE = 4 -- Brake lever travel per second while the rider squeezes (estimate)
local BRAKE_SQUEEZE_LEAN_SHARE = 0.8 -- With lean assist, how much slower the squeeze is at full lean
local CORNERING_ABS_MARGIN = 0.9 -- Cornering ABS keeps the rear below this share of its side grip
local PICK_UP_GAIN = 0.5 -- Lean assist: share of lean given up per unit of tyre slip past the peak
local PICK_UP_FLOOR = 0.5
local LEAN_ASSIST_MARGIN = 0.9 -- With lean assist, the rider uses at most this share of the cornering grip (estimate)
local HANG_OFF_FULL_LEAN = math.rad(35) -- The rider is fully off the seat at this lean
local HANG_OFF_RATE = 3 -- 1/s

-- Electronics (estimates)
local ABS_LIFT_START = math.rad(1) -- Stoppie angle where rear-lift mitigation starts to ease the front brake
local ABS_LIFT_FULL = math.rad(4) -- ...and where it has released it
local TC_SLIP_FACTOR = 1.2 -- Traction control acts above this x the tyre's peak slip
local WHEELIE_CONTROL_ANGLE = math.rad(4)
local WHEELIE_CONTROL_FRONT_SHARE = 0.2 -- Wheelie control also acts when the front carries less than this share of its static load
local WHEELIE_CONTROL_LEAN = math.rad(10)
local TC_COMBINED_SLIP = 0.95 -- Traction control acts when the rear's combined slip passes this (with drive)
local ENGINE_BRAKE_CONTROL_SLIP = 0.04 -- Rear overrun slip ratio above which engine braking is taken away (with traction control; also when the rear is past its peak)
local ENGINE_BRAKE_CONTROL_SHARE = 0.05 -- Share of clutch capacity engine brake control leaves (estimate)
local SLIPPER_SHARE = 0.25 -- Slipper clutch: share of clutch capacity left on overrun; above the engine's own drag, so engine braking stays locked and only downshift spikes slip (estimate)
local CUT_RATE = 20 -- 1/s (ignition and throttle cut together)
local RECOVER_RATE = 4 -- 1/s
local MAX_CUT = 0.95

-- Crashes
local FRONT_TUCK_SLIP = 1.6 -- Front combined slip that is a tuck...
local FRONT_TUCK_TIME = 0.25 -- ...held this long (s)
local REAR_SLIDE_SLIP = 1.2 -- Rear combined slip that counts as sliding
local HIGHSIDE_SLIDE_TIME = 0.15 -- s of rear slide before a sudden regrip throws the rider
local HIGHSIDE_REGRIP_SLIP = 0.9
local POWER_SLIDE_SPIN = 1.5 -- Rear slip ratio (in peaks) that makes a slide a power slide
local HIGHSIDE_CHOP_SPIN = 0.5 -- Rear slip ratio (in peaks) left after the throttle is chopped
local HIGHSIDE_REGRIP_WINDOW = 0.15 -- s after a slide ends in which a hard regrip still throws the rider
local HIGHSIDE_MIN_LEAN = math.rad(20)
local SPIN_OUT_SIDE_SLIP = math.rad(40)
local REAR_LOWSIDE_TIME = 0.5 -- s of rear sliding while leaned before the bike is down
local PEG_FALL_TIME = 0.2 -- s on the pegs with the tyres unable to hold the lean
local PEG_FALL_SHORTFALL = 0.15 -- Share of the needed side force missing that counts as falling
local LOOP_ANGLE = math.rad(75)
local ENDO_ANGLE = math.rad(50)

local BikeDynamics = {}

BikeDynamics.FIXED_DT = VehicleSimulator.FIXED_DT
BikeDynamics.MAX_STEPS_PER_ADVANCE = VehicleSimulator.MAX_STEPS_PER_ADVANCE

local function NewWheel(): WheelState
    return {
        AngularVelocity = 0,
        Load = 0,
        SlipRatio = 0,
        SlipAngle = 0,
        ForceX = 0,
        ForceY = 0,
        Compression = 0,
        Sliding = false,
        Locked = false,
        BrakeTorque = 0,
        CombinedSlip = 0,
    }
end

-- A bike at rest at the origin facing +X, around a powertrain state (fresh, or prepared on the line by DragRace.Prepare)
function BikeDynamics.NewState(powertrain: VehicleTypes.VehicleState): BikeState
    return {
        Powertrain = powertrain,
        Time = 0,
        TimeAccumulator = 0,
        X = 0,
        Y = 0,
        Heading = 0,
        VelocityX = 0,
        VelocityY = 0,
        YawRate = 0,
        AccelerationX = 0,
        AccelerationY = 0,
        Lean = 0,
        LeanRate = 0,
        Pitch = 0,
        PitchRate = 0,
        Wheelie = 0,
        WheelieRate = 0,
        SteerAngle = 0,
        HangOff = 0,
        LeanCommand = 0,
        SteerTrim = 0,
        Front = NewWheel(),
        Rear = NewWheel(),
        SideSlip = 0,
        GripUsage = 0,
        ScrapingPegs = false,
        RearSlideTime = 0,
        RegripTimer = 0,
        BrakeLever = 0,
        PowerSlide = false,
        FrontSlideTime = 0,
        PegFallTime = 0,
        Crash = nil,
    }
end

function BikeDynamics.NewInput(): BikeInput
    local input = VehicleSimulator.NewInput() :: any
    input.LeanTarget = 0
    return input :: BikeInput
end

function BikeDynamics.Place(state: BikeState, x: number, y: number, heading: number)
    state.X = x
    state.Y = y
    state.Heading = heading
end

-- Back on two wheels after a crash: upright and still at a point, the powertrain left as it is
function BikeDynamics.Respawn(state: BikeState, x: number, y: number, heading: number)
    BikeDynamics.Place(state, x, y, heading)
    state.VelocityX = 0
    state.VelocityY = 0
    state.YawRate = 0
    state.AccelerationX = 0
    state.AccelerationY = 0
    state.Lean = 0
    state.LeanRate = 0
    state.Pitch = 0
    state.PitchRate = 0
    state.Wheelie = 0
    state.WheelieRate = 0
    state.SteerAngle = 0
    state.HangOff = 0
    state.SteerTrim = 0
    state.LeanCommand = 0
    state.Front = NewWheel()
    state.Rear = NewWheel()
    state.SideSlip = 0
    state.GripUsage = 0
    state.ScrapingPegs = false
    state.RearSlideTime = 0
    state.RegripTimer = 0
    state.BrakeLever = 0
    state.PowerSlide = false
    state.FrontSlideTime = 0
    state.PegFallTime = 0
    state.Crash = nil
    state.Powertrain.Speed = 0
    state.Powertrain.WheelSpeed = 0
end

-- Riding straight and upright at a speed (m/s), wheels turning with the road (tests, respawns)
function BikeDynamics.SetSpeed(setup: BikeSetupData, state: BikeState, speed: number)
    state.VelocityX = speed
    state.VelocityY = 0
    state.YawRate = 0
    state.Lean = 0
    state.LeanRate = 0
    state.LeanCommand = 0
    state.SteerTrim = 0
    state.Wheelie = 0
    state.WheelieRate = 0
    state.Front.AngularVelocity = speed / setup.WheelRadius
    state.Rear.AngularVelocity = speed / setup.WheelRadius
    state.Powertrain.Speed = speed
end

--LOADS--

-- Normal load on the front and rear tyre (N)
function BikeDynamics.GetLoads(setup: BikeSetupData, state: BikeState): (number, number)
    local mass = setup.Mass
    local weight = mass * GRAVITY
    local speedSquared = state.VelocityX * state.VelocityX + state.VelocityY * state.VelocityY
    local dynamicPressure = 0.5 * AIR_DENSITY * speedSquared
    local liftFront = dynamicPressure * setup.LiftAreaFront
    local liftRear = dynamicPressure * setup.LiftAreaRear

    if state.Wheelie > 0 then return 0, math.max(weight - liftFront - liftRear, 0) end
    if state.Wheelie < 0 then return math.max(weight - liftFront - liftRear, 0), 0 end

    local wheelbase = setup.Wheelbase
    local pitchStiffness, pitchDamping = BikeSetup.GetPitchStiffness(setup)
    local transfer = (pitchStiffness * state.Pitch + pitchDamping * state.PitchRate) / wheelbase
        - mass * state.AccelerationX * setup.CgHeight * setup.AntiPitch / wheelbase
    local front = weight * setup.RearDistance / wheelbase + transfer - liftFront
    local rear = weight * setup.FrontDistance / wheelbase - transfer - liftRear
    return math.clamp(front, 0, weight), math.clamp(rear, 0, weight)
end

-- Steady lean (rad) for a lateral acceleration (m/s^2) with the rider hung off (share 0 to 1)
function BikeDynamics.GetLeanForLateralAcceleration(setup: BikeSetupData, lateralAcceleration: number, hangOff: number): number
    local target = math.abs(lateralAcceleration) / GRAVITY
    local low, high = 0, math.pi / 2 - 0.01
    for _ = 1, 24 do
        local middle = (low + high) / 2
        if BikeSetup.GetLateralAccelerationForLean(setup, middle, hangOff) < target then low = middle else high = middle end
    end
    return math.sign(lateralAcceleration) * (low + high) / 2
end

-- Largest steady lateral acceleration (m/s^2) the tyres allow now. In a steady turn the yaw moments
-- balance, so each tyre must carry the share of the side force its end of the bike weighs statically
-- (front: b / L), whatever its load; drive or braking force uses part of each tyre's grip first.
-- ignoreDrive: as if neither tyre were driving or braking
function BikeDynamics.GetGripLimitedLateral(setup: BikeSetupData, state: BikeState, frontLoad: number, rearLoad: number, surface: number, ignoreDrive: boolean?): number
    local function Available(tyre: DynamicsTypes.TyreSetup, wheel: WheelState, load: number): number
        if load <= 0 then return 0 end
        local frictionX, frictionY = Tyre.GetPeakFriction(tyre, load, surface)
        local used = if ignoreDrive then 0 else math.min(math.abs(wheel.ForceX) / (frictionX * load), 1)
        return frictionY * load * math.sqrt(1 - used * used)
    end
    local mass, wheelbase = setup.Mass, setup.Wheelbase
    local frontLimit = Available(setup.FrontTyre, state.Front, frontLoad) * wheelbase / (mass * setup.RearDistance)
    local rearLimit = Available(setup.RearTyre, state.Rear, rearLoad) * wheelbase / (mass * setup.FrontDistance)
    return math.min(frontLimit, rearLimit)
end

--RIDER--

-- The lean a steady turn at this lean needs from the tyres (m/s^2, signed)
local function NeededLateral(setup: BikeSetupData, state: BikeState): number
    return BikeSetup.GetLateralAccelerationForLean(setup, state.Lean, math.abs(state.HangOff)) * math.sign(state.Lean) * GRAVITY
end

-- Front wheel angle the rider uses this step: the steady steer for the path the lean asks for, a
-- correction toward the yaw rate that path needs, and a slow trim that removes what is left of the
-- side force shortfall
local function RiderSteer(setup: BikeSetupData, state: BikeState, speed: number, dt: number): number
    local needed = NeededLateral(setup, state)
    local reference = math.max(speed, UPRIGHT_SPEED)
    if setup.LeanAssist and state.Front.CombinedSlip > 1 then
        -- The front is past its peak: more steer only slides it further, so the trim lets go
        state.SteerTrim *= math.max(1 - TRIM_RELEASE_RATE * dt, 0)
    else
        state.SteerTrim = math.clamp(state.SteerTrim + (needed - state.AccelerationY) * dt, -TRIM_LIMIT, TRIM_LIMIT)
    end
    local kinematic = math.atan(setup.Wheelbase * (needed + TRIM_GAIN * state.SteerTrim) / (reference * reference))
    local yawError = needed / reference - state.YawRate
    local slide = if speed > UPRIGHT_SPEED then math.atan2(state.VelocityY, speed) else 0
    -- Countersteer: steering away from the lean still to come pushes the tyres out from under the bike
    local countersteer = -COUNTERSTEER_GAIN * (state.LeanCommand - state.Lean)
    local steer = kinematic + YAW_GAIN * yawError * setup.Wheelbase / reference + SLIDE_GAIN * slide + countersteer
    if setup.LeanAssist and speed > UPRIGHT_SPEED then
        -- The rider feels the front: steering more than its peak slip angle past its path only slides it
        local path = math.atan2(state.VelocityY + state.YawRate * setup.FrontDistance, speed)
        local reach = setup.FrontTyre.SlipAnglePeak * LEAN_ASSIST_FRONT_SLIP
        steer = math.clamp(steer, path - reach, path + reach)
    end
    return math.clamp(steer, -setup.MaxSteerAngle, setup.MaxSteerAngle)
end

--STEP--

function BikeDynamics.Step(vehicle: VehicleConfiguration, setup: BikeSetupData, engineConfig: EngineConfiguration, state: BikeState, input: BikeInput, dt: number)
    if not (dt > 0 and dt <= 0.05) then
        error("dt must be in (0, 0.05] s; use Advance for frame-driven updates", 2)
    end
    state.Time += dt
    if state.Crash then return end

    local powertrain = state.Powertrain
    local engine = powertrain.Engine
    local drivetrain = vehicle.Drivetrain
    local front, rear = state.Front, state.Rear
    local radius = setup.WheelRadius
    local inertia = setup.WheelInertia
    local surface = if input.Road and input.Road.SurfaceFriction then input.Road.SurfaceFriction else 1
    local surfaceDrag = if input.Road and input.Road.SurfaceDrag then input.Road.SurfaceDrag else 0

    --GEARBOX--
    local rearSurfaceSpeed = rear.AngularVelocity * radius
    local shifting, downshifting, blipThrottle = VehicleSimulator.StepShift(vehicle, powertrain, input, dt, math.max(rearSurfaceSpeed, 0))
    local ratio = VehicleSimulator.GetOverallRatio(vehicle, if shifting then 0 else powertrain.Gear)

    --RIDER--
    local vx, vy, yawRate = state.VelocityX, state.VelocityY, state.YawRate
    local speed = math.sqrt(vx * vx + vy * vy)
    local leanTarget = if vx > UPRIGHT_SPEED then input.LeanTarget else 0
    local hangWanted = math.sign(leanTarget) * math.min(math.abs(leanTarget) / HANG_OFF_FULL_LEAN, 1)
    state.HangOff += math.clamp(hangWanted - state.HangOff, -HANG_OFF_RATE * dt, HANG_OFF_RATE * dt)
    local frontLoad, rearLoad = BikeDynamics.GetLoads(setup, state)
    local leanLimit = setup.MaxLean
    if setup.LeanAssist then
        -- The rider never asks the tyres for more than they have: lean is held to what grip allows now
        local lateral = BikeDynamics.GetGripLimitedLateral(setup, state, frontLoad, rearLoad, surface) * LEAN_ASSIST_MARGIN
        leanLimit = math.min(leanLimit, math.abs(BikeDynamics.GetLeanForLateralAcceleration(setup, lateral, math.abs(state.HangOff))))
        -- A tyre past its peak makes the rider pick the bike up
        local overSlip = math.max(state.Front.CombinedSlip, state.Rear.CombinedSlip) - 1
        if overSlip > 0 then
            leanLimit *= math.max(1 - overSlip * PICK_UP_GAIN, PICK_UP_FLOOR)
        end
    end
    local commandStep = setup.MaxLeanRate * dt
    local wanted = math.clamp(leanTarget, -leanLimit, leanLimit)
    state.LeanCommand += math.clamp(wanted - state.LeanCommand, -commandStep, commandStep)
    local steer = if state.Wheelie > 0 then 0 else RiderSteer(setup, state, vx, dt)
    state.SteerAngle = steer

    --WHEELS BEFORE DRIVE--
    -- The rider squeezes the lever progressively (more gently when leaned over) and lets go at once
    local lever = math.clamp(input.Brake, 0, 1)
    if lever > state.BrakeLever then
        local leanShare = math.min(math.abs(state.Lean) / setup.MaxLean, 1)
        local rate = BRAKE_SQUEEZE_RATE * (if setup.LeanAssist then 1 - BRAKE_SQUEEZE_LEAN_SHARE * leanShare else 1)
        lever = math.min(lever, state.BrakeLever + rate * dt)
    end
    state.BrakeLever = lever
    local brakeDemand = lever * setup.BrakeTorque
    local frontBrakeDemand = brakeDemand * setup.BrakeFrontFraction
    local rearBrakeDemand = brakeDemand - frontBrakeDemand
    if setup.Abs and state.Wheelie == 0 and brakeDemand > 0 then
        -- Cornering ABS: braking moves load off the rear, which still has to carry its share of the
        -- turn, so the deceleration is capped where the rear would run out of side grip
        local needed = math.abs(NeededLateral(setup, state))
        if needed > 0 then
            local weight = setup.Mass * GRAVITY
            local _, rearFriction = Tyre.GetPeakFriction(setup.RearTyre, rearLoad, surface)
            local minimumRear = setup.Mass * needed * setup.FrontDistance / setup.Wheelbase / (rearFriction * CORNERING_ABS_MARGIN)
            local spare = weight * setup.FrontDistance / setup.Wheelbase - minimumRear
            local braking = (state.Front.BrakeTorque + state.Rear.BrakeTorque) / radius
            local otherDeceleration = math.max(-setup.Mass * state.AccelerationX - braking, 0) -- drag and engine braking
            local maxForce = math.max(math.max(spare, 0) * setup.Wheelbase / setup.CgHeight - otherDeceleration, 0)
            local wanted = (frontBrakeDemand + rearBrakeDemand) / radius
            if wanted > maxForce then
                local scale = maxForce / wanted
                frontBrakeDemand *= scale
                rearBrakeDemand *= scale
            end
        end
    end
    if setup.Abs and state.Wheelie < -ABS_LIFT_START then
        -- Rear-lift mitigation: the front brake eases off as the rear comes up
        frontBrakeDemand *= math.clamp(1 - (-state.Wheelie - ABS_LIFT_START) / (ABS_LIFT_FULL - ABS_LIFT_START), 0, 1)
    end

    local cosine, sine = math.cos(steer), math.sin(steer)
    local frontForward = vx * cosine + (vy + yawRate * setup.FrontDistance) * sine
    local frontSide = -vx * sine + (vy + yawRate * setup.FrontDistance) * cosine
    local rearForward = vx
    local rearSide = vy - yawRate * setup.RearDistance

    -- Spin each wheel would reach with no drive and no brake (implicit in the tyre), and its brake torque
    local function Prepare(wheel: WheelState, tyre: DynamicsTypes.TyreSetup, load: number, forward: number, sideways: number, demand: number): (number, number, number)
        local spin = wheel.AngularVelocity
        local slipRatio, tanSlipAngle = Tyre.GetSlip(forward, sideways, spin * radius)
        local forceX = Tyre.GetForces(tyre, load, surface, slipRatio, tanSlipAngle, state.Lean)
        local stiffness = Tyre.GetLongitudinalStiffness(tyre, load, surface, forward) * radius * radius
        local rolling = (tyre.RollingResistance + surfaceDrag) * load * radius * math.clamp(spin * radius / ROLLING_SMOOTH_SPEED, -1, 1)
        local denominator = inertia + dt * stiffness
        local free = (inertia * spin + dt * (-radius * forceX - rolling) + dt * stiffness * spin) / denominator
        local brake = demand
        if setup.Abs and demand > 0 and forward > ABS_MIN_SPEED then
            -- Cornering ABS: hold the slip that keeps the tyre at its peak with the side grip in use
            local target = forward * (1 - Tyre.GetPeakSlipRatio(tyre, Tyre.GetLateralSlip(tyre, tanSlipAngle, state.Lean))) / radius
            brake = math.min(demand, math.max((free - target) * denominator / dt, 0))
        end
        return free, denominator, brake
    end
    local frontFree, frontDenominator, frontBrake = Prepare(front, setup.FrontTyre, frontLoad, frontForward, frontSide, frontBrakeDemand)
    local rearFree, rearDenominator, rearBrake = Prepare(rear, setup.RearTyre, rearLoad, rearForward, rearSide, rearBrakeDemand)

    --CLUTCH--
    local efficiency = drivetrain.Efficiency
    local clutchTorque = 0
    local locked = false
    local engagement = 0
    local slipPower = 0
    local limit: VehicleTypes.DriveLimit = "None"
    if ratio > 0 then
        local kinetic = if math.abs(rear.AngularVelocity) > 1e-6 then dt * rearBrake * math.sign(rear.AngularVelocity) else 0
        local wheelA = rearFree - kinetic / rearDenominator
        local wheelB = dt * ratio * efficiency / rearDenominator
        local engineInertia = EngineSimulator.GetRotationalInertia(engineConfig)
        local engineSpeed = engine.AngularVelocity
        local lockTorque = (engineSpeed + dt * engine.BrakeTorque / engineInertia - ratio * wheelA) / (dt / engineInertia + ratio * wheelB)

        if engine.Rpm < drivetrain.ClutchReleaseRpm then
            powertrain.ClutchHeld = false
            powertrain.ClutchLaunch = 0
        end
        local pedal = input.ClutchPedal
        if pedal then
            engagement = 1 - math.clamp(pedal, 0, 1)
            powertrain.ClutchLaunch = engagement
        else
            if not powertrain.ClutchHeld then
                powertrain.ClutchLaunch = VehicleSimulator.StepClutchLaunch(vehicle, powertrain.ClutchLaunch, engine.Rpm, input.Throttle, dt)
            end
            engagement = VehicleSimulator.GetClutchEngagement(vehicle, engine.Rpm, powertrain.ClutchHeld, powertrain.ClutchLaunch)
        end
        local capacity = drivetrain.ClutchMaxTorque * engagement * Drivetrain.GetClutchFadeFactor(drivetrain, powertrain.ClutchTemperature)
        if setup.SlipperClutch and lockTorque < 0 then
            -- The ramps lift the plates on overrun, so engine braking cannot lock the rear
            capacity = math.min(capacity, drivetrain.ClutchMaxTorque * SLIPPER_SHARE)
            if setup.TractionControl and (state.Rear.SlipRatio < -ENGINE_BRAKE_CONTROL_SLIP or state.Rear.CombinedSlip > 1) then
                -- Engine brake control: once the rear is dragged past its grip the ECU cracks the
                -- throttle, so almost no engine braking reaches it but the revs stay with the road
                capacity = math.min(capacity, drivetrain.ClutchMaxTorque * ENGINE_BRAKE_CONTROL_SHARE)
            end
        end

        if math.abs(lockTorque) <= capacity then
            clutchTorque = lockTorque
            locked = engagement > 0
            if locked and engine.Rpm >= drivetrain.ClutchReleaseRpm then powertrain.ClutchHeld = true end
        else
            clutchTorque = math.sign(lockTorque) * capacity
            limit = "Clutch"
            slipPower = math.abs(clutchTorque * (engineSpeed - ratio * rearSurfaceSpeed / radius))
        end
    end
    powertrain.ClutchSlipPower = slipPower
    powertrain.ClutchTemperature = Drivetrain.StepClutchTemperature(drivetrain, powertrain.ClutchTemperature, slipPower, dt)

    --ENGINE--
    local riderThrottle = input.Throttle * (1 - powertrain.RiderThrottleCut)
    local engineInput: EngineTypes.EngineInput = {
        Throttle = if blipThrottle then math.max(blipThrottle, riderThrottle) else riderThrottle,
        IgnitionOn = input.IgnitionOn and (not shifting or downshifting),
        StarterEngaged = input.StarterEngaged,
        LoadTorque = clutchTorque + (if ratio > 0 then 0 else input.DynoLoadTorque),
        CoolingAirSpeed = math.abs(vx),
        RadiatorConductance = vehicle.RadiatorConductance,
    }
    EngineSimulator.Step(engineConfig, engine, engineInput, dt)

    --WHEEL SPIN--
    local function Brake(free: number, torque: number, denominator: number): number
        local reduction = dt * torque / denominator
        if math.abs(free) <= reduction then return 0 end
        return free - math.sign(free) * reduction
    end
    local wheelTorque = clutchTorque * ratio * efficiency
    front.AngularVelocity = Brake(frontFree, frontBrake, frontDenominator)
    rear.AngularVelocity = Brake(rearFree + dt * wheelTorque / rearDenominator, rearBrake, rearDenominator)

    --TYRE FORCES--
    local function Forces(wheel: WheelState, tyre: DynamicsTypes.TyreSetup, load: number, forward: number, sideways: number, brake: number, suspension: DynamicsTypes.SuspensionSetup): (number, number)
        local slipRatio, tanSlipAngle = Tyre.GetSlip(forward, sideways, wheel.AngularVelocity * radius)
        local forceX, forceY, combined = Tyre.GetForces(tyre, load, surface, slipRatio, tanSlipAngle, state.Lean)
        wheel.Load = load
        wheel.SlipRatio = slipRatio
        wheel.SlipAngle = math.atan(tanSlipAngle)
        wheel.ForceX = forceX
        wheel.ForceY = forceY
        wheel.Compression = math.min(load / suspension.SpringRate, suspension.Travel)
        wheel.CombinedSlip = combined
        wheel.Sliding = combined > 1
        wheel.Locked = wheel.AngularVelocity == 0 and math.abs(forward) > LOCKED_SPEED
        wheel.BrakeTorque = brake
        return forceX, forceY
    end
    local frontX, frontY = Forces(front, setup.FrontTyre, frontLoad, frontForward, frontSide, frontBrake, setup.Fork)
    local rearX, rearY = Forces(rear, setup.RearTyre, rearLoad, rearForward, rearSide, rearBrake, setup.Shock)

    local frontBodyX = frontX * cosine - frontY * sine
    local frontBodyY = frontX * sine + frontY * cosine
    local dragFactor = 0.5 * AIR_DENSITY * setup.DragArea * speed
    local forceX = frontBodyX + rearX - dragFactor * vx
    local forceY = frontBodyY + rearY - dragFactor * vy
    local moment = setup.FrontDistance * frontBodyY - setup.RearDistance * rearY

    --BODY--
    local mass = setup.Mass
    local accelerationX = forceX / mass
    local accelerationY = forceY / mass
    vx += (accelerationX + yawRate * vy) * dt
    vy += (accelerationY - yawRate * vx) * dt
    yawRate += moment / setup.YawInertia * dt

    if input.Brake > 0 and math.abs(wheelTorque) < HOLD_DRIVE_TORQUE and math.sqrt(vx * vx + vy * vy) < HOLD_SPEED then
        vx, vy, yawRate = 0, 0, 0
        front.AngularVelocity = 0
        rear.AngularVelocity = 0
    end

    local heading = state.Heading + yawRate * dt
    local headingCos, headingSin = math.cos(heading), math.sin(heading)
    state.X += (vx * headingCos - vy * headingSin) * dt
    state.Y += (vx * headingSin + vy * headingCos) * dt
    state.Heading = heading
    state.VelocityX = vx
    state.VelocityY = vy
    state.YawRate = yawRate
    state.AccelerationX = accelerationX
    state.AccelerationY = accelerationY

    --LEAN--
    state.ScrapingPegs = false
    if vx <= UPRIGHT_SPEED then
        state.LeanRate = -FOOT_DOWN_RATE * state.Lean
        state.Lean += state.LeanRate * dt
    else
        -- The rider steers the lean toward the command (a well-damped response, limited to the rider's
        -- lean rate). That only works while the tyres deliver the side force the lean needs: any
        -- shortfall tips the bike further in, exactly as the lean equation says.
        local target = math.clamp(state.LeanCommand, -setup.MaxLean, setup.MaxLean)
        local omega = LEAN_FREQUENCY
        local control = omega * omega * (target - state.Lean) - 2 * LEAN_DAMPING * omega * state.LeanRate
        -- The rider moves the bike through the tyres: with either one at its limit there is nothing to push against
        local worst = math.max(front.CombinedSlip, rear.CombinedSlip)
        control *= math.clamp((AUTHORITY_SLIP - worst) / AUTHORITY_BAND, 0, 1)
        local crown = setup.RearTyre.CrownRadius
        local height = crown + (setup.CgHeight - crown) * math.cos(state.Lean)
        local shortfall = mass * height * (NeededLateral(setup, state) - accelerationY) / setup.LeanInertia
        state.LeanRate += (control + shortfall) * dt
        if math.abs(state.LeanRate) > setup.MaxLeanRate and shortfall * state.LeanRate <= 0 then
            state.LeanRate = math.sign(state.LeanRate) * setup.MaxLeanRate
        end
        state.Lean += state.LeanRate * dt
        if setup.LeanAssist then
            -- The save (a game allowance, like a knee and elbow on the ground): past the lean the grip
            -- can hold, the assisted rider is not tipped further in but eased back, and runs wide instead
            local holdable = BikeDynamics.GetGripLimitedLateral(setup, state, front.Load, rear.Load, surface)
            local bound = math.abs(BikeDynamics.GetLeanForLateralAcceleration(setup, holdable, math.abs(state.HangOff))) + SAVE_MARGIN
            local excess = math.abs(state.Lean) - bound
            if excess > 0 then
                state.Lean = math.sign(state.Lean) * (bound + excess * math.max(1 - SAVE_RATE * dt, 0))
                if state.LeanRate * state.Lean > 0 then state.LeanRate = 0 end
            end
        end
        if math.abs(state.Lean) >= setup.MaxLean then
            -- Pegs and fairing on the ground: they hold the bike up (and lever the tyres)
            state.Lean = math.sign(state.Lean) * setup.MaxLean
            if state.LeanRate * state.Lean > 0 then state.LeanRate = 0 end
            state.ScrapingPegs = true
        end
    end

    --PITCH, WHEELIE AND STOPPIE--
    local a, b, h = setup.FrontDistance, setup.RearDistance, setup.CgHeight
    if state.Wheelie == 0 then
        local pitchStiffness, pitchDamping = BikeSetup.GetPitchStiffness(setup)
        local pitchAcceleration = (-mass * accelerationX * h * (1 - setup.AntiPitch) - pitchStiffness * state.Pitch - pitchDamping * state.PitchRate) / setup.PitchInertia
        state.PitchRate += pitchAcceleration * dt
        state.Pitch += state.PitchRate * dt
    end
    -- Nose-up moment about the rear patch (positive lifts the front) or tail-up about the front patch
    local wheelie = state.Wheelie
    local wheelieMoment, wheelieInertia
    if wheelie > 0 or (wheelie == 0 and frontLoad <= 0 and accelerationX > 0) then
        local angle = math.max(wheelie, 0)
        wheelieMoment = mass * accelerationX * (b * math.sin(angle) + h * math.cos(angle)) - mass * GRAVITY * (b * math.cos(angle) - h * math.sin(angle))
        wheelieInertia = setup.PitchInertia + mass * (b * b + h * h)
    elseif wheelie < 0 or (wheelie == 0 and rearLoad <= 0 and accelerationX < 0) then
        local angle = math.max(-wheelie, 0)
        wheelieMoment = -(-mass * accelerationX * (a * math.sin(angle) + h * math.cos(angle)) - mass * GRAVITY * (a * math.cos(angle) - h * math.sin(angle)))
        wheelieInertia = setup.PitchInertia + mass * (a * a + h * h)
    end
    if wheelieMoment and wheelieInertia then
        state.WheelieRate += wheelieMoment / wheelieInertia * dt
        local next = wheelie + state.WheelieRate * dt
        if (wheelie >= 0 and next < 0) or (wheelie <= 0 and next > 0) or (wheelie == 0 and next == 0) then
            -- Back down on both wheels
            state.Wheelie = 0
            state.WheelieRate = 0
        else
            state.Wheelie = next
        end
    end

    --ELECTRONICS--
    local rearPeak = Tyre.GetPeakSlipRatio(setup.RearTyre, Tyre.GetLateralSlip(setup.RearTyre, math.tan(rear.SlipAngle), state.Lean))
    -- Lean-sensitive traction control watches the drive slip and the grip left over in the corner
    local spinning = setup.TractionControl and rear.SlipRatio > 0
        and (rear.SlipRatio > rearPeak * TC_SLIP_FACTOR or rear.CombinedSlip > TC_COMBINED_SLIP)
    local frontLight = frontLoad < setup.FrontTyre.NominalLoad * WHEELIE_CONTROL_FRONT_SHARE and accelerationX > 0
        and math.abs(state.Lean) > WHEELIE_CONTROL_LEAN -- the front has to steer in a corner
    local lifting = setup.WheelieControl and (state.Wheelie > WHEELIE_CONTROL_ANGLE or frontLight)
    -- Lean assist: drive force uses grip the turn needs, and driving hard takes load off the front;
    -- the rider rolls the throttle back before either tyre is left short for the lean
    -- It is the lean the rider wants that counts (up to what the tyres could hold without drive):
    -- otherwise driving keeps the lean down and the low lean never asks for the throttle back
    local overDriven = false
    if setup.LeanAssist and accelerationX > 0 then
        local available = BikeDynamics.GetGripLimitedLateral(setup, state, frontLoad, rearLoad, surface)
        local undriven = BikeDynamics.GetGripLimitedLateral(setup, state, frontLoad, rearLoad, surface, true)
        local asked = BikeSetup.GetLateralAccelerationForLean(setup, math.min(math.abs(input.LeanTarget), setup.MaxLean), math.abs(state.HangOff)) * GRAVITY
        local wanted = math.max(math.abs(NeededLateral(setup, state)), math.min(asked, undriven * LEAN_ASSIST_MARGIN))
        overDriven = wanted > available * LEAN_ASSIST_DRIVE_MARGIN
    end
    if (spinning or lifting or overDriven) and input.Throttle > 0 then
        powertrain.RiderThrottleCut = math.min(powertrain.RiderThrottleCut + CUT_RATE * dt, MAX_CUT)
    else
        powertrain.RiderThrottleCut = math.max(powertrain.RiderThrottleCut - RECOVER_RATE * dt, 0)
    end

    --CRASHES--
    state.FrontSlideTime = if front.CombinedSlip > FRONT_TUCK_SLIP and frontLoad > 0 then state.FrontSlideTime + dt else 0
    local rearSpinning = rear.SlipRatio > setup.RearTyre.SlipPeak * POWER_SLIDE_SPIN
    local rearSliding = rear.CombinedSlip > REAR_SLIDE_SLIP and rearLoad > 0
        and (math.abs(rear.SlipAngle) > setup.RearTyre.SlipAnglePeak or rearSpinning)
    if rearSliding then
        state.RearSlideTime += dt
        if rearSpinning then
            state.PowerSlide = true
        elseif state.PowerSlide and rear.SlipRatio < setup.RearTyre.SlipPeak * HIGHSIDE_CHOP_SPIN
            and state.RearSlideTime >= HIGHSIDE_SLIDE_TIME and math.abs(state.Lean) > HIGHSIDE_MIN_LEAN then
            -- Drive shut off mid power slide: the rear stops spinning, bites while sideways and flicks the bike
            state.Crash = "Highside"
        end
    else
        state.PowerSlide = false
        if state.RearSlideTime >= HIGHSIDE_SLIDE_TIME then
            state.RegripTimer = HIGHSIDE_REGRIP_WINDOW
        end
        state.RearSlideTime = 0
    end
    if state.RegripTimer > 0 then
        state.RegripTimer = math.max(state.RegripTimer - dt, 0)
        if rear.CombinedSlip < HIGHSIDE_REGRIP_SLIP and math.abs(state.Lean) > HIGHSIDE_MIN_LEAN then
            state.Crash = "Highside"
        end
    end
    local newSpeed = math.sqrt(vx * vx + vy * vy)
    state.SideSlip = if newSpeed > 1 then math.atan2(vy, math.abs(vx)) else 0
    local needed = NeededLateral(setup, state)
    local falling = state.ScrapingPegs and math.abs(needed - accelerationY) > PEG_FALL_SHORTFALL * math.abs(needed)
    state.PegFallTime = if falling then state.PegFallTime + dt else 0
    local slidOut = state.RearSlideTime >= REAR_LOWSIDE_TIME and math.abs(state.Lean) > HIGHSIDE_MIN_LEAN
    if state.FrontSlideTime >= FRONT_TUCK_TIME or slidOut or state.PegFallTime >= PEG_FALL_TIME
        or (newSpeed > UPRIGHT_SPEED and math.abs(state.SideSlip) > SPIN_OUT_SIDE_SLIP) then
        state.Crash = "Lowside"
    elseif state.Wheelie > LOOP_ANGLE then
        state.Crash = "Looped"
    elseif state.Wheelie < -ENDO_ANGLE then
        state.Crash = "Endo"
    end

    --REPORT--
    local function Usage(wheel: WheelState, tyre: DynamicsTypes.TyreSetup): number
        if wheel.Load <= 0 then return 0 end
        local frictionX, frictionY = Tyre.GetPeakFriction(tyre, wheel.Load, surface)
        local x, y = wheel.ForceX / (frictionX * wheel.Load), wheel.ForceY / (frictionY * wheel.Load)
        return math.sqrt(x * x + y * y)
    end
    state.GripUsage = math.max(Usage(front, setup.FrontTyre), Usage(rear, setup.RearTyre))

    local rearSlipping = rear.Sliding and rear.SlipRatio > 0
    if rearSlipping and limit == "None" then limit = "Traction" end
    if state.Wheelie > 0 and limit == "None" then limit = "Wheelie" end
    powertrain.Speed = math.max(vx, 0)
    powertrain.Distance += newSpeed * dt
    powertrain.Acceleration = accelerationX
    powertrain.Time += dt
    powertrain.ClutchEngagement = engagement
    powertrain.ClutchTorque = clutchTorque
    powertrain.ClutchLocked = locked
    powertrain.DriveLimit = limit
    powertrain.DriveForce = rearX
    powertrain.ResistanceForce = dragFactor * vx
    powertrain.TyreSliding = rearSlipping
    powertrain.WheelSpeed = rear.AngularVelocity * radius
    powertrain.SlipRatio = rear.SlipRatio
    powertrain.FrontLocked = front.Locked
    powertrain.RearLocked = rear.Locked
    powertrain.FrontLoad = frontLoad
    powertrain.RearLoad = rearLoad
    powertrain.LateralAcceleration = accelerationY
    powertrain.GripUsage = state.GripUsage
end

function BikeDynamics.Advance(vehicle: VehicleConfiguration, setup: BikeSetupData, engineConfig: EngineConfiguration, state: BikeState, input: BikeInput, elapsed: number): number
    if not (elapsed >= 0) then return 0 end

    local dt = BikeDynamics.FIXED_DT
    state.TimeAccumulator += elapsed
    local steps = 0
    while state.TimeAccumulator >= dt and steps < BikeDynamics.MAX_STEPS_PER_ADVANCE do
        BikeDynamics.Step(vehicle, setup, engineConfig, state, input, dt)
        state.TimeAccumulator -= dt
        steps += 1
    end
    if steps == BikeDynamics.MAX_STEPS_PER_ADVANCE then
        state.TimeAccumulator = math.min(state.TimeAccumulator, dt)
    end
    return steps
end

return BikeDynamics

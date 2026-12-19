--!strict

-- Builds the chassis dynamics setup of a motorcycle from its VehicleConfiguration. Until suspension,
-- tyre and brake parts carry their own numbers (parts stage of the racing physics plan), fork and
-- shock rates come from target ride frequencies for a sportbike. Pure.

local DynamicsTypes = require("./DynamicsTypes")
local VehicleTypes = require("../Vehicle/VehicleTypes")

type BikeSetup = DynamicsTypes.BikeSetup
type SuspensionSetup = DynamicsTypes.SuspensionSetup

local GRAVITY = 9.80665

local BikeSetup = {}

BikeSetup.Defaults = table.freeze({
    YAW_INERTIA_INDEX = 1.0, -- Iz / (m * a * b) (estimate)
    LEAN_RADIUS_OF_GYRATION = 0.25, -- m about the centre of mass (estimate: bike and rider)
    PITCH_INERTIA_INDEX = 0.6, -- Iy / (m * a * b) (estimate)
    FORK_RIDE_FREQUENCY = 1.9, -- Hz (estimate: sportbike)
    SHOCK_RIDE_FREQUENCY = 2.0, -- Hz (estimate)
    DAMPING_RATIO = 0.4, -- Share of critical damping (estimate)
    FORK_TRAVEL = 0.12, -- m (estimate: sportbike forks)
    SHOCK_TRAVEL = 0.13, -- m at the wheel (estimate)
    ANTI_PITCH = 0.3, -- (estimate: chain pull and fork angle carry part of the transfer)
    MAX_STEER_ANGLE = math.rad(30), -- Front wheel at full lock (estimate)
    MAX_LEAN = math.rad(70), -- Ground clearance of a race-ready sportbike (game: Nikolas wants 70 deg reachable on slicks)
    MAX_LEAN_RATE = math.rad(90), -- rad/s a committed rider flicks the bike at (estimate)
    HANG_OFF = 0.07, -- m the combined centre of mass moves inward when the rider hangs off (estimate: 75 kg of rider moving about 0.25 m)
    FRONT_SLIP_ANGLE_PEAK = math.rad(6), -- (estimate: 120-section front)
    REAR_SLIP_ANGLE_PEAK = math.rad(3.5), -- (estimate: 180-section rear is much stiffer in cornering; keeps the bike yaw-stable at top speed)
    LOAD_SENSITIVITY = 0.08, -- (estimate)
    CAMBER_STIFFNESS = 0.9, -- per rad (estimate: motorcycle tyres make about 0.8 to 1.0 x load per rad of camber)
    CROWN_RADIUS = 0.08, -- m (estimate: 120 front / 180 rear sport tyres)
})

local function SpringFor(frequency: number, mass: number): number
    local omega = 2 * math.pi * frequency
    return omega * omega * mass
end

function BikeSetup.FromVehicle(vehicle: VehicleTypes.VehicleConfiguration): BikeSetup
    local defaults = BikeSetup.Defaults
    local mass = vehicle.Mass
    local wheelbase = vehicle.Wheelbase
    local rearFraction = vehicle.StaticRearFraction
    local frontDistance = wheelbase * rearFraction
    local rearDistance = wheelbase - frontDistance

    local function Suspension(frequency: number, share: number, travel: number): SuspensionSetup
        local cornerMass = mass * share
        local spring = SpringFor(frequency, cornerMass)
        return {
            SpringRate = spring,
            DamperRate = 2 * defaults.DAMPING_RATIO * math.sqrt(spring * cornerMass),
            Travel = travel,
        }
    end

    local function Tyre(slipAnglePeak: number, nominalLoad: number): DynamicsTypes.TyreSetup
        return {
            Friction = vehicle.TireFriction,
            LateralFriction = vehicle.TireLateralFriction or vehicle.TireFriction,
            SlipPeak = vehicle.TireSlipPeak,
            SlipAnglePeak = slipAnglePeak,
            SlidingFactor = vehicle.TireSlidingFactor,
            LoadSensitivity = defaults.LOAD_SENSITIVITY,
            NominalLoad = nominalLoad,
            RollingResistance = vehicle.RollingResistance,
            CamberStiffness = defaults.CAMBER_STIFFNESS,
            CrownRadius = defaults.CROWN_RADIUS,
        }
    end

    local gyration = defaults.LEAN_RADIUS_OF_GYRATION
    return {
        Mass = mass,
        Wheelbase = wheelbase,
        FrontDistance = frontDistance,
        RearDistance = rearDistance,
        CgHeight = vehicle.CgHeight,
        YawInertia = defaults.YAW_INERTIA_INDEX * mass * frontDistance * rearDistance,
        LeanInertia = mass * (gyration * gyration + vehicle.CgHeight * vehicle.CgHeight),
        PitchInertia = defaults.PITCH_INERTIA_INDEX * mass * frontDistance * rearDistance,
        AntiPitch = defaults.ANTI_PITCH,
        Fork = Suspension(defaults.FORK_RIDE_FREQUENCY, 1 - rearFraction, defaults.FORK_TRAVEL),
        Shock = Suspension(defaults.SHOCK_RIDE_FREQUENCY, rearFraction, defaults.SHOCK_TRAVEL),
        WheelRadius = vehicle.WheelRadius,
        WheelInertia = vehicle.WheelInertia / 2,
        MaxSteerAngle = defaults.MAX_STEER_ANGLE,
        MaxLean = defaults.MAX_LEAN,
        MaxLeanRate = defaults.MAX_LEAN_RATE,
        HangOff = defaults.HANG_OFF,
        BrakeTorque = vehicle.Brakes.MaxForce * vehicle.WheelRadius,
        BrakeFrontFraction = vehicle.Brakes.FrontFraction,
        Abs = vehicle.Brakes.Abs,
        TractionControl = true,
        WheelieControl = true,
        SlipperClutch = true,
        LeanAssist = true,
        FrontTyre = Tyre(defaults.FRONT_SLIP_ANGLE_PEAK, mass * GRAVITY * rearDistance / wheelbase),
        RearTyre = Tyre(defaults.REAR_SLIP_ANGLE_PEAK, mass * GRAVITY * frontDistance / wheelbase),
        DragArea = vehicle.DragArea,
        LiftAreaFront = vehicle.LiftAreaFront,
        LiftAreaRear = vehicle.LiftAreaRear,
    }
end

-- Pitch stiffness and damping on the fork and shock (N*m/rad, N*m*s/rad)
function BikeSetup.GetPitchStiffness(setup: BikeSetup): (number, number)
    local a, b = setup.FrontDistance, setup.RearDistance
    return setup.Fork.SpringRate * a * a + setup.Shock.SpringRate * b * b,
        setup.Fork.DamperRate * a * a + setup.Shock.DamperRate * b * b
end

-- Lateral acceleration (in g) a steady turn needs at a lean (rad) with a share of hang-off (0 to 1):
-- moments about the contact patch, which sits out on the tyre's crown
function BikeSetup.GetLateralAccelerationForLean(setup: BikeSetup, lean: number, hangOff: number): number
    local crown = setup.RearTyre.CrownRadius
    local above = setup.CgHeight - crown
    local lean0 = math.abs(lean)
    local sideways = above * math.sin(lean0) + setup.HangOff * hangOff
    local height = crown + above * math.cos(lean0)
    return sideways / height
end

return BikeSetup

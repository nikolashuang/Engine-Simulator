--!strict

--[[
    Test vehicles. Both are fictional; every number is a representative (estimate), not a real
    model's specification. They exist so engines can be driven, not as final vehicle content
    (vehicle construction is Phase 11).
]]

local VehicleTypes = require("../Simulation/Vehicle/VehicleTypes")

type VehicleConfiguration = VehicleTypes.VehicleConfiguration

local VehicleConfig = {}

VehicleConfig.Hatchback = {
    Name = "Test hatchback",
    Kind = "Car",
    Mass = 1250, -- kg with driver
    WheelRadius = 0.31, -- m, 205/55 R16 class tyre
    WheelInertia = 4.0, -- kg*m^2, four wheels and tyres
    DragArea = 0.67, -- m^2, Cd 0.32 x 2.1 m^2
    RadiatorConductance = 2200, -- W/K at 30 m/s (estimate: rejects about 200 kW at 90 K over ambient)
    RollingResistance = 0.012,
    Wheelbase = 2.6,
    CgHeight = 0.55,
    StaticRearFraction = 0.40, -- Front-heavy front-wheel-drive layout
    DrivenAxle = "Front",
    TireFriction = 1.0,
    TireSlipPeak = 0.10, -- (estimate, road tyre)
    TireSlidingFactor = 0.75, -- (estimate)
    LiftAreaFront = 0.06, -- m^2 (estimate: mild lift, typical of a hatchback body)
    LiftAreaRear = 0.04, -- m^2 (estimate)
    Brakes = {
        MaxForce = 16000, -- N (estimate: about 1.3 g, enough to lock the wheels without ABS)
        FrontFraction = 0.70, -- (estimate)
        Abs = true,
    },
    Drivetrain = {
        GearRatios = { 3.40, 2.05, 1.40, 1.07, 0.87, 0.73 },
        FinalDriveRatio = 4.10,
        Efficiency = 0.90,
        ClutchMaxTorque = 300,
        ClutchEngageStartRpm = 1500, -- Above every car preset idle, so it never creeps
        ClutchEngageFullRpm = 3000,
        ClutchReleaseRpm = 1250,
        ShiftTime = 0.30,
        RevMatchDownshifts = true, -- Heel-and-toe
        RevMatchMaxTime = 0.6, -- (estimate)
        ClutchHeatCapacity = 1400, -- J/K (estimate: about 3 kg of flywheel face and pressure plate)
        ClutchCooling = 10, -- W/K (estimate: dry clutch in a bell housing)
        ClutchFadeStartTemperature = 523.15, -- 250 C (estimate, organic facing)
        ClutchFadeFullTemperature = 673.15, -- 400 C (estimate)
        ClutchFadeMinFactor = 0.6, -- (estimate)
    },
} :: VehicleConfiguration

VehicleConfig.Supersport = {
    Name = "Test supersport bike",
    Kind = "Motorcycle",
    Mass = 265, -- kg, bike wet + rider
    WheelRadius = 0.31, -- m, 180/55 ZR17 class rear tyre
    WheelInertia = 1.1, -- kg*m^2, both wheels
    DragArea = 0.30, -- m^2, rider tucked
    RadiatorConductance = 1300, -- W/K at 30 m/s (estimate: curved radiator sized for about 90 kW at 30 m/s)
    RollingResistance = 0.012,
    Wheelbase = 1.38,
    CgHeight = 0.62, -- With rider
    StaticRearFraction = 0.50,
    DrivenAxle = "Rear",
    TireFriction = 1.1,
    TireSlipPeak = 0.12, -- (estimate, sport tyre)
    TireSlidingFactor = 0.75, -- (estimate)
    LiftAreaFront = 0, -- m^2 (estimate: rider tucked, treated as neutral)
    LiftAreaRear = 0,
    Brakes = {
        MaxForce = 3400, -- N (estimate: about 1.3 g)
        FrontFraction = 0.75, -- (estimate: the front does most of the work)
        Abs = true,
    },
    Drivetrain = {
        GearRatios = { 2.60, 1.95, 1.62, 1.40, 1.25, 1.13 },
        FinalDriveRatio = 1.95 * 2.80, -- Primary gear x chain sprockets
        Efficiency = 0.90,
        ClutchMaxTorque = 140,
        ClutchEngageStartRpm = 5000, -- Bikes launch high in the rev range
        ClutchEngageFullRpm = 10000,
        ClutchReleaseRpm = 2500,
        ShiftTime = 0.08, -- Quickshifter
        RevMatchDownshifts = true, -- Quickshifter auto-blip
        RevMatchMaxTime = 0.35, -- (estimate)
        ClutchHeatCapacity = 800, -- J/K (estimate: wet multi-plate pack and its oil)
        ClutchCooling = 30, -- W/K (estimate: oil-bathed plates)
        ClutchFadeStartTemperature = 453.15, -- 180 C (estimate, oil limits a wet clutch)
        ClutchFadeFullTemperature = 573.15, -- 300 C (estimate)
        ClutchFadeMinFactor = 0.6, -- (estimate)
    },
} :: VehicleConfiguration

return VehicleConfig

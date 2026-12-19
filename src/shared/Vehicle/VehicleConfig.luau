--!strict

--[[
    Test vehicle. Fictional; every number is a representative (estimate), not a real model's
    specification. It exists so engines can be driven, not as final vehicle content (vehicles are
    built from parts, VehicleBuild). The test hatchback moved to tests/CarFixtures when the game
    became motorcycles only.
]]

local VehicleTypes = require("../Simulation/Vehicle/VehicleTypes")

type VehicleConfiguration = VehicleTypes.VehicleConfiguration

local VehicleConfig = {}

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

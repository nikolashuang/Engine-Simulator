--!strict

--[[
    Vehicle parts catalogue (Phase 11). Every part is fictional and every number is a
    representative (estimate), not a real product's specification. Ids are permanent: saved
    vehicles reference them, so never rename or reuse one; add a new part instead.
]]

local VehiclePartTypes = require("../Simulation/Vehicle/VehiclePartTypes")

type VehiclePartDefinition = VehiclePartTypes.VehiclePartDefinition

local CAR_CLUTCH = {
    MaxTorque = 300, EngageStartRpm = 1500, EngageFullRpm = 3000, ReleaseRpm = 1250,
    ShiftTime = 0.30, RevMatchDownshifts = true, RevMatchMaxTime = 0.6,
    HeatCapacity = 1400, Cooling = 10, FadeStartTemperature = 523.15, FadeFullTemperature = 673.15, FadeMinFactor = 0.6,
}

local CAR_CLUTCH_SPORT = {
    MaxTorque = 420, EngageStartRpm = 1500, EngageFullRpm = 3200, ReleaseRpm = 1250,
    ShiftTime = 0.25, RevMatchDownshifts = true, RevMatchMaxTime = 0.6,
    HeatCapacity = 1600, Cooling = 12, FadeStartTemperature = 573.15, FadeFullTemperature = 723.15, FadeMinFactor = 0.6,
}

local BIKE_CLUTCH = {
    MaxTorque = 140, EngageStartRpm = 5000, EngageFullRpm = 10000, ReleaseRpm = 2500,
    ShiftTime = 0.08, RevMatchDownshifts = true, RevMatchMaxTime = 0.35,
    HeatCapacity = 800, Cooling = 30, FadeStartTemperature = 453.15, FadeFullTemperature = 573.15, FadeMinFactor = 0.6,
}

local BIKE_CLUTCH_LITER = {
    MaxTorque = 190, EngageStartRpm = 5000, EngageFullRpm = 9500, ReleaseRpm = 2500,
    ShiftTime = 0.07, RevMatchDownshifts = true, RevMatchMaxTime = 0.35,
    HeatCapacity = 900, Cooling = 32, FadeStartTemperature = 453.15, FadeFullTemperature = 573.15, FadeMinFactor = 0.6,
}

local VehiclePartConfig: { VehiclePartDefinition } = {
    --CHASSIS--
    {
        Id = "CHASSIS_HATCH_FWD",
        Name = "Hatchback, front-wheel drive",
        Category = "Chassis",
        Kind = "Car",
        Mass = 900, -- kg (estimate)
        MassRearFraction = 0.45,
        Wheelbase = 2.6,
        CgHeight = 0.55,
        DrivenAxle = "Front",
        EngineMounts = { "I4_86" },
        MaxEngineMass = 200,
        AncillaryMass = 45, -- kg (estimate)
        EngineRearFraction = -0.04, -- Transverse engine slightly ahead of the front axle
        DriverMass = 75,
        DriverRearFraction = 0.45,
        DragArea = 0.67, -- m^2, Cd 0.32 x 2.1 m^2
        LiftAreaFront = 0.06,
        LiftAreaRear = 0.04,
        WheelRadius = 0.31,
        WheelInertia = 2.4,
        RadiatorConductance = 2200,
        Brakes = { MaxForce = 16000, FrontFraction = 0.70, Abs = true },
        DrivetrainEfficiency = 0.90,
        Clutch = CAR_CLUTCH,
    },
    {
        Id = "CHASSIS_COUPE_RWD",
        Name = "Coupe, rear-wheel drive",
        Category = "Chassis",
        Kind = "Car",
        Mass = 880, -- kg (estimate)
        MassRearFraction = 0.55,
        Wheelbase = 2.5,
        CgHeight = 0.50,
        DrivenAxle = "Rear",
        EngineMounts = { "I4_86" },
        MaxEngineMass = 220,
        AncillaryMass = 45,
        EngineRearFraction = 0.08, -- Longitudinal engine just behind the front axle
        DriverMass = 75,
        DriverRearFraction = 0.55,
        DragArea = 0.62, -- m^2, Cd 0.31 x 2.0 m^2
        LiftAreaFront = 0.05,
        LiftAreaRear = 0.06,
        WheelRadius = 0.32,
        WheelInertia = 2.6,
        RadiatorConductance = 2400,
        Brakes = { MaxForce = 17000, FrontFraction = 0.65, Abs = true },
        DrivetrainEfficiency = 0.88, -- Longer driveline with a separate differential (estimate)
        Clutch = CAR_CLUTCH_SPORT,
    },
    {
        Id = "CHASSIS_SUPERSPORT",
        Name = "Supersport frame",
        Category = "Chassis",
        Kind = "Motorcycle",
        Mass = 110, -- kg (estimate: frame, swingarm, forks, bodywork, fuel)
        MassRearFraction = 0.48,
        Wheelbase = 1.38,
        CgHeight = 0.62,
        DrivenAxle = "Rear",
        EngineMounts = { "I4_66" },
        MaxEngineMass = 70,
        AncillaryMass = 12,
        EngineRearFraction = 0.40,
        DriverMass = 75,
        DriverRearFraction = 0.62,
        DragArea = 0.30, -- m^2, rider tucked
        LiftAreaFront = 0,
        LiftAreaRear = 0,
        WheelRadius = 0.31,
        WheelInertia = 0.7,
        RadiatorConductance = 1300,
        Brakes = { MaxForce = 3400, FrontFraction = 0.75, Abs = true },
        DrivetrainEfficiency = 0.90,
        Clutch = BIKE_CLUTCH,
    },
    {
        Id = "CHASSIS_SUPERBIKE",
        Name = "Hyper Sport frame",
        Category = "Chassis",
        Kind = "Motorcycle",
        Mass = 112, -- kg (estimate: frame, swingarm, forks, bodywork, fuel)
        MassRearFraction = 0.47,
        Wheelbase = 1.42,
        CgHeight = 0.64,
        DrivenAxle = "Rear",
        EngineMounts = { "I4_77", "V4_81" },
        MaxEngineMass = 80,
        AncillaryMass = 14,
        EngineRearFraction = 0.42,
        DriverMass = 75,
        DriverRearFraction = 0.62,
        DragArea = 0.31, -- m^2, rider tucked
        LiftAreaFront = 0,
        LiftAreaRear = 0,
        WheelRadius = 0.31,
        WheelInertia = 0.7,
        RadiatorConductance = 1700, -- W/K at 30 m/s (estimate: larger radiator for the extra heat)
        Brakes = { MaxForce = 3500, FrontFraction = 0.75, Abs = true },
        DrivetrainEfficiency = 0.90,
        Clutch = BIKE_CLUTCH_LITER,
    },

    --TYRES--
    { Id = "TYRE_CAR_ECO", Name = "Low-rolling-resistance tyres", Category = "Tyres", Kind = "Car", Friction = 0.9, SlipPeak = 0.09, SlidingFactor = 0.75, RollingResistance = 0.009, Mass = 36, Inertia = 1.4 },
    { Id = "TYRE_CAR_STREET", Name = "Street tyres", Category = "Tyres", Kind = "Car", Friction = 1.0, SlipPeak = 0.10, SlidingFactor = 0.75, RollingResistance = 0.012, Mass = 40, Inertia = 1.6 },
    { Id = "TYRE_CAR_SPORT", Name = "Sport tyres", Category = "Tyres", Kind = "Car", Friction = 1.1, SlipPeak = 0.11, SlidingFactor = 0.75, RollingResistance = 0.013, Mass = 44, Inertia = 1.8 },
    { Id = "TYRE_CAR_DRAG", Name = "Drag radials", Category = "Tyres", Kind = "Car", Friction = 1.35, SlipPeak = 0.14, SlidingFactor = 0.80, RollingResistance = 0.016, Mass = 48, Inertia = 2.0 },
    { Id = "TYRE_BIKE_STREET", Name = "Sport-touring tyres", Category = "Tyres", Kind = "Motorcycle", Friction = 1.05, SlipPeak = 0.11, SlidingFactor = 0.75, RollingResistance = 0.012, Mass = 11, Inertia = 0.35 },
    { Id = "TYRE_BIKE_SPORT", Name = "Hypersport tyres", Category = "Tyres", Kind = "Motorcycle", Friction = 1.15, SlipPeak = 0.12, SlidingFactor = 0.75, RollingResistance = 0.013, Mass = 11, Inertia = 0.36 },
    { Id = "TYRE_BIKE_SLICK", Name = "Race slicks", Category = "Tyres", Kind = "Motorcycle", Friction = 1.3, SlipPeak = 0.13, SlidingFactor = 0.78, RollingResistance = 0.015, Mass = 10, Inertia = 0.33 },

    --SUSPENSION--
    { Id = "SUSP_CAR_STOCK", Name = "Standard suspension", Category = "Suspension", Kind = "Car", CgHeightChange = 0, Mass = 60 },
    { Id = "SUSP_CAR_LOWERED", Name = "Lowered coilovers (-30 mm)", Category = "Suspension", Kind = "Car", CgHeightChange = -0.03, Mass = 58 },
    { Id = "SUSP_CAR_DRAG", Name = "Drag suspension (+20 mm, soft rear)", Category = "Suspension", Kind = "Car", CgHeightChange = 0.02, Mass = 55 },
    { Id = "SUSP_BIKE_STOCK", Name = "Standard forks and shock", Category = "Suspension", Kind = "Motorcycle", CgHeightChange = 0, Mass = 14 },
    { Id = "SUSP_BIKE_LOWERED", Name = "Lowering link (-25 mm)", Category = "Suspension", Kind = "Motorcycle", CgHeightChange = -0.025, Mass = 14 },

    --AERO--
    { Id = "AERO_CAR_NONE", Name = "No aero parts", Category = "Aero", Kind = "Car", DragAreaChange = 0, LiftFrontChange = 0, LiftRearChange = 0, Mass = 0 },
    { Id = "AERO_CAR_LIP", Name = "Front lip and roof spoiler", Category = "Aero", Kind = "Car", DragAreaChange = -0.01, LiftFrontChange = -0.06, LiftRearChange = -0.05, Mass = 4 },
    { Id = "AERO_CAR_WING", Name = "Rear wing", Category = "Aero", Kind = "Car", DragAreaChange = 0.06, LiftFrontChange = 0.01, LiftRearChange = -0.30, Mass = 9 },
    { Id = "AERO_BIKE_NONE", Name = "No aero parts", Category = "Aero", Kind = "Motorcycle", DragAreaChange = 0, LiftFrontChange = 0, LiftRearChange = 0, Mass = 0 },
    { Id = "AERO_BIKE_WINGLETS", Name = "Fairing winglets", Category = "Aero", Kind = "Motorcycle", DragAreaChange = 0.015, LiftFrontChange = -0.05, LiftRearChange = 0, Mass = 1 },
}

return VehiclePartConfig

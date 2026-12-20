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
        Id = "CHASSIS_SUPERSPORT",
        Name = "Supersport frame",
        Category = "Chassis",
        Kind = "Motorcycle",
        Mass = 110, -- kg (estimate: frame, swingarm, forks, bodywork, fuel)
        MassRearFraction = 0.48,
        Wheelbase = 1.38,
        CgHeight = 0.62,
        DrivenAxle = "Rear",
        EngineMounts = { "I4_66", "P2_80", "I3_78CP", "I3_78", "P2_68", "I4_57", "P2_70", "P2_83", "I4_67SS", "I4_70", "I3_74", "V2_100" },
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
        EngineMounts = { "I4_77", "V4_81", "I4_79", "I4_80", "I4_76SC" },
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
    { Id = "TYRE_BIKE_STREET", Name = "Sport-touring tyres", Category = "Tyres", Kind = "Motorcycle", Friction = 1.05, SlipPeak = 0.11, SlidingFactor = 0.75, RollingResistance = 0.012, Mass = 11, Inertia = 0.35 },
    { Id = "TYRE_BIKE_SPORT", Name = "Hypersport tyres", Category = "Tyres", Kind = "Motorcycle", Friction = 1.15, SlipPeak = 0.12, SlidingFactor = 0.75, RollingResistance = 0.013, Mass = 11, Inertia = 0.36 },
    { Id = "TYRE_BIKE_SLICK", Name = "Race slicks", Category = "Tyres", Kind = "Motorcycle", Friction = 1.3, SlipPeak = 0.13, SlidingFactor = 0.78, LateralFriction = 2.3, -- game allowance (Nikolas, 2026-12-19): enough cornering grip for 70 deg of lean
      RollingResistance = 0.015, Mass = 10, Inertia = 0.33 },

    --SUSPENSION--
    { Id = "SUSP_BIKE_STOCK", Name = "Standard forks and shock", Category = "Suspension", Kind = "Motorcycle", CgHeightChange = 0, Mass = 14 },
    { Id = "SUSP_BIKE_LOWERED", Name = "Lowering link (-25 mm)", Category = "Suspension", Kind = "Motorcycle", CgHeightChange = -0.025, Mass = 14 },

    --AERO--
    { Id = "AERO_BIKE_NONE", Name = "No aero parts", Category = "Aero", Kind = "Motorcycle", DragAreaChange = 0, LiftFrontChange = 0, LiftRearChange = 0, Mass = 0 },
    { Id = "AERO_BIKE_WINGLETS", Name = "Fairing winglets", Category = "Aero", Kind = "Motorcycle", DragAreaChange = 0.015, LiftFrontChange = -0.05, LiftRearChange = 0, Mass = 1 },
}

return VehiclePartConfig

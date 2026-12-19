--!strict

-- Vehicle construction types (Phase 11). A vehicle is built from parts like an engine is.

local VehicleTypes = require("./VehicleTypes")
local EngineTypes = require("../Engine/EngineTypes")

export type VehiclePartCategory = "Chassis" | "Tyres" | "Suspension" | "Aero"

export type ChassisDefinition = {
    Id: string,
    Name: string,
    Category: "Chassis",
    Kind: VehicleTypes.VehicleKind,
    Mass: number, -- kg, rolling chassis without engine, tyres, suspension or rider
    MassRearFraction: number, -- Where the chassis mass sits: share carried by the rear axle
    Wheelbase: number, -- m
    CgHeight: number, -- m, whole vehicle on standard suspension
    DrivenAxle: VehicleTypes.DrivenAxle,
    EngineMounts: { string }, -- Cylinder head interfaces the mounts accept
    MaxEngineMass: number, -- kg, engine with ancillaries
    AncillaryMass: number, -- kg added to the engine's parts: manifolds, oil, coolant, alternator...
    EngineRearFraction: number, -- Where the engine sits (negative = ahead of the front axle)
    DriverMass: number, -- kg, driver or rider
    DriverRearFraction: number,
    DragArea: number, -- m^2, Cd x A without aero parts
    LiftAreaFront: number, -- m^2
    LiftAreaRear: number, -- m^2
    WheelRadius: number, -- m
    WheelInertia: number, -- kg*m^2, rims, hubs, brakes (tyres add their own)
    RadiatorConductance: number, -- W/K at 30 m/s
    Brakes: VehicleTypes.BrakeConfiguration,
    DrivetrainEfficiency: number,
    -- Clutch and shift behaviour; gear ratios come from the chosen gearset and final drive
    Clutch: {
        MaxTorque: number,
        EngageStartRpm: number,
        EngageFullRpm: number,
        ReleaseRpm: number,
        ShiftTime: number,
        RevMatchDownshifts: boolean,
        RevMatchMaxTime: number,
        HeatCapacity: number,
        Cooling: number,
        FadeStartTemperature: number,
        FadeFullTemperature: number,
        FadeMinFactor: number,
    },
}

export type TyreDefinition = {
    Id: string,
    Name: string,
    Category: "Tyres",
    Kind: VehicleTypes.VehicleKind,
    Friction: number, -- Peak friction coefficient
    SlipPeak: number,
    SlidingFactor: number,
    LateralFriction: number?, -- Peak cornering friction when it differs from Friction (game allowance on race slicks)
    RollingResistance: number,
    Mass: number, -- kg, full set
    Inertia: number, -- kg*m^2, full set
}

export type SuspensionDefinition = {
    Id: string,
    Name: string,
    Category: "Suspension",
    Kind: VehicleTypes.VehicleKind,
    CgHeightChange: number, -- m
    Mass: number, -- kg, difference from no suspension parts at all (springs, dampers, arms)
}

export type AeroDefinition = {
    Id: string,
    Name: string,
    Category: "Aero",
    Kind: VehicleTypes.VehicleKind,
    DragAreaChange: number, -- m^2
    LiftFrontChange: number, -- m^2 (negative = more downforce)
    LiftRearChange: number,
    Mass: number, -- kg
}

export type VehiclePartDefinition = ChassisDefinition | TyreDefinition | SuspensionDefinition | AeroDefinition

export type VehicleParts = {
    Chassis: string,
    Tyres: string,
    Suspension: string,
    Aero: string,
}

-- What a vehicle is made of; the engine is a separate EngineAssembly
export type VehicleAssembly = {
    Name: string,
    Parts: VehicleParts,
    GearsetId: string,
    FinalDriveId: string,
}

export type VehicleIssue = {
    Code: string,
    Outcome: EngineTypes.AssemblyOutcome,
    Message: string,
}

export type VehicleDerived = {
    EngineMass: number, -- kg with ancillaries
    TotalMass: number, -- kg with driver or rider
    RearFraction: number, -- Static share of weight on the rear axle
    CgHeight: number, -- m
    DragArea: number, -- m^2
}

export type VehicleBuildResult = {
    Outcome: EngineTypes.AssemblyOutcome,
    Issues: { VehicleIssue },
    Derived: VehicleDerived?,
    Vehicle: VehicleTypes.VehicleConfiguration?, -- nil when Outcome is CannotAssemble
}

return {}

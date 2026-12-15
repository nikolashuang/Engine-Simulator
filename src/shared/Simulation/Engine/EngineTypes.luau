--!strict

-- Shared engine type definitions. No logic lives here.
-- Every quantity is SI: m, m^3, kg, s, K, Pa, J, W, N*m, rad/s. RPM is the one exception
-- because it is the natural input axis for curves and limits; convert with Units before physics.

local Interpolation = require("../../Utilities/Interpolation")

export type Curve = Interpolation.Curve

export type EngineLayout = "Inline" -- Grows with "V", "Flat", ... in later phases

export type FuelDefinition = {
    Name: string,
    StoichiometricAfr: number, -- kg air per kg fuel
    LowerHeatingValue: number, -- J/kg
    Density: number, -- kg/m^3 liquid, for volume-based economy figures
}

export type CombustionModel = {
    Gamma: number, -- Effective ratio of specific heats used in the Otto efficiency
    CycleEfficiencyFactor: number, -- Real-cycle fraction of ideal Otto efficiency (calibration)
    LambdaWorkFactor: Curve, -- X = lambda, Y = indicated work relative to the best mixture
}

export type FrictionModel = {
    -- FMEP = Constant + Linear * Up + Quadratic * Up^2, Up = mean piston speed (m/s), result in Pa
    Constant: number,
    Linear: number,
    Quadratic: number,
}

export type EngineLimits = {
    IdleRpm: number,
    RevLimitRpm: number, -- ECU fuel cut
    RecommendedMaxRpm: number, -- Continuous operation limit
    MechanicalMaxRpm: number, -- Beyond this the bottom end is at risk
    MaxMeanPistonSpeed: number, -- m/s
}

export type InertiaModel = {
    Crankshaft: number, -- kg*m^2
    Flywheel: number, -- kg*m^2
    Accessories: number, -- kg*m^2, damper, pulleys, cam drive reflected to the crank
    ReciprocatingMass: number, -- kg per cylinder: piston, pin, rings and ~1/3 of the rod
}

export type IntakeModel = {
    ThrottleDiameter: number, -- m, throttle bore
    ThrottleClosedAngle: number, -- rad, plate angle from perpendicular when fully closed
    ThrottleDischargeCoefficient: number,
    ThrottleLeakArea: number, -- m^2, flow past a fully closed plate
    IdleBypassMaxArea: number, -- m^2, idle air valve fully open
    ManifoldVolume: number, -- m^3, plenum + runners
}

export type StarterModel = {
    StallTorque: number, -- N*m at the crank, at 0 RPM
    NoLoadRpm: number, -- crank RPM where starter torque falls to 0
}

-- Idle and rev limiter control. Moves into ECU settings in Phase 5.
export type ControlModel = {
    -- Idle target is Limits.IdleRpm
    IdleProportionalGain: number, -- bypass fraction per RPM of error
    IdleIntegralGain: number, -- bypass fraction per RPM*s of error
    IdleBaseBypass: number, -- bypass fraction with zero error
    RevLimitHysteresisRpm: number, -- fuel returns this far below the rev limit
    MinFiringRpm: number, -- below this, combustion cannot sustain itself
}

-- What an engine is. Treated as immutable once built.
export type EngineConfiguration = {
    Name: string,
    Layout: EngineLayout,
    CylinderCount: number,
    StrokesPerCycle: number, -- Only 4 is supported for now

    Bore: number, -- m
    Stroke: number, -- m
    ConRodLength: number, -- m, centre to centre
    CompressionRatio: number,

    VolumetricEfficiency: Curve, -- X = RPM, Y = wide open throttle VE referenced to manifold density
    ExhaustBackpressure: Curve?, -- X = RPM, Y = Pa above ambient at wide open throttle; nil = free exhaust
    Fuel: FuelDefinition,
    Combustion: CombustionModel,
    Friction: FrictionModel,
    Limits: EngineLimits,

    Inertia: InertiaModel,
    Intake: IntakeModel,
    Starter: StarterModel,
    Control: ControlModel,
}

-- What is being asked of the engine at one steady-state point.
export type OperatingPoint = {
    Rpm: number,
    ManifoldPressure: number, -- Pa absolute, equal to AmbientPressure at wide open throttle
    AmbientPressure: number, -- Pa absolute; exhaust pressure is this plus ExhaustBackpressure
    IntakeTemperature: number, -- K
    Lambda: number, -- Commanded air-fuel ratio / stoichiometric air-fuel ratio
    CombustionEnabled: boolean?, -- False forces fuel cut (ignition off, limiter); nil = enabled
}

-- What the engine produced at that point.
export type PerformanceResult = {
    Rpm: number,
    AngularVelocity: number, -- rad/s
    MeanPistonSpeed: number, -- m/s

    VolumetricEfficiency: number,
    AirDensity: number, -- kg/m^3 in the manifold
    AirMassFlow: number, -- kg/s
    FuelMassFlow: number, -- kg/s
    FuelCut: boolean,

    IndicatedEfficiency: number,
    IndicatedMep: number, -- Pa
    FrictionMep: number, -- Pa
    PumpingMep: number, -- Pa
    ExhaustPressure: number, -- Pa absolute
    BrakeMep: number, -- Pa

    Torque: number, -- N*m, brake
    Power: number, -- W, brake
    BrakeThermalEfficiency: number,
}

-- What external systems request from the engine each step.
export type EngineInput = {
    Throttle: number, -- 0 (closed) to 1 (wide open), pedal position
    IgnitionOn: boolean,
    StarterEngaged: boolean,
    LoadTorque: number, -- N*m opposing rotation; negative means the drivetrain is driving the engine
}

-- What the engine is currently doing. Owned and mutated only by EngineSimulator.
export type EngineState = {
    Time: number, -- s of simulated time
    AngularVelocity: number, -- rad/s, never negative
    CrankAngle: number, -- rad, 0 to 4*pi over one four-stroke cycle
    ManifoldPressure: number, -- Pa absolute

    IsRunning: boolean, -- Combustion happened this step
    RevLimiterActive: boolean,
    IdleBypassFraction: number, -- 0 to 1
    IdleIntegral: number,
    TimeAccumulator: number, -- s carried between Advance calls

    -- Last step outputs
    Rpm: number,
    CombustionTorque: number, -- N*m, from indicated work
    LossTorque: number, -- N*m, friction + pumping, applied against rotation
    StarterTorque: number, -- N*m
    BrakeTorque: number, -- N*m, CombustionTorque - LossTorque: what the crank can deliver
    NetTorque: number, -- N*m, everything including the external load
    AirMassFlow: number, -- kg/s into the cylinders
    FuelMassFlow: number, -- kg/s
    FuelUsed: number, -- kg, cumulative
}

export type ValidationSeverity = "Error" | "Warning" | "Info"

export type ValidationIssue = {
    Code: string,
    Severity: ValidationSeverity,
    Field: string,
    Message: string,
    Suggestion: string?,
}

export type ValidationResult = {
    IsValid: boolean, -- False only when at least one Error exists
    Issues: { ValidationIssue },
}

export type DynoSettings = {
    StartRpm: number,
    EndRpm: number,
    StepRpm: number,
    AmbientPressure: number,
    IntakeTemperature: number,
    Lambda: number,
}

export type DynoWarning = {
    Code: string,
    Rpm: number,
    Message: string,
}

export type DynoResult = {
    EngineName: string,
    Settings: DynoSettings,
    Rows: { PerformanceResult },
    PeakTorque: number,
    PeakTorqueRpm: number,
    PeakPower: number,
    PeakPowerRpm: number,
    Warnings: { DynoWarning },
}

--ASSEMBLY--

-- Component ids, one per slot. Ids come from ComponentConfig.
export type AssemblyParts = {
    Block: string,
    Crankshaft: string,
    Pistons: string,
    ConnectingRods: string,
    CylinderHead: string,
    Camshaft: string,
    Intake: string,
    Exhaust: string,
    Flywheel: string,
}

-- Choices the builder makes that are not parts. Move into ECU settings in Phase 5.
export type AssemblySettings = {
    IdleRpm: number,
    RevLimitRpm: number,
}

-- What a player builds: parts plus settings. Becomes an EngineConfiguration through EngineAssembly.Build.
export type EngineAssembly = {
    Name: string,
    Parts: AssemblyParts,
    Settings: AssemblySettings,
}

-- Worst first: CannotAssemble > Unreliable > PoorPerformance > Compatible
export type AssemblyOutcome = "Compatible" | "PoorPerformance" | "Unreliable" | "CannotAssemble"

export type AssemblyIssue = {
    Code: string,
    Outcome: AssemblyOutcome, -- Info issues use "Compatible": worth knowing, no penalty
    Field: string, -- Part slot ("Parts.Pistons") or config field
    Message: string,
    Suggestion: string?,
}

-- Numbers worked out from the parts, shown to the builder and used in tests
export type AssemblyDerived = {
    Bore: number, -- m
    Stroke: number, -- m
    Displacement: number, -- m^3
    DeckClearance: number, -- m, piston crown below the deck at TDC (negative = above)
    PistonToHeadClearance: number, -- m, deck clearance + compressed gasket
    ClearanceVolume: number, -- m^3 per cylinder
    CompressionRatio: number,
    RodToStrokeRatio: number,
    RodLoadLimitRpm: number,
    MechanicalMaxRpm: number,
    MechanicalLimitedBy: string, -- Part name that sets MechanicalMaxRpm
    CamPeakRpm: number,
    InletMachIndexAtRevLimit: number,
}

export type AssemblyResult = {
    Outcome: AssemblyOutcome,
    Issues: { AssemblyIssue },
    Derived: AssemblyDerived?, -- nil when a part is missing or the geometry cannot be worked out
    Config: EngineConfiguration?, -- nil when Outcome is CannotAssemble
}

return {}

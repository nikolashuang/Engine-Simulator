--!strict

-- Shared engine type definitions. No logic lives here.
-- Every quantity is SI: m, m^3, kg, s, K, Pa, J, W, N*m, rad/s. RPM is the one exception
-- because it is the natural input axis for curves and limits; convert with Units before physics.

local Interpolation = require("../../Utilities/Interpolation")

export type Curve = Interpolation.Curve

export type EngineLayout = "Inline" -- Grows with "V", "Flat", ... in later phases

export type FuelDefinition = {
    Id: string, -- Permanent id, e.g. "PREMIUM_91"
    Name: string,
    Octane: number, -- Anti-knock index (R+M)/2, as on US pumps
    StoichiometricAfr: number, -- kg air per kg fuel
    LowerHeatingValue: number, -- J/kg
    Density: number, -- kg/m^3 liquid, for volume-based economy figures
}

export type CombustionModel = {
    Gamma: number, -- Effective ratio of specific heats used in the Otto efficiency
    CycleEfficiencyFactor: number, -- Real-cycle fraction of ideal Otto efficiency (calibration)
    LambdaWorkFactor: Curve, -- X = lambda, Y = indicated work relative to the best mixture
    Spark: SparkModel,
    Knock: KnockModel,
}

-- Minimum advance for best torque (MBT) and the cost of running away from it, all (estimate)
export type SparkModel = {
    MbtBase: number, -- deg BTDC at 0 rpm, full load
    MbtPerKrpm: number, -- deg added per 1000 rpm (burn takes more crank angle at speed)
    MbtLowLoad: number, -- deg added at zero load (thin charge burns slowly)
    MbtMax: number, -- deg
    LossPerDegreeSquared: number, -- Torque fraction lost per deg^2 away from MBT
}

-- Knock-limited spark advance (deg BTDC), linear in its drivers around a reference point:
-- 3000 rpm, full load, CR 10, 91 AKI, lambda 1, 25 C intake, 86 mm bore. All (estimate).
export type KnockModel = {
    ReferenceAdvance: number,
    PerOctane: number, -- deg per AKI point above 91
    PerCompressionRatio: number, -- deg removed per CR point above 10
    PerKrpm: number, -- deg per 1000 rpm above 3000 (less time for the end gas to autoignite)
    PerLowLoad: number, -- deg per unit of load below 1; boost (load above 1) removes advance at the same rate
    PerRichLambda: number, -- deg per unit of lambda below 1 (fuel cooling)
    PerTenKelvin: number, -- deg removed per 10 K intake temperature above 25 C
    PerMillimetreBore: number, -- deg per mm of bore below 86 mm (shorter flame travel)
}

-- 2D lookup table. Values[loadIndex][rpmIndex]; axes strictly increasing; bilinear, clamped.
export type Map2D = {
    RpmAxis: { number },
    LoadAxis: { number }, -- Manifold pressure / ambient pressure (above 1 = boost)
    Values: { { number } },
}

-- The engine computer: what it commands at each speed and load. Built from an EcuTune.
export type EcuConfiguration = {
    LambdaMap: Map2D, -- Target lambda
    SparkMap: Map2D, -- Ignition advance, deg BTDC
    KnockControl: boolean, -- Knock sensor retards spark to the knock limit
    OverrunFuelCut: boolean, -- No fuel on a closed throttle above OverrunCutRpm
    OverrunCutRpm: number,
}

-- The player's tuning choices, turned into maps by EngineEcu.Generate
export type EcuTune = {
    FuelGrade: string, -- FuelConfig id
    SparkOffset: number, -- deg added to the safe base spark map (positive = more advance)
    WotLambda: number, -- Lambda target at full load
    KnockControl: boolean,
    OverrunFuelCut: boolean,
}

-- Lumped cooling system: engine metal + coolant, and oil. Capacities and conductances are per litre
-- of displacement so one model fits a 600 cc bike and a 2.0 L car. All (estimate) unless noted.
export type ThermalModel = {
    HeatCapacityPerLitre: number, -- J/K, block, head and coolant
    OilHeatCapacityPerLitre: number, -- J/K
    OilToCoolantPerLitre: number, -- W/K, oil to block and coolant
    CoolantHeatFraction: number, -- Share of fuel power that goes into the coolant directly
    FrictionToOilFraction: number, -- Share of friction heat into the oil (the rest: ring friction into the bores and coolant)
    RadiatorPerLitre: number, -- W/K at the reference air speed with the thermostat open
    RadiatorReferenceAirSpeed: number, -- m/s
    RadiatorAirSpeedExponent: number, -- Conductance ~ air speed ^ exponent
    FanAirSpeed: number, -- m/s equivalent air speed through the radiator with the fan on
    NaturalAirSpeed: number, -- m/s through the radiator standing still, fan off
    BlockConvectionPerLitre: number, -- W/K straight from the engine to the air
    ThermostatOpenTemperature: number, -- K, starts to open
    ThermostatFullTemperature: number, -- K, fully open
    ThermostatLeak: number, -- Share of radiator flow with the thermostat closed
    FanOnTemperature: number, -- K
    FanOffTemperature: number, -- K
    ChargeHeating: number, -- Intake temperature rise as a share of (coolant - ambient)
    ColdFrictionIncrease: number, -- Extra friction share with oil at ambient (thick oil)
    WarmOilTemperature: number, -- K, friction is nominal at and above this
    OperatingTemperature: number, -- K, where a warmed-up engine starts
}

-- How fast parts lose condition (1 = new, 0 = failed) when abused. All (estimate).
export type WearModel = {
    KnockRate: number, -- Pistons: per s per deg^1.5 of knock intensity
    OverRevRate: number, -- Camshaft (valve float) and rods: per s per (rpm / mechanical max - 1)^2
    HighRpmRate: number, -- Rods and crank: per s per (rpm / recommended max - 1)^2
    PistonSpeedRate: number, -- Pistons and rods: per s per (piston speed / max - 1)^2
    OverheatTemperature: number, -- K, coolant above this damages the head gasket
    OverheatRate: number, -- CylinderHead: per s per K above OverheatTemperature
    OilLimitTemperature: number, -- K, oil above this damages the bearings
    OilRate: number, -- Crankshaft: per s per K above OilLimitTemperature
}

export type WearPart = "Pistons" | "ConnectingRods" | "Crankshaft" | "CylinderHead" | "Camshaft"

-- Condition of the wearing parts, 1 = new, 0 = failed
export type EngineCondition = {
    Pistons: number,
    ConnectingRods: number,
    Crankshaft: number,
    CylinderHead: number,
    Camshaft: number,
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
    Ecu: EcuConfiguration,
    Thermal: ThermalModel,
    Wear: WearModel,
}

-- What is being asked of the engine at one steady-state point.
export type OperatingPoint = {
    Rpm: number,
    ManifoldPressure: number, -- Pa absolute, equal to AmbientPressure at wide open throttle
    AmbientPressure: number, -- Pa absolute; exhaust pressure is this plus ExhaustBackpressure
    IntakeTemperature: number, -- K
    Lambda: number, -- Commanded air-fuel ratio / stoichiometric air-fuel ratio
    CombustionEnabled: boolean?, -- False forces fuel cut (ignition off, limiter); nil = enabled
    SparkAdvance: number?, -- deg BTDC commanded; nil = MBT with knock ignored (ideal reference)
    KnockControl: boolean?, -- Retard to the knock limit when SparkAdvance asks for more
    IndicatedWorkFactor: number?, -- Worn parts (ring seal, valves); nil = 1
    FrictionFactor: number?, -- Cold oil, worn bearings; nil = 1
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

    Lambda: number,
    MbtAdvance: number, -- deg BTDC
    KnockLimitAdvance: number, -- deg BTDC
    SparkAdvance: number, -- deg BTDC actually fired
    KnockRetard: number, -- deg the knock control took away
    KnockIntensity: number, -- deg fired beyond the knock limit (0 = no knock)
}

-- What external systems request from the engine each step.
export type EngineInput = {
    Throttle: number, -- 0 (closed) to 1 (wide open), pedal position
    IgnitionOn: boolean,
    StarterEngaged: boolean,
    LoadTorque: number, -- N*m opposing rotation; negative means the drivetrain is driving the engine
    CoolingAirSpeed: number?, -- m/s of air through the radiator from vehicle motion; nil = standing still
    RadiatorConductance: number?, -- W/K at the reference air speed for the vehicle's radiator; nil = engine default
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
    Lambda: number,
    SparkAdvance: number, -- deg BTDC
    KnockRetard: number, -- deg
    KnockIntensity: number, -- deg past the knock limit
    OverrunCutActive: boolean,

    CoolantTemperature: number, -- K
    OilTemperature: number, -- K
    IntakeTemperature: number, -- K, after heating in the intake
    ThermostatOpening: number, -- 0 closed to 1 fully open
    FanOn: boolean,
    HeatToCoolant: number, -- W, last step
    HeatRejected: number, -- W, radiator + block, last step
    Condition: EngineCondition,
    Failure: WearPart?, -- The part that broke; the engine will not run until reset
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
    Lambda: number?, -- Overrides the ECU's lambda map when set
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
    Tune: EcuTune?, -- nil = the stock tune (EngineEcu.DEFAULT_TUNE)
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

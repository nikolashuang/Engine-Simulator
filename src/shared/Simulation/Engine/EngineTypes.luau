--!strict

-- Shared engine type definitions. No logic lives here.
-- Every quantity is SI: m, m^3, kg, s, K, Pa, J, W, N*m, rad/s. RPM is the one exception
-- because it is the natural input axis for curves and limits; convert with Units before physics.

local Interpolation = require("../../Utilities/Interpolation")

export type Curve = Interpolation.Curve

export type EngineLayout = "Inline" | "V" -- Grows with "Flat", ... later

-- Flatplane: every crank pin in one plane (0/180 deg). Crossplane: pins out of one plane (90 deg on a four or 270 twin, 120 deg on a triple).
export type CrankArrangement = "Flatplane" | "Crossplane"

-- One cylinder's place in the engine, from the block (axis, offset) and the crank (pin)
export type CylinderPlacement = {
    AxisAngle: number, -- deg, cylinder axis from vertical seen from the front; banks at +/- BankAngle / 2
    PinAngle: number, -- deg, crank throw angle of this cylinder's pin
    Offset: number, -- m along the crank axis from cylinder 1
}

export type CrankLayout = {
    Arrangement: CrankArrangement,
    FiringOrder: { number }, -- Cylinder numbers in firing order, starting with cylinder 1
}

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
    PerLowLoad: number, -- deg per unit of load below 1
    PerBoost: number, -- deg removed per unit of load above 1 (boost)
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
    BoostTarget: number, -- Pa gauge at full pedal; scales with pedal (no effect without a turbo)
}

-- The player's tuning choices, turned into maps by EngineEcu.Generate
export type EcuTune = {
    FuelGrade: string, -- FuelConfig id
    SparkOffset: number, -- deg added to the safe base spark map (positive = more advance)
    WotLambda: number, -- Lambda target at full load
    KnockControl: boolean,
    OverrunFuelCut: boolean,
    BoostTarget: number?, -- Pa gauge; nil = EngineEcu.DEFAULT_TUNE
}

-- Turbocharger, reduced order. Compressor work per kg = WorkFactor * U^2 (U = tip speed); the
-- turbine is a nozzle of TurbineArea with the wastegate in parallel. Values come from the part
-- (estimate) except the wastegate controller gains (calibration).
export type TurboModel = {
    Name: string,
    CompressorRadius: number, -- m, wheel tip radius
    WorkFactor: number, -- Slip/work factor sigma (estimate, about 0.7)
    PeakEfficiency: number, -- Compressor isentropic efficiency at PeakFlow
    PeakFlow: number, -- kg/s corrected air flow at peak efficiency
    ChokeFlow: number, -- kg/s corrected; efficiency falls to MinEfficiency here
    MinEfficiency: number,
    MaxShaftSpeed: number, -- rad/s, overspeed limit
    TurbineEfficiency: number,
    TurbineArea: number, -- m^2 effective nozzle area
    WastegateArea: number, -- m^2 effective, fully open
    RotorInertia: number, -- kg*m^2
    BearingDrag: number, -- W per (rad/s)^2
    SpringBoost: number, -- Pa gauge; the wastegate cannot open below this
    IntercoolerEffectiveness: number, -- 0 = none, share of (T_compressor - T_ambient) removed
    IntercoolerPressureLoss: number, -- Pa per (kg/s)^2
    ExhaustEnergyFraction: number, -- Share of fuel power left in the exhaust gas at the turbine (estimate)
    MaxExhaustTemperature: number, -- K
    WastegateGain: number, -- Opening per Pa of overboost (calibration)
    WastegateIntegralGain: number, -- Opening per Pa*s (calibration)
    DriveRatio: number?, -- Crank-driven supercharger: impeller speed / crank speed; nil = exhaust turbo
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

-- How fast parts lose condition (1 = new, 0 = failed) when abused and in normal running. All (estimate).
export type WearModel = {
    KnockRate: number, -- Pistons: per s per deg^1.5 of knock intensity
    OverRevRate: number, -- Camshaft (valve float) and rods: per s per (rpm / mechanical max - 1)^2
    HighRpmRate: number, -- Rods and crank: per s per (rpm / recommended max - 1)^2
    PistonSpeedRate: number, -- Pistons and rods: per s per (piston speed / max - 1)^2
    OverheatTemperature: number, -- K, coolant above this damages the head gasket
    OverheatRate: number, -- CylinderHead: per s per K above OverheatTemperature
    OilLimitTemperature: number, -- K, oil above this damages the bearings
    OilRate: number, -- Crankshaft: per s per K above OilLimitTemperature
    ServiceLife: number, -- Crank turns at the reference duty until the most worn part needs a rebuild
    ReferenceMep: number, -- Pa, indicated MEP of the reference duty (a hard pull)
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

-- What one stint of running did to an engine: added to its record afterwards
export type EngineUse = {
    Distance: number, -- m the vehicle covered
    Revolutions: number, -- Crank turns
    RunTime: number, -- s with the crank turning
    Condition: EngineCondition, -- At the end
    Failure: WearPart?,
}

export type RebuildKind = "TopEnd" | "Full"

-- The life of one built engine: mileage, condition and rebuilds. Saved with the engine.
export type EngineRecord = {
    Odometer: number, -- m driven with this engine
    Revolutions: number, -- Crank turns
    RunTime: number, -- s with the crank turning
    Condition: EngineCondition,
    Failure: WearPart?,
    Rebuilds: number,
    RebuiltAt: number, -- m on the odometer at the last rebuild (0 = never)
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
    SyncRevolutions: number, -- crank turns the ECU must see (crank and cam signals) before it fires
}

-- What an engine is. Treated as immutable once built.
export type EngineConfiguration = {
    Name: string,
    Layout: EngineLayout,
    CylinderCount: number,
    StrokesPerCycle: number, -- Only 4 is supported for now
    BankAngle: number, -- deg between the banks of a V; 0 for inline
    Cylinders: { CylinderPlacement }, -- One per cylinder, numbered as in Crank.FiringOrder
    Crank: CrankLayout,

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
    ForcedInduction: TurboModel?, -- nil = naturally aspirated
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
    ExhaustPressure: number?, -- Pa at the exhaust valve; nil = from the exhaust backpressure curve
    IndicatedWorkFactor: number?, -- Worn parts (ring seal, valves); nil = 1
    FrictionFactor: number?, -- Cold oil, worn bearings; nil = 1
}

-- What the engine produced at that point.
export type PerformanceResult = {
    Rpm: number,
    ManifoldPressure: number, -- Pa absolute (above ambient = boost)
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
    CrankSyncAngle: number, -- rad the ECU has seen the crank turn since it last lost sync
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
    Revolutions: number, -- Crank turns since NewState
    RunTime: number, -- s with the crank turning since NewState

    TurboSpeed: number, -- rad/s
    BoostPressure: number, -- Pa absolute before the throttle (ambient without a turbo)
    ChargeTemperature: number, -- K after the compressor and intercooler (ambient without a turbo)
    ExhaustManifoldPressure: number, -- Pa at the exhaust valve
    WastegateOpening: number, -- 0 to 1
    WastegateIntegral: number,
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
    Condition: EngineCondition?, -- Worn parts of a used engine; nil = new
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
    Turbo: string?, -- nil = naturally aspirated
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
    FiringIntervals: { number }, -- deg between successive firings, in firing order; sums to 720
    Balance: EngineBalance,
}

-- Free shaking after crank counterweights, as multiples of m*r*w^2 (m = reciprocating mass per
-- cylinder, r = crank radius); secondary terms also carry the rod ratio r/L. See EngineCrank.
export type EngineBalance = {
    PrimaryForce: number, -- x m*r*w^2
    SecondaryForce: number, -- x m*r*w^2*(r/L)
    PrimaryCouple: number, -- m, x m*r*w^2 gives N*m
    SecondaryCouple: number, -- m, x m*r*w^2*(r/L) gives N*m
    InertiaTorque: number, -- x m*r^2*w^2, peak reciprocating inertia torque on the crank
}

export type AssemblyResult = {
    Outcome: AssemblyOutcome,
    Issues: { AssemblyIssue },
    Derived: AssemblyDerived?, -- nil when a part is missing or the geometry cannot be worked out
    Config: EngineConfiguration?, -- nil when Outcome is CannotAssemble
}

return {}

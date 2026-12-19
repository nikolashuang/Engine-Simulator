--!strict

--[[
    Fictional naturally aspirated 2.0 L inline-four used as the Phase 1 reference engine.
    Not modelled on any real engine. Every value marked (estimate) or (calibration) is a
    representative assumption, not a measured specification.
]]

local EngineTypes = require("../Simulation/Engine/EngineTypes")
local FuelConfig = require("./FuelConfig")
local EngineEcu = require("../Simulation/Engine/EngineEcu")

type EngineConfiguration = EngineTypes.EngineConfiguration

-- Friction: Barnes-Moss style correlation (originally in bar vs RPM/1000), re-expressed on mean piston
-- speed for an 86 mm stroke and scaled by 0.6 for a modern low-friction engine. (calibration)
local FRICTION_SCALE = 0.6
local STROKE_FOR_FRICTION_FIT = 0.086
local UP_PER_KRPM = 2 * STROKE_FOR_FRICTION_FIT * 1000 / 60 -- m/s of piston speed per 1000 RPM

local ReferenceEngineConfig = {}

ReferenceEngineConfig.Inline4_2000 = {
    Name = "Reference I4 2.0 NA",
    Layout = "Inline",
    BankAngle = 0,
    Cylinders = { -- 94 mm bore spacing (estimate)
        { AxisAngle = 0, PinAngle = 0, Offset = 0 },
        { AxisAngle = 0, PinAngle = 180, Offset = 0.094 },
        { AxisAngle = 0, PinAngle = 180, Offset = 0.188 },
        { AxisAngle = 0, PinAngle = 0, Offset = 0.282 },
    },
    Crank = { Arrangement = "Flatplane", FiringOrder = { 1, 3, 4, 2 } },
    CylinderCount = 4,
    StrokesPerCycle = 4,

    Bore = 0.086,
    Stroke = 0.086,
    ConRodLength = 0.145, -- (estimate) rod/stroke 1.69
    CompressionRatio = 10.5, -- (estimate) typical NA pump gasoline

    -- (calibration) representative shape: peak near 5000 RPM, falling off as valve flow chokes
    VolumetricEfficiency = {
        { X = 500, Y = 0.72 },
        { X = 1000, Y = 0.78 },
        { X = 2000, Y = 0.85 },
        { X = 3000, Y = 0.90 },
        { X = 4000, Y = 0.93 },
        { X = 5000, Y = 0.95 },
        { X = 5500, Y = 0.95 },
        { X = 6000, Y = 0.93 },
        { X = 6500, Y = 0.90 },
        { X = 7000, Y = 0.86 },
        { X = 7500, Y = 0.82 },
        { X = 8000, Y = 0.77 },
    },

    Fuel = FuelConfig.Gasoline,

    Combustion = {
        Gamma = 1.3, -- (estimate) effective value for the real working gas
        CycleEfficiencyFactor = 0.75, -- (calibration) heat loss, finite burn, real-gas effects
        -- (estimate) indicated work vs lambda at MBT timing, peak slightly rich
        LambdaWorkFactor = {
            { X = 0.70, Y = 0.90 },
            { X = 0.80, Y = 0.98 },
            { X = 0.88, Y = 1.00 },
            { X = 1.00, Y = 0.96 },
            { X = 1.10, Y = 0.90 },
            { X = 1.20, Y = 0.83 },
            { X = 1.30, Y = 0.75 },
        },
        Spark = {
            MbtBase = 14, -- deg BTDC (estimate)
            MbtPerKrpm = 2.0, -- (estimate)
            MbtLowLoad = 14, -- (estimate)
            MbtMax = 42, -- (estimate)
            LossPerDegreeSquared = 0.0004, -- 10 deg from MBT costs about 4% torque (estimate)
        },
        Knock = {
            ReferenceAdvance = 24, -- deg BTDC at the reference point (estimate)
            PerOctane = 1.5, -- (estimate)
            PerCompressionRatio = 3.5, -- (estimate)
            PerKrpm = 2.5, -- Knock is worst at low speed, where the end gas has most time (estimate)
            PerLowLoad = 30, -- (estimate)
            PerBoost = 15, -- About 1 deg per psi of boost (estimate)
            PerRichLambda = 20, -- (estimate)
            PerTenKelvin = 1.0, -- (estimate)
            PerMillimetreBore = 0.4, -- (estimate)
        },
    },

    Friction = {
        Constant = FRICTION_SCALE * 0.97e5, -- Pa
        Linear = FRICTION_SCALE * 0.15e5 / UP_PER_KRPM, -- Pa per m/s
        Quadratic = FRICTION_SCALE * 0.05e5 / (UP_PER_KRPM * UP_PER_KRPM), -- Pa per (m/s)^2
    },

    Limits = {
        IdleRpm = 800, -- (estimate)
        RevLimitRpm = 7200, -- (estimate)
        RecommendedMaxRpm = 7000, -- (estimate)
        MechanicalMaxRpm = 7800, -- (estimate)
        MaxMeanPistonSpeed = 22, -- m/s (estimate) typical production upper bound
    },

    Inertia = {
        Crankshaft = 0.02, -- kg*m^2 (estimate)
        Flywheel = 0.10, -- kg*m^2 (estimate) flywheel + clutch for a manual gearbox
        Accessories = 0.01, -- kg*m^2 (estimate)
        ReciprocatingMass = 0.55, -- kg per cylinder (estimate)
    },

    Intake = {
        ThrottleDiameter = 0.060, -- m (estimate)
        ThrottleClosedAngle = math.rad(7), -- (estimate)
        ThrottleDischargeCoefficient = 0.7, -- (estimate)
        ThrottleLeakArea = 5e-6, -- m^2 (estimate)
        IdleBypassMaxArea = 5e-5, -- m^2 (estimate) ~8 mm idle air valve
        ManifoldVolume = 0.003, -- m^3 (estimate) 1.5x displacement
    },

    Starter = {
        StallTorque = 40, -- N*m at the crank (estimate)
        NoLoadRpm = 400, -- (estimate)
    },

    Control = {
        IdleProportionalGain = 0.0005, -- (calibration)
        IdleIntegralGain = 0.001, -- (calibration)
        IdleBaseBypass = 0.25, -- (calibration)
        RevLimitHysteresisRpm = 100, -- (calibration)
        MinFiringRpm = 150, -- (estimate)
        SyncRevolutions = 2, -- (estimate) worst case to see the crank's missing tooth and the cam phase: one 720 deg cycle
    },

    -- Per litre of displacement, see EngineThermal. All (estimate) unless noted.
    Thermal = {
        HeatCapacityPerLitre = 42000, -- J/K: about 3 L of coolant and 60 kg of metal per litre
        OilHeatCapacityPerLitre = 6000, -- J/K: about 2.2 L of oil per litre plus the crank and bearings it wets
        OilToCoolantPerLitre = 500, -- W/K, through the block, piston cooling jets and an oil cooler
        CoolantHeatFraction = 0.28, -- Typical 25 to 35% of fuel energy goes to the coolant
        FrictionToOilFraction = 0.5, -- Bearings and valvetrain heat the oil; rings and skirts heat the bores
        RadiatorPerLitre = 900, -- W/K at 30 m/s, thermostat open
        RadiatorReferenceAirSpeed = 30, -- m/s
        RadiatorAirSpeedExponent = 0.8, -- Turbulent forced-convection scaling
        FanAirSpeed = 7, -- m/s equivalent
        NaturalAirSpeed = 1, -- m/s equivalent
        BlockConvectionPerLitre = 10, -- W/K
        ThermostatOpenTemperature = 358.15, -- 85 C
        ThermostatFullTemperature = 368.15, -- 95 C
        ThermostatLeak = 0.05,
        FanOnTemperature = 373.15, -- 100 C
        FanOffTemperature = 369.15, -- 96 C
        ChargeHeating = 0.1, -- About 6 K of intake heating at 90 C coolant
        ColdFrictionIncrease = 0.6, -- 60% more friction with oil at 25 C
        WarmOilTemperature = 363.15, -- 90 C
        OperatingTemperature = 363.15, -- 90 C
    },

    -- Condition lost per second when abused, see EngineWear. All (estimate).
    Wear = {
        KnockRate = 0.002, -- 4 deg of knock destroys pistons in about a minute
        OverRevRate = 3, -- 30% past mechanical max: about 27% of the valvetrain per second
        HighRpmRate = 0.2, -- At mechanical max (about 9% past recommended): minutes, not seconds
        PistonSpeedRate = 0.5,
        OverheatTemperature = 388.15, -- 115 C, above the pressure cap's boiling point margin
        OverheatRate = 0.002, -- 10 K over: about 50 s to a blown gasket
        OilLimitTemperature = 423.15, -- 150 C, where oil films start to break down
        OilRate = 0.001,
        ServiceLife = 10e6, -- Hard track use: about 1,500 (bike) to 2,500 (car) miles, like a club race engine (estimate)
        ReferenceMep = 1.2e6, -- A full-throttle pull of a good NA engine (estimate)
    },
} :: any

-- The stock tune for the reference engine; maps reach 1000 rpm past the rev limit
local reference = ReferenceEngineConfig.Inline4_2000
reference.Ecu = EngineEcu.Generate(reference, EngineEcu.DEFAULT_TUNE, reference.Limits.RevLimitRpm + 1000)
ReferenceEngineConfig.Inline4_2000 = reference :: EngineConfiguration

return ReferenceEngineConfig

--!strict

--[[
    Fictional naturally aspirated 2.0 L inline-four used as the Phase 1 reference engine.
    Not modelled on any real engine. Every value marked (estimate) or (calibration) is a
    representative assumption, not a measured specification.
]]

local EngineTypes = require("../Simulation/Engine/EngineTypes")
local FuelConfig = require("./FuelConfig")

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
    },
} :: EngineConfiguration

return ReferenceEngineConfig

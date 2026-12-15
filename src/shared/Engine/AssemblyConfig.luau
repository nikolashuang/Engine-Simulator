--!strict

--[[
    Shared calibration for assembled engines, plus preset builds.
    Parts decide geometry, breathing, friction multipliers, inertia and limits. Everything that
    is not a part (fuel, combustion baseline, friction baseline, starter, idle control) is
    shared with the reference engine so assembled engines and the reference stay comparable.
]]

local EngineTypes = require("../Simulation/Engine/EngineTypes")
local ReferenceEngineConfig = require("./ReferenceEngineConfig")

type EngineAssembly = EngineTypes.EngineAssembly

local reference = ReferenceEngineConfig.Inline4_2000

local AssemblyConfig = {}

AssemblyConfig.BaseModels = table.freeze({
    Gamma = reference.Combustion.Gamma,
    CycleEfficiencyFactor = reference.Combustion.CycleEfficiencyFactor, -- (calibration) x head ChamberEfficiency
    LambdaWorkFactor = reference.Combustion.LambdaWorkFactor,
    Spark = reference.Combustion.Spark,
    Knock = reference.Combustion.Knock,
    Friction = reference.Friction, -- (calibration) Constant x cam factor; Linear, Quadratic x piston factor

    ThrottleClosedAngle = reference.Intake.ThrottleClosedAngle,
    ThrottleDischargeCoefficient = reference.Intake.ThrottleDischargeCoefficient,
    ThrottleLeakArea = reference.Intake.ThrottleLeakArea,

    Starter = reference.Starter,
    Control = reference.Control,
    Thermal = reference.Thermal,
    Wear = reference.Wear,

    -- Turbo values that are not part of the turbo catalogue entry
    Turbo = table.freeze({
        WorkFactor = 0.7, -- Compressor slip/work factor (estimate)
        MinEfficiency = 0.55, -- Compressor efficiency floor off-map (estimate)
        ExhaustEnergyFraction = 0.38, -- Share of fuel power in the exhaust at the turbine (estimate)
        MaxExhaustTemperature = 1223.15, -- K, 950 C (estimate)
        WastegateGain = 2e-5, -- Opening per Pa of overboost (calibration)
        WastegateIntegralGain = 1.5e-4, -- Opening per Pa*s (calibration)
    }),

    RECOMMENDED_FRACTION_OF_MECHANICAL = 0.92, -- (estimate) continuous-use margin below the weakest part
})

AssemblyConfig.Presets = table.freeze({
    Stock = {
        Name = "Stock 2.0",
        Parts = {
            Block = "BLK_I4_IRON_86",
            Crankshaft = "CRK_86_CAST",
            Pistons = "PST_86_CAST",
            ConnectingRods = "ROD_145_STEEL",
            CylinderHead = "HEAD_I4_16V_STD",
            Camshaft = "CAM_STREET_220",
            Intake = "INT_STOCK",
            Exhaust = "EXH_STOCK",
            Flywheel = "FLY_STOCK",
        },
        Settings = { IdleRpm = 800, RevLimitRpm = 7200 },
    } :: EngineAssembly,

    Street = {
        Name = "Street 2.0",
        Parts = {
            Block = "BLK_I4_IRON_86",
            Crankshaft = "CRK_86_CAST",
            Pistons = "PST_86_CAST",
            ConnectingRods = "ROD_145_STEEL",
            CylinderHead = "HEAD_I4_16V_STD",
            Camshaft = "CAM_SPORT_236",
            Intake = "INT_SPORT",
            Exhaust = "EXH_SPORT",
            Flywheel = "FLY_STOCK",
        },
        Settings = { IdleRpm = 850, RevLimitRpm = 7200 }, -- Cast pistons are rated to 21 m/s (7325 RPM)
    } :: EngineAssembly,

    Track = {
        Name = "Track 2.0",
        Parts = {
            Block = "BLK_I4_IRON_86",
            Crankshaft = "CRK_86_FORGED",
            Pistons = "PST_86_FORGED_HC",
            ConnectingRods = "ROD_145_FORGED_H",
            CylinderHead = "HEAD_I4_16V_PORTED",
            Camshaft = "CAM_RACE_252",
            Intake = "INT_SPORT",
            Exhaust = "EXH_STRAIGHT",
            Flywheel = "FLY_LIGHT",
        },
        Settings = { IdleRpm = 1100, RevLimitRpm = 8500 },
    } :: EngineAssembly,

    Turbo = {
        Name = "Turbo 2.0",
        Parts = {
            Block = "BLK_I4_IRON_86",
            Crankshaft = "CRK_86_FORGED",
            Pistons = "PST_86_FORGED_LC",
            ConnectingRods = "ROD_145_FORGED_H",
            CylinderHead = "HEAD_I4_16V_STD",
            Camshaft = "CAM_STREET_220",
            Intake = "INT_STOCK",
            Exhaust = "EXH_SPORT",
            Flywheel = "FLY_STOCK",
            Turbo = "TURBO_SMALL",
        },
        Settings = { IdleRpm = 800, RevLimitRpm = 7000 },
    } :: EngineAssembly,

    Stroker = {
        Name = "Stroker 2.2",
        Parts = {
            Block = "BLK_I4_IRON_86",
            Crankshaft = "CRK_92_FORGED",
            Pistons = "PST_865_FORGED_STROKER",
            ConnectingRods = "ROD_145_FORGED_H",
            CylinderHead = "HEAD_I4_16V_PORTED",
            Camshaft = "CAM_SPORT_236",
            Intake = "INT_SPORT",
            Exhaust = "EXH_SPORT",
            Flywheel = "FLY_STOCK",
        },
        Settings = { IdleRpm = 850, RevLimitRpm = 7600 },
    } :: EngineAssembly,

    Bike = {
        Name = "Supersport 600",
        Parts = {
            Block = "BLK_I4_600_SS",
            Crankshaft = "CRK_438_SS",
            Pistons = "PST_66_FORGED_SS",
            ConnectingRods = "ROD_88_SS",
            CylinderHead = "HEAD_I4_600_SS",
            Camshaft = "CAM_SS_245",
            Intake = "INT_SS_ITB",
            Exhaust = "EXH_SS_421",
            Flywheel = "FLY_SS_ROTOR",
        },
        Settings = { IdleRpm = 1300, RevLimitRpm = 15500 },
    } :: EngineAssembly,

    -- Liter bikes: the I4 and CP4 share every part but the crank, so the crank is the only difference
    LiterI4 = {
        Name = "Hyper Sport I4 1000",
        Parts = {
            Block = "BLK_I4_1000_SB",
            Crankshaft = "CRK_536_FLAT",
            Pistons = "PST_77_FORGED_SB",
            ConnectingRods = "ROD_102_SB",
            CylinderHead = "HEAD_I4_1000_SB",
            Camshaft = "CAM_SB_255",
            Intake = "INT_SB_ITB",
            Exhaust = "EXH_SB_421",
            Flywheel = "FLY_SB_ROTOR",
        },
        Settings = { IdleRpm = 1200, RevLimitRpm = 14000 },
    } :: EngineAssembly,

    LiterCP4 = {
        Name = "Hyper Sport CP4 1000",
        Parts = {
            Block = "BLK_I4_1000_SB",
            Crankshaft = "CRK_536_CROSS",
            Pistons = "PST_77_FORGED_SB",
            ConnectingRods = "ROD_102_SB",
            CylinderHead = "HEAD_I4_1000_SB",
            Camshaft = "CAM_SB_255",
            Intake = "INT_SB_ITB",
            Exhaust = "EXH_SB_421",
            Flywheel = "FLY_SB_ROTOR",
        },
        Settings = { IdleRpm = 1200, RevLimitRpm = 13800 },
    } :: EngineAssembly,

    LiterV4 = {
        Name = "Hyper Sport V4 1000",
        Parts = {
            Block = "BLK_V4_1000_SB",
            Crankshaft = "CRK_484_V4",
            Pistons = "PST_81_FORGED_V4",
            ConnectingRods = "ROD_93_V4",
            CylinderHead = "HEAD_V4_1000_SB",
            Camshaft = "CAM_V4_250",
            Intake = "INT_V4_ITB",
            Exhaust = "EXH_V4_SB",
            Flywheel = "FLY_V4_ROTOR",
        },
        Settings = { IdleRpm = 1300, RevLimitRpm = 14500 },
    } :: EngineAssembly,
})

AssemblyConfig.PRESET_ORDER = table.freeze({ "Stock", "Street", "Track", "Stroker", "Turbo", "Bike", "LiterI4", "LiterCP4", "LiterV4" })

return AssemblyConfig

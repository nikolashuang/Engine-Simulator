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
})

AssemblyConfig.PRESET_ORDER = table.freeze({ "Stock", "Street", "Track", "Stroker", "Bike" })

return AssemblyConfig

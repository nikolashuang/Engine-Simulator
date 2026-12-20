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
    --SPORT--
    Sport300 = {
        Name = "Sport 300 Twin",
        Parts = {
            Block = "BLK_P2_321_SP",
            Crankshaft = "CRK_P2_321_SP",
            Pistons = "PST_P2_321_SP",
            ConnectingRods = "ROD_P2_321_SP",
            CylinderHead = "HEAD_P2_321_SP",
            Camshaft = "CAM_P2_321_SP",
            Intake = "INT_P2_321_SP",
            Exhaust = "EXH_P2_321_SP",
            Flywheel = "FLY_P2_321_SP",
        },
        Settings = { IdleRpm = 1300, RevLimitRpm = 12500 },
    } :: EngineAssembly,
    Sport400 = {
        Name = "Sport 400 Four",
        Parts = {
            Block = "BLK_I4_399_SP",
            Crankshaft = "CRK_I4_399_SP",
            Pistons = "PST_I4_399_SP",
            ConnectingRods = "ROD_I4_399_SP",
            CylinderHead = "HEAD_I4_399_SP",
            Camshaft = "CAM_I4_399_SP",
            Intake = "INT_I4_399_SP",
            Exhaust = "EXH_I4_399_SP",
            Flywheel = "FLY_I4_399_SP",
        },
        Settings = { IdleRpm = 1400, RevLimitRpm = 16000 },
    } :: EngineAssembly,
    Sport500 = {
        Name = "Sport 500 Twin",
        Parts = {
            Block = "BLK_P2_451_SP",
            Crankshaft = "CRK_P2_451_SP",
            Pistons = "PST_P2_451_SP",
            ConnectingRods = "ROD_P2_451_SP",
            CylinderHead = "HEAD_P2_451_SP",
            Camshaft = "CAM_P2_451_SP",
            Intake = "INT_P2_451_SP",
            Exhaust = "EXH_P2_451_SP",
            Flywheel = "FLY_P2_451_SP",
        },
        Settings = { IdleRpm = 1300, RevLimitRpm = 11000 },
    } :: EngineAssembly,
    Sport650 = {
        Name = "Sport 650 Twin",
        Parts = {
            Block = "BLK_P2_649_SP",
            Crankshaft = "CRK_P2_649_SP",
            Pistons = "PST_P2_649_SP",
            ConnectingRods = "ROD_P2_649_SP",
            CylinderHead = "HEAD_P2_649_SP",
            Camshaft = "CAM_P2_649_SP",
            Intake = "INT_P2_649_SP",
            Exhaust = "EXH_P2_649_SP",
            Flywheel = "FLY_P2_649_SP",
        },
        Settings = { IdleRpm = 1300, RevLimitRpm = 10000 },
    } :: EngineAssembly,
    ParallelTwin = {
        Name = "Sport 689 Twin",
        Parts = {
            Block = "BLK_P2_700_PT",
            Crankshaft = "CRK_686_P2",
            Pistons = "PST_80_FORGED_P2",
            ConnectingRods = "ROD_118_P2",
            CylinderHead = "HEAD_P2_700_PT",
            Camshaft = "CAM_P2_235",
            Intake = "INT_P2_TB",
            Exhaust = "EXH_P2_21",
            Flywheel = "FLY_P2_ROTOR",
        },
        Settings = { IdleRpm = 1300, RevLimitRpm = 9500 },
    } :: EngineAssembly,

    --SUPERSPORT--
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
    Supersport636 = {
        Name = "Supersport 636",
        Parts = {
            Block = "BLK_I4_636_SS",
            Crankshaft = "CRK_I4_636_SS",
            Pistons = "PST_I4_636_SS",
            ConnectingRods = "ROD_I4_636_SS",
            CylinderHead = "HEAD_I4_636_SS",
            Camshaft = "CAM_I4_636_SS",
            Intake = "INT_I4_636_SS",
            Exhaust = "EXH_I4_636_SS",
            Flywheel = "FLY_I4_636_SS",
        },
        Settings = { IdleRpm = 1300, RevLimitRpm = 15000 },
    } :: EngineAssembly,
    Supersport750 = {
        Name = "Supersport 750",
        Parts = {
            Block = "BLK_I4_749_SS",
            Crankshaft = "CRK_I4_749_SS",
            Pistons = "PST_I4_749_SS",
            ConnectingRods = "ROD_I4_749_SS",
            CylinderHead = "HEAD_I4_749_SS",
            Camshaft = "CAM_I4_749_SS",
            Intake = "INT_I4_749_SS",
            Exhaust = "EXH_I4_749_SS",
            Flywheel = "FLY_I4_749_SS",
        },
        Settings = { IdleRpm = 1250, RevLimitRpm = 14000 },
    } :: EngineAssembly,
    Triple660 = {
        Name = "Supersport 660 Triple",
        Parts = {
            Block = "BLK_I3_660_SS",
            Crankshaft = "CRK_I3_660_SS",
            Pistons = "PST_I3_660_SS",
            ConnectingRods = "ROD_I3_660_SS",
            CylinderHead = "HEAD_I3_660_SS",
            Camshaft = "CAM_I3_660_SS",
            Intake = "INT_I3_660_SS",
            Exhaust = "EXH_I3_660_SS",
            Flywheel = "FLY_I3_660_SS",
        },
        Settings = { IdleRpm = 1300, RevLimitRpm = 12650 },
    } :: EngineAssembly,
    Triple = {
        Name = "Supersport 765 Triple",
        Parts = {
            Block = "BLK_I3_765_TR",
            Crankshaft = "CRK_534_I3",
            Pistons = "PST_78_FORGED_I3",
            ConnectingRods = "ROD_100_I3",
            CylinderHead = "HEAD_I3_765_TR",
            Camshaft = "CAM_I3_248",
            Intake = "INT_I3_ITB",
            Exhaust = "EXH_I3_31",
            Flywheel = "FLY_I3_ROTOR",
        },
        Settings = { IdleRpm = 1300, RevLimitRpm = 12650 },
    } :: EngineAssembly,
    CP3 = {
        Name = "Supersport CP3 890",
        Parts = {
            Block = "BLK_I3_890_CP",
            Crankshaft = "CRK_621_CP3",
            Pistons = "PST_78_FORGED_CP3",
            ConnectingRods = "ROD_104_CP3",
            CylinderHead = "HEAD_I3_890_CP",
            Camshaft = "CAM_CP3_235",
            Intake = "INT_CP3_TB",
            Exhaust = "EXH_CP3_31",
            Flywheel = "FLY_CP3_ROTOR",
        },
        Settings = { IdleRpm = 1250, RevLimitRpm = 10500 },
    } :: EngineAssembly,
    VTwin = {
        Name = "Supersport V2 955",
        Parts = {
            Block = "BLK_V2_955_SS",
            Crankshaft = "CRK_V2_955_SS",
            Pistons = "PST_V2_955_SS",
            ConnectingRods = "ROD_V2_955_SS",
            CylinderHead = "HEAD_V2_955_SS",
            Camshaft = "CAM_V2_955_SS",
            Intake = "INT_V2_955_SS",
            Exhaust = "EXH_V2_955_SS",
            Flywheel = "FLY_V2_955_SS",
        },
        Settings = { IdleRpm = 1400, RevLimitRpm = 11500 },
    } :: EngineAssembly,

    --HYPER SPORT--
    LiterCP4 = {
        Name = "Hyper Sport CP4 1000",
        Parts = {
            Block = "BLK_I4_998_CP",
            Crankshaft = "CRK_I4_998_CP",
            Pistons = "PST_I4_998_CP",
            ConnectingRods = "ROD_I4_998_CP",
            CylinderHead = "HEAD_I4_998_CP",
            Camshaft = "CAM_I4_998_CP",
            Intake = "INT_I4_998_CP",
            Exhaust = "EXH_I4_998_CP",
            Flywheel = "FLY_I4_998_CP",
        },
        Settings = { IdleRpm = 1200, RevLimitRpm = 14000 },
    } :: EngineAssembly,
    LiterI4 = {
        Name = "Hyper Sport I4 1000",
        Parts = {
            Block = "BLK_I4_999_RR",
            Crankshaft = "CRK_I4_999_RR",
            Pistons = "PST_I4_999_RR",
            ConnectingRods = "ROD_I4_999_RR",
            CylinderHead = "HEAD_I4_999_RR",
            Camshaft = "CAM_I4_999_RR",
            Intake = "INT_I4_999_RR",
            Exhaust = "EXH_I4_999_RR",
            Flywheel = "FLY_I4_999_RR",
        },
        Settings = { IdleRpm = 1250, RevLimitRpm = 14600 },
    } :: EngineAssembly,
    LiterV4 = {
        Name = "Hyper Sport V4 R",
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
        Settings = { IdleRpm = 1300, RevLimitRpm = 16000 },
    } :: EngineAssembly,
    LiterV4S = {
        Name = "Hyper Sport V4 1103",
        Parts = {
            Block = "BLK_V4_1103_SB",
            Crankshaft = "CRK_535_V4",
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
    Supercharged = {
        Name = "Hyper Sport SC 1000",
        Parts = {
            Block = "BLK_I4_998_SC",
            Crankshaft = "CRK_I4_998_SC",
            Pistons = "PST_I4_998_SC",
            ConnectingRods = "ROD_I4_998_SC",
            CylinderHead = "HEAD_I4_998_SC",
            Camshaft = "CAM_I4_998_SC",
            Intake = "INT_I4_998_SC",
            Exhaust = "EXH_I4_998_SC",
            Flywheel = "FLY_I4_998_SC",
            Turbo = "SC_I4_998_SC",
        },
        Settings = { IdleRpm = 1100, RevLimitRpm = 14000 },
    } :: EngineAssembly,
})

AssemblyConfig.PRESET_ORDER = table.freeze({ "Sport300", "Sport400", "Sport500", "Sport650", "ParallelTwin", "Bike", "Supersport636", "Supersport750", "Triple660", "Triple", "CP3", "VTwin", "LiterCP4", "LiterI4", "LiterV4", "LiterV4S", "Supercharged" })

-- Bike classes for menus, smallest first. Every preset is in exactly one class.
AssemblyConfig.CLASSES = table.freeze({
    table.freeze({ Id = "Sport", Name = "Sport", Presets = table.freeze({ "Sport300", "Sport400", "Sport500", "Sport650", "ParallelTwin" }) }),
    table.freeze({ Id = "Supersport", Name = "Supersport", Presets = table.freeze({ "Bike", "Supersport636", "Supersport750", "Triple660", "Triple", "CP3", "VTwin" }) }),
    table.freeze({ Id = "HyperSport", Name = "Hyper Sport", Presets = table.freeze({ "LiterCP4", "LiterI4", "LiterV4", "LiterV4S", "Supercharged" }) }),
})

return AssemblyConfig

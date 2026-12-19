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

    -- Smaller bikes: these fit the 600's frame, except the V-twin, which needs the Hyper Sport frame
    Single = {
        Name = "Single 690",
        Parts = {
            Block = "BLK_S1_690_SM",
            Crankshaft = "CRK_80_S1",
            Pistons = "PST_105_FORGED_S1",
            ConnectingRods = "ROD_140_S1",
            CylinderHead = "HEAD_S1_690_SM",
            Camshaft = "CAM_S1_230",
            Intake = "INT_S1_TB",
            Exhaust = "EXH_S1",
            Flywheel = "FLY_S1_ROTOR",
        },
        Settings = { IdleRpm = 1600, RevLimitRpm = 9000 },
    } :: EngineAssembly,

    ParallelTwin = {
        Name = "Parallel Twin 700",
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

    VTwin = {
        Name = "V-Twin 1000",
        Parts = {
            Block = "BLK_V2_1000_VT",
            Crankshaft = "CRK_66_V2",
            Pistons = "PST_98_FORGED_V2",
            ConnectingRods = "ROD_124_V2",
            CylinderHead = "HEAD_V2_1000_VT",
            Camshaft = "CAM_V2_235",
            Intake = "INT_V2_TB",
            Exhaust = "EXH_V2_21",
            Flywheel = "FLY_V2_ROTOR",
        },
        Settings = { IdleRpm = 1400, RevLimitRpm = 10800 },
    } :: EngineAssembly,

    CP3 = {
        Name = "CP3 890",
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

    Triple = {
        Name = "Triple 765",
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
        Settings = { IdleRpm = 1300, RevLimitRpm = 12750 },
    } :: EngineAssembly,
})

AssemblyConfig.PRESET_ORDER = table.freeze({ "Single", "ParallelTwin", "CP3", "Triple", "Bike", "VTwin", "LiterI4", "LiterCP4", "LiterV4" })

return AssemblyConfig

--!strict

--[[
    Engine parts catalogue. Every part is fictional and every number is a representative
    (estimate), not a real product specification. Ids are permanent: saved builds and player
    inventories reference them, so never rename or reuse one; add a new part instead.
]]

local ComponentTypes = require("./ComponentTypes")

type ComponentDefinition = ComponentTypes.ComponentDefinition

local CC = 1e-6 -- m^3 per cubic centimetre

local INLINE_4_BANKS = table.freeze({ 1, 1, 1, 1 })
local FLATPLANE_4_PINS = table.freeze({ 0, 180, 180, 0 })
local CROSSPLANE_4_PINS = table.freeze({ 0, 270, 90, 180 })
local ORDER_1342 = table.freeze({ 1, 3, 4, 2 })
local ORDER_1243 = table.freeze({ 1, 2, 4, 3 })
local ORDER_1324 = table.freeze({ 1, 3, 2, 4 })

local function Inline4Offsets(spacing: number): { number }
    return table.freeze({ 0, spacing, 2 * spacing, 3 * spacing })
end

local ComponentConfig: { ComponentDefinition } = {
    --BLOCKS--
    {
        Id = "BLK_I4_IRON_86",
        Name = "Iron I4 block",
        Category = "Block",
        Layout = "Inline",
        CylinderCount = 4,
        BankAngle = 0,
        CylinderBanks = INLINE_4_BANKS,
        BoreMin = 0.0855,
        BoreMax = 0.0875, -- Thick iron walls allow a 1.5 mm overbore
        DeckHeight = 0.2205,
        MaxStroke = 0.092,
        CylinderOffsets = Inline4Offsets(0.094), -- Bore spacing (estimate)
        HeadInterface = "I4_86",
        AccessoryInertia = 0.01,
        Mass = 38,
    },
    {
        Id = "BLK_I4_ALU_86",
        Name = "Aluminium I4 block",
        Category = "Block",
        Layout = "Inline",
        CylinderCount = 4,
        BankAngle = 0,
        CylinderBanks = INLINE_4_BANKS,
        BoreMin = 0.0855,
        BoreMax = 0.0865, -- Thin liners: 0.5 mm overbore at most
        DeckHeight = 0.2205,
        MaxStroke = 0.088,
        CylinderOffsets = Inline4Offsets(0.094), -- Bore spacing (estimate)
        HeadInterface = "I4_86",
        AccessoryInertia = 0.01,
        Mass = 24,
    },

    --CRANKSHAFTS--
    {
        Id = "CRK_86_CAST",
        Name = "Cast crank, 86 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.086,
        Arrangement = "Flatplane",
        PinAngles = FLATPLANE_4_PINS,
        FiringOrder = ORDER_1342,
        RodJournalDiameter = 0.045,
        Inertia = 0.017,
        MaxRpm = 7800,
        Mass = 14,
    },
    {
        Id = "CRK_86_FORGED",
        Name = "Forged crank, 86 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.086,
        Arrangement = "Flatplane",
        PinAngles = FLATPLANE_4_PINS,
        FiringOrder = ORDER_1342,
        RodJournalDiameter = 0.045,
        Inertia = 0.016,
        MaxRpm = 9000,
        Mass = 13,
    },
    {
        Id = "CRK_92_FORGED",
        Name = "Forged stroker crank, 92 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.092,
        Arrangement = "Flatplane",
        PinAngles = FLATPLANE_4_PINS,
        FiringOrder = ORDER_1342,
        RodJournalDiameter = 0.045,
        Inertia = 0.019,
        MaxRpm = 8400,
        Mass = 14.5,
    },

    --PISTONS--
    {
        Id = "PST_86_CAST",
        Name = "Cast pistons, 86 mm, flat top",
        Category = "Pistons",
        Bore = 0.086,
        CompressionHeight = 0.032,
        CrownVolume = 0,
        PinDiameter = 0.021,
        MaxValveLift = 0.0105,
        MaxMeanPistonSpeed = 21,
        FrictionFactor = 1,
        Mass = 0.38,
    },
    {
        Id = "PST_86_FORGED_HC",
        Name = "Forged pistons, 86 mm, high-compression dome",
        Category = "Pistons",
        Bore = 0.086,
        CompressionHeight = 0.032,
        CrownVolume = -5 * CC,
        PinDiameter = 0.021,
        MaxValveLift = 0.012,
        MaxMeanPistonSpeed = 25,
        FrictionFactor = 1,
        Mass = 0.35,
    },
    {
        Id = "PST_86_FORGED_LC",
        Name = "Forged pistons, 86 mm, low-compression dish (boost)",
        Category = "Pistons",
        Bore = 0.086,
        CompressionHeight = 0.032,
        CrownVolume = 7 * CC,
        PinDiameter = 0.021,
        MaxValveLift = 0.012,
        MaxMeanPistonSpeed = 25,
        FrictionFactor = 1,
        Mass = 0.36,
    },
    {
        Id = "PST_865_FORGED_STROKER",
        Name = "Forged stroker pistons, 86.5 mm, dish",
        Category = "Pistons",
        Bore = 0.0865,
        CompressionHeight = 0.029, -- Short to make room for the 92 mm stroke
        CrownVolume = 3 * CC,
        PinDiameter = 0.021,
        MaxValveLift = 0.012,
        MaxMeanPistonSpeed = 25,
        FrictionFactor = 1,
        Mass = 0.34,
    },
    {
        Id = "PST_87_CAST",
        Name = "Cast overbore pistons, 87 mm, flat top",
        Category = "Pistons",
        Bore = 0.087,
        CompressionHeight = 0.032,
        CrownVolume = 0,
        PinDiameter = 0.021,
        MaxValveLift = 0.0105,
        MaxMeanPistonSpeed = 21,
        FrictionFactor = 1,
        Mass = 0.39,
    },

    --CONNECTING RODS--
    {
        Id = "ROD_145_STEEL",
        Name = "Steel I-beam rods, 145 mm",
        Category = "ConnectingRods",
        Length = 0.145,
        BigEndDiameter = 0.045,
        SmallEndDiameter = 0.021,
        MaxTensileLoad = 22000,
        Mass = 0.55,
    },
    {
        Id = "ROD_145_FORGED_H",
        Name = "Forged H-beam rods, 145 mm",
        Category = "ConnectingRods",
        Length = 0.145,
        BigEndDiameter = 0.045,
        SmallEndDiameter = 0.021,
        MaxTensileLoad = 40000,
        Mass = 0.52,
    },

    --CYLINDER HEADS--
    {
        Id = "HEAD_I4_16V_STD",
        Name = "16-valve head",
        Category = "CylinderHead",
        Interface = "I4_86",
        MinBore = 0.084,
        ChamberVolume = 45.6 * CC,
        GasketThickness = 0.0007,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.033,
        FlowCoefficient = 0.35,
        ChamberEfficiency = 1,
        Mass = 16,
    },
    {
        Id = "HEAD_I4_16V_PORTED",
        Name = "16-valve head, ported, big valves",
        Category = "CylinderHead",
        Interface = "I4_86",
        MinBore = 0.0855, -- 35 mm valves shroud on smaller bores
        ChamberVolume = 45.6 * CC,
        GasketThickness = 0.0007,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.035,
        FlowCoefficient = 0.40,
        ChamberEfficiency = 1,
        Mass = 16,
    },
    {
        Id = "HEAD_I4_8V",
        Name = "8-valve head",
        Category = "CylinderHead",
        Interface = "I4_86",
        MinBore = 0.084,
        ChamberVolume = 50 * CC,
        GasketThickness = 0.0007,
        IntakeValvesPerCylinder = 1,
        IntakeValveDiameter = 0.042,
        FlowCoefficient = 0.33,
        ChamberEfficiency = 0.96, -- Wedge chamber, off-centre plug: slower burn
        Mass = 14,
    },

    --CAMSHAFTS--
    {
        Id = "CAM_STREET_220",
        Name = "Street cam 220/112",
        Category = "Camshaft",
        Duration = 220,
        LobeSeparation = 112,
        ValveLift = 0.0095,
        MaxValveRpm = 8000,
        FrictionFactor = 1,
    },
    {
        Id = "CAM_SPORT_236",
        Name = "Sport cam 236/110",
        Category = "Camshaft",
        Duration = 236,
        LobeSeparation = 110,
        ValveLift = 0.0105,
        MaxValveRpm = 8200,
        FrictionFactor = 1.08,
    },
    {
        Id = "CAM_RACE_252",
        Name = "Race cam 252/106",
        Category = "Camshaft",
        Duration = 252,
        LobeSeparation = 106,
        ValveLift = 0.0115,
        MaxValveRpm = 8800,
        FrictionFactor = 1.18,
    },

    --INTAKES--
    {
        Id = "INT_STOCK",
        Name = "Stock intake, 60 mm throttle",
        Category = "Intake",
        ThrottleDiameter = 0.060,
        DuctDiameter = 0.060,
        RunnerLength = 0.40,
        LossCoefficient = 3.0,
        ManifoldVolume = 0.003,
        IdleBypassMaxArea = 5e-5,
    },
    {
        Id = "INT_SPORT",
        Name = "Sport intake, 66 mm throttle",
        Category = "Intake",
        ThrottleDiameter = 0.066,
        DuctDiameter = 0.070,
        RunnerLength = 0.40,
        LossCoefficient = 1.5,
        ManifoldVolume = 0.0032,
        IdleBypassMaxArea = 5e-5,
    },

    --EXHAUSTS--
    {
        Id = "EXH_STOCK",
        Name = "Stock exhaust, 50 mm",
        Category = "Exhaust",
        PipeDiameter = 0.050,
        LossCoefficient = 3.0,
    },
    {
        Id = "EXH_SPORT",
        Name = "Sport exhaust, 57 mm",
        Category = "Exhaust",
        PipeDiameter = 0.057,
        LossCoefficient = 1.6,
    },
    {
        Id = "EXH_STRAIGHT",
        Name = "Straight-through exhaust, 63 mm",
        Category = "Exhaust",
        PipeDiameter = 0.063,
        LossCoefficient = 0.8,
    },

    --FLYWHEELS--
    {
        Id = "FLY_STOCK",
        Name = "Stock flywheel",
        Category = "Flywheel",
        Inertia = 0.10,
        MaxRpm = 8500,
        Mass = 9,
    },
    {
        Id = "FLY_LIGHT",
        Name = "Lightweight flywheel",
        Category = "Flywheel",
        Inertia = 0.055,
        MaxRpm = 9500,
        Mass = 5,
    },
    --SUPERSPORT I4 600 (motorcycle family, 66 x 43.8 mm)--
    {
        Id = "BLK_I4_600_SS",
        Name = "600 supersport crankcase",
        Category = "Block",
        Layout = "Inline",
        CylinderCount = 4,
        BankAngle = 0,
        CylinderBanks = INLINE_4_BANKS,
        BoreMin = 0.0655,
        BoreMax = 0.0665, -- Plated aluminium bores: no overbore range
        DeckHeight = 0.1324,
        MaxStroke = 0.0445,
        CylinderOffsets = Inline4Offsets(0.073), -- Bore spacing (estimate)
        HeadInterface = "I4_66",
        AccessoryInertia = 0.003, -- Cam chain, starter clutch, oil pump
        Mass = 13,
    },
    {
        Id = "CRK_438_SS",
        Name = "Supersport crank, 43.8 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.0438,
        Arrangement = "Flatplane",
        PinAngles = FLATPLANE_4_PINS,
        FiringOrder = ORDER_1243,
        RodJournalDiameter = 0.033,
        Inertia = 0.008,
        MaxRpm = 16500,
        Mass = 9,
    },
    {
        Id = "PST_66_FORGED_SS",
        Name = "Forged pistons, 66 mm, dome",
        Category = "Pistons",
        Bore = 0.066,
        CompressionHeight = 0.022,
        CrownVolume = -3 * CC,
        PinDiameter = 0.016,
        MaxValveLift = 0.0095,
        MaxMeanPistonSpeed = 25,
        FrictionFactor = 1,
        Mass = 0.17,
    },
    {
        Id = "ROD_88_SS",
        Name = "Supersport rods, 88 mm",
        Category = "ConnectingRods",
        Length = 0.088,
        BigEndDiameter = 0.033,
        SmallEndDiameter = 0.016,
        MaxTensileLoad = 26000,
        Mass = 0.25,
    },
    {
        Id = "HEAD_I4_600_SS",
        Name = "600 supersport 16-valve head",
        Category = "CylinderHead",
        Interface = "I4_66",
        MinBore = 0.065,
        ChamberVolume = 11.6 * CC,
        GasketThickness = 0.0006,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.027,
        FlowCoefficient = 0.40,
        ChamberEfficiency = 1,
        Mass = 7,
    },
    {
        Id = "CAM_SS_245",
        Name = "Supersport cam 245/108",
        Category = "Camshaft",
        Duration = 245,
        LobeSeparation = 108,
        ValveLift = 0.0090,
        MaxValveRpm = 16500, -- Bucket tappets, light valves
        FrictionFactor = 1,
    },
    {
        Id = "INT_SS_ITB",
        Name = "Airbox + 4 x 40 mm throttle bodies",
        Category = "Intake",
        ThrottleDiameter = 0.080, -- Four 40 mm bores have the area of one 80 mm bore
        DuctDiameter = 0.070,
        RunnerLength = 0.16,
        LossCoefficient = 2.0,
        ManifoldVolume = 0.0006, -- Runners only; the airbox sits upstream of the throttles
        IdleBypassMaxArea = 3e-5,
    },
    {
        Id = "EXH_SS_421",
        Name = "4-2-1 supersport exhaust",
        Category = "Exhaust",
        PipeDiameter = 0.050,
        LossCoefficient = 2.0,
    },
    {
        Id = "FLY_SS_ROTOR",
        Name = "Alternator rotor + clutch",
        Category = "Flywheel",
        Inertia = 0.012, -- Reflected to the crank through the primary drive
        MaxRpm = 18000,
        Mass = 4,
    },

    --SUPERBIKE I4 1000 (motorcycle family, 77 x 53.6 mm; flat-plane or crossplane crank)--
    {
        Id = "BLK_I4_1000_SB",
        Name = "1000 hyper sport I4 crankcase",
        Category = "Block",
        Layout = "Inline",
        CylinderCount = 4,
        BankAngle = 0,
        CylinderBanks = INLINE_4_BANKS,
        CylinderOffsets = Inline4Offsets(0.083), -- Bore spacing (estimate)
        BoreMin = 0.0765,
        BoreMax = 0.0775, -- Plated aluminium bores: no overbore range
        DeckHeight = 0.1500,
        MaxStroke = 0.0545,
        HeadInterface = "I4_77",
        AccessoryInertia = 0.0035, -- Cam chain, starter clutch, oil pump
        Mass = 15,
    },
    {
        Id = "CRK_536_FLAT",
        Name = "Flat-plane crank, 53.6 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.0536,
        Arrangement = "Flatplane",
        PinAngles = FLATPLANE_4_PINS,
        FiringOrder = ORDER_1243, -- Even 180 deg firing
        RodJournalDiameter = 0.034,
        Inertia = 0.009,
        MaxRpm = 15000,
        Mass = 10,
    },
    {
        Id = "CRK_536_CROSS",
        Name = "Crossplane crank, 53.6 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.0536,
        Arrangement = "Crossplane",
        PinAngles = CROSSPLANE_4_PINS,
        FiringOrder = ORDER_1324, -- 270-180-90-180 deg firing
        RodJournalDiameter = 0.034,
        Inertia = 0.0125, -- Heavy counterweights cancel the rotating part of its rocking couple (estimate)
        MaxRpm = 14500,
        Mass = 12.5,
    },
    {
        Id = "PST_77_FORGED_SB",
        Name = "Forged pistons, 77 mm, dome",
        Category = "Pistons",
        Bore = 0.077,
        CompressionHeight = 0.021,
        CrownVolume = -4 * CC,
        PinDiameter = 0.017,
        MaxValveLift = 0.0105,
        MaxMeanPistonSpeed = 26,
        FrictionFactor = 0.65, -- Short skirts, low-tension rings, coated pins and skirts (estimate)
        Mass = 0.22,
    },
    {
        Id = "ROD_102_SB",
        Name = "Hyper Sport rods, 102 mm",
        Category = "ConnectingRods",
        Length = 0.102,
        BigEndDiameter = 0.034,
        SmallEndDiameter = 0.017,
        MaxTensileLoad = 30000,
        Mass = 0.30,
    },
    {
        Id = "HEAD_I4_1000_SB",
        Name = "1000 hyper sport 16-valve head",
        Category = "CylinderHead",
        Interface = "I4_77",
        MinBore = 0.076,
        ChamberVolume = 21.1 * CC,
        GasketThickness = 0.0006,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.032,
        FlowCoefficient = 0.40,
        ChamberEfficiency = 1.03, -- Narrow valve angle, compact chamber; less time to lose heat at high rpm (estimate)
        Mass = 8,
    },
    {
        Id = "CAM_SB_255",
        Name = "Hyper Sport cam 255/106",
        Category = "Camshaft",
        Duration = 255,
        LobeSeparation = 106,
        ValveLift = 0.0098,
        MaxValveRpm = 15000,
        FrictionFactor = 0.85, -- Coated finger followers, no water pump or alternator belt (estimate)
    },
    {
        Id = "INT_SB_ITB",
        Name = "Airbox + 4 x 46 mm throttle bodies",
        Category = "Intake",
        ThrottleDiameter = 0.092, -- Four 46 mm bores have the area of one 92 mm bore
        DuctDiameter = 0.090, -- Ram-air snout through the steering head
        RunnerLength = 0.14,
        LossCoefficient = 1.5,
        ManifoldVolume = 0.0008, -- Runners only; the airbox sits upstream of the throttles
        IdleBypassMaxArea = 4e-5,
        TuningGain = 0.10, -- Variable-length stacks in a resonant ram-air airbox (estimate)
    },
    {
        Id = "EXH_SB_421",
        Name = "4-2-1 hyper sport exhaust",
        Category = "Exhaust",
        PipeDiameter = 0.056,
        LossCoefficient = 1.8,
        TuningGain = 0.08, -- Tuned primaries and a collector valve (estimate)
    },
    {
        Id = "FLY_SB_ROTOR",
        Name = "Hyper Sport alternator rotor + clutch",
        Category = "Flywheel",
        Inertia = 0.014, -- Reflected to the crank through the primary drive
        MaxRpm = 17000,
        Mass = 4.5,
    },

    --SUPERBIKE V4 1000 (motorcycle family, 81 x 48.4 mm, 90 deg V, two-pin 180 deg crank)--
    {
        Id = "BLK_V4_1000_SB",
        Name = "1000 hyper sport 90-degree V4 crankcase",
        Category = "Block",
        Layout = "V",
        CylinderCount = 4,
        BankAngle = 90,
        CylinderBanks = table.freeze({ 1, 1, 2, 2 }), -- 1, 2 front; 3, 4 rear
        CylinderOffsets = table.freeze({ 0, 0.088, 0.021, 0.109 }), -- Rear rods sit beside the front ones on the same pins (estimate)
        BoreMin = 0.0805,
        BoreMax = 0.0815,
        DeckHeight = 0.1374,
        MaxStroke = 0.0490,
        HeadInterface = "V4_81",
        AccessoryInertia = 0.004, -- Gear-driven cams, oil and water pumps
        Mass = 17,
    },
    {
        Id = "CRK_484_V4",
        Name = "V4 two-pin crank, 48.4 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.0484,
        Arrangement = "Flatplane", -- Two pins 180 deg apart, each shared by a front and a rear rod
        PinAngles = table.freeze({ 0, 180, 0, 180 }),
        FiringOrder = ORDER_1342, -- 90-180-270-180 deg firing
        RodJournalDiameter = 0.036,
        Inertia = 0.0075, -- Short two-pin crank (estimate)
        MaxRpm = 15500,
        Mass = 8.5,
    },
    {
        Id = "PST_81_FORGED_V4",
        Name = "Forged pistons, 81 mm, dome",
        Category = "Pistons",
        Bore = 0.081,
        CompressionHeight = 0.020,
        CrownVolume = -4 * CC,
        PinDiameter = 0.018,
        MaxValveLift = 0.0110,
        MaxMeanPistonSpeed = 26,
        FrictionFactor = 0.65, -- Short skirts, low-tension rings, coated pins and skirts (estimate)
        Mass = 0.24,
    },
    {
        Id = "ROD_93_V4",
        Name = "V4 rods, 93 mm",
        Category = "ConnectingRods",
        Length = 0.093,
        BigEndDiameter = 0.036,
        SmallEndDiameter = 0.018,
        MaxTensileLoad = 30000,
        Mass = 0.30,
    },
    {
        Id = "HEAD_V4_1000_SB",
        Name = "1000 hyper sport V4 heads (pair)",
        Category = "CylinderHead",
        Interface = "V4_81",
        MinBore = 0.080,
        ChamberVolume = 20.4 * CC,
        GasketThickness = 0.0006,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.034,
        FlowCoefficient = 0.40,
        ChamberEfficiency = 1.03, -- Narrow valve angle, compact chamber; less time to lose heat at high rpm (estimate)
        Mass = 12,
    },
    {
        Id = "CAM_V4_250",
        Name = "V4 cams 250/106",
        Category = "Camshaft",
        Duration = 250,
        LobeSeparation = 106,
        ValveLift = 0.0100,
        MaxValveRpm = 15500,
        FrictionFactor = 0.9, -- Coated finger followers, but four camshafts instead of two (estimate)
    },
    {
        Id = "INT_V4_ITB",
        Name = "Airbox + 4 x 48 mm throttle bodies (in the vee)",
        Category = "Intake",
        ThrottleDiameter = 0.096, -- Four 48 mm bores have the area of one 96 mm bore
        DuctDiameter = 0.090, -- Ram-air snout through the steering head
        RunnerLength = 0.13,
        LossCoefficient = 1.5,
        ManifoldVolume = 0.0008,
        IdleBypassMaxArea = 4e-5,
        TuningGain = 0.10, -- Variable-length stacks in a resonant ram-air airbox (estimate)
    },
    {
        Id = "EXH_V4_SB",
        Name = "V4 hyper sport exhaust",
        Category = "Exhaust",
        PipeDiameter = 0.058,
        LossCoefficient = 1.9, -- Rear-bank headers wind under the seat
        TuningGain = 0.07, -- Primaries cannot all be the ideal length around the frame (estimate)
    },
    {
        Id = "FLY_V4_ROTOR",
        Name = "V4 alternator rotor + clutch",
        Category = "Flywheel",
        Inertia = 0.013,
        MaxRpm = 17000,
        Mass = 4.5,
    },

    --TURBOS-- (estimates; fictional parts, sized for the 2.0 family)
    {
        Id = "TURBO_SMALL",
        Name = "Small turbo + intercooler",
        Category = "Turbo",
        Interface = "I4_86",
        CompressorRadius = 0.023,
        PeakEfficiency = 0.74,
        PeakFlow = 0.11,
        ChokeFlow = 0.20,
        MaxShaftSpeed = 21000, -- about 200,000 rpm
        TurbineEfficiency = 0.68,
        TurbineArea = 6.0e-4,
        WastegateArea = 5.0e-4,
        RotorInertia = 2.0e-5,
        BearingDrag = 1.2e-6,
        SpringBoost = 35000,
        IntercoolerEffectiveness = 0.65,
        IntercoolerPressureLoss = 250000,
        Mass = 14,
    },
    {
        Id = "TURBO_LARGE",
        Name = "Large turbo + intercooler",
        Category = "Turbo",
        Interface = "I4_86",
        CompressorRadius = 0.029,
        PeakEfficiency = 0.76,
        PeakFlow = 0.20,
        ChokeFlow = 0.34,
        MaxShaftSpeed = 17000, -- about 160,000 rpm
        TurbineEfficiency = 0.70,
        TurbineArea = 1.0e-3,
        WastegateArea = 7.0e-4,
        RotorInertia = 4.5e-5,
        BearingDrag = 2.0e-6,
        SpringBoost = 35000,
        IntercoolerEffectiveness = 0.72,
        IntercoolerPressureLoss = 150000,
        Mass = 18,
    },
}

return ComponentConfig

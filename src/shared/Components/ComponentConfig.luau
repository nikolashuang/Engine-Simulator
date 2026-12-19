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

    --SINGLE 690 (motorcycle family, 105 x 80 mm, supermoto)--
    {
        Id = "BLK_S1_690_SM",
        Name = "690 single crankcase",
        Category = "Block",
        Layout = "Inline",
        CylinderCount = 1,
        BankAngle = 0,
        CylinderBanks = table.freeze({ 1 }),
        CylinderOffsets = table.freeze({ 0 }),
        BoreMin = 0.1045,
        BoreMax = 0.1055, -- Plated aluminium bore: no overbore range
        DeckHeight = 0.2083,
        MaxStroke = 0.0815,
        HeadInterface = "S1_105",
        AccessoryInertia = 0.0025, -- Balancer shafts, cam chain, oil pumps
        Mass = 14,
    },
    {
        Id = "CRK_80_S1",
        Name = "Single crank, 80 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.080,
        Arrangement = "Flatplane",
        PinAngles = table.freeze({ 0 }),
        FiringOrder = table.freeze({ 1 }),
        RodJournalDiameter = 0.044,
        Inertia = 0.010, -- Full-circle flywheel webs (estimate)
        MaxRpm = 9500,
        Mass = 8,
    },
    {
        Id = "PST_105_FORGED_S1",
        Name = "Forged piston, 105 mm, dome",
        Category = "Pistons",
        Bore = 0.105,
        CompressionHeight = 0.028,
        CrownVolume = -3 * CC,
        PinDiameter = 0.022,
        MaxValveLift = 0.012,
        MaxMeanPistonSpeed = 26,
        FrictionFactor = 0.8, -- One big piston has less skirt and ring area than several small ones (estimate)
        Mass = 0.45,
    },
    {
        Id = "ROD_140_S1",
        Name = "Single rod, 140 mm",
        Category = "ConnectingRods",
        Length = 0.140,
        BigEndDiameter = 0.044,
        SmallEndDiameter = 0.022,
        MaxTensileLoad = 45000,
        Mass = 0.55,
    },
    {
        Id = "HEAD_S1_690_SM",
        Name = "690 single 4-valve head",
        Category = "CylinderHead",
        Interface = "S1_105",
        MinBore = 0.104,
        ChamberVolume = 55.4 * CC,
        GasketThickness = 0.0006,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.042,
        FlowCoefficient = 0.40,
        ChamberEfficiency = 1, -- Twin plugs offset the long flame travel of a big bore (estimate)
        Mass = 6,
    },
    {
        Id = "CAM_S1_230",
        Name = "Single cams 230/108",
        Category = "Camshaft",
        Duration = 230,
        LobeSeparation = 108,
        ValveLift = 0.0110,
        MaxValveRpm = 9800, -- Heavy 42 mm valves
        FrictionFactor = 0.85,
    },
    {
        Id = "INT_S1_TB",
        Name = "Airbox + 50 mm throttle body",
        Category = "Intake",
        ThrottleDiameter = 0.050,
        DuctDiameter = 0.060,
        RunnerLength = 0.20,
        LossCoefficient = 2.0,
        ManifoldVolume = 0.0004,
        IdleBypassMaxArea = 2.5e-5,
        TuningGain = 0.10, -- Tuned airbox and intake length (estimate)
    },
    {
        Id = "EXH_S1",
        Name = "Single exhaust, under-seat silencer",
        Category = "Exhaust",
        PipeDiameter = 0.045,
        LossCoefficient = 2.0,
        TuningGain = 0.08, -- Tuned header length (estimate)
    },
    {
        Id = "FLY_S1_ROTOR",
        Name = "Single alternator rotor + clutch",
        Category = "Flywheel",
        Inertia = 0.018, -- Heavy, so one power stroke per two turns still idles smoothly (estimate)
        MaxRpm = 11000,
        Mass = 4,
    },

    --PARALLEL TWIN 700 (motorcycle family, 80 x 68.6 mm, 270 deg crank)--
    {
        Id = "BLK_P2_700_PT",
        Name = "700 parallel twin crankcase",
        Category = "Block",
        Layout = "Inline",
        CylinderCount = 2,
        BankAngle = 0,
        CylinderBanks = table.freeze({ 1, 1 }),
        CylinderOffsets = table.freeze({ 0, 0.088 }), -- Bore spacing (estimate)
        BoreMin = 0.0795,
        BoreMax = 0.0805,
        DeckHeight = 0.1766,
        MaxStroke = 0.0695,
        HeadInterface = "P2_80",
        AccessoryInertia = 0.003, -- Balancer shaft, cam chain, oil pump
        Mass = 13,
    },
    {
        Id = "CRK_686_P2",
        Name = "270-degree twin crank, 68.6 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.0686,
        Arrangement = "Crossplane", -- Pins 90 deg out of line: fires 270-450 like a 90 deg V-twin
        PinAngles = table.freeze({ 0, 270 }),
        FiringOrder = table.freeze({ 1, 2 }),
        RodJournalDiameter = 0.040,
        Inertia = 0.009,
        MaxRpm = 11000,
        Mass = 9,
    },
    {
        Id = "PST_80_FORGED_P2",
        Name = "Forged pistons, 80 mm, dome",
        Category = "Pistons",
        Bore = 0.080,
        CompressionHeight = 0.024,
        CrownVolume = -2 * CC,
        PinDiameter = 0.019,
        MaxValveLift = 0.0105,
        MaxMeanPistonSpeed = 25,
        FrictionFactor = 0.85,
        Mass = 0.28,
    },
    {
        Id = "ROD_118_P2",
        Name = "Twin rods, 118 mm",
        Category = "ConnectingRods",
        Length = 0.118,
        BigEndDiameter = 0.040,
        SmallEndDiameter = 0.019,
        MaxTensileLoad = 32000,
        Mass = 0.38,
    },
    {
        Id = "HEAD_P2_700_PT",
        Name = "700 parallel twin 8-valve head",
        Category = "CylinderHead",
        Interface = "P2_80",
        MinBore = 0.079,
        ChamberVolume = 30.3 * CC,
        GasketThickness = 0.0006,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.033,
        FlowCoefficient = 0.40,
        ChamberEfficiency = 1,
        Mass = 7,
    },
    {
        Id = "CAM_P2_235",
        Name = "Twin cams 235/108",
        Category = "Camshaft",
        Duration = 235,
        LobeSeparation = 108,
        ValveLift = 0.0095,
        MaxValveRpm = 11000,
        FrictionFactor = 0.9,
    },
    {
        Id = "INT_P2_TB",
        Name = "Airbox + 2 x 38 mm throttle bodies",
        Category = "Intake",
        ThrottleDiameter = 0.0537, -- Two 38 mm bores have the area of one 53.7 mm bore
        DuctDiameter = 0.065,
        RunnerLength = 0.18,
        LossCoefficient = 2.0,
        ManifoldVolume = 0.0005,
        IdleBypassMaxArea = 2.5e-5,
        TuningGain = 0.10, -- Tuned airbox and intake length (estimate)
    },
    {
        Id = "EXH_P2_21",
        Name = "2-into-1 twin exhaust",
        Category = "Exhaust",
        PipeDiameter = 0.045,
        LossCoefficient = 2.0,
        TuningGain = 0.04, -- Tuned header length (estimate)
    },
    {
        Id = "FLY_P2_ROTOR",
        Name = "Twin alternator rotor + clutch",
        Category = "Flywheel",
        Inertia = 0.014,
        MaxRpm = 13000,
        Mass = 4,
    },

    --V-TWIN 1000 (motorcycle family, 98 x 66 mm, 90 deg V, one shared crank pin)--
    {
        Id = "BLK_V2_1000_VT",
        Name = "1000 90-degree V-twin crankcase",
        Category = "Block",
        Layout = "V",
        CylinderCount = 2,
        BankAngle = 90,
        CylinderBanks = table.freeze({ 1, 2 }), -- 1 front, 2 rear
        CylinderOffsets = table.freeze({ 0, 0.024 }), -- Side-by-side rods on one pin (estimate)
        BoreMin = 0.0975,
        BoreMax = 0.0985,
        DeckHeight = 0.1833,
        MaxStroke = 0.0670,
        HeadInterface = "V2_98",
        AccessoryInertia = 0.0035, -- Two cam drives, oil and water pumps
        Mass = 16,
    },
    {
        Id = "CRK_66_V2",
        Name = "V-twin crank, 66 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.066,
        Arrangement = "Flatplane", -- One pin shared by both rods
        PinAngles = table.freeze({ 0, 0 }),
        FiringOrder = table.freeze({ 1, 2 }), -- 270-450 deg firing
        RodJournalDiameter = 0.042,
        Inertia = 0.011,
        MaxRpm = 11500,
        Mass = 9.5,
    },
    {
        Id = "PST_98_FORGED_V2",
        Name = "Forged pistons, 98 mm, dome",
        Category = "Pistons",
        Bore = 0.098,
        CompressionHeight = 0.026,
        CrownVolume = -3 * CC,
        PinDiameter = 0.021,
        MaxValveLift = 0.0120,
        MaxMeanPistonSpeed = 26,
        FrictionFactor = 0.75, -- Short skirts, low-tension rings (estimate)
        Mass = 0.38,
    },
    {
        Id = "ROD_124_V2",
        Name = "V-twin rods, 124 mm",
        Category = "ConnectingRods",
        Length = 0.124,
        BigEndDiameter = 0.042,
        SmallEndDiameter = 0.021,
        MaxTensileLoad = 40000,
        Mass = 0.45,
    },
    {
        Id = "HEAD_V2_1000_VT",
        Name = "1000 V-twin heads (pair)",
        Category = "CylinderHead",
        Interface = "V2_98",
        MinBore = 0.097,
        ChamberVolume = 39.5 * CC,
        GasketThickness = 0.0006,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.040,
        FlowCoefficient = 0.40,
        ChamberEfficiency = 1,
        Mass = 10,
    },
    {
        Id = "CAM_V2_235",
        Name = "V-twin cams 235/106",
        Category = "Camshaft",
        Duration = 235,
        LobeSeparation = 106,
        ValveLift = 0.0115,
        MaxValveRpm = 11500,
        FrictionFactor = 0.9,
    },
    {
        Id = "INT_V2_TB",
        Name = "Airbox + 2 x 54 mm throttle bodies",
        Category = "Intake",
        ThrottleDiameter = 0.0764, -- Two 54 mm bores have the area of one 76.4 mm bore
        DuctDiameter = 0.085,
        RunnerLength = 0.15,
        LossCoefficient = 1.6,
        ManifoldVolume = 0.0007,
        IdleBypassMaxArea = 3.5e-5,
        TuningGain = 0.10, -- Long resonant stacks in a ram-air airbox (estimate)
    },
    {
        Id = "EXH_V2_21",
        Name = "2-into-1 V-twin exhaust",
        Category = "Exhaust",
        PipeDiameter = 0.052,
        LossCoefficient = 1.9,
        TuningGain = 0.08,
    },
    {
        Id = "FLY_V2_ROTOR",
        Name = "V-twin alternator rotor + clutch",
        Category = "Flywheel",
        Inertia = 0.016,
        MaxRpm = 13000,
        Mass = 4.5,
    },

    --CP3 890 (motorcycle family, 78 x 62.1 mm, 120 deg "crossplane" triple)--
    {
        Id = "BLK_I3_890_CP",
        Name = "890 CP3 crankcase",
        Category = "Block",
        Layout = "Inline",
        CylinderCount = 3,
        BankAngle = 0,
        CylinderBanks = table.freeze({ 1, 1, 1 }),
        CylinderOffsets = table.freeze({ 0, 0.086, 0.172 }), -- Bore spacing (estimate)
        BoreMin = 0.0775,
        BoreMax = 0.0785,
        DeckHeight = 0.1573,
        MaxStroke = 0.0630,
        HeadInterface = "I3_78CP",
        AccessoryInertia = 0.003,
        Mass = 14,
    },
    {
        Id = "CRK_621_CP3",
        Name = "CP3 crank, 62.1 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.0621,
        Arrangement = "Crossplane", -- Pins 120 deg apart
        PinAngles = table.freeze({ 0, 240, 120 }),
        FiringOrder = table.freeze({ 1, 3, 2 }), -- Even 240 deg firing
        RodJournalDiameter = 0.036,
        Inertia = 0.010, -- Heavy webs for a lazy, torquey feel (estimate)
        MaxRpm = 12000,
        Mass = 9,
    },
    {
        Id = "PST_78_FORGED_CP3",
        Name = "Forged pistons, 78 mm, CP3",
        Category = "Pistons",
        Bore = 0.078,
        CompressionHeight = 0.022,
        CrownVolume = -2 * CC,
        PinDiameter = 0.018,
        MaxValveLift = 0.0100,
        MaxMeanPistonSpeed = 25,
        FrictionFactor = 0.8,
        Mass = 0.24,
    },
    {
        Id = "ROD_104_CP3",
        Name = "CP3 rods, 104 mm",
        Category = "ConnectingRods",
        Length = 0.104,
        BigEndDiameter = 0.036,
        SmallEndDiameter = 0.018,
        MaxTensileLoad = 30000,
        Mass = 0.32,
    },
    {
        Id = "HEAD_I3_890_CP",
        Name = "890 CP3 12-valve head",
        Category = "CylinderHead",
        Interface = "I3_78CP",
        MinBore = 0.077,
        ChamberVolume = 26.0 * CC,
        GasketThickness = 0.0006,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.031,
        FlowCoefficient = 0.40,
        ChamberEfficiency = 1,
        Mass = 7.5,
    },
    {
        Id = "CAM_CP3_235",
        Name = "CP3 cams 235/108",
        Category = "Camshaft",
        Duration = 235,
        LobeSeparation = 108,
        ValveLift = 0.0092,
        MaxValveRpm = 12000,
        FrictionFactor = 0.9,
    },
    {
        Id = "INT_CP3_TB",
        Name = "Airbox + 3 x 41 mm throttle bodies",
        Category = "Intake",
        ThrottleDiameter = 0.071, -- Three 41 mm bores have the area of one 71 mm bore
        DuctDiameter = 0.075,
        RunnerLength = 0.17,
        LossCoefficient = 1.8,
        ManifoldVolume = 0.0006,
        IdleBypassMaxArea = 3e-5,
        TuningGain = 0.10, -- Tuned airbox and intake length (estimate)
    },
    {
        Id = "EXH_CP3_31",
        Name = "3-into-1 CP3 exhaust",
        Category = "Exhaust",
        PipeDiameter = 0.050,
        LossCoefficient = 1.9,
        TuningGain = 0.08, -- Tuned header length (estimate)
    },
    {
        Id = "FLY_CP3_ROTOR",
        Name = "CP3 alternator rotor + clutch",
        Category = "Flywheel",
        Inertia = 0.013,
        MaxRpm = 14000,
        Mass = 4,
    },

    --INLINE TRIPLE 765 (motorcycle family, 78 x 53.4 mm, 120 deg crank, short-stroke screamer)--
    {
        Id = "BLK_I3_765_TR",
        Name = "765 triple crankcase",
        Category = "Block",
        Layout = "Inline",
        CylinderCount = 3,
        BankAngle = 0,
        CylinderBanks = table.freeze({ 1, 1, 1 }),
        CylinderOffsets = table.freeze({ 0, 0.086, 0.172 }), -- Bore spacing (estimate)
        BoreMin = 0.0775,
        BoreMax = 0.0785,
        DeckHeight = 0.1480,
        MaxStroke = 0.0545,
        HeadInterface = "I3_78",
        AccessoryInertia = 0.003,
        Mass = 13,
    },
    {
        Id = "CRK_534_I3",
        Name = "Triple crank, 53.4 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.0534,
        Arrangement = "Crossplane", -- Pins 120 deg apart
        PinAngles = table.freeze({ 0, 120, 240 }),
        FiringOrder = table.freeze({ 1, 2, 3 }), -- Even 240 deg firing
        RodJournalDiameter = 0.034,
        Inertia = 0.008,
        MaxRpm = 14000,
        Mass = 8,
    },
    {
        Id = "PST_78_FORGED_I3",
        Name = "Forged pistons, 78 mm, triple",
        Category = "Pistons",
        Bore = 0.078,
        CompressionHeight = 0.021,
        CrownVolume = -3 * CC,
        PinDiameter = 0.017,
        MaxValveLift = 0.0105,
        MaxMeanPistonSpeed = 26,
        FrictionFactor = 0.7, -- Short skirts, low-tension rings (estimate)
        Mass = 0.22,
    },
    {
        Id = "ROD_100_I3",
        Name = "Triple rods, 100 mm",
        Category = "ConnectingRods",
        Length = 0.100,
        BigEndDiameter = 0.034,
        SmallEndDiameter = 0.017,
        MaxTensileLoad = 30000,
        Mass = 0.29,
    },
    {
        Id = "HEAD_I3_765_TR",
        Name = "765 triple 12-valve head",
        Category = "CylinderHead",
        Interface = "I3_78",
        MinBore = 0.077,
        ChamberVolume = 21.4 * CC,
        GasketThickness = 0.0006,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.031,
        FlowCoefficient = 0.40,
        ChamberEfficiency = 1.02,
        Mass = 7,
    },
    {
        Id = "CAM_I3_248",
        Name = "Triple cams 248/106",
        Category = "Camshaft",
        Duration = 248,
        LobeSeparation = 106,
        ValveLift = 0.0100,
        MaxValveRpm = 14000,
        FrictionFactor = 0.85,
    },
    {
        Id = "INT_I3_ITB",
        Name = "Airbox + 3 x 44 mm throttle bodies",
        Category = "Intake",
        ThrottleDiameter = 0.0762, -- Three 44 mm bores have the area of one 76.2 mm bore
        DuctDiameter = 0.080,
        RunnerLength = 0.15,
        LossCoefficient = 1.6,
        ManifoldVolume = 0.0006,
        IdleBypassMaxArea = 3e-5,
        TuningGain = 0.10, -- Tuned stacks in a ram-air airbox (estimate)
    },
    {
        Id = "EXH_I3_31",
        Name = "3-into-1 triple exhaust",
        Category = "Exhaust",
        PipeDiameter = 0.050,
        LossCoefficient = 1.8,
        TuningGain = 0.06,
    },
    {
        Id = "FLY_I3_ROTOR",
        Name = "Triple alternator rotor + clutch",
        Category = "Flywheel",
        Inertia = 0.012,
        MaxRpm = 15000,
        Mass = 4,
    },
}

return ComponentConfig

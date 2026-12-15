--!strict

--[[
    Engine parts catalogue. Every part is fictional and every number is a representative
    (estimate), not a real product specification. Ids are permanent: saved builds and player
    inventories reference them, so never rename or reuse one; add a new part instead.
]]

local ComponentTypes = require("./ComponentTypes")

type ComponentDefinition = ComponentTypes.ComponentDefinition

local CC = 1e-6 -- m^3 per cubic centimetre

local ComponentConfig: { ComponentDefinition } = {
    --BLOCKS--
    {
        Id = "BLK_I4_IRON_86",
        Name = "Iron I4 block",
        Category = "Block",
        Layout = "Inline",
        CylinderCount = 4,
        BoreMin = 0.0855,
        BoreMax = 0.0875, -- Thick iron walls allow a 1.5 mm overbore
        DeckHeight = 0.2205,
        MaxStroke = 0.092,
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
        BoreMin = 0.0855,
        BoreMax = 0.0865, -- Thin liners: 0.5 mm overbore at most
        DeckHeight = 0.2205,
        MaxStroke = 0.088,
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
        BoreMin = 0.0655,
        BoreMax = 0.0665, -- Plated aluminium bores: no overbore range
        DeckHeight = 0.1324,
        MaxStroke = 0.0445,
        HeadInterface = "I4_66",
        AccessoryInertia = 0.003, -- Cam chain, starter clutch, oil pump
        Mass = 13,
    },
    {
        Id = "CRK_438_SS",
        Name = "Supersport crank, 43.8 mm stroke",
        Category = "Crankshaft",
        Stroke = 0.0438,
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
}

return ComponentConfig

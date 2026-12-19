--!strict

--[[
    The 2.0 car engine family and the test hatchback, kept only for tests. The game is motorcycles only (Nikolas,
    2026-12-19): these parts and presets are not in the player catalogue. They stay as the
    calibration baseline beside the hand-written reference engine (ReferenceEngineConfig), and they
    are the only engines with a turbo, so the turbo model keeps its tests.
]]

local ComponentTypes = require("../src/shared/Components/ComponentTypes")
local ComponentConfig = require("../src/shared/Components/ComponentConfig")
local ComponentRegistry = require("../src/shared/Components/ComponentRegistry")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local VehicleTypes = require("../src/shared/Simulation/Vehicle/VehicleTypes")
local GearingConfig = require("../src/shared/Vehicle/GearingConfig")

type ComponentDefinition = ComponentTypes.ComponentDefinition
type EngineAssembly = EngineTypes.EngineAssembly
type VehicleConfiguration = VehicleTypes.VehicleConfiguration

local CC = 1e-6 -- m^3 per cubic centimetre

local INLINE_4_BANKS = table.freeze({ 1, 1, 1, 1 })
local FLATPLANE_4_PINS = table.freeze({ 0, 180, 180, 0 })
local ORDER_1342 = table.freeze({ 1, 3, 4, 2 })

local function Inline4Offsets(spacing: number): { number }
    return table.freeze({ 0, spacing, 2 * spacing, 3 * spacing })
end

local CarFixtures = {}

CarFixtures.Parts = {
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
} :: { ComponentDefinition }

-- The player catalogue plus this family
local everything = table.clone(ComponentConfig)
for _, definition in CarFixtures.Parts do
    table.insert(everything, definition)
end
CarFixtures.Registry = ComponentRegistry.Build(everything)

CarFixtures.Presets = table.freeze({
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
})

CarFixtures.PRESET_ORDER = table.freeze({ "Stock", "Street", "Track", "Stroker", "Turbo" })

-- The 1D test car: front-wheel drive, for the car code paths VehicleSimulator still has
CarFixtures.Hatchback = {
    Name = "Test hatchback",
    Kind = "Car",
    Mass = 1250, -- kg with driver
    WheelRadius = 0.31, -- m, 205/55 R16 class tyre
    WheelInertia = 4.0, -- kg*m^2, four wheels and tyres
    DragArea = 0.67, -- m^2, Cd 0.32 x 2.1 m^2
    RadiatorConductance = 2200, -- W/K at 30 m/s (estimate: rejects about 200 kW at 90 K over ambient)
    RollingResistance = 0.012,
    Wheelbase = 2.6,
    CgHeight = 0.55,
    StaticRearFraction = 0.40, -- Front-heavy front-wheel-drive layout
    DrivenAxle = "Front",
    TireFriction = 1.0,
    TireSlipPeak = 0.10, -- (estimate, road tyre)
    TireSlidingFactor = 0.75, -- (estimate)
    LiftAreaFront = 0.06, -- m^2 (estimate: mild lift, typical of a hatchback body)
    LiftAreaRear = 0.04, -- m^2 (estimate)
    Brakes = {
        MaxForce = 16000, -- N (estimate: about 1.3 g, enough to lock the wheels without ABS)
        FrontFraction = 0.70, -- (estimate)
        Abs = true,
    },
    Drivetrain = {
        GearRatios = { 3.40, 2.05, 1.40, 1.07, 0.87, 0.73 },
        FinalDriveRatio = 4.10,
        Efficiency = 0.90,
        ClutchMaxTorque = 300,
        ClutchEngageStartRpm = 1500, -- Above every car preset idle, so it never creeps
        ClutchEngageFullRpm = 3000,
        ClutchReleaseRpm = 1250,
        ShiftTime = 0.30,
        RevMatchDownshifts = true, -- Heel-and-toe
        RevMatchMaxTime = 0.6, -- (estimate)
        ClutchHeatCapacity = 1400, -- J/K (estimate: about 3 kg of flywheel face and pressure plate)
        ClutchCooling = 10, -- W/K (estimate: dry clutch in a bell housing)
        ClutchFadeStartTemperature = 523.15, -- 250 C (estimate, organic facing)
        ClutchFadeFullTemperature = 673.15, -- 400 C (estimate)
        ClutchFadeMinFactor = 0.6, -- (estimate)
    },
} :: VehicleConfiguration

CarFixtures.HatchbackGearing = {
    Gearsets = {
        { Id = "CAR_STOCK_6", Name = "Stock 6-speed", GearRatios = { 3.40, 2.05, 1.40, 1.07, 0.87, 0.73 } },
        { Id = "CAR_CLOSE_6", Name = "Close-ratio 6-speed", GearRatios = { 3.15, 2.25, 1.72, 1.38, 1.14, 0.96 } },
        { Id = "CAR_LONG_5", Name = "Long 5-speed", GearRatios = { 3.55, 1.96, 1.30, 0.97, 0.76 } },
    },
    FinalDrives = {
        { Id = "FD_3_55", Name = "3.55", Ratio = 3.55 },
        { Id = "FD_3_94", Name = "3.94", Ratio = 3.94 },
        { Id = "FD_4_10", Name = "4.10 (stock)", Ratio = 4.10 },
        { Id = "FD_4_44", Name = "4.44", Ratio = 4.44 },
        { Id = "FD_4_77", Name = "4.77", Ratio = 4.77 },
    },
} :: GearingConfig.GearingOptions

return CarFixtures

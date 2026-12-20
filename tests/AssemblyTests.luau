--!strict

local TestRunner = require("./TestRunner")
local CarFixtures = require("./CarFixtures")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local EngineGeometry = require("../src/shared/Simulation/Engine/EngineGeometry")
local EngineValidation = require("../src/shared/Simulation/Engine/EngineValidation")
local EnginePerformance = require("../src/shared/Simulation/Engine/EnginePerformance")
local EngineDyno = require("../src/shared/Simulation/Engine/EngineDyno")
local EngineSimulator = require("../src/shared/Simulation/Engine/EngineSimulator")
local ComponentTypes = require("../src/shared/Components/ComponentTypes")
local ComponentConfig = require("../src/shared/Components/ComponentConfig")
local ComponentRegistry = require("../src/shared/Components/ComponentRegistry")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local ReferenceEngineConfig = require("../src/shared/Engine/ReferenceEngineConfig")

-- Builds with the car family available too (tests/CarFixtures)
local function Build(assembly: any, registry: any?): any
    return EngineAssembly.Build(assembly, registry or CarFixtures.Registry)
end


local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

type EngineAssembly = EngineTypes.EngineAssembly
type AssemblyResult = EngineTypes.AssemblyResult

local Presets = setmetatable(table.clone(CarFixtures.Presets) :: any, { __index = AssemblyConfig.Presets })
local stock = Presets.Stock
local CC = 1e-6

local function Swap(assembly: EngineAssembly, category: ComponentTypes.ComponentCategory, id: string): EngineAssembly
    return EngineAssembly.ReplacePart(assembly, category, id)
end

local function ExpectIssue(result: AssemblyResult, code: string, outcome: EngineTypes.AssemblyOutcome)
    ExpectTrue(EngineAssembly.HasIssue(result, code), `expected issue {code}, got outcome {result.Outcome}`)
    ExpectEqual(result.Outcome, outcome, "outcome")
    if outcome == "CannotAssemble" then
        ExpectTrue(result.Config == nil, "no config should be produced")
    else
        ExpectTrue(result.Config ~= nil, "config should be produced")
    end
end

-- Catalogue plus test-only parts derived from real ones
local function RegistryWith(id: string, baseId: string, changes: { [string]: any }): ComponentRegistry.Registry
    local definitions = table.clone(ComponentConfig)
    for _, definition in CarFixtures.Parts do
        table.insert(definitions, definition)
    end
    local part = table.clone(ComponentRegistry.Get(CarFixtures.Registry, baseId) :: any)
    part.Id = id
    for key, value in changes do
        part[key] = value
    end
    table.insert(definitions, part :: ComponentTypes.ComponentDefinition)
    return ComponentRegistry.Build(definitions)
end

local function Config(assembly: EngineAssembly): EngineTypes.EngineConfiguration
    local result = Build(assembly)
    assert(result.Config, `{assembly.Name} did not build: {result.Outcome}`)
    return result.Config
end

local function TorqueAt(config: EngineTypes.EngineConfiguration, rpm: number): number
    return EnginePerformance.Evaluate(config, {
        Rpm = rpm,
        ManifoldPressure = 101325,
        AmbientPressure = 101325,
        IntakeTemperature = 298.15,
        Lambda = 0.88,
    }).Torque
end

local function TimeToRpm(config: EngineTypes.EngineConfiguration, fromRpm: number, toRpm: number): number
    local state = EngineSimulator.NewState(config)
    state.AngularVelocity = fromRpm * math.pi / 30
    state.ManifoldPressure = 101325
    local input = EngineSimulator.NewInput()
    input.IgnitionOn = true
    input.Throttle = 1
    while state.AngularVelocity * 30 / math.pi < toRpm and state.Time < 5 do
        EngineSimulator.Step(config, state, input, EngineSimulator.FIXED_DT)
    end
    return state.Time
end

return function(test: TestRunner.TestContext)
    --PRESETS--

    test.Case("every preset assembles with no problems", function()
        for _, key in AssemblyConfig.PRESET_ORDER do
            local result = Build(Presets[key])
            ExpectEqual(result.Outcome, "Compatible", `{key} outcome`)
            local config = result.Config :: EngineTypes.EngineConfiguration
            ExpectTrue(EngineValidation.Validate(config).IsValid, `{key} config invalid`)
        end
    end)

    test.Case("every preset is in exactly one bike class", function()
        local seen = {}
        for _, class in AssemblyConfig.CLASSES do
            ExpectTrue(#class.Presets > 0, `{class.Id} is empty`)
            for _, key in class.Presets do
                ExpectTrue((AssemblyConfig.Presets :: any)[key] ~= nil, `{class.Id} lists unknown preset {key}`)
                ExpectTrue(not seen[key], `{key} is in two classes`)
                seen[key] = true
            end
        end
        for _, key in AssemblyConfig.PRESET_ORDER do
            ExpectTrue(seen[key], `{key} has no class`)
        end
    end)

    test.Case("building is deterministic", function()
        local a = EngineDyno.RunSweep(Config(Presets.Track))
        local b = EngineDyno.RunSweep(Config(Presets.Track))
        ExpectEqual(a.PeakPower, b.PeakPower)
        ExpectEqual(a.PeakTorque, b.PeakTorque)
    end)

    test.Case("stock parts reproduce the reference geometry", function()
        local result = Build(stock)
        local derived = result.Derived :: EngineTypes.AssemblyDerived
        local reference = ReferenceEngineConfig.Inline4_2000
        ExpectNear(derived.Displacement, EngineGeometry.GetDisplacement(reference))
        ExpectNear(derived.DeckClearance, 0.0005, 1e-9)
        ExpectNear(derived.PistonToHeadClearance, 0.0012, 1e-9)
        ExpectNear(derived.CompressionRatio, 10.5, 1e-3)
    end)

    test.Case("compression ratio by hand: domed pistons", function()
        -- Vc = 45.6 + A * 0.7 mm + A * 0.5 mm - 5 cc, A = pi/4 * 86^2 mm^2
        local area = math.pi / 4 * 0.086 ^ 2
        local clearance = 45.6 * CC + area * 0.0012 - 5 * CC
        local swept = area * 0.086
        local derived = Build(Presets.Track).Derived :: EngineTypes.AssemblyDerived
        ExpectNear(derived.ClearanceVolume, clearance, 1e-9)
        ExpectNear(derived.CompressionRatio, (swept + clearance) / clearance, 1e-9)
        ExpectTrue(derived.CompressionRatio > 11.4 and derived.CompressionRatio < 11.6)
    end)

    test.Case("power is still torque times angular velocity", function()
        local dyno = EngineDyno.RunSweep(Config(Presets.Stroker))
        for _, row in dyno.Rows do
            ExpectNear(row.Power, row.Torque * row.AngularVelocity, 1e-9)
        end
    end)

    --CANNOT ASSEMBLE--

    test.Case("missing and unknown parts", function()
        local missing = Swap(stock, "Camshaft", "CAM_STREET_220");
        (missing.Parts :: any).Camshaft = nil
        ExpectIssue(Build(missing), "MISSING_PART", "CannotAssemble")
        ExpectIssue(Build(Swap(stock, "Camshaft", "CRK_86_CAST")), "UNKNOWN_PART", "CannotAssemble")
    end)

    test.Case("head from another engine family does not bolt on", function()
        local registry = RegistryWith("HEAD_TEST_V6", "HEAD_I4_16V_STD", { Interface = "V6_93" })
        ExpectIssue(Build(Swap(stock, "CylinderHead", "HEAD_TEST_V6"), registry), "HEAD_DOES_NOT_FIT_BLOCK", "CannotAssemble")
    end)

    test.Case("overbore pistons do not fit the thin-liner block", function()
        local build = Swap(Swap(stock, "Block", "BLK_I4_ALU_86"), "Pistons", "PST_87_CAST")
        ExpectIssue(Build(build), "BORE_OUTSIDE_BLOCK_RANGE", "CannotAssemble")
        -- The same pistons fit the iron block
        ExpectEqual(Build(Swap(stock, "Pistons", "PST_87_CAST")).Outcome ~= "CannotAssemble", true)
    end)

    test.Case("big valves need a big enough bore", function()
        local registry = RegistryWith("PST_TEST_855", "PST_86_CAST", { Bore = 0.0855 })
        local fits = Swap(Swap(stock, "Pistons", "PST_TEST_855"), "CylinderHead", "HEAD_I4_16V_PORTED")
        ExpectTrue(Build(fits, registry).Outcome ~= "CannotAssemble")
        local tooSmall = RegistryWith("PST_TEST_85", "PST_86_CAST", { Bore = 0.085 })
        local result = Build(Swap(Swap(stock, "Pistons", "PST_TEST_85"), "CylinderHead", "HEAD_I4_16V_PORTED"), tooSmall)
        ExpectTrue(EngineAssembly.HasIssue(result, "VALVES_HIT_CYLINDER_WALL"))
    end)

    test.Case("stroker crank does not clear the aluminium block", function()
        local build = Swap(Presets.Stroker, "Block", "BLK_I4_ALU_86")
        ExpectIssue(Build(build), "STROKE_TOO_LONG_FOR_BLOCK", "CannotAssemble")
    end)

    test.Case("rod must match crank journal and piston pin", function()
        local registry = RegistryWith("ROD_TEST_BIG_END", "ROD_145_STEEL", { BigEndDiameter = 0.048 })
        ExpectIssue(Build(Swap(stock, "ConnectingRods", "ROD_TEST_BIG_END"), registry), "ROD_DOES_NOT_FIT_CRANK", "CannotAssemble")
        local pinRegistry = RegistryWith("ROD_TEST_PIN", "ROD_145_STEEL", { SmallEndDiameter = 0.022 })
        ExpectIssue(Build(Swap(stock, "ConnectingRods", "ROD_TEST_PIN"), pinRegistry), "ROD_DOES_NOT_FIT_PISTON", "CannotAssemble")
    end)

    test.Case("race cam lift hits cast pistons", function()
        ExpectIssue(Build(Swap(stock, "Camshaft", "CAM_RACE_252")), "VALVE_HITS_PISTON", "CannotAssemble")
    end)

    test.Case("stroker crank with standard pistons pushes them into the head", function()
        local result = Build(Swap(stock, "Crankshaft", "CRK_92_FORGED"))
        ExpectIssue(result, "PISTON_HITS_HEAD", "CannotAssemble")
        local derived = result.Derived :: EngineTypes.AssemblyDerived
        -- 0.2205 - (0.046 + 0.145 + 0.032) = -2.5 mm, plus 0.7 mm gasket
        ExpectNear(derived.PistonToHeadClearance, -0.0018, 1e-9)
    end)

    --UNRELIABLE--

    test.Case("rev limit past the weakest part names that part", function()
        local result = Build(EngineAssembly.WithSettings(stock, 800, 8000))
        ExpectIssue(result, "REV_LIMIT_ABOVE_PART_RATING", "Unreliable")
        local derived = result.Derived :: EngineTypes.AssemblyDerived
        ExpectEqual(derived.MechanicalLimitedBy, "Cast crank, 86 mm stroke")
        ExpectTrue(not EngineAssembly.HasIssue(result, "REV_LIMIT_ABOVE_MECHANICAL"), "duplicate validation issue")
    end)

    test.Case("rod load limit by hand", function()
        -- m = 0.38 + 0.55 / 3, r = 0.043, F = m r w^2 (1 + r / L) = 22000 N
        local mass = 0.38 + 0.55 / 3
        local omega = math.sqrt(22000 / (mass * 0.043 * (1 + 0.043 / 0.145)))
        local derived = Build(stock).Derived :: EngineTypes.AssemblyDerived
        ExpectNear(derived.RodLoadLimitRpm, omega * 30 / math.pi, 1e-9)
        ExpectTrue(derived.RodLoadLimitRpm > 7900 and derived.RodLoadLimitRpm < 8100)
    end)

    test.Case("piston speed past the piston rating is unreliable", function()
        local result = Build(EngineAssembly.WithSettings(stock, 800, 7500))
        ExpectIssue(result, "PISTON_SPEED_AT_REV_LIMIT", "Unreliable")
    end)

    --POOR PERFORMANCE--

    test.Case("race cam below its power band", function()
        local build = EngineAssembly.WithSettings(Presets.Track, 1100, 7000)
        ExpectIssue(Build(build), "CAM_PEAK_ABOVE_REV_LIMIT", "PoorPerformance")
    end)

    test.Case("8-valve head chokes at a high rev limit", function()
        local build = Swap(stock, "CylinderHead", "HEAD_I4_8V")
        ExpectIssue(Build(build), "HEAD_FLOW_LIMITED", "PoorPerformance")
    end)

    test.Case("worst outcome wins", function()
        ExpectEqual(EngineAssembly.GetWorstOutcome({}), "Compatible")
        ExpectEqual(EngineAssembly.GetWorstOutcome({
            { Code = "A", Outcome = "PoorPerformance", Field = "", Message = "" },
            { Code = "B", Outcome = "Unreliable", Field = "", Message = "" },
            { Code = "C", Outcome = "Compatible", Field = "", Message = "" },
        }), "Unreliable")
    end)

    test.Case("replacing a part leaves the original build untouched", function()
        local swapped = Swap(stock, "Flywheel", "FLY_LIGHT")
        ExpectEqual(swapped.Parts.Flywheel, "FLY_LIGHT")
        ExpectEqual(stock.Parts.Flywheel, "FLY_STOCK")
        ExpectEqual(swapped.Parts.Block, stock.Parts.Block)
    end)

    --TRADE-OFFS--

    test.Case("lighter flywheel revs up faster with the same peak power", function()
        local heavy = Config(stock)
        local light = Config(Swap(stock, "Flywheel", "FLY_LIGHT"))
        ExpectNear(EngineSimulator.GetRotationalInertia(heavy) - EngineSimulator.GetRotationalInertia(light), 0.045, 1e-9)
        ExpectTrue(TimeToRpm(light, 2000, 6500) < 0.8 * TimeToRpm(heavy, 2000, 6500))
        ExpectNear(EngineDyno.RunSweep(light).PeakPower, EngineDyno.RunSweep(heavy).PeakPower)
    end)

    test.Case("race cam trades low-end torque for top-end power", function()
        local base = Swap(Swap(stock, "Pistons", "PST_86_FORGED_HC"), "ConnectingRods", "ROD_145_FORGED_H")
        local street = Config(EngineAssembly.WithSettings(Swap(Swap(base, "Crankshaft", "CRK_86_FORGED"), "Camshaft", "CAM_STREET_220"), 800, 8500))
        local race = Config(EngineAssembly.WithSettings(Swap(Swap(base, "Crankshaft", "CRK_86_FORGED"), "Camshaft", "CAM_RACE_252"), 800, 8500))
        ExpectTrue(TorqueAt(race, 2500) < TorqueAt(street, 2500), "race cam should be weaker low down")
        ExpectTrue(TorqueAt(race, 8000) > TorqueAt(street, 8000), "race cam should be stronger up top")
    end)

    test.Case("stroker adds displacement, low-end torque and piston speed", function()
        local stroker = Build(Presets.Stroker)
        local baseline = Build(Swap(Swap(Swap(Presets.Stroker, "Crankshaft", "CRK_86_FORGED"), "Pistons", "PST_86_FORGED_HC"), "Camshaft", "CAM_SPORT_236"))
        local strokerDerived = stroker.Derived :: EngineTypes.AssemblyDerived
        local baselineDerived = baseline.Derived :: EngineTypes.AssemblyDerived
        ExpectTrue(strokerDerived.Displacement > 1.08 * baselineDerived.Displacement)
        ExpectTrue(TorqueAt(stroker.Config :: any, 3000) > TorqueAt(baseline.Config :: any, 3000))
        ExpectTrue(EngineGeometry.GetMeanPistonSpeed(strokerDerived.Stroke, 7000) > EngineGeometry.GetMeanPistonSpeed(baselineDerived.Stroke, 7000))
    end)

    test.Case("freer exhaust makes more power through lower backpressure", function()
        local restricted = Config(stock)
        local free = Config(Swap(stock, "Exhaust", "EXH_STRAIGHT"))
        ExpectTrue(EngineDyno.RunSweep(free).PeakPower > EngineDyno.RunSweep(restricted).PeakPower)
        local restrictedPoint = EnginePerformance.Evaluate(restricted, { Rpm = 6500, ManifoldPressure = 101325, AmbientPressure = 101325, IntakeTemperature = 298.15, Lambda = 0.88 })
        local freePoint = EnginePerformance.Evaluate(free, { Rpm = 6500, ManifoldPressure = 101325, AmbientPressure = 101325, IntakeTemperature = 298.15, Lambda = 0.88 })
        ExpectTrue(freePoint.PumpingMep < restrictedPoint.PumpingMep)
        ExpectTrue(restrictedPoint.ExhaustPressure > 101325)
    end)

    test.Case("presets start and idle at their target speed", function()
        for _, key in AssemblyConfig.PRESET_ORDER do
            local config = Config(Presets[key])
            local state = EngineSimulator.NewState(config)
            local input = EngineSimulator.NewInput()
            input.IgnitionOn = true
            input.StarterEngaged = true
            EngineSimulator.Advance(config, state, input, 0.5)
            input.StarterEngaged = false
            for _ = 1, 8 do
                EngineSimulator.Advance(config, state, input, 2)
            end
            ExpectTrue(state.IsRunning, `{key} stalled`)
            ExpectNear(state.Rpm, config.Limits.IdleRpm, 0.05, `{key} idle`)
        end
    end)
end

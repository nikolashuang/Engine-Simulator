--!strict

local TestRunner = require("./TestRunner")
local CarFixtures = require("./CarFixtures")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineKnock = require("../src/shared/Simulation/Engine/EngineKnock")
local EngineEcu = require("../src/shared/Simulation/Engine/EngineEcu")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local EngineDyno = require("../src/shared/Simulation/Engine/EngineDyno")
local EnginePerformance = require("../src/shared/Simulation/Engine/EnginePerformance")
local EngineSimulator = require("../src/shared/Simulation/Engine/EngineSimulator")
local Interpolation = require("../src/shared/Utilities/Interpolation")
local FuelConfig = require("../src/shared/Engine/FuelConfig")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local ReferenceEngineConfig = require("../src/shared/Engine/ReferenceEngineConfig")
local DynoRequest = require("../src/shared/Simulation/Dyno/DynoRequest")

type EngineAssembly = EngineTypes.EngineAssembly
type EngineConfiguration = EngineTypes.EngineConfiguration
type EcuTune = EngineTypes.EcuTune

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local reference = ReferenceEngineConfig.Inline4_2000
local DT = EngineSimulator.FIXED_DT
local AMBIENT = 101325
local INTAKE = 298.15

-- Builds with the car family available too (tests/CarFixtures)
local function BuildAssembly(assembly: any): any
    return EngineAssembly.Build(assembly, CarFixtures.Registry)
end

local function Preset(name: string): EngineAssembly
    return ((CarFixtures.Presets :: any)[name] or (AssemblyConfig.Presets :: any)[name]) :: EngineAssembly
end

local function Tune(changes: { [string]: any }): EcuTune
    local tune = table.clone(EngineEcu.DEFAULT_TUNE) :: any
    for key, value in changes do
        tune[key] = value
    end
    return tune :: EcuTune
end

local function Build(preset: string, changes: { [string]: any }): EngineConfiguration
    local result = BuildAssembly(EngineAssembly.WithTune(Preset(preset), Tune(changes)))
    assert(result.Config, `{preset} did not build`)
    return result.Config
end

local function WotPoint(rpm: number, lambda: number, spark: number?, knockControl: boolean?): EngineTypes.OperatingPoint
    return {
        Rpm = rpm,
        ManifoldPressure = AMBIENT,
        AmbientPressure = AMBIENT,
        IntakeTemperature = INTAKE,
        Lambda = lambda,
        SparkAdvance = spark,
        KnockControl = knockControl,
    }
end

local function PeakPower(config: EngineConfiguration): number
    return EngineDyno.RunSweep(config).PeakPower
end

return function(test: TestRunner.TestContext)
    --TABLES--

    test.Case("bilinear table lookup interpolates and clamps", function()
        local xAxis = { 0, 10 }
        local yAxis = { 0, 1 }
        local values = { { 0, 10 }, { 100, 110 } }
        ExpectNear(Interpolation.EvaluateTable(xAxis, yAxis, values, 5, 0.5), 55)
        ExpectNear(Interpolation.EvaluateTable(xAxis, yAxis, values, -5, 0), 0)
        ExpectNear(Interpolation.EvaluateTable(xAxis, yAxis, values, 20, 2), 110)
        ExpectTrue(Interpolation.IsAxisValid({ 0, 1, 2 }))
        ExpectTrue(not Interpolation.IsAxisValid({ 0, 2, 1 }))
    end)

    --SPARK AND KNOCK--

    test.Case("MBT advance grows with speed and at lower load", function()
        ExpectTrue(EngineKnock.GetMbtAdvance(reference, 6000, 1) > EngineKnock.GetMbtAdvance(reference, 2000, 1))
        ExpectTrue(EngineKnock.GetMbtAdvance(reference, 3000, 0.4) > EngineKnock.GetMbtAdvance(reference, 3000, 1))
        ExpectEqual(EngineKnock.GetMbtAdvance(reference, 30000, 0.2), reference.Combustion.Spark.MbtMax)
    end)

    test.Case("firing away from MBT costs torque either way", function()
        local mbt = EnginePerformance.Evaluate(reference, WotPoint(4000, 0.88))
        local retarded = EnginePerformance.Evaluate(reference, WotPoint(4000, 0.88, mbt.MbtAdvance - 10, true))
        local advanced = EnginePerformance.Evaluate(reference, WotPoint(4000, 0.88, mbt.MbtAdvance + 3, false))
        ExpectTrue(retarded.Torque < mbt.Torque)
        ExpectTrue(advanced.Torque < mbt.Torque)
        ExpectEqual(retarded.KnockIntensity, 0)
    end)

    test.Case("knock limit falls with compression, boost and heat, rises with octane and enrichment", function()
        local base = EngineKnock.GetKnockLimitAdvance(reference, 3000, 1, 1, INTAKE)
        local highCompression = table.clone(reference)
        highCompression.CompressionRatio += 1
        local race = table.clone(reference)
        race.Fuel = FuelConfig.Race100
        ExpectTrue(EngineKnock.GetKnockLimitAdvance(highCompression, 3000, 1, 1, INTAKE) < base)
        ExpectTrue(EngineKnock.GetKnockLimitAdvance(reference, 3000, 1.5, 1, INTAKE) < base)
        ExpectTrue(EngineKnock.GetKnockLimitAdvance(reference, 3000, 1, 1, INTAKE + 30) < base)
        ExpectTrue(EngineKnock.GetKnockLimitAdvance(race, 3000, 1, 1, INTAKE) > base)
        ExpectTrue(EngineKnock.GetKnockLimitAdvance(reference, 3000, 1, 0.85, INTAKE) > base)
        ExpectTrue(EngineKnock.GetKnockLimitAdvance(reference, 1500, 1, 1, INTAKE) < base)
    end)

    test.Case("knock control retards to the knock limit; without it the engine knocks", function()
        local probe = EnginePerformance.Evaluate(reference, WotPoint(2000, 0.88))
        local tooMuch = probe.KnockLimitAdvance + 6
        local controlled = EnginePerformance.Evaluate(reference, WotPoint(2000, 0.88, tooMuch, true))
        local uncontrolled = EnginePerformance.Evaluate(reference, WotPoint(2000, 0.88, tooMuch, false))
        ExpectNear(controlled.SparkAdvance, probe.KnockLimitAdvance)
        ExpectNear(controlled.KnockRetard, 6)
        ExpectEqual(controlled.KnockIntensity, 0)
        ExpectNear(uncontrolled.KnockIntensity, 6)
        ExpectEqual(uncontrolled.KnockRetard, 0)
    end)

    --MAPS--

    test.Case("base maps: stoichiometric at part load, enriched at full load, spark below the knock limit", function()
        local config = Build("Track", {})
        local cruiseLambda, cruiseSpark = EngineEcu.GetCommand(config, 3000, 0.4)
        local wotLambda, wotSpark = EngineEcu.GetCommand(config, 2000, 1)
        ExpectNear(cruiseLambda, 1)
        ExpectNear(wotLambda, EngineEcu.DEFAULT_TUNE.WotLambda)
        ExpectTrue(cruiseSpark > wotSpark, "light load runs more advance")
        local knockLimit = EngineKnock.GetKnockLimitAdvance(config, 2000, 1, wotLambda, INTAKE)
        ExpectNear(wotSpark, knockLimit - EngineEcu.KNOCK_MARGIN, 1e-6)
    end)

    test.Case("boost enriches the lambda map down to its floor", function()
        local tune = EngineEcu.DEFAULT_TUNE
        ExpectTrue(EngineEcu.GetBaseLambda(tune, 1.5) < EngineEcu.GetBaseLambda(tune, 1))
        ExpectEqual(EngineEcu.GetBaseLambda(tune, 100), EngineEcu.MIN_LAMBDA)
    end)

    --TUNING TRADEOFFS--

    test.Case("a high-compression build gains power on better fuel", function()
        local regular = PeakPower(Build("Track", { FuelGrade = "REGULAR_87" }))
        local premium = PeakPower(Build("Track", { FuelGrade = "PREMIUM_91" }))
        local race = PeakPower(Build("Track", { FuelGrade = "RACE_100" }))
        ExpectTrue(regular < premium, `87 {regular} vs 91 {premium}`)
        ExpectTrue(premium <= race)
    end)

    test.Case("extra advance with knock control is pulled back and reported", function()
        local config = Build("Track", { SparkOffset = 6 })
        local sweep = EngineDyno.RunSweep(config)
        local codes = {}
        for _, warning in sweep.Warnings do
            codes[warning.Code] = true
        end
        ExpectTrue(codes.KNOCK_RETARD == true)
        ExpectTrue(codes.KNOCK == nil)
    end)

    test.Case("extra advance without knock control knocks", function()
        local result = BuildAssembly(EngineAssembly.WithTune(Preset("Track"), Tune({ SparkOffset = 6, KnockControl = false })))
        ExpectTrue(EngineAssembly.HasIssue(result, "ADVANCE_WITHOUT_KNOCK_CONTROL"))
        assert(result.Config)
        local codes = {}
        for _, warning in EngineDyno.RunSweep(result.Config).Warnings do
            codes[warning.Code] = true
        end
        ExpectTrue(codes.KNOCK == true)
    end)

    test.Case("lean full-load lambda is flagged; out-of-range tunes and unknown fuel are refused", function()
        ExpectTrue(EngineAssembly.HasIssue(BuildAssembly(EngineAssembly.WithTune(Preset("Stock"), Tune({ WotLambda = 1.0 }))), "LEAN_FULL_LOAD"))
        local badFuel = BuildAssembly(EngineAssembly.WithTune(Preset("Stock"), Tune({ FuelGrade = "ROCKET" })))
        ExpectEqual(badFuel.Outcome, "CannotAssemble")
        ExpectTrue(EngineAssembly.HasIssue(badFuel, "UNKNOWN_FUEL"))
        ExpectEqual(BuildAssembly(EngineAssembly.WithTune(Preset("Stock"), Tune({ SparkOffset = 30 }))).Outcome, "CannotAssemble")
    end)

    test.Case("tune survives part and settings changes", function()
        local tuned = EngineAssembly.WithTune(Preset("Stock"), Tune({ FuelGrade = "RACE_100" }))
        local swapped = EngineAssembly.ReplacePart(tuned, "Exhaust", tuned.Parts.Exhaust)
        local reset = EngineAssembly.WithSettings(swapped, 850, 6500)
        ExpectEqual(reset.Tune and reset.Tune.FuelGrade, "RACE_100")
    end)

    --DYNAMIC ENGINE--

    test.Case("overrun fuel cut stops fuel on a closed throttle and returns near idle", function()
        local config = reference
        local state = EngineSimulator.NewState(config)
        state.AngularVelocity = 4000 * 2 * math.pi / 60
        state.Rpm = 4000
        state.IsRunning = true
        local input = EngineSimulator.NewInput()
        input.IgnitionOn = true
        input.Throttle = 0
        EngineSimulator.Step(config, state, input, DT)
        ExpectTrue(state.OverrunCutActive)
        ExpectEqual(state.FuelMassFlow, 0)

        for _ = 1, 240 * 6 do
            EngineSimulator.Step(config, state, input, DT)
        end
        ExpectTrue(not state.OverrunCutActive)
        ExpectTrue(state.IsRunning, "fuel came back before the engine stalled")
        ExpectTrue(math.abs(state.Rpm - config.Limits.IdleRpm) < 60, `settled at {state.Rpm}`)
    end)

    test.Case("the running engine follows the maps: stoichiometric cruise, rich at full throttle", function()
        local state = EngineSimulator.NewState(reference)
        state.AngularVelocity = 2500 * 2 * math.pi / 60
        state.Rpm = 2500
        state.IsRunning = true
        local input = EngineSimulator.NewInput()
        input.IgnitionOn = true
        input.Throttle = 1
        input.LoadTorque = 150
        for _ = 1, 240 do
            EngineSimulator.Step(reference, state, input, DT)
        end
        ExpectTrue(state.Lambda < 0.92, `WOT lambda {state.Lambda}`)
        ExpectTrue(state.SparkAdvance > 0)
    end)

    --REQUESTS--

    test.Case("dyno requests carry a sanitized tune, defaulting to stock", function()
        local assembly = Preset("Stock")
        local raw: any = { Name = "x", Parts = table.clone(assembly.Parts), Settings = table.clone(assembly.Settings) }
        local request = DynoRequest.Sanitize(raw)
        assert(request)
        ExpectEqual(request.Tune.FuelGrade, EngineEcu.DEFAULT_TUNE.FuelGrade)

        raw.Tune = { FuelGrade = "RACE_100", SparkOffset = 2, WotLambda = 0.86, KnockControl = true, OverrunFuelCut = false, Boost = 9 }
        local tuned = DynoRequest.Sanitize(raw)
        assert(tuned)
        ExpectEqual(tuned.Tune.FuelGrade, "RACE_100")
        ExpectEqual((tuned.Tune :: any).Boost, nil)

        raw.Tune.SparkOffset = 0 / 0
        local refused, reason = DynoRequest.Sanitize(raw)
        ExpectEqual(refused, nil)
        ExpectTrue(reason ~= nil)
    end)
end

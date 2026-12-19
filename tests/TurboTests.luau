--!strict

local TestRunner = require("./TestRunner")
local CarFixtures = require("./CarFixtures")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineTurbo = require("../src/shared/Simulation/Engine/EngineTurbo")
local EngineSimulator = require("../src/shared/Simulation/Engine/EngineSimulator")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local EngineDyno = require("../src/shared/Simulation/Engine/EngineDyno")
local EngineEcu = require("../src/shared/Simulation/Engine/EngineEcu")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local DynoRequest = require("../src/shared/Simulation/Dyno/DynoRequest")
local DynoSession = require("../src/shared/Simulation/Dyno/DynoSession")

type EngineAssembly = EngineTypes.EngineAssembly
type EngineConfiguration = EngineTypes.EngineConfiguration
type EngineState = EngineTypes.EngineState

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local DT = EngineSimulator.FIXED_DT
local AMBIENT = EngineSimulator.Environment.AMBIENT_PRESSURE
local AMBIENT_TEMPERATURE = EngineSimulator.Environment.AMBIENT_TEMPERATURE

local function WithTurbo(turboId: string?, boostTarget: number?): EngineAssembly
    local assembly = EngineAssembly.ReplacePart(CarFixtures.Presets.Turbo, "Turbo", turboId)
    if boostTarget then
        local tune = table.clone(EngineEcu.DEFAULT_TUNE)
        tune.BoostTarget = boostTarget
        assembly = EngineAssembly.WithTune(assembly, tune)
    end
    return assembly
end

local function Build(assembly: EngineAssembly): EngineConfiguration
    local result = EngineAssembly.Build(assembly, CarFixtures.Registry)
    assert(result.Config, "build failed")
    return result.Config
end

-- Full throttle, crank held at rpm (speed-controlled dyno)
local function Hold(config: EngineConfiguration, rpm: number, seconds: number, state: EngineState?): EngineState
    local held = state or EngineSimulator.NewState(config)
    held.IsRunning = true
    local input = EngineSimulator.NewInput()
    input.IgnitionOn = true
    input.Throttle = 1
    for _ = 1, math.floor(seconds / DT + 0.5) do
        held.AngularVelocity = rpm * 2 * math.pi / 60
        EngineSimulator.Step(config, held, input, DT)
    end
    return held
end

local function TorqueAt(dyno: EngineTypes.DynoResult, rpm: number): number
    for _, row in dyno.Rows do
        if row.Rpm == rpm then return row.Torque end
    end
    error(`no row at {rpm}`)
end

return function(test: TestRunner.TestContext)
    local small = CarFixtures.Presets.Turbo
    local smallConfig = Build(small)
    local largeConfig = Build(WithTurbo("TURBO_LARGE"))
    local naConfig = Build(WithTurbo(nil))

    --COMPRESSOR AND TURBINE--

    test.Case("pressure ratio and shaft speed are inverses; work grows with tip speed squared", function()
        local turbo = smallConfig.ForcedInduction
        assert(turbo)
        local speed = EngineTurbo.GetShaftSpeedForPressureRatio(turbo, 1.8, 0.72, AMBIENT_TEMPERATURE)
        ExpectNear(EngineTurbo.GetPressureRatio(turbo, speed, 0.72, AMBIENT_TEMPERATURE), 1.8, 1e-9)
        ExpectNear(EngineTurbo.GetCompressorPower(turbo, 0.1, 2 * speed), 4 * EngineTurbo.GetCompressorPower(turbo, 0.1, speed), 1e-6)
    end)

    test.Case("compressor efficiency peaks at its design flow and falls to the floor at choke", function()
        local turbo = smallConfig.ForcedInduction
        assert(turbo)
        ExpectEqual(EngineTurbo.GetCompressorEfficiency(turbo, turbo.PeakFlow), turbo.PeakEfficiency)
        ExpectNear(EngineTurbo.GetCompressorEfficiency(turbo, turbo.ChokeFlow), turbo.MinEfficiency)
        ExpectTrue(EngineTurbo.GetCompressorEfficiency(turbo, turbo.PeakFlow * 0.5) < turbo.PeakEfficiency)
    end)

    test.Case("compression heats the charge and the intercooler takes some back", function()
        local turbo = smallConfig.ForcedInduction
        assert(turbo)
        local hot = EngineTurbo.GetCompressorOutletTemperature(AMBIENT_TEMPERATURE, 2, 0.7)
        ExpectTrue(hot > AMBIENT_TEMPERATURE + 60)
        local cooled = EngineTurbo.GetChargeTemperature(turbo, hot, AMBIENT_TEMPERATURE)
        ExpectNear(cooled, hot - turbo.IntercoolerEffectiveness * (hot - AMBIENT_TEMPERATURE))
    end)

    test.Case("the turbine inlet pressure passes the exhaust flow; opening the wastegate lowers it", function()
        local turbo = smallConfig.ForcedInduction
        assert(turbo)
        local closed, closedShare = EngineTurbo.SolveTurbineInlet(turbo, 0.15, 1100, AMBIENT, 0)
        local open, openShare = EngineTurbo.SolveTurbineInlet(turbo, 0.15, 1100, AMBIENT, 1)
        ExpectEqual(closedShare, 1)
        ExpectTrue(openShare < 1)
        ExpectTrue(open < closed)
        ExpectTrue(EngineTurbo.GetTurbinePower(turbo, 0.15, 1100, closed, AMBIENT) > EngineTurbo.GetTurbinePower(turbo, 0.15 * openShare, 1100, open, AMBIENT))
    end)

    --ENGINE--

    test.Case("a turbo engine idles like an NA engine and makes no boost off throttle", function()
        local state = EngineSimulator.NewState(smallConfig)
        state.AngularVelocity = 900 * 2 * math.pi / 60
        state.IsRunning = true
        local input = EngineSimulator.NewInput()
        input.IgnitionOn = true
        for _ = 1, 240 * 6 do
            EngineSimulator.Step(smallConfig, state, input, DT)
        end
        ExpectTrue(state.IsRunning)
        ExpectTrue(math.abs(state.Rpm - smallConfig.Limits.IdleRpm) < 60, `idle {state.Rpm}`)
        ExpectTrue(state.ManifoldPressure < AMBIENT)
    end)

    test.Case("boost builds over time (spool), then the wastegate holds the target", function()
        local early = Hold(smallConfig, 4000, 0.1)
        local settled = Hold(smallConfig, 4000, 3)
        ExpectTrue(early.BoostPressure - AMBIENT < 20000, `boost after 0.1 s {early.BoostPressure - AMBIENT}`)
        ExpectNear(settled.BoostPressure - AMBIENT, smallConfig.Ecu.BoostTarget, 2000)
        ExpectTrue(settled.WastegateOpening > 0)
        ExpectTrue(settled.BrakeTorque > Hold(naConfig, 4000, 3).BrakeTorque * 1.2)
    end)

    test.Case("boost target follows the tune and can never go below the wastegate spring", function()
        local high = Build(WithTurbo("TURBO_SMALL", 90000))
        local low = Build(WithTurbo("TURBO_SMALL", 0))
        ExpectNear(Hold(high, 4500, 3).BoostPressure - AMBIENT, 90000, 3000)
        local turbo = low.ForcedInduction
        assert(turbo)
        ExpectNear(Hold(low, 4500, 3).BoostPressure - AMBIENT, turbo.SpringBoost, 3000)
    end)

    test.Case("a large turbo spools later than a small one but makes more power at the top", function()
        local smallDyno = EngineDyno.RunSweep(Build(WithTurbo("TURBO_SMALL", 120000)))
        local largeDyno = EngineDyno.RunSweep(Build(WithTurbo("TURBO_LARGE", 120000)))
        ExpectTrue(TorqueAt(smallDyno, 3000) > TorqueAt(largeDyno, 3000) + 20, "small turbo has more low-end")
        ExpectTrue(largeDyno.PeakPower > smallDyno.PeakPower, "large turbo has more peak power")
    end)

    test.Case("a boosted dyno sweep reports manifold pressure above ambient and power from torque", function()
        local dyno = EngineDyno.RunSweep(smallConfig)
        local boosted = false
        for _, row in dyno.Rows do
            if row.ManifoldPressure > AMBIENT + 30000 then boosted = true end
            ExpectNear(row.Power, row.Torque * row.AngularVelocity, 1e-6)
        end
        ExpectTrue(boosted)
        ExpectTrue(dyno.PeakTorque > EngineDyno.RunSweep(naConfig).PeakTorque * 1.2)
    end)

    test.Case("the throttle is the only thing between boost and the manifold", function()
        local state = Hold(smallConfig, 4000, 3)
        ExpectTrue(state.ManifoldPressure <= state.BoostPressure + 1)
    end)

    --ASSEMBLY AND REQUESTS--

    test.Case("turbo kits only fit their own head family; no turbo is naturally aspirated", function()
        ExpectEqual(naConfig.ForcedInduction, nil)
        local bike = EngineAssembly.ReplacePart(AssemblyConfig.Presets.Bike, "Turbo", "TURBO_SMALL")
        local result = EngineAssembly.Build(bike, CarFixtures.Registry)
        ExpectEqual(result.Outcome, "CannotAssemble")
        ExpectTrue(EngineAssembly.HasIssue(result, "TURBO_DOES_NOT_FIT_HEAD"))
    end)

    test.Case("dyno requests take an optional turbo and boost target", function()
        local raw: any = { Name = "t", Parts = table.clone(small.Parts), Settings = table.clone(small.Settings) }
        local request = DynoRequest.Sanitize(raw)
        assert(request)
        ExpectEqual(request.Parts.Turbo, "TURBO_SMALL")
        ExpectEqual(request.Tune.BoostTarget, EngineEcu.DEFAULT_TUNE.BoostTarget)
        raw.Tune = table.clone(EngineEcu.DEFAULT_TUNE)
        raw.Tune.BoostTarget = 1e9
        local refused = DynoRequest.Sanitize(raw)
        ExpectEqual(refused, nil)

        -- Turbos belong to the 2.0 car family, which is not in the motorcycle game's catalogue
        local response = DynoSession.Run(DynoSession.New(), { Name = "t", Parts = table.clone(small.Parts), Settings = table.clone(small.Settings) }, 0)
        assert(response.Run)
        ExpectEqual(response.Run.Outcome, "CannotAssemble")
        ExpectTrue(not response.Run.HasCurve)
    end)
end

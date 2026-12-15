--!strict

local TestRunner = require("./TestRunner")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EnginePerformance = require("../src/shared/Simulation/Engine/EnginePerformance")
local EngineGeometry = require("../src/shared/Simulation/Engine/EngineGeometry")
local Units = require("../src/shared/Utilities/Units")
local ReferenceEngineConfig = require("../src/shared/Engine/ReferenceEngineConfig")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectFinite = TestRunner.ExpectFinite
local ExpectError = TestRunner.ExpectError

local reference = ReferenceEngineConfig.Inline4_2000

local function Point(rpm: number, overrides: { [string]: number }?): EngineTypes.OperatingPoint
    local point = {
        Rpm = rpm,
        ManifoldPressure = 101325,
        AmbientPressure = 101325,
        IntakeTemperature = 298.15,
        Lambda = 0.88,
    }
    if overrides then
        for key, value in overrides do
            (point :: any)[key] = value
        end
    end
    return point
end

return function(test: TestRunner.TestContext)
    test.Case("power equals torque times angular velocity", function()
        for rpm = 0, 8000, 500 do
            local result = EnginePerformance.Evaluate(reference, Point(rpm))
            ExpectNear(result.Power, result.Torque * Units.RpmToRadiansPerSecond(rpm), 1e-9, `at {rpm}`)
        end
    end)

    test.Case("torque equals BMEP * Vd / 4pi", function()
        local result = EnginePerformance.Evaluate(reference, Point(4000))
        local displacement = EngineGeometry.GetDisplacement(reference)
        ExpectNear(result.Torque, result.BrakeMep * displacement / (4 * math.pi))
        ExpectNear(result.BrakeMep, result.IndicatedMep - result.FrictionMep - result.PumpingMep)
    end)

    test.Case("air density from the ideal gas law", function()
        ExpectNear(EnginePerformance.GetAirDensity(101325, 298.15), 101325 / (287.05 * 298.15))
        ExpectNear(EnginePerformance.GetAirDensity(101325, 298.15), 1.1839, 1e-4)
    end)

    test.Case("airflow = Vd * RPM / 120 * VE * density", function()
        local result = EnginePerformance.Evaluate(reference, Point(5000))
        local displacement = EngineGeometry.GetDisplacement(reference)
        local expected = displacement * 5000 / 120 * result.VolumetricEfficiency * result.AirDensity
        ExpectNear(result.AirMassFlow, expected)
    end)

    test.Case("fuel flow = air flow / (lambda * stoich AFR)", function()
        local rich = EnginePerformance.Evaluate(reference, Point(5000, { Lambda = 0.88 }))
        local stoich = EnginePerformance.Evaluate(reference, Point(5000, { Lambda = 1.0 }))
        ExpectNear(stoich.FuelMassFlow, stoich.AirMassFlow / 14.7)
        ExpectNear(rich.FuelMassFlow / stoich.FuelMassFlow, 1 / 0.88)
    end)

    test.Case("zero RPM is finite with no flow and no power", function()
        local result = EnginePerformance.Evaluate(reference, Point(0))
        ExpectNear(result.AirMassFlow, 0)
        ExpectNear(result.FuelMassFlow, 0)
        ExpectNear(result.Power, 0)
        ExpectFinite(result.Torque)
        ExpectFinite(result.BrakeThermalEfficiency)
    end)

    test.Case("closing the throttle lowers torque", function()
        local wot = EnginePerformance.Evaluate(reference, Point(3000))
        local partThrottle = EnginePerformance.Evaluate(reference, Point(3000, { ManifoldPressure = 50000 }))
        ExpectTrue(partThrottle.Torque < wot.Torque)
        ExpectTrue(partThrottle.PumpingMep > 0)
        ExpectNear(wot.PumpingMep, 0)
    end)

    test.Case("hotter intake air lowers torque", function()
        local cool = EnginePerformance.Evaluate(reference, Point(4000))
        local hot = EnginePerformance.Evaluate(reference, Point(4000, { IntakeTemperature = 330 }))
        ExpectTrue(hot.Torque < cool.Torque)
    end)

    test.Case("lean mixture loses power, rich mixture costs fuel", function()
        local best = EnginePerformance.Evaluate(reference, Point(5000, { Lambda = 0.88 }))
        local lean = EnginePerformance.Evaluate(reference, Point(5000, { Lambda = 1.2 }))
        local veryRich = EnginePerformance.Evaluate(reference, Point(5000, { Lambda = 0.75 }))
        ExpectTrue(lean.Power < best.Power)
        ExpectTrue(veryRich.Power < best.Power)
        ExpectTrue(veryRich.FuelMassFlow > best.FuelMassFlow)
    end)

    test.Case("higher compression raises torque", function()
        local higher = table.clone(reference)
        higher.CompressionRatio = 12
        local base = EnginePerformance.Evaluate(reference, Point(4000))
        local raised = EnginePerformance.Evaluate(higher, Point(4000))
        ExpectTrue(raised.Torque > base.Torque)
    end)

    test.Case("fuel cut above the rev limit leaves friction torque only", function()
        local result = EnginePerformance.Evaluate(reference, Point(reference.Limits.RevLimitRpm + 100))
        ExpectTrue(result.FuelCut)
        ExpectNear(result.FuelMassFlow, 0)
        ExpectNear(result.IndicatedMep, 0)
        ExpectTrue(result.Torque < 0)
    end)

    test.Case("indicated efficiency is physically plausible", function()
        local result = EnginePerformance.Evaluate(reference, Point(4000))
        ExpectTrue(result.IndicatedEfficiency > 0.3 and result.IndicatedEfficiency < 0.5)
        ExpectTrue(result.BrakeThermalEfficiency > 0.2 and result.BrakeThermalEfficiency < result.IndicatedEfficiency)
    end)

    test.Case("invalid operating points raise errors", function()
        ExpectError(function() EnginePerformance.Evaluate(reference, Point(-100)) end)
        ExpectError(function() EnginePerformance.Evaluate(reference, Point(0 / 0)) end)
        ExpectError(function() EnginePerformance.Evaluate(reference, Point(3000, { ManifoldPressure = -1 })) end)
        ExpectError(function() EnginePerformance.Evaluate(reference, Point(3000, { IntakeTemperature = 0 })) end)
        ExpectError(function() EnginePerformance.Evaluate(reference, Point(3000, { Lambda = 0 })) end)
    end)

    test.Case("every output stays finite from 0 to 9000 RPM", function()
        for rpm = 0, 9000, 50 do
            local result = EnginePerformance.Evaluate(reference, Point(rpm)) :: any
            for key, value in result do
                if type(value) == "number" then
                    ExpectFinite(value, `{key} at {rpm}`)
                end
            end
        end
    end)
    test.Case("no backpressure curve means exhaust at ambient", function()
        local result = EnginePerformance.Evaluate(reference, Point(6000))
        ExpectNear(result.ExhaustPressure, 101325)
        ExpectNear(result.PumpingMep, 0)
    end)

    test.Case("backpressure adds to pumping loss and scales with load squared", function()
        local config = table.clone(reference)
        config.ExhaustBackpressure = { { X = 0, Y = 10000 }, { X = 8000, Y = 10000 } }
        local wot = EnginePerformance.Evaluate(config, Point(6000))
        ExpectNear(wot.ExhaustPressure, 111325)
        ExpectNear(wot.PumpingMep, 10000)
        ExpectTrue(wot.Torque < EnginePerformance.Evaluate(reference, Point(6000)).Torque)
        ExpectNear(EnginePerformance.GetExhaustPressure(config, 6000, 101325, 50662.5), 101325 + 2500)
    end)

    test.Case("backpressure raises residuals even at wide open throttle", function()
        local config = table.clone(reference)
        config.ExhaustBackpressure = { { X = 0, Y = 20000 }, { X = 8000, Y = 20000 } }
        ExpectTrue(EnginePerformance.GetPartLoadChargeFactor(config, 101325, 101325, 121325) < 1)
        ExpectNear(EnginePerformance.GetPartLoadChargeFactor(config, 101325, 101325), 1)
    end)
end

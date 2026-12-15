--!strict

local TestRunner = require("./TestRunner")
local EngineDyno = require("../src/shared/Simulation/Engine/EngineDyno")
local ReferenceEngineConfig = require("../src/shared/Engine/ReferenceEngineConfig")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual
local ExpectError = TestRunner.ExpectError

local reference = ReferenceEngineConfig.Inline4_2000

-- Recorded from this model version with `lune run scripts/ReferenceDyno`.
-- Change these deliberately, and say why in the commit, whenever the model or reference config changes.
local REGRESSION_PEAK_TORQUE = 169.40627993051467 -- N*m (Phase 7: dyno charge picks up warm-engine heat)
local REGRESSION_PEAK_TORQUE_RPM = 4000
local REGRESSION_PEAK_POWER = 100135.94914505779 -- W
local REGRESSION_PEAK_POWER_RPM = 6500

return function(test: TestRunner.TestContext)
    test.Case("default sweep covers start to rev limit", function()
        local result = EngineDyno.RunSweep(reference)
        ExpectEqual(result.Rows[1].Rpm, 1000)
        ExpectEqual(result.Rows[#result.Rows].Rpm, reference.Limits.RevLimitRpm)
        ExpectEqual(#result.Rows, 26) -- 1000..7000 in 250 steps, plus 7200
    end)

    test.Case("peaks match the rows", function()
        local result = EngineDyno.RunSweep(reference)
        local maxTorque, maxPower = -math.huge, -math.huge
        for _, row in result.Rows do
            maxTorque = math.max(maxTorque, row.Torque)
            maxPower = math.max(maxPower, row.Power)
        end
        ExpectNear(result.PeakTorque, maxTorque)
        ExpectNear(result.PeakPower, maxPower)
        ExpectTrue(result.PeakPowerRpm > result.PeakTorqueRpm, "peak power should come after peak torque")
    end)

    test.Case("sweep is deterministic", function()
        local first = EngineDyno.RunSweep(reference)
        local second = EngineDyno.RunSweep(reference)
        for index, row in first.Rows do
            ExpectEqual(row.Torque, second.Rows[index].Torque)
        end
    end)

    test.Case("sweeping past the limits produces warnings", function()
        local settings = EngineDyno.GetDefaultSettings(reference)
        settings.EndRpm = 8000
        local result = EngineDyno.RunSweep(reference, settings)
        local codes = {}
        for _, warning in result.Warnings do
            codes[warning.Code] = true
        end
        ExpectTrue(codes.FUEL_CUT == true)
        ExpectTrue(codes.ABOVE_MECHANICAL_MAX == true)
        ExpectTrue(codes.PISTON_SPEED_HIGH == true)
    end)

    test.Case("invalid sweep settings raise errors", function()
        local settings = EngineDyno.GetDefaultSettings(reference)
        settings.StepRpm = 0
        ExpectError(function() EngineDyno.RunSweep(reference, settings) end)
    end)

    test.Case("reference engine regression", function()
        local result = EngineDyno.RunSweep(reference)
        ExpectEqual(result.PeakTorqueRpm, REGRESSION_PEAK_TORQUE_RPM)
        ExpectEqual(result.PeakPowerRpm, REGRESSION_PEAK_POWER_RPM)
        ExpectNear(result.PeakTorque, REGRESSION_PEAK_TORQUE, 1e-6)
        ExpectNear(result.PeakPower, REGRESSION_PEAK_POWER, 1e-6)
    end)
end

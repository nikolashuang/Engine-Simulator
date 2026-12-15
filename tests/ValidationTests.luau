--!strict

local TestRunner = require("./TestRunner")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineValidation = require("../src/shared/Simulation/Engine/EngineValidation")
local ReferenceEngineConfig = require("../src/shared/Engine/ReferenceEngineConfig")

local ExpectTrue = TestRunner.ExpectTrue

local reference = ReferenceEngineConfig.Inline4_2000

local function Modified(change: (EngineTypes.EngineConfiguration) -> ()): EngineTypes.EngineConfiguration
    local config = table.clone(reference)
    config.Limits = table.clone(reference.Limits)
    config.Combustion = table.clone(reference.Combustion)
    config.Friction = table.clone(reference.Friction)
    change(config)
    return config
end

local function ExpectIssue(config: EngineTypes.EngineConfiguration, code: string, isValid: boolean)
    local result = EngineValidation.Validate(config)
    ExpectTrue(EngineValidation.HasIssue(result, code), `expected issue {code}`)
    ExpectTrue(result.IsValid == isValid, `expected IsValid = {isValid}`)
end

return function(test: TestRunner.TestContext)
    test.Case("reference engine is valid with no warnings", function()
        local result = EngineValidation.Validate(reference)
        ExpectTrue(result.IsValid)
        for _, issue in result.Issues do
            ExpectTrue(issue.Severity == "Info", `unexpected {issue.Severity} {issue.Code}`)
        end
    end)

    test.Case("zero bore is an error", function()
        ExpectIssue(Modified(function(c) c.Bore = 0 end), "INVALID_BORE", false)
    end)

    test.Case("NaN stroke is an error", function()
        ExpectIssue(Modified(function(c) c.Stroke = 0 / 0 end), "INVALID_STROKE", false)
    end)

    test.Case("compression ratio of 1 is an error", function()
        ExpectIssue(Modified(function(c) c.CompressionRatio = 1 end), "INVALID_COMPRESSION_RATIO", false)
    end)

    test.Case("rod shorter than crank radius is an error", function()
        ExpectIssue(Modified(function(c) c.ConRodLength = 0.04 end), "ROD_SHORTER_THAN_CRANK_RADIUS", false)
    end)

    test.Case("short rod is a warning only", function()
        ExpectIssue(Modified(function(c) c.ConRodLength = 0.11 end), "LOW_ROD_RATIO", true)
    end)

    test.Case("very high compression is a warning only", function()
        ExpectIssue(Modified(function(c) c.CompressionRatio = 14.5 end), "HIGH_COMPRESSION_RATIO", true)
    end)

    test.Case("unsupported cylinder counts are errors", function()
        ExpectIssue(Modified(function(c) c.CylinderCount = 0 end), "INVALID_CYLINDER_COUNT", false)
        ExpectIssue(Modified(function(c) c.CylinderCount = 2.5 end), "INVALID_CYLINDER_COUNT", false)
        ExpectIssue(Modified(function(c) c.CylinderCount = 8 end), "INVALID_CYLINDER_COUNT", false)
    end)

    test.Case("two-stroke is rejected", function()
        ExpectIssue(Modified(function(c) c.StrokesPerCycle = 2 end), "UNSUPPORTED_CYCLE", false)
    end)

    test.Case("unsorted VE curve is an error", function()
        ExpectIssue(Modified(function(c)
            c.VolumetricEfficiency = { { X = 3000, Y = 0.9 }, { X = 1000, Y = 0.8 } }
        end), "INVALID_VE_CURVE", false)
    end)

    test.Case("VE curve that misses the rev limit is a warning", function()
        ExpectIssue(Modified(function(c)
            c.VolumetricEfficiency = { { X = 500, Y = 0.8 }, { X = 5000, Y = 0.9 } }
        end), "VE_CURVE_DOES_NOT_COVER_RANGE", true)
    end)

    test.Case("rev limit above mechanical max is a warning, not blocked", function()
        ExpectIssue(Modified(function(c) c.Limits.RevLimitRpm = 8500 end), "REV_LIMIT_ABOVE_MECHANICAL", true)
    end)

    test.Case("piston speed at the rev limit is checked", function()
        ExpectIssue(Modified(function(c) c.Limits.MaxMeanPistonSpeed = 18 end), "PISTON_SPEED_AT_REV_LIMIT", true)
    end)

    test.Case("negative friction is an error", function()
        ExpectIssue(Modified(function(c) c.Friction.Linear = -1 end), "NEGATIVE_FRICTION", false)
    end)

    test.Case("issues carry a message and field", function()
        local result = EngineValidation.Validate(Modified(function(c) c.Bore = -1 end))
        for _, issue in result.Issues do
            ExpectTrue(#issue.Message > 0 and #issue.Field > 0)
        end
    end)
    test.Case("negative or malformed backpressure is an error", function()
        ExpectIssue(Modified(function(config)
            config.ExhaustBackpressure = { { X = 0, Y = 0 }, { X = 8000, Y = -1 } }
        end), "NEGATIVE_BACKPRESSURE", false)
        ExpectIssue(Modified(function(config)
            config.ExhaustBackpressure = { { X = 0, Y = 0 } }
        end), "INVALID_BACKPRESSURE_CURVE", false)
    end)
end

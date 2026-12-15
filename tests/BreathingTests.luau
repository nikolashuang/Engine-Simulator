--!strict

local TestRunner = require("./TestRunner")
local EngineBreathing = require("../src/shared/Simulation/Engine/EngineBreathing")
local Interpolation = require("../src/shared/Utilities/Interpolation")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue

local Defaults = EngineBreathing.Defaults

local function Input(overrides: { [string]: number }?): EngineBreathing.BreathingInput
    local input: EngineBreathing.BreathingInput = {
        Bore = 0.086,
        Stroke = 0.086,
        CylinderCount = 4,
        CamDuration = 220,
        CamLobeSeparation = 112,
        ValveLift = 0.0095,
        IntakeValvesPerCylinder = 2,
        IntakeValveDiameter = 0.033,
        ValveFlowCoefficient = 0.35,
        IntakeDuctDiameter = 0.060,
        IntakeRunnerLength = 0.40,
        IntakeLossCoefficient = 3,
        ExhaustPipeDiameter = 0.050,
        ExhaustLossCoefficient = 3,
    }
    if overrides then
        for key, value in overrides do
            (input :: any)[key] = value
        end
    end
    return input
end

return function(test: TestRunner.TestContext)
    test.Case("cam peak moves up with duration", function()
        ExpectNear(EngineBreathing.GetCamPeakRpm(Defaults.REFERENCE_DURATION), Defaults.REFERENCE_PEAK_RPM)
        ExpectNear(EngineBreathing.GetCamPeakRpm(220 + 70), 4800 * math.exp(1))
        ExpectTrue(EngineBreathing.GetCamPeakRpm(252) > EngineBreathing.GetCamPeakRpm(236))
    end)

    test.Case("overlap narrows the band down to a floor", function()
        ExpectNear(EngineBreathing.GetOverlap(252, 106), 40)
        ExpectNear(EngineBreathing.GetBandWidth(220, 112), Defaults.BASE_BAND_WIDTH)
        ExpectNear(EngineBreathing.GetBandWidth(252, 106), Defaults.BASE_BAND_WIDTH - 40 * Defaults.BAND_WIDTH_PER_OVERLAP)
        ExpectNear(EngineBreathing.GetBandWidth(400, 100), Defaults.MIN_BAND_WIDTH)
    end)

    test.Case("lift only limits flow below a quarter of valve diameter", function()
        ExpectNear(EngineBreathing.GetLiftFactor(0.010, 0.040), 1)
        ExpectNear(EngineBreathing.GetLiftFactor(0.012, 0.040), 1)
        ExpectNear(EngineBreathing.GetLiftFactor(0.005, 0.040), 0.5 ^ Defaults.LIFT_EXPONENT)
    end)

    test.Case("cam VE peaks at the cam's peak RPM", function()
        local input = Input()
        local peak = EngineBreathing.GetCamVe(input, 4800)
        ExpectNear(peak, Defaults.PEAK_VE)
        ExpectTrue(EngineBreathing.GetCamVe(input, 2000) < peak)
        ExpectTrue(EngineBreathing.GetCamVe(input, 8000) < peak)
        ExpectNear(EngineBreathing.GetCamVe(input, 0), Defaults.BASE_VE)
    end)

    test.Case("inlet Mach index matches Taylor's formula", function()
        -- (0.086 / (0.033 * sqrt 2))^2 * 20.0667 / (0.35 * 346)
        local expected = (0.086 / (0.033 * math.sqrt(2))) ^ 2 * (2 * 0.086 * 7000 / 60) / (0.35 * 346)
        ExpectNear(EngineBreathing.GetInletMachIndex(Input(), 7000), expected)
        ExpectTrue(EngineBreathing.GetInletMachIndex(Input({ IntakeValveDiameter = 0.035 }), 7000) < expected)
    end)

    test.Case("valve flow factor is 1 until choking starts", function()
        ExpectNear(EngineBreathing.GetValveFlowFactor(0.3), 1)
        ExpectNear(EngineBreathing.GetValveFlowFactor(Defaults.CHOKE_ONSET_INDEX), 1)
        ExpectNear(EngineBreathing.GetValveFlowFactor(Defaults.CHOKE_ONSET_INDEX + Defaults.CHOKE_WIDTH), 0.5)
    end)

    test.Case("intake loss: none without flow or restriction, grows with restriction", function()
        ExpectNear(EngineBreathing.GetIntakePressureRatio(Input(), 0.9, 0), 1)
        ExpectNear(EngineBreathing.GetIntakePressureRatio(Input({ IntakeLossCoefficient = 0 }), 0.9, 7000), 1)
        local stock = EngineBreathing.GetIntakePressureRatio(Input(), 0.9, 7000)
        local free = EngineBreathing.GetIntakePressureRatio(Input({ IntakeLossCoefficient = 1.5 }), 0.9, 7000)
        ExpectTrue(stock < free and free < 1)
        ExpectTrue(stock > 0.95, "a stock intake should cost a few percent, not more")
    end)

    test.Case("exhaust backpressure scales with zeta and pipe area squared", function()
        local base = EngineBreathing.GetExhaustBackpressure(Input(), 0.9, 6000)
        ExpectNear(EngineBreathing.GetExhaustBackpressure(Input({ ExhaustLossCoefficient = 1.5 }), 0.9, 6000), base / 2)
        ExpectNear(EngineBreathing.GetExhaustBackpressure(Input({ ExhaustPipeDiameter = 0.100 }), 0.9, 6000), base / 16)
        ExpectNear(EngineBreathing.GetExhaustBackpressure(Input(), 0.9, 0), 0)
        ExpectTrue(EngineBreathing.GetExhaustBackpressure(Input(), 0.9, 3000) < base)
    end)

    test.Case("derived curves are valid and cover 500 to 9000 RPM", function()
        local result = EngineBreathing.Derive(Input())
        ExpectTrue(Interpolation.IsCurveValid(result.VolumetricEfficiency))
        ExpectTrue(Interpolation.IsCurveValid(result.ExhaustBackpressure))
        ExpectNear(result.VolumetricEfficiency[1].X, Defaults.START_RPM)
        ExpectNear(result.VolumetricEfficiency[#result.VolumetricEfficiency].X, Defaults.END_RPM)
        for _, point in result.VolumetricEfficiency do
            ExpectTrue(point.Y > 0.4 and point.Y < 1, `VE {point.Y} at {point.X}`)
        end
    end)
end

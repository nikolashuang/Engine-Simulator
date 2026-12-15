--!strict

local TestRunner = require("./TestRunner")
local EngineIntake = require("../src/shared/Simulation/Engine/EngineIntake")
local ReferenceEngineConfig = require("../src/shared/Engine/ReferenceEngineConfig")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue

local intake = ReferenceEngineConfig.Inline4_2000.Intake

return function(test: TestRunner.TestContext)
    test.Case("throttle area is zero closed and the full bore wide open", function()
        ExpectNear(EngineIntake.GetThrottleArea(intake, 0), 0, 1e-12)
        ExpectNear(EngineIntake.GetThrottleArea(intake, 1), math.pi / 4 * 0.06 * 0.06 * (1 - 0 / math.cos(intake.ThrottleClosedAngle)), 1e-9)
    end)

    test.Case("throttle area rises monotonically", function()
        local previous = -1
        for step = 0, 20 do
            local area = EngineIntake.GetThrottleArea(intake, step / 20)
            ExpectTrue(area > previous)
            previous = area
        end
    end)

    test.Case("flow function is choked below the critical ratio and zero at 1", function()
        ExpectNear(EngineIntake.GetFlowFunction(0.3), EngineIntake.GetFlowFunction(0.5))
        ExpectNear(EngineIntake.GetFlowFunction(0.3), 0.6847, 1e-3)
        ExpectNear(EngineIntake.GetFlowFunction(1), 0)
        ExpectTrue(EngineIntake.GetFlowFunction(0.9) < EngineIntake.GetFlowFunction(0.6))
    end)

    test.Case("flow function is continuous at the critical ratio", function()
        local critical = (2 / 2.4) ^ (1.4 / 0.4)
        ExpectNear(EngineIntake.GetFlowFunction(critical - 1e-9), EngineIntake.GetFlowFunction(critical + 1e-9), 1e-6)
    end)

    test.Case("closed throttle with an engine pumping pulls the manifold down", function()
        local area = EngineIntake.GetEffectiveInletArea(intake, 0, 0)
        local pressure = 101325
        for _ = 1, 2000 do
            pressure = EngineIntake.StepManifoldPressure(intake, pressure, area, 101325, 298.15, 1e-7, 1 / 240)
        end
        ExpectTrue(pressure < 20000)
        ExpectTrue(pressure > EngineIntake.MIN_MANIFOLD_PRESSURE)
    end)

    test.Case("manifold reaches steady state where inflow equals outflow", function()
        local area = EngineIntake.GetEffectiveInletArea(intake, 0.2, 0)
        local coefficient = 5e-7
        local pressure = 101325
        for _ = 1, 5000 do
            pressure = EngineIntake.StepManifoldPressure(intake, pressure, area, 101325, 298.15, coefficient, 1 / 240)
        end
        local inflow = EngineIntake.GetOrificeMassFlow(area, 101325, 298.15, pressure)
        ExpectNear(inflow, coefficient * pressure, 1e-4)
    end)

    test.Case("with no engine flow the manifold fills to ambient and never exceeds it", function()
        local area = EngineIntake.GetEffectiveInletArea(intake, 0.5, 0)
        local pressure = 30000
        for _ = 1, 2000 do
            pressure = EngineIntake.StepManifoldPressure(intake, pressure, area, 101325, 298.15, 0, 1 / 240)
            ExpectTrue(pressure <= 101325)
        end
        ExpectNear(pressure, 101325, 1e-3)
    end)
end

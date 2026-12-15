--!strict

local TestRunner = require("./TestRunner")
local EngineGeometry = require("../src/shared/Simulation/Engine/EngineGeometry")
local ReferenceEngineConfig = require("../src/shared/Engine/ReferenceEngineConfig")

local ExpectNear = TestRunner.ExpectNear

local reference = ReferenceEngineConfig.Inline4_2000

return function(test: TestRunner.TestContext)
    test.Case("86 x 86 mm x 4 is 1.998 L", function()
        -- pi/4 * 0.086^2 * 0.086 * 4 = 0.0019982 m^3
        ExpectNear(EngineGeometry.GetDisplacement(reference), 0.001998229, 1e-6)
    end)

    test.Case("clearance volume reproduces the compression ratio", function()
        local swept = EngineGeometry.GetCylinderSweptVolume(reference.Bore, reference.Stroke)
        local clearance = EngineGeometry.GetClearanceVolume(reference)
        ExpectNear(EngineGeometry.GetCompressionRatio(swept, clearance), reference.CompressionRatio)
        ExpectNear(clearance, swept / 9.5)
    end)

    test.Case("mean piston speed", function()
        ExpectNear(EngineGeometry.GetMeanPistonSpeed(0.086, 7000), 20.0667, 1e-4)
        ExpectNear(EngineGeometry.GetMeanPistonSpeed(0.086, 0), 0)
        ExpectNear(EngineGeometry.GetRpmForMeanPistonSpeed(0.086, 20.0667), 7000, 1e-4)
    end)

    test.Case("crank radius and rod ratio", function()
        ExpectNear(EngineGeometry.GetCrankRadius(0.086), 0.043)
        ExpectNear(EngineGeometry.GetRodToStrokeRatio(reference), 0.145 / 0.086)
    end)

    test.Case("displacement scales with cylinder count", function()
        local single = table.clone(reference)
        single.CylinderCount = 1
        ExpectNear(EngineGeometry.GetDisplacement(single) * 4, EngineGeometry.GetDisplacement(reference))
    end)
end

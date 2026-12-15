--!strict

local TestRunner = require("./TestRunner")
local Interpolation = require("../src/shared/Utilities/Interpolation")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue

local curve = {
    { X = 1000, Y = 0.8 },
    { X = 3000, Y = 1.0 },
    { X = 6000, Y = 0.7 },
}

return function(test: TestRunner.TestContext)
    test.Case("exact at knots", function()
        ExpectNear(Interpolation.EvaluateCurve(curve, 1000), 0.8)
        ExpectNear(Interpolation.EvaluateCurve(curve, 3000), 1.0)
        ExpectNear(Interpolation.EvaluateCurve(curve, 6000), 0.7)
    end)

    test.Case("linear between knots", function()
        ExpectNear(Interpolation.EvaluateCurve(curve, 2000), 0.9)
        ExpectNear(Interpolation.EvaluateCurve(curve, 4500), 0.85)
    end)

    test.Case("clamped outside the range", function()
        ExpectNear(Interpolation.EvaluateCurve(curve, 0), 0.8)
        ExpectNear(Interpolation.EvaluateCurve(curve, 99999), 0.7)
    end)

    test.Case("continuous across a knot", function()
        local below = Interpolation.EvaluateCurve(curve, 3000 - 1e-6)
        local above = Interpolation.EvaluateCurve(curve, 3000 + 1e-6)
        ExpectNear(below, above, 1e-6)
    end)

    test.Case("rejects unsorted, duplicate and short curves", function()
        ExpectTrue(Interpolation.IsCurveValid(curve))
        ExpectTrue(not Interpolation.IsCurveValid({ { X = 2, Y = 1 }, { X = 1, Y = 1 } }))
        ExpectTrue(not Interpolation.IsCurveValid({ { X = 1, Y = 1 }, { X = 1, Y = 2 } }))
        ExpectTrue(not Interpolation.IsCurveValid({ { X = 1, Y = 1 } }))
        ExpectTrue(not Interpolation.IsCurveValid({ { X = 1, Y = 0 / 0 }, { X = 2, Y = 1 } }))
    end)
end

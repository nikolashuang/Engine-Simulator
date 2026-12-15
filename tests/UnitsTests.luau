--!strict

local TestRunner = require("./TestRunner")
local Units = require("../src/shared/Utilities/Units")

local ExpectNear = TestRunner.ExpectNear

return function(test: TestRunner.TestContext)
    test.Case("745.699872 W is exactly 1 hp", function()
        ExpectNear(Units.WattsToHorsepower(745.699872), 1)
        ExpectNear(Units.HorsepowerToWatts(1), 745.699872)
    end)

    test.Case("1 lb-ft is 1.3558179 N*m", function()
        ExpectNear(Units.PoundFeetToNewtonMeters(1), 1.3558179483314004)
        ExpectNear(Units.NewtonMetersToPoundFeet(Units.PoundFeetToNewtonMeters(123.4)), 123.4)
    end)

    test.Case("pressure conversions", function()
        ExpectNear(Units.PsiToPascals(14.6959), 101325, 1e-5)
        ExpectNear(Units.BarToPascals(1.01325), 101325)
        ExpectNear(Units.PascalsToBar(Units.BarToPascals(2.5)), 2.5)
    end)

    test.Case("temperature conversions", function()
        ExpectNear(Units.CelsiusToKelvin(25), 298.15)
        ExpectNear(Units.FahrenheitToKelvin(212), 373.15)
        ExpectNear(Units.KelvinToFahrenheit(273.15), 32)
        ExpectNear(Units.KelvinToCelsius(Units.CelsiusToKelvin(-40)), -40)
    end)

    test.Case("RPM and rad/s", function()
        ExpectNear(Units.RpmToRadiansPerSecond(60), 2 * math.pi)
        ExpectNear(Units.RadiansPerSecondToRpm(Units.RpmToRadiansPerSecond(6500)), 6500)
        ExpectNear(Units.RpmToRadiansPerSecond(0), 0)
    end)

    test.Case("length and volume", function()
        ExpectNear(Units.MillimetersToMeters(86), 0.086)
        ExpectNear(Units.CubicMetersToLiters(0.002), 2)
        ExpectNear(Units.CubicMetersToCc(0.0006), 600)
    end)

    test.Case("fuel economy", function()
        -- 100 km on 5 L is 5 L/100 km and 47.04 mpg (US)
        local metersPerCubicMeter = 100000 / 0.005
        ExpectNear(Units.MetersPerCubicMeterToLitersPer100Km(metersPerCubicMeter), 5, 1e-9)
        ExpectNear(Units.MetersPerCubicMeterToMilesPerGallon(metersPerCubicMeter), 47.04, 0.01)
        ExpectNear(Units.CubicMetersToUsGallons(0.017034), 4.5, 1e-3)
    end)
end

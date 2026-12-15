--!strict

-- All physics runs in SI. These conversions are for presentation boundaries only (UI, docs, dyno tables).

local Units = {}

Units.WATTS_PER_HORSEPOWER = 745.699872 -- Mechanical horsepower
Units.NEWTON_METERS_PER_POUND_FOOT = 1.3558179483314004
Units.PASCALS_PER_PSI = 6894.757293168361
Units.PASCALS_PER_BAR = 100000
Units.KELVIN_OFFSET = 273.15
Units.CUBIC_METERS_PER_LITER = 0.001
Units.CUBIC_METERS_PER_CC = 0.000001
Units.METERS_PER_MILLIMETER = 0.001
Units.METERS_PER_MILE = 1609.344 -- International mile
Units.CUBIC_METERS_PER_US_GALLON = 3.785411784e-3

--LENGTH AND VOLUME--

function Units.MillimetersToMeters(millimeters: number): number
    return millimeters * Units.METERS_PER_MILLIMETER
end

function Units.MetersToMillimeters(meters: number): number
    return meters / Units.METERS_PER_MILLIMETER
end

function Units.CubicMetersToLiters(cubicMeters: number): number
    return cubicMeters / Units.CUBIC_METERS_PER_LITER
end

function Units.LitersToCubicMeters(liters: number): number
    return liters * Units.CUBIC_METERS_PER_LITER
end

function Units.CubicMetersToCc(cubicMeters: number): number
    return cubicMeters / Units.CUBIC_METERS_PER_CC
end

--ROTATION--

function Units.RpmToRadiansPerSecond(rpm: number): number
    return rpm * 2 * math.pi / 60
end

function Units.RadiansPerSecondToRpm(radiansPerSecond: number): number
    return radiansPerSecond * 60 / (2 * math.pi)
end

--POWER AND TORQUE--

function Units.WattsToHorsepower(watts: number): number
    return watts / Units.WATTS_PER_HORSEPOWER
end

function Units.HorsepowerToWatts(horsepower: number): number
    return horsepower * Units.WATTS_PER_HORSEPOWER
end

function Units.NewtonMetersToPoundFeet(newtonMeters: number): number
    return newtonMeters / Units.NEWTON_METERS_PER_POUND_FOOT
end

function Units.PoundFeetToNewtonMeters(poundFeet: number): number
    return poundFeet * Units.NEWTON_METERS_PER_POUND_FOOT
end

--PRESSURE--

function Units.PascalsToPsi(pascals: number): number
    return pascals / Units.PASCALS_PER_PSI
end

function Units.PsiToPascals(psi: number): number
    return psi * Units.PASCALS_PER_PSI
end

function Units.PascalsToBar(pascals: number): number
    return pascals / Units.PASCALS_PER_BAR
end

function Units.BarToPascals(bar: number): number
    return bar * Units.PASCALS_PER_BAR
end

--TEMPERATURE--

function Units.CelsiusToKelvin(celsius: number): number
    return celsius + Units.KELVIN_OFFSET
end

function Units.KelvinToCelsius(kelvin: number): number
    return kelvin - Units.KELVIN_OFFSET
end

function Units.FahrenheitToKelvin(fahrenheit: number): number
    return (fahrenheit - 32) * 5 / 9 + Units.KELVIN_OFFSET
end

function Units.KelvinToFahrenheit(kelvin: number): number
    return (kelvin - Units.KELVIN_OFFSET) * 9 / 5 + 32
end

--MASS FLOW--

function Units.KilogramsPerSecondToGramsPerSecond(kilogramsPerSecond: number): number
    return kilogramsPerSecond * 1000
end

--FUEL ECONOMY--

function Units.CubicMetersToUsGallons(cubicMeters: number): number
    return cubicMeters / Units.CUBIC_METERS_PER_US_GALLON
end

-- Distance per fuel volume (m per m^3) to litres per 100 km
function Units.MetersPerCubicMeterToLitersPer100Km(metersPerCubicMeter: number): number
    return 1e8 / metersPerCubicMeter
end

function Units.MetersPerCubicMeterToMilesPerGallon(metersPerCubicMeter: number): number
    return metersPerCubicMeter * Units.CUBIC_METERS_PER_US_GALLON / Units.METERS_PER_MILE
end

--SPEED--

function Units.MetersPerSecondToKilometersPerHour(metersPerSecond: number): number
    return metersPerSecond * 3.6
end

function Units.MetersPerSecondToMilesPerHour(metersPerSecond: number): number
    return metersPerSecond * 3600 / Units.METERS_PER_MILE
end

function Units.KilometersPerHourToMetersPerSecond(kilometersPerHour: number): number
    return kilometersPerHour / 3.6
end

function Units.MilesPerHourToMetersPerSecond(milesPerHour: number): number
    return milesPerHour * Units.METERS_PER_MILE / 3600
end

return Units

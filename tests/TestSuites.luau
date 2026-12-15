--!strict

-- Every test suite, in run order. Add new suites here; both runners pick them up.

local TestRunner = require("./TestRunner")

local suites: { TestRunner.SuiteEntry } = {
    { Name = "Units", Suite = require("./UnitsTests") },
    { Name = "Interpolation", Suite = require("./InterpolationTests") },
    { Name = "Geometry", Suite = require("./GeometryTests") },
    { Name = "Validation", Suite = require("./ValidationTests") },
    { Name = "Performance", Suite = require("./PerformanceTests") },
    { Name = "Dyno", Suite = require("./DynoTests") },
    { Name = "Intake", Suite = require("./IntakeTests") },
    { Name = "Dynamics", Suite = require("./DynamicsTests") },
    { Name = "Components", Suite = require("./ComponentTests") },
    { Name = "Breathing", Suite = require("./BreathingTests") },
    { Name = "Assembly", Suite = require("./AssemblyTests") },
    { Name = "Vehicle", Suite = require("./VehicleTests") },
    { Name = "DynoRoom", Suite = require("./DynoRoomTests") },
    { Name = "Ecu", Suite = require("./EcuTests") },
    { Name = "Thermal", Suite = require("./ThermalTests") },
}

return suites

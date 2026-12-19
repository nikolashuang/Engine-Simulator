--!strict

local TestRunner = require("./TestRunner")
local CarFixtures = require("./CarFixtures")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local EngineDyno = require("../src/shared/Simulation/Engine/EngineDyno")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local DynoTypes = require("../src/shared/Simulation/Dyno/DynoTypes")
local DynoRequest = require("../src/shared/Simulation/Dyno/DynoRequest")
local DynoReport = require("../src/shared/Simulation/Dyno/DynoReport")
local DynoSession = require("../src/shared/Simulation/Dyno/DynoSession")

-- Builds with the car family available too (tests/CarFixtures)
local function Build(assembly: any, registry: any?): any
    return EngineAssembly.Build(assembly, registry or CarFixtures.Registry)
end


local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local function Request(preset: string): any
    local assembly = ((CarFixtures.Presets :: any)[preset] or (AssemblyConfig.Presets :: any)[preset]) :: EngineTypes.EngineAssembly
    return {
        Name = assembly.Name,
        Parts = table.clone(assembly.Parts),
        Settings = table.clone(assembly.Settings),
    }
end

local function Points(values: { { number } }): { DynoTypes.CurvePoint }
    local points = {}
    for _, value in values do
        table.insert(points, { Rpm = value[1], Torque = value[2], Power = value[3] })
    end
    return points
end

return function(test: TestRunner.TestContext)
    --REQUESTS--

    test.Case("a preset build is a valid request and extra fields are dropped", function()
        local raw = Request("LiterCP4")
        raw.PeakPower = 1e9
        raw.Parts.Nitrous = "NOS_HUGE" -- Not a slot (Turbo became a real optional slot in Phase 7)
        local request = DynoRequest.Sanitize(raw)
        ExpectTrue(request ~= nil)
        local clean = request :: DynoTypes.DynoRequest
        ExpectEqual((clean :: any).PeakPower, nil)
        ExpectEqual((clean.Parts :: any).Nitrous, nil)
        ExpectEqual(clean.Parts.Camshaft, raw.Parts.Camshaft)
        ExpectEqual(clean.Settings.RevLimitRpm, raw.Settings.RevLimitRpm)
    end)

    test.Case("malformed requests are refused with a reason", function()
        local cases: { any } = {
            "not a table",
            {},
            { Parts = {}, Settings = {} },
        }
        local missingSlot = Request("Bike")
        missingSlot.Parts.Flywheel = nil
        table.insert(cases, missingSlot)
        local numberId = Request("Bike")
        numberId.Parts.Block = 5
        table.insert(cases, numberId)
        local notANumber = Request("Bike")
        notANumber.Settings.IdleRpm = 0 / 0
        table.insert(cases, notANumber)
        local hugeLimit = Request("Bike")
        hugeLimit.Settings.RevLimitRpm = math.huge
        table.insert(cases, hugeLimit)
        local limitBelowIdle = Request("Bike")
        limitBelowIdle.Settings.IdleRpm = 2000
        limitBelowIdle.Settings.RevLimitRpm = 1800
        table.insert(cases, limitBelowIdle)

        for index, raw in cases do
            local request, problem = DynoRequest.Sanitize(raw)
            ExpectEqual(request, nil, `case {index}`)
            ExpectTrue(type(problem) == "string", `case {index} gives a reason`)
        end
    end)

    test.Case("long names are cut and empty names get the default", function()
        local raw = Request("Bike")
        raw.Name = string.rep("x", 200)
        local request = DynoRequest.Sanitize(raw) :: DynoTypes.DynoRequest
        ExpectEqual(#request.Name, DynoRequest.MAX_NAME_LENGTH)
        raw.Name = ""
        ExpectEqual((DynoRequest.Sanitize(raw) :: DynoTypes.DynoRequest).Name, DynoRequest.DEFAULT_NAME)
    end)

    --BANDS AND AVERAGES--

    test.Case("power band edges are interpolated between sweep points", function()
        -- Peak 100 W at 3000; 90 W threshold crossed halfway between 2000 (80) and 3000, and at 3500 on the way down
        local points = Points({ { 1000, 0, 50 }, { 2000, 0, 80 }, { 3000, 0, 100 }, { 4000, 0, 80 } })
        local band = DynoReport.GetBand(points, "Power", 0.9)
        ExpectNear(band.LowRpm, 2500)
        ExpectNear(band.HighRpm, 3500)
    end)

    test.Case("average power is the area under the curve over the width", function()
        local flat = Points({ { 1000, 0, 60 }, { 2000, 0, 60 }, { 3000, 0, 60 } })
        ExpectNear(DynoReport.GetAveragePower(flat, 1200, 2700), 60)
        -- Straight line 0 W at 1000 to 100 W at 3000: mean over 1000-3000 is 50 W
        local ramp = Points({ { 1000, 0, 0 }, { 2000, 0, 50 }, { 3000, 0, 100 } })
        ExpectNear(DynoReport.GetAveragePower(ramp, 1000, 3000), 50)
        ExpectNear(DynoReport.GetAveragePower(ramp, 1500, 2500), 50)
    end)

    --WARNINGS--

    test.Case("dyno warnings appear once per code with the first rpm, worst first", function()
        local issues: { EngineTypes.AssemblyIssue } = {
            { Code = "INFO_THING", Outcome = "Compatible", Field = "x", Message = "fyi" },
            { Code = "BAD_FIT", Outcome = "Unreliable", Field = "Parts.Pistons", Message = "tight" },
        }
        local dyno: { EngineTypes.DynoWarning } = {
            { Code = "ABOVE_RECOMMENDED_MAX", Rpm = 7000, Message = "a" },
            { Code = "ABOVE_RECOMMENDED_MAX", Rpm = 7250, Message = "a" },
            { Code = "ABOVE_MECHANICAL_MAX", Rpm = 7500, Message = "b" },
            { Code = "ABOVE_MECHANICAL_MAX", Rpm = 7750, Message = "b" },
        }
        local warnings = DynoReport.CollectWarnings(issues, dyno)
        ExpectEqual(#warnings, 4)
        ExpectEqual(warnings[1].Code, "ABOVE_MECHANICAL_MAX")
        ExpectEqual(warnings[1].Severity, "Error")
        ExpectEqual(warnings[1].Rpm, 7500)
        ExpectEqual(warnings[#warnings].Severity, "Info")
    end)

    --SESSIONS--

    test.Case("a session run matches the dyno sweep of the same build", function()
        local session = DynoSession.New()
        local response = DynoSession.Run(session, Request("Bike"), 0)
        ExpectTrue(response.Ok)
        local run = response.Run :: DynoTypes.DynoRun
        local direct = EngineDyno.RunSweep(Build(AssemblyConfig.Presets.Bike).Config :: EngineTypes.EngineConfiguration)
        ExpectTrue(run.HasCurve)
        ExpectEqual(#run.Points, #direct.Rows)
        ExpectNear(run.PeakPower, direct.PeakPower, 1e-9)
        ExpectNear(run.PeakTorque, direct.PeakTorque, 1e-9)
        ExpectEqual(run.PeakPowerRpm, direct.PeakPowerRpm)
        ExpectTrue(run.PowerBand.LowRpm < run.PeakPowerRpm and run.PowerBand.HighRpm >= run.PeakPowerRpm)
        ExpectTrue(run.AveragePowerInBand <= run.PeakPower and run.AveragePowerInBand >= run.PeakPower * DynoReport.BAND_FRACTION)
        for _, point in run.Points do
            ExpectNear(point.Power, point.Torque * point.Rpm * 2 * math.pi / 60, 1e-6, "power comes from torque")
        end
    end)

    test.Case("runs are rate limited, numbered and the history is capped", function()
        local session = DynoSession.New()
        ExpectTrue(DynoSession.Run(session, Request("Bike"), 0).Ok)
        local tooSoon = DynoSession.Run(session, Request("Bike"), 0.5)
        ExpectTrue(not tooSoon.Ok and tooSoon.Error ~= nil)

        local time = 0
        for _ = 1, DynoSession.HISTORY_SIZE + 3 do
            time += DynoSession.MIN_INTERVAL
            ExpectTrue(DynoSession.Run(session, Request("Bike"), time).Ok)
        end
        ExpectEqual(#session.Runs, DynoSession.HISTORY_SIZE)
        ExpectEqual(session.Runs[#session.Runs].Id, DynoSession.HISTORY_SIZE + 4)
        ExpectEqual(DynoSession.GetRun(session, 1), nil)
    end)

    test.Case("a build that cannot be assembled still reports why, with no curve", function()
        local raw = Request("Bike")
        raw.Parts.Crankshaft = "CRK_536_FLAT" -- A liter crank in the 600 crankcase
        local response = DynoSession.Run(DynoSession.New(), raw, 0)
        ExpectTrue(response.Ok)
        local run = response.Run :: DynoTypes.DynoRun
        ExpectEqual(run.Outcome, "CannotAssemble")
        ExpectTrue(not run.HasCurve)
        ExpectEqual(#run.Points, 0)
        ExpectEqual(run.Warnings[1].Severity, "Error")
    end)

    test.Case("comparing runs gives B minus A at the same rpm", function()
        local session = DynoSession.New()
        local stock = DynoSession.Run(session, Request("Bike"), 0).Run :: DynoTypes.DynoRun
        local track = DynoSession.Run(session, Request("LiterCP4"), 2).Run :: DynoTypes.DynoRun

        local same = DynoReport.Compare(stock, stock)
        ExpectNear(same.PeakPowerDelta, 0)
        for _, point in same.Points do
            ExpectNear(point.TorqueDelta, 0, 1e-9)
        end

        local comparison = DynoReport.Compare(stock, track)
        ExpectNear(comparison.PeakPowerDelta, track.PeakPower - stock.PeakPower)
        ExpectTrue(#comparison.Points > 0)
        local last = comparison.Points[#comparison.Points]
        ExpectTrue(last.Rpm <= track.Points[#track.Points].Rpm)
    end)
end

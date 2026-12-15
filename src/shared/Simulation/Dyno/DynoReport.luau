--!strict

-- Turns an assembly and its dyno sweep into a DynoRun the UI can show, and compares two runs.
-- Pure post-processing of model output: no number here changes what the engine makes.

local DynoTypes = require("./DynoTypes")
local EngineTypes = require("../Engine/EngineTypes")
local EngineEcu = require("../Engine/EngineEcu")
local EngineThermal = require("../Engine/EngineThermal")
local EnginePerformance = require("../Engine/EnginePerformance")
local EngineGeometry = require("../Engine/EngineGeometry")
local Interpolation = require("../../Utilities/Interpolation")

type CurvePoint = DynoTypes.CurvePoint
type Band = DynoTypes.Band
type DynoRun = DynoTypes.DynoRun
type ReportWarning = DynoTypes.ReportWarning

local DynoReport = {}

DynoReport.BAND_FRACTION = 0.9 -- Power band / torque band: at or above 90% of peak

local OUTCOME_SEVERITY: { [EngineTypes.AssemblyOutcome]: EngineTypes.ValidationSeverity } = {
    CannotAssemble = "Error",
    Unreliable = "Warning",
    PoorPerformance = "Warning",
    Compatible = "Info",
}

local DYNO_SEVERITY: { [string]: EngineTypes.ValidationSeverity } = {
    ABOVE_MECHANICAL_MAX = "Error",
    PISTON_SPEED_HIGH = "Warning",
    ABOVE_RECOMMENDED_MAX = "Warning",
    FUEL_CUT = "Info",
    KNOCK = "Error",
    KNOCK_RETARD = "Info",
}

local SEVERITY_ORDER: { [EngineTypes.ValidationSeverity]: number } = { Error = 1, Warning = 2, Info = 3 }

--BANDS--

local function GetValue(point: CurvePoint, field: "Torque" | "Power"): number
    return if field == "Torque" then point.Torque else point.Power
end

-- Contiguous RPM range around the peak where the curve stays at or above fraction x peak.
-- Edges are interpolated between sweep points.
function DynoReport.GetBand(points: { CurvePoint }, field: "Torque" | "Power", fraction: number): Band
    if #points == 0 then return { LowRpm = 0, HighRpm = 0 } end

    local peakIndex = 1
    for index, point in points do
        if GetValue(point, field) > GetValue(points[peakIndex], field) then peakIndex = index end
    end
    local threshold = GetValue(points[peakIndex], field) * fraction

    local function Crossing(inside: CurvePoint, outside: CurvePoint): number
        local a = GetValue(inside, field)
        local b = GetValue(outside, field)
        if a == b then return inside.Rpm end
        return inside.Rpm + (outside.Rpm - inside.Rpm) * (a - threshold) / (a - b)
    end

    local low = points[1].Rpm
    for index = peakIndex, 2, -1 do
        if GetValue(points[index - 1], field) < threshold then
            low = Crossing(points[index], points[index - 1])
            break
        end
    end

    local high = points[#points].Rpm
    for index = peakIndex, #points - 1 do
        if GetValue(points[index + 1], field) < threshold then
            high = Crossing(points[index], points[index + 1])
            break
        end
    end

    return { LowRpm = low, HighRpm = high }
end

local function PowerCurve(points: { CurvePoint }): Interpolation.Curve
    local curve = {}
    for _, point in points do
        table.insert(curve, { X = point.Rpm, Y = point.Power })
    end
    return curve
end

-- Mean power between two RPMs: trapezoid area under the curve divided by the width
function DynoReport.GetAveragePower(points: { CurvePoint }, lowRpm: number, highRpm: number): number
    if #points == 0 then return 0 end

    local curve = PowerCurve(points)
    if highRpm <= lowRpm then return Interpolation.EvaluateCurve(curve, lowRpm) end

    local rpms = { lowRpm }
    for _, point in points do
        if point.Rpm > lowRpm and point.Rpm < highRpm then table.insert(rpms, point.Rpm) end
    end
    table.insert(rpms, highRpm)

    local area = 0
    for index = 2, #rpms do
        local a = Interpolation.EvaluateCurve(curve, rpms[index - 1])
        local b = Interpolation.EvaluateCurve(curve, rpms[index])
        area += (a + b) / 2 * (rpms[index] - rpms[index - 1])
    end
    return area / (highRpm - lowRpm)
end

--WARNINGS--

-- Assembly issues and dyno warnings in one list, worst first. Dyno warnings repeat at every RPM
-- step they apply to, so each code is kept once with the first RPM it appears at.
function DynoReport.CollectWarnings(issues: { EngineTypes.AssemblyIssue }, dynoWarnings: { EngineTypes.DynoWarning }): { ReportWarning }
    local warnings: { ReportWarning } = {}

    for _, issue in issues do
        table.insert(warnings, {
            Source = "Assembly",
            Severity = OUTCOME_SEVERITY[issue.Outcome],
            Code = issue.Code,
            Message = issue.Message,
            Suggestion = issue.Suggestion,
        })
    end

    local seen: { [string]: boolean } = {}
    for _, warning in dynoWarnings do
        if not seen[warning.Code] then
            seen[warning.Code] = true
            table.insert(warnings, {
                Source = "Dyno",
                Severity = DYNO_SEVERITY[warning.Code] or "Warning",
                Code = warning.Code,
                Message = `{warning.Message} From {math.floor(warning.Rpm + 0.5)} rpm.`,
                Rpm = warning.Rpm,
            })
        end
    end

    table.sort(warnings, function(a: ReportWarning, b: ReportWarning): boolean
        local orderA = SEVERITY_ORDER[a.Severity]
        local orderB = SEVERITY_ORDER[b.Severity]
        if orderA ~= orderB then return orderA < orderB end
        return (a.Rpm or 0) < (b.Rpm or 0)
    end)

    return warnings
end

--RUNS--

local function GetPeakBoost(dyno: EngineTypes.DynoResult): number
    local peak = 0
    for _, row in dyno.Rows do
        peak = math.max(peak, row.ManifoldPressure - dyno.Settings.AmbientPressure)
    end
    return peak
end

function DynoReport.Create(id: number, assembly: EngineTypes.EngineAssembly, result: EngineTypes.AssemblyResult, dyno: EngineTypes.DynoResult?): DynoRun
    local points: { CurvePoint } = {}
    if dyno then
        for _, row in dyno.Rows do
            table.insert(points, {
                Rpm = row.Rpm,
                Torque = row.Torque,
                Power = row.Power,
                ManifoldPressure = row.ManifoldPressure,
                Lambda = row.Lambda,
                SparkAdvance = row.SparkAdvance,
                KnockRetard = row.KnockRetard,
            })
        end
    end

    local powerBand = DynoReport.GetBand(points, "Power", DynoReport.BAND_FRACTION)
    local derived = result.Derived

    local heatAtPeak = 0
    local config = result.Config
    if dyno and config then
        for _, row in dyno.Rows do
            if row.Rpm ~= dyno.PeakPowerRpm then continue end
            local frictionTorque = EnginePerformance.GetTorqueFromMep(row.FrictionMep, EngineGeometry.GetDisplacement(config))
            local fuelPower = EngineThermal.GetFuelPower(config, row.FuelMassFlow, row.Lambda)
            heatAtPeak = EngineThermal.GetHeatLoad(config, fuelPower, frictionTorque * row.AngularVelocity)
            break
        end
    end

    return {
        Id = id,
        Name = assembly.Name,
        Parts = table.clone(assembly.Parts),
        Settings = table.clone(assembly.Settings),
        Tune = table.clone(assembly.Tune or EngineEcu.DEFAULT_TUNE),
        Outcome = result.Outcome,
        HasCurve = dyno ~= nil,
        Displacement = if dyno and derived then derived.Displacement else 0,
        CompressionRatio = if dyno and derived then derived.CompressionRatio else 0,
        Points = points,
        PeakTorque = if dyno then dyno.PeakTorque else 0,
        PeakTorqueRpm = if dyno then dyno.PeakTorqueRpm else 0,
        PeakPower = if dyno then dyno.PeakPower else 0,
        PeakPowerRpm = if dyno then dyno.PeakPowerRpm else 0,
        TorqueBand = DynoReport.GetBand(points, "Torque", DynoReport.BAND_FRACTION),
        PowerBand = powerBand,
        AveragePowerInBand = DynoReport.GetAveragePower(points, powerBand.LowRpm, powerBand.HighRpm),
        HeatToCoolantAtPeakPower = heatAtPeak,
        PeakBoost = if dyno then GetPeakBoost(dyno) else 0,
        Warnings = DynoReport.CollectWarnings(result.Issues, if dyno then dyno.Warnings else {}),
    }
end

-- B relative to A, at A's RPM points where both runs have data
function DynoReport.Compare(a: DynoRun, b: DynoRun): DynoTypes.Comparison
    local comparison: DynoTypes.Comparison = {
        PeakTorqueDelta = b.PeakTorque - a.PeakTorque,
        PeakPowerDelta = b.PeakPower - a.PeakPower,
        AveragePowerInBandDelta = b.AveragePowerInBand - a.AveragePowerInBand,
        Points = {},
    }
    if #a.Points == 0 or #b.Points < 2 then return comparison end

    local torqueB = {}
    for _, point in b.Points do
        table.insert(torqueB, { X = point.Rpm, Y = point.Torque })
    end
    local powerB = PowerCurve(b.Points)
    local lowRpm = b.Points[1].Rpm
    local highRpm = b.Points[#b.Points].Rpm

    for _, point in a.Points do
        if point.Rpm >= lowRpm and point.Rpm <= highRpm then
            table.insert(comparison.Points, {
                Rpm = point.Rpm,
                TorqueDelta = Interpolation.EvaluateCurve(torqueB, point.Rpm) - point.Torque,
                PowerDelta = Interpolation.EvaluateCurve(powerB, point.Rpm) - point.Power,
            })
        end
    end

    return comparison
end

return DynoReport

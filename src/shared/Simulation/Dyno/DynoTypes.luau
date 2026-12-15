--!strict

-- Dyno room types. A DynoRun is what the server sends back for one pull: plain data, safe to
-- replicate, everything in SI units (convert at the UI).

local EngineTypes = require("../Engine/EngineTypes")

export type CurvePoint = {
    Rpm: number,
    Torque: number, -- N*m at the crank (brake)
    Power: number, -- W, from Torque * angular speed
    ManifoldPressure: number, -- Pa absolute; above ambient = boost
    Lambda: number,
    SparkAdvance: number, -- deg BTDC fired
    KnockRetard: number, -- deg pulled by knock control
}

-- RPM range where a curve stays at or above a share of its peak, around the peak
export type Band = {
    LowRpm: number,
    HighRpm: number,
}

export type WarningSource = "Assembly" | "Dyno"

export type ReportWarning = {
    Source: WarningSource,
    Severity: EngineTypes.ValidationSeverity,
    Code: string,
    Message: string,
    Rpm: number?, -- First RPM it appears at, for dyno warnings
    Suggestion: string?,
}

export type DynoRun = {
    Id: number, -- Per player, counts up
    Name: string,
    Parts: EngineTypes.AssemblyParts,
    Settings: EngineTypes.AssemblySettings,
    Tune: EngineTypes.EcuTune,
    Outcome: EngineTypes.AssemblyOutcome,
    HasCurve: boolean, -- False when the build cannot be assembled
    Displacement: number, -- m^3, 0 without a curve
    CompressionRatio: number, -- 0 without a curve
    Points: { CurvePoint },
    PeakTorque: number,
    PeakTorqueRpm: number,
    PeakPower: number,
    PeakPowerRpm: number,
    TorqueBand: Band, -- Torque at or above BAND_FRACTION of peak
    PowerBand: Band, -- Power at or above BAND_FRACTION of peak
    AveragePowerInBand: number, -- W, mean power across PowerBand (area under the curve / width)
    PeakBoost: number, -- Pa gauge, highest manifold pressure above ambient (0 for NA)
    HeatToCoolantAtPeakPower: number, -- W the cooling system must remove at peak power (fuel share + friction)
    Warnings: { ReportWarning },
}

export type ComparisonPoint = {
    Rpm: number,
    TorqueDelta: number, -- N*m, B - A
    PowerDelta: number, -- W, B - A
}

-- B relative to A
export type Comparison = {
    PeakTorqueDelta: number,
    PeakPowerDelta: number,
    AveragePowerInBandDelta: number,
    Points: { ComparisonPoint }, -- Over the RPM range both runs cover
}

-- What a client may ask for: parts, settings and tune only, never numbers about the result
export type DynoRequest = {
    Name: string,
    Parts: EngineTypes.AssemblyParts,
    Settings: EngineTypes.AssemblySettings,
    Tune: EngineTypes.EcuTune,
}

return {}

--!strict

-- Steady-state dyno sweep: evaluates EnginePerformance at fixed RPM steps at wide open throttle.
-- Every number in the result comes from the model; nothing here shapes the curve.

local EngineTypes = require("./EngineTypes")
local EnginePerformance = require("./EnginePerformance")
local EngineEcu = require("./EngineEcu")

type EngineConfiguration = EngineTypes.EngineConfiguration
type DynoSettings = EngineTypes.DynoSettings
type DynoResult = EngineTypes.DynoResult
type DynoWarning = EngineTypes.DynoWarning
type PerformanceResult = EngineTypes.PerformanceResult

local EngineDyno = {}

EngineDyno.Defaults = {
    START_RPM = 1000,
    STEP_RPM = 250,
    AMBIENT_PRESSURE = 101325, -- Pa, standard sea level
    INTAKE_TEMPERATURE = 298.15, -- K, 25 C
}

function EngineDyno.GetDefaultSettings(config: EngineConfiguration): DynoSettings
    local defaults = EngineDyno.Defaults

    return {
        StartRpm = defaults.START_RPM,
        EndRpm = config.Limits.RevLimitRpm,
        StepRpm = defaults.STEP_RPM,
        AmbientPressure = defaults.AMBIENT_PRESSURE,
        IntakeTemperature = defaults.INTAKE_TEMPERATURE,
        Lambda = nil, -- From the ECU's lambda map
    }
end

local function CollectWarnings(config: EngineConfiguration, row: PerformanceResult, warnings: { DynoWarning })
    local limits = config.Limits

    if row.MeanPistonSpeed > limits.MaxMeanPistonSpeed then
        table.insert(warnings, {
            Code = "PISTON_SPEED_HIGH",
            Rpm = row.Rpm,
            Message = string.format("Mean piston speed %.1f m/s exceeds %.1f m/s.", row.MeanPistonSpeed, limits.MaxMeanPistonSpeed),
        })
    end

    if row.Rpm > limits.MechanicalMaxRpm then
        table.insert(warnings, {
            Code = "ABOVE_MECHANICAL_MAX",
            Rpm = row.Rpm,
            Message = "RPM exceeds the mechanical maximum.",
        })
    elseif row.Rpm > limits.RecommendedMaxRpm then
        table.insert(warnings, {
            Code = "ABOVE_RECOMMENDED_MAX",
            Rpm = row.Rpm,
            Message = "RPM exceeds the recommended continuous maximum.",
        })
    end

    if row.KnockIntensity > 0 then
        table.insert(warnings, {
            Code = "KNOCK",
            Rpm = row.Rpm,
            Message = string.format("Knocking: spark is %.1f° past the knock limit with knock control off. This damages pistons.", row.KnockIntensity),
        })
    elseif row.KnockRetard > 0 then
        table.insert(warnings, {
            Code = "KNOCK_RETARD",
            Rpm = row.Rpm,
            Message = string.format("Knock control pulled %.1f° of spark; the tune asks for more than this fuel allows.", row.KnockRetard),
        })
    end

    if row.FuelCut then
        table.insert(warnings, {
            Code = "FUEL_CUT",
            Rpm = row.Rpm,
            Message = "Above the ECU rev limit; fuel is cut and torque is friction only.",
        })
    end
end

function EngineDyno.RunSweep(config: EngineConfiguration, settings: DynoSettings?): DynoResult
    local sweep = settings or EngineDyno.GetDefaultSettings(config)
    if sweep.StepRpm <= 0 then error("StepRpm must be positive", 2) end
    if sweep.EndRpm < sweep.StartRpm then error("EndRpm must not be below StartRpm", 2) end

    local rows: { PerformanceResult } = {}
    local warnings: { DynoWarning } = {}

    local peakTorque = -math.huge
    local peakTorqueRpm = 0
    local peakPower = -math.huge
    local peakPowerRpm = 0

    -- Fixed steps from StartRpm, plus EndRpm itself when the steps do not land on it
    local rpmPoints: { number } = {}
    local stepCount = math.floor((sweep.EndRpm - sweep.StartRpm) / sweep.StepRpm + 1e-9)
    for step = 0, stepCount do
        table.insert(rpmPoints, sweep.StartRpm + step * sweep.StepRpm)
    end
    if rpmPoints[#rpmPoints] < sweep.EndRpm then
        table.insert(rpmPoints, sweep.EndRpm)
    end

    for _, rpm in rpmPoints do
        local mapLambda, sparkAdvance = EngineEcu.GetCommand(config, rpm, 1) -- Wide open throttle: load 1
        local row = EnginePerformance.Evaluate(config, {
            Rpm = rpm,
            ManifoldPressure = sweep.AmbientPressure,
            AmbientPressure = sweep.AmbientPressure,
            IntakeTemperature = sweep.IntakeTemperature,
            Lambda = sweep.Lambda or mapLambda,
            SparkAdvance = sparkAdvance,
            KnockControl = config.Ecu.KnockControl,
        })
        table.insert(rows, row)
        CollectWarnings(config, row, warnings)

        if row.Torque > peakTorque then
            peakTorque = row.Torque
            peakTorqueRpm = rpm
        end
        if row.Power > peakPower then
            peakPower = row.Power
            peakPowerRpm = rpm
        end
    end

    return {
        EngineName = config.Name,
        Settings = sweep,
        Rows = rows,
        PeakTorque = peakTorque,
        PeakTorqueRpm = peakTorqueRpm,
        PeakPower = peakPower,
        PeakPowerRpm = peakPowerRpm,
        Warnings = warnings,
    }
end

return EngineDyno

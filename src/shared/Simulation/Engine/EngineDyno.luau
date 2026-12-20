--!strict

-- Steady-state dyno sweep: evaluates EnginePerformance at fixed RPM steps at wide open throttle.
-- Every number in the result comes from the model; nothing here shapes the curve.

local EngineTypes = require("./EngineTypes")
local EnginePerformance = require("./EnginePerformance")
local EngineEcu = require("./EngineEcu")
local EngineThermal = require("./EngineThermal")
local EngineSimulator = require("./EngineSimulator")
local EngineWear = require("./EngineWear")
local EngineTurbo = require("./EngineTurbo")
local EngineGeometry = require("./EngineGeometry")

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

--BOOSTED--
-- A turbo engine's boost depends on how fast the turbo spins, which depends on the exhaust it has
-- been fed. The dyno holds each rpm with the dynamic engine at full throttle until the turbo and
-- wastegate settle, carrying the turbo from point to point like a slow real sweep, then reads the
-- settled point. Coolant and oil are held at operating temperature and the engine never wears
-- during the sweep; settings.Condition reads a used engine's worn parts.
-- Boosted sweeps run at standard conditions (EngineSimulator.Environment).

local FIRST_SETTLE_TIME = 3 -- s
local SETTLE_TIME = 1.5 -- s per point after the first
local LIMITER_MARGIN_RPM = 150

type BoostedRig = { State: EngineTypes.EngineState, Input: EngineTypes.EngineInput }

local function NewBoostedRig(config: EngineConfiguration): BoostedRig
    local state = EngineSimulator.NewState(config)
    state.IsRunning = true
    local input = EngineSimulator.NewInput()
    input.IgnitionOn = true
    input.Throttle = 1
    return { State = state, Input = input }
end

local function EvaluateBoosted(config: EngineConfiguration, rig: BoostedRig, rpm: number, sweep: DynoSettings, settleTime: number): PerformanceResult
    local state = rig.State
    local operating = config.Thermal.OperatingTemperature
    local dt = EngineSimulator.FIXED_DT
    -- Each step spins the unloaded crank up a little before it is held again, so settle points at
    -- the limiter a margin below it; otherwise the limiter cuts fuel and starves the turbo
    local holdRpm = math.min(rpm, config.Limits.RevLimitRpm - LIMITER_MARGIN_RPM)
    for _ = 1, math.floor(settleTime / dt + 0.5) do
        EngineSimulator.SetRunning(config, state, holdRpm)
        state.CoolantTemperature = operating
        state.OilTemperature = operating
        state.Failure = nil
        EngineSimulator.Step(config, state, rig.Input, dt)
    end
    state.Condition = EngineWear.NewCondition()
    local condition = sweep.Condition

    local ambient = EngineSimulator.Environment.AMBIENT_PRESSURE
    local mapLambda, sparkAdvance = EngineEcu.GetCommand(config, rpm, state.ManifoldPressure / ambient)
    local row = EnginePerformance.Evaluate(config, {
        Rpm = rpm,
        ManifoldPressure = state.ManifoldPressure,
        AmbientPressure = ambient,
        IntakeTemperature = state.IntakeTemperature,
        Lambda = sweep.Lambda or mapLambda,
        SparkAdvance = sparkAdvance,
        KnockControl = config.Ecu.KnockControl,
        ExhaustPressure = state.ExhaustManifoldPressure,
        IndicatedWorkFactor = if condition then EngineWear.GetIndicatedWorkFactor(condition) else nil,
        FrictionFactor = if condition then EngineWear.GetFrictionFactor(condition) else nil,
    })

    -- A supercharger is driven by the crank, so the brake figures pay for it
    local turbo = config.ForcedInduction :: EngineTypes.TurboModel
    if turbo.DriveRatio then
        local driveTorque = EngineTurbo.GetDriveTorque(turbo, row.AirMassFlow, row.AngularVelocity)
        row.Torque -= driveTorque
        row.Power = row.Torque * row.AngularVelocity
        row.BrakeMep -= driveTorque * 4 * math.pi / EngineGeometry.GetDisplacement(config)
    end
    return row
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

    local boosted = if config.ForcedInduction then NewBoostedRig(config) else nil
    -- The dyno cell holds coolant at operating temperature, so the charge picks up the same engine heat as on the road
    local naIntakeTemperature = EngineThermal.GetIntakeTemperature(config.Thermal, sweep.IntakeTemperature, config.Thermal.OperatingTemperature)

    for index, rpm in rpmPoints do
        local row
        if boosted then
            row = EvaluateBoosted(config, boosted, rpm, sweep, if index == 1 then FIRST_SETTLE_TIME else SETTLE_TIME)
        else
            local mapLambda, sparkAdvance = EngineEcu.GetCommand(config, rpm, 1) -- Wide open throttle: load 1
            row = EnginePerformance.Evaluate(config, {
                Rpm = rpm,
                ManifoldPressure = sweep.AmbientPressure,
                AmbientPressure = sweep.AmbientPressure,
                IntakeTemperature = naIntakeTemperature,
                Lambda = sweep.Lambda or mapLambda,
                SparkAdvance = sparkAdvance,
                KnockControl = config.Ecu.KnockControl,
                IndicatedWorkFactor = if sweep.Condition then EngineWear.GetIndicatedWorkFactor(sweep.Condition) else nil,
                FrictionFactor = if sweep.Condition then EngineWear.GetFrictionFactor(sweep.Condition) else nil,
            })
        end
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

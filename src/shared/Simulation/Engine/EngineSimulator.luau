--!strict

--[[----------------------------------------------------------------------------------------

DYNAMIC ENGINE SIMULATION

Fixed-step rotational dynamics on top of the steady-state EnginePerformance model:

    I * dw/dt = T_combustion + T_starter - T_losses - T_load

Throttle sets the inlet area, the intake model sets manifold pressure, manifold pressure and
RPM set combustion torque. RPM is never commanded directly; it is the result of net torque
and inertia. Running, stalling and the rev limiter all emerge from the same equations.

Use Advance(config, state, input, elapsed) from frame-driven code; it always runs whole
FIXED_DT steps, so results never depend on frame rate.

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")
local EngineGeometry = require("./EngineGeometry")
local EngineIntake = require("./EngineIntake")
local EnginePerformance = require("./EnginePerformance")
local EngineEcu = require("./EngineEcu")
local EngineThermal = require("./EngineThermal")
local EngineWear = require("./EngineWear")
local EngineTurbo = require("./EngineTurbo")
local Interpolation = require("../../Utilities/Interpolation")

type EngineConfiguration = EngineTypes.EngineConfiguration
type EngineInput = EngineTypes.EngineInput
type EngineState = EngineTypes.EngineState

local SPECIFIC_GAS_CONSTANT_AIR = 287.05
local FOUR_STROKE_CYCLE_ANGLE = 4 * math.pi -- 720 degrees
local RADIANS_PER_SECOND_PER_RPM = 2 * math.pi / 60

local EngineSimulator = {}

EngineSimulator.FIXED_DT = 1 / 240 -- s, chosen by the convergence test in tests/DynamicsTests
EngineSimulator.MAX_STEPS_PER_ADVANCE = 240 -- Never simulate more than 1 s per call (hitch guard)

EngineSimulator.Environment = {
    AMBIENT_PRESSURE = 101325, -- Pa
    AMBIENT_TEMPERATURE = 298.15, -- K, air around the engine and into the intake before heating
}

local MIN_BOOST_FRACTION = 0.5 -- Boost pressure floor as a share of ambient (intercooler loss at a stalled turbo)

EngineSimulator.OVERRUN_CUT_HYSTERESIS_RPM = 300 -- Fuel returns this far below the overrun cut rpm
EngineSimulator.CLOSED_THROTTLE = 0.01 -- Pedal at or below this counts as closed for overrun cut
local IDLE_INTEGRATION_BAND_RPM = 400 -- Idle control learns only within this far of the idle target (estimate)

-- Total inertia at the crank: rotating parts + reciprocating parts averaged over a revolution.
-- Reciprocating equivalent ~ n * m * r^2 / 2 (piston speed varies, so it is a cycle average).
function EngineSimulator.GetRotationalInertia(config: EngineConfiguration): number
    local inertia = config.Inertia
    local crankRadius = EngineGeometry.GetCrankRadius(config.Stroke)
    local reciprocatingEquivalent = config.CylinderCount * inertia.ReciprocatingMass * crankRadius * crankRadius / 2

    return inertia.Crankshaft + inertia.Flywheel + inertia.Accessories + reciprocatingEquivalent
end

-- startTemperature: K for coolant and oil; nil = warmed up (Thermal.OperatingTemperature)
function EngineSimulator.NewState(config: EngineConfiguration, startTemperature: number?): EngineState
    local state: EngineState = {
        Time = 0,
        AngularVelocity = 0,
        CrankAngle = 0,
        ManifoldPressure = EngineSimulator.Environment.AMBIENT_PRESSURE,

        IsRunning = false,
        CrankSyncAngle = 0,
        RevLimiterActive = false,
        IdleBypassFraction = config.Control.IdleBaseBypass,
        IdleIntegral = 0,
        TimeAccumulator = 0,

        Rpm = 0,
        CombustionTorque = 0,
        LossTorque = 0,
        StarterTorque = 0,
        BrakeTorque = 0,
        NetTorque = 0,
        AirMassFlow = 0,
        FuelMassFlow = 0,
        FuelUsed = 0,
        Lambda = 1,
        SparkAdvance = 0,
        KnockRetard = 0,
        KnockIntensity = 0,
        OverrunCutActive = false,

        CoolantTemperature = 0,
        OilTemperature = 0,
        IntakeTemperature = 0,
        ThermostatOpening = 0,
        FanOn = false,
        HeatToCoolant = 0,
        HeatRejected = 0,
        Condition = EngineWear.NewCondition(),
        Failure = nil,
        Revolutions = 0,
        RunTime = 0,

        TurboSpeed = if config.ForcedInduction then EngineTurbo.IDLE_SHAFT_SPEED else 0,
        BoostPressure = EngineSimulator.Environment.AMBIENT_PRESSURE,
        ChargeTemperature = EngineSimulator.Environment.AMBIENT_TEMPERATURE,
        ExhaustManifoldPressure = EngineSimulator.Environment.AMBIENT_PRESSURE,
        WastegateOpening = 0,
        WastegateIntegral = 0,
    }
    EngineThermal.Reset(config, state, startTemperature or config.Thermal.OperatingTemperature, EngineSimulator.Environment.AMBIENT_TEMPERATURE)
    return state
end

-- Puts the crank at rpm as an engine that is already running, with the ECU in sync (tests, dyno rigs)
function EngineSimulator.SetRunning(config: EngineConfiguration, state: EngineState, rpm: number)
    state.AngularVelocity = rpm * RADIANS_PER_SECOND_PER_RPM
    state.Rpm = rpm
    state.IsRunning = true
    state.CrankSyncAngle = config.Control.SyncRevolutions * 2 * math.pi
end

function EngineSimulator.NewInput(): EngineInput
    return {
        Throttle = 0,
        IgnitionOn = false,
        StarterEngaged = false,
        LoadTorque = 0,
        CoolingAirSpeed = nil,
    }
end

--IDLE AND LIMITER CONTROL--

local function UpdateIdleControl(config: EngineConfiguration, state: EngineState, dt: number)
    local control = config.Control
    local rpmError = config.Limits.IdleRpm - state.Rpm

    -- Integrate only while running near idle. Cranking would wind the integrator up, and far above idle
    -- the error says nothing about idle air: the ECU keeps the opening it learned at idle and comes back
    -- to it, instead of storing opening on the way up that bounced the revs off the overrun cut coming down.
    if state.IsRunning and math.abs(rpmError) <= IDLE_INTEGRATION_BAND_RPM then
        state.IdleIntegral += rpmError * dt
    end

    -- Anti-windup: the integral term alone never pushes past the valve limits
    if control.IdleIntegralGain > 0 then
        local low = -control.IdleBaseBypass / control.IdleIntegralGain
        local high = (1 - control.IdleBaseBypass) / control.IdleIntegralGain
        state.IdleIntegral = math.clamp(state.IdleIntegral, low, high)
    end

    -- Dashpot: coming down onto idle the valve keeps more of its learned opening the closer the revs
    -- are, so they land on idle instead of dropping through it
    local learned = math.clamp(control.IdleBaseBypass + control.IdleIntegralGain * state.IdleIntegral, 0, 1)
    local dashpot = learned * math.clamp(1 + rpmError / IDLE_INTEGRATION_BAND_RPM, 0, 1)
    local unclamped = learned + control.IdleProportionalGain * rpmError
    state.IdleBypassFraction = math.clamp(unclamped, if rpmError < 0 then dashpot else 0, 1)
end

local function UpdateRevLimiter(config: EngineConfiguration, state: EngineState)
    local limit = config.Limits.RevLimitRpm

    if state.Rpm > limit then
        state.RevLimiterActive = true
    elseif state.Rpm < limit - config.Control.RevLimitHysteresisRpm then
        state.RevLimiterActive = false
    end
end

-- Boost target scales with the pedal; the wastegate spring sets the lowest boost it can hold
local function UpdateWastegate(config: EngineConfiguration, turbo: EngineTypes.TurboModel, state: EngineState, input: EngineInput, ambientPressure: number, dt: number)
    local target = ambientPressure + math.max(config.Ecu.BoostTarget * math.clamp(input.Throttle, 0, 1), turbo.SpringBoost)
    local overboost = state.BoostPressure - target
    local maxIntegral = 1 / turbo.WastegateIntegralGain

    state.WastegateIntegral = math.clamp(state.WastegateIntegral + overboost * dt, 0, maxIntegral)
    state.WastegateOpening = math.clamp(turbo.WastegateGain * overboost + turbo.WastegateIntegralGain * state.WastegateIntegral, 0, 1)
end

local function GetStarterTorque(config: EngineConfiguration, rpm: number): number
    local starter = config.Starter

    return starter.StallTorque * math.max(0, 1 - rpm / starter.NoLoadRpm)
end

--STEP--

function EngineSimulator.Step(config: EngineConfiguration, state: EngineState, input: EngineInput, dt: number)
    if not (dt > 0 and dt <= 0.05) then
        error("dt must be in (0, 0.05] s; use Advance for frame-driven updates", 2)
    end

    local environment = EngineSimulator.Environment
    local ambientPressure = environment.AMBIENT_PRESSURE
    local ambientTemperature = environment.AMBIENT_TEMPERATURE
    local turbo = config.ForcedInduction

    -- Turbo compressor from the shaft speed and the previous step's air flow
    local upstreamPressure = ambientPressure
    if turbo then
        if turbo.DriveRatio then
            state.TurboSpeed = EngineTurbo.GetDrivenShaftSpeed(turbo, state.AngularVelocity)
        end
        local airFlow = state.AirMassFlow
        local efficiency = EngineTurbo.GetCompressorEfficiency(turbo, EngineTurbo.GetCorrectedFlow(airFlow, ambientPressure, ambientTemperature))
        local pressureRatio = EngineTurbo.GetPressureRatio(turbo, state.TurboSpeed, efficiency, ambientTemperature)
        local outletTemperature = EngineTurbo.GetCompressorOutletTemperature(ambientTemperature, pressureRatio, efficiency)
        state.ChargeTemperature = EngineTurbo.GetChargeTemperature(turbo, outletTemperature, ambientTemperature)
        state.BoostPressure = math.max(pressureRatio * ambientPressure - EngineTurbo.GetIntercoolerLoss(turbo, airFlow), MIN_BOOST_FRACTION * ambientPressure)
        upstreamPressure = state.BoostPressure
    end

    -- Charge picks up heat from the hot engine on the way in
    local intakeTemperature = EngineThermal.GetIntakeTemperature(config.Thermal, state.ChargeTemperature, state.CoolantTemperature)
    state.IntakeTemperature = intakeTemperature

    local rpm = state.AngularVelocity / RADIANS_PER_SECOND_PER_RPM

    -- Controls read the state from the end of the previous step
    UpdateIdleControl(config, state, dt)
    UpdateRevLimiter(config, state)

    -- Manifold: filled through the throttle, emptied by the cylinders
    local displacement = EngineGeometry.GetDisplacement(config)
    local volumetricEfficiency = Interpolation.EvaluateCurve(config.VolumetricEfficiency, rpm)
    local exhaustPressure = if turbo then state.ExhaustManifoldPressure else EnginePerformance.GetExhaustPressure(config, rpm, ambientPressure, state.ManifoldPressure)
    local chargeFactor = EnginePerformance.GetPartLoadChargeFactor(config, ambientPressure, state.ManifoldPressure, exhaustPressure)
    local pumpingCoefficient = volumetricEfficiency * chargeFactor * displacement * (rpm / 120) / (SPECIFIC_GAS_CONSTANT_AIR * intakeTemperature)
    local inletArea = EngineIntake.GetEffectiveInletArea(config.Intake, input.Throttle, state.IdleBypassFraction)
    state.ManifoldPressure = EngineIntake.StepManifoldPressure(config.Intake, state.ManifoldPressure, inletArea, upstreamPressure, intakeTemperature, pumpingCoefficient, dt)

    -- Overrun fuel cut: closed throttle well above idle, fuel returns below the cut speed
    local ecu = config.Ecu
    if ecu.OverrunFuelCut and input.Throttle <= EngineSimulator.CLOSED_THROTTLE and rpm > ecu.OverrunCutRpm then
        state.OverrunCutActive = true
    elseif input.Throttle > EngineSimulator.CLOSED_THROTTLE or rpm < ecu.OverrunCutRpm - EngineSimulator.OVERRUN_CUT_HYSTERESIS_RPM then
        state.OverrunCutActive = false
    end

    -- The ECU fires nothing until it has seen enough crank and cam signal to know each cylinder's stroke
    local synced = state.CrankSyncAngle >= config.Control.SyncRevolutions * 2 * math.pi

    -- Combustion needs spark, fuel and enough speed for each event to light the next
    local canFire = input.IgnitionOn and synced and not state.RevLimiterActive and not state.OverrunCutActive and state.Failure == nil and rpm >= config.Control.MinFiringRpm
    local frictionFactor = EngineThermal.GetFrictionFactor(config.Thermal, ambientTemperature, state.OilTemperature) * EngineWear.GetFrictionFactor(state.Condition)

    local load = EngineEcu.GetLoad(state.ManifoldPressure, ambientPressure)
    local lambda, sparkAdvance = EngineEcu.GetCommand(config, rpm, load)
    local result = EnginePerformance.Evaluate(config, {
        Rpm = rpm,
        ManifoldPressure = state.ManifoldPressure,
        AmbientPressure = ambientPressure,
        IntakeTemperature = intakeTemperature,
        Lambda = lambda,
        CombustionEnabled = canFire,
        SparkAdvance = sparkAdvance,
        KnockControl = ecu.KnockControl,
        ExhaustPressure = if turbo then state.ExhaustManifoldPressure else nil,
        IndicatedWorkFactor = EngineWear.GetIndicatedWorkFactor(state.Condition),
        FrictionFactor = frictionFactor,
    })

    local combustionTorque = EnginePerformance.GetTorqueFromMep(result.IndicatedMep, displacement)
    local frictionTorque = EnginePerformance.GetTorqueFromMep(result.FrictionMep, displacement)
    local lossTorque = frictionTorque + EnginePerformance.GetTorqueFromMep(result.PumpingMep, displacement)
    if EngineWear.IsSeized(state.Failure) then
        lossTorque += EngineWear.SEIZED_TORQUE
    end
    if turbo and turbo.DriveRatio then
        lossTorque += EngineTurbo.GetDriveTorque(turbo, result.AirMassFlow, state.AngularVelocity)
    end
    local starterTorque = if input.StarterEngaged then GetStarterTorque(config, rpm) else 0

    -- Losses only oppose motion. At standstill they act as static friction up to their magnitude.
    local drivingTorque = combustionTorque + starterTorque - input.LoadTorque
    local inertia = EngineSimulator.GetRotationalInertia(config)
    local angularVelocity = state.AngularVelocity

    local netTorque
    if angularVelocity <= 0 and drivingTorque <= lossTorque then
        netTorque = 0
        angularVelocity = 0
    else
        netTorque = drivingTorque - lossTorque
        angularVelocity += netTorque / inertia * dt

        -- Friction can stop the crank but cannot reverse it; reverse rotation is not modelled
        if angularVelocity < 0 then
            angularVelocity = 0
        end
    end

    state.AngularVelocity = angularVelocity
    -- A stopped crank loses its position; IgnitionOn doubles as spark cut, so it does not reset the ECU
    if angularVelocity <= 0 then
        state.CrankSyncAngle = 0
    elseif not synced then
        state.CrankSyncAngle += angularVelocity * dt
    end
    state.CrankAngle = (state.CrankAngle + angularVelocity * dt) % FOUR_STROKE_CYCLE_ANGLE
    state.Time += dt
    if angularVelocity > 0 then
        state.Revolutions += angularVelocity * dt / (2 * math.pi)
        state.RunTime += dt
    end

    state.Rpm = angularVelocity / RADIANS_PER_SECOND_PER_RPM
    state.IsRunning = canFire and result.IndicatedMep > 0
    state.CombustionTorque = combustionTorque
    state.LossTorque = lossTorque
    state.StarterTorque = starterTorque
    state.BrakeTorque = combustionTorque - lossTorque
    state.NetTorque = netTorque
    state.AirMassFlow = result.AirMassFlow
    state.FuelMassFlow = result.FuelMassFlow
    state.FuelUsed += result.FuelMassFlow * dt
    state.Lambda = result.Lambda
    state.SparkAdvance = result.SparkAdvance
    state.KnockRetard = if canFire then result.KnockRetard else 0
    state.KnockIntensity = if canFire then result.KnockIntensity else 0

    -- Heat and wear from what happened in this step
    local fuelPower = EngineThermal.GetFuelPower(config, result.FuelMassFlow, result.Lambda)
    local frictionPower = frictionTorque * angularVelocity
    EngineThermal.Step(config, state, fuelPower, frictionPower, input.CoolingAirSpeed or 0, input.RadiatorConductance, ambientTemperature, dt)

    -- Turbine and wastegate from this step's exhaust
    local downstreamPressure = EnginePerformance.GetExhaustPressure(config, rpm, ambientPressure, state.ManifoldPressure)
    if turbo and not turbo.DriveRatio then
        UpdateWastegate(config, turbo, state, input, ambientPressure, dt)
        local exhaustFlow = result.AirMassFlow + result.FuelMassFlow
        local exhaustTemperature = EngineTurbo.GetExhaustTemperature(turbo, fuelPower, exhaustFlow, intakeTemperature)
        local inletPressure, turbineShare = EngineTurbo.SolveTurbineInlet(turbo, exhaustFlow, exhaustTemperature, downstreamPressure, state.WastegateOpening)
        local turbinePower = EngineTurbo.GetTurbinePower(turbo, exhaustFlow * turbineShare, exhaustTemperature, inletPressure, downstreamPressure)
        local compressorPower = EngineTurbo.GetCompressorPower(turbo, result.AirMassFlow, state.TurboSpeed)
        local netPower = turbinePower - compressorPower - EngineTurbo.GetBearingLoss(turbo, state.TurboSpeed)
        state.TurboSpeed = EngineTurbo.StepShaft(turbo, state.TurboSpeed, netPower, dt)
        state.ExhaustManifoldPressure = inletPressure
    else
        state.ExhaustManifoldPressure = downstreamPressure
    end

    local rates = EngineWear.GetRates(config, state.Rpm, result.MeanPistonSpeed, state.KnockIntensity, state.CoolantTemperature, state.OilTemperature)
    local warmOil = config.Thermal.WarmOilTemperature
    local coldness = if warmOil > ambientTemperature then (warmOil - state.OilTemperature) / (warmOil - ambientTemperature) else 0
    local serviceRates = EngineWear.GetServiceRates(config, state.Rpm, if canFire then result.IndicatedMep else 0, coldness)
    local failed = EngineWear.Step(state.Condition, rates, dt, serviceRates)
    if failed and not state.Failure then
        state.Failure = failed
        state.IsRunning = false
    end
end

-- Runs as many whole fixed steps as fit in elapsed + carried time. Returns the step count.
function EngineSimulator.Advance(config: EngineConfiguration, state: EngineState, input: EngineInput, elapsed: number): number
    if not (elapsed >= 0) then return 0 end

    local dt = EngineSimulator.FIXED_DT
    state.TimeAccumulator += elapsed

    local steps = 0
    while state.TimeAccumulator >= dt and steps < EngineSimulator.MAX_STEPS_PER_ADVANCE do
        EngineSimulator.Step(config, state, input, dt)
        state.TimeAccumulator -= dt
        steps += 1
    end

    -- Drop time we refused to simulate rather than spiralling after a long hitch
    if steps == EngineSimulator.MAX_STEPS_PER_ADVANCE then
        state.TimeAccumulator = math.min(state.TimeAccumulator, dt)
    end

    return steps
end

return EngineSimulator

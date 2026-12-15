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
    INTAKE_TEMPERATURE = 298.15, -- K
    LAMBDA = 0.88, -- Phase 5 replaces this with the fuel map
}

-- Total inertia at the crank: rotating parts + reciprocating parts averaged over a revolution.
-- Reciprocating equivalent ~ n * m * r^2 / 2 (piston speed varies, so it is a cycle average).
function EngineSimulator.GetRotationalInertia(config: EngineConfiguration): number
    local inertia = config.Inertia
    local crankRadius = EngineGeometry.GetCrankRadius(config.Stroke)
    local reciprocatingEquivalent = config.CylinderCount * inertia.ReciprocatingMass * crankRadius * crankRadius / 2

    return inertia.Crankshaft + inertia.Flywheel + inertia.Accessories + reciprocatingEquivalent
end

function EngineSimulator.NewState(config: EngineConfiguration): EngineState
    return {
        Time = 0,
        AngularVelocity = 0,
        CrankAngle = 0,
        ManifoldPressure = EngineSimulator.Environment.AMBIENT_PRESSURE,

        IsRunning = false,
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
    }
end

function EngineSimulator.NewInput(): EngineInput
    return {
        Throttle = 0,
        IgnitionOn = false,
        StarterEngaged = false,
        LoadTorque = 0,
    }
end

--IDLE AND LIMITER CONTROL--

local function UpdateIdleControl(config: EngineConfiguration, state: EngineState, dt: number)
    local control = config.Control
    local rpmError = config.Limits.IdleRpm - state.Rpm

    -- Integrate only while running so cranking does not wind the integrator up
    if state.IsRunning then
        state.IdleIntegral += rpmError * dt
    end

    local unclamped = control.IdleBaseBypass + control.IdleProportionalGain * rpmError + control.IdleIntegralGain * state.IdleIntegral
    local bypass = math.clamp(unclamped, 0, 1)

    -- Anti-windup: back the integral out so it never pushes past the valve limits
    if unclamped ~= bypass and control.IdleIntegralGain > 0 then
        state.IdleIntegral = (bypass - control.IdleBaseBypass - control.IdleProportionalGain * rpmError) / control.IdleIntegralGain
    end

    state.IdleBypassFraction = bypass
end

local function UpdateRevLimiter(config: EngineConfiguration, state: EngineState)
    local limit = config.Limits.RevLimitRpm

    if state.Rpm > limit then
        state.RevLimiterActive = true
    elseif state.Rpm < limit - config.Control.RevLimitHysteresisRpm then
        state.RevLimiterActive = false
    end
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
    local intakeTemperature = environment.INTAKE_TEMPERATURE

    local rpm = state.AngularVelocity / RADIANS_PER_SECOND_PER_RPM

    -- Controls read the state from the end of the previous step
    UpdateIdleControl(config, state, dt)
    UpdateRevLimiter(config, state)

    -- Manifold: filled through the throttle, emptied by the cylinders
    local displacement = EngineGeometry.GetDisplacement(config)
    local volumetricEfficiency = Interpolation.EvaluateCurve(config.VolumetricEfficiency, rpm)
    local exhaustPressure = EnginePerformance.GetExhaustPressure(config, rpm, ambientPressure, state.ManifoldPressure)
    local chargeFactor = EnginePerformance.GetPartLoadChargeFactor(config, ambientPressure, state.ManifoldPressure, exhaustPressure)
    local pumpingCoefficient = volumetricEfficiency * chargeFactor * displacement * (rpm / 120) / (SPECIFIC_GAS_CONSTANT_AIR * intakeTemperature)
    local inletArea = EngineIntake.GetEffectiveInletArea(config.Intake, input.Throttle, state.IdleBypassFraction)
    state.ManifoldPressure = EngineIntake.StepManifoldPressure(config.Intake, state.ManifoldPressure, inletArea, ambientPressure, intakeTemperature, pumpingCoefficient, dt)

    -- Combustion needs spark, fuel and enough speed for each event to light the next
    local canFire = input.IgnitionOn and not state.RevLimiterActive and rpm >= config.Control.MinFiringRpm

    local result = EnginePerformance.Evaluate(config, {
        Rpm = rpm,
        ManifoldPressure = state.ManifoldPressure,
        AmbientPressure = ambientPressure,
        IntakeTemperature = intakeTemperature,
        Lambda = environment.LAMBDA,
        CombustionEnabled = canFire,
    })

    local combustionTorque = EnginePerformance.GetTorqueFromMep(result.IndicatedMep, displacement)
    local lossTorque = EnginePerformance.GetTorqueFromMep(result.FrictionMep + result.PumpingMep, displacement)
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
    state.CrankAngle = (state.CrankAngle + angularVelocity * dt) % FOUR_STROKE_CYCLE_ANGLE
    state.Time += dt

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

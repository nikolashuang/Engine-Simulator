--!strict

local TestRunner = require("./TestRunner")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineSimulator = require("../src/shared/Simulation/Engine/EngineSimulator")
local ReferenceEngineConfig = require("../src/shared/Engine/ReferenceEngineConfig")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual
local ExpectFinite = TestRunner.ExpectFinite
local ExpectError = TestRunner.ExpectError

type EngineConfiguration = EngineTypes.EngineConfiguration
type EngineState = EngineTypes.EngineState
type EngineInput = EngineTypes.EngineInput

local reference = ReferenceEngineConfig.Inline4_2000
local DT = EngineSimulator.FIXED_DT

local function Run(config: EngineConfiguration, state: EngineState, input: EngineInput, seconds: number)
    for _ = 1, math.floor(seconds / DT + 0.5) do
        EngineSimulator.Step(config, state, input, DT)
    end
end

-- Engine already turning at rpm with ignition on, as if it had just been started
local function Running(config: EngineConfiguration, rpm: number): (EngineState, EngineInput)
    local state = EngineSimulator.NewState(config)
    state.AngularVelocity = rpm * 2 * math.pi / 60
    state.Rpm = rpm
    state.IsRunning = true
    local input = EngineSimulator.NewInput()
    input.IgnitionOn = true
    return state, input
end

local function WithInertia(scale: number): EngineConfiguration
    local config = table.clone(reference)
    config.Inertia = table.clone(reference.Inertia)
    config.Inertia.Flywheel *= scale
    config.Inertia.Crankshaft *= scale
    return config
end

-- Started engine settled at idle
local function Idling(): (EngineState, EngineInput)
    local state, input = Running(reference, 900)
    Run(reference, state, input, 6)
    return state, input
end

return function(test: TestRunner.TestContext)
    test.Case("inertia includes the reciprocating equivalent", function()
        local inertia = reference.Inertia
        local rotating = inertia.Crankshaft + inertia.Flywheel + inertia.Accessories
        local reciprocating = 4 * inertia.ReciprocatingMass * 0.043 * 0.043 / 2
        ExpectNear(EngineSimulator.GetRotationalInertia(reference), rotating + reciprocating)
    end)

    test.Case("positive net torque accelerates the crank", function()
        local state, input = Running(reference, 2000)
        input.Throttle = 1
        Run(reference, state, input, 0.1)
        ExpectTrue(state.Rpm > 2000)
        ExpectTrue(state.NetTorque > 0)
    end)

    test.Case("negative net torque decelerates the crank", function()
        local state, input = Running(reference, 5000)
        input.IgnitionOn = false
        Run(reference, state, input, 0.1)
        ExpectTrue(state.Rpm < 5000)
        ExpectTrue(state.NetTorque < 0)
    end)

    test.Case("acceleration matches net torque / inertia for one step", function()
        local state, input = Running(reference, 3000)
        input.Throttle = 1
        local before = state.AngularVelocity
        EngineSimulator.Step(reference, state, input, DT)
        local inertia = EngineSimulator.GetRotationalInertia(reference)
        ExpectNear((state.AngularVelocity - before) / DT, state.NetTorque / inertia, 1e-9)
    end)

    test.Case("more inertia means slower free revving, same steady torque", function()
        local light = WithInertia(0.5)
        local heavy = WithInertia(2)
        local lightState, lightInput = Running(light, 2000)
        local heavyState, heavyInput = Running(heavy, 2000)
        lightInput.Throttle = 1
        heavyInput.Throttle = 1
        Run(light, lightState, lightInput, 0.2)
        Run(heavy, heavyState, heavyInput, 0.2)
        ExpectTrue(lightState.Rpm > heavyState.Rpm)

        -- Held at the same speed by a load, both make the same brake torque
        local a, ai = Running(light, 4000)
        local b, bi = Running(heavy, 4000)
        ai.Throttle, bi.Throttle = 1, 1
        EngineSimulator.Step(light, a, ai, DT)
        EngineSimulator.Step(heavy, b, bi, DT)
        ExpectNear(a.BrakeTorque, b.BrakeTorque, 1e-9)
    end)

    test.Case("throttle does not set RPM directly; RPM follows torque over time", function()
        local state, input = Running(reference, 1500)
        input.Throttle = 1
        EngineSimulator.Step(reference, state, input, DT)
        ExpectTrue(state.Rpm < 1600, "one step at WOT must not jump RPM")
    end)

    test.Case("external load lowers the RPM the engine settles at", function()
        local free, freeInput = Running(reference, 3000)
        local loaded, loadedInput = Running(reference, 3000)
        freeInput.Throttle, loadedInput.Throttle = 0.15, 0.15
        loadedInput.LoadTorque = 40
        Run(reference, free, freeInput, 3)
        Run(reference, loaded, loadedInput, 3)
        ExpectTrue(loaded.Rpm < free.Rpm)
    end)

    test.Case("engine starts with the starter and settles near idle", function()
        local state = EngineSimulator.NewState(reference)
        local input = EngineSimulator.NewInput()
        input.IgnitionOn = true
        input.StarterEngaged = true
        Run(reference, state, input, 1)
        ExpectTrue(state.IsRunning, "should be running after 1 s of cranking")
        input.StarterEngaged = false
        Run(reference, state, input, 6)
        ExpectTrue(state.IsRunning)
        ExpectTrue(math.abs(state.Rpm - reference.Limits.IdleRpm) < 30, `idle settled at {state.Rpm}`)
    end)

    test.Case("starter alone cranks but does not start without ignition", function()
        local state = EngineSimulator.NewState(reference)
        local input = EngineSimulator.NewInput()
        input.StarterEngaged = true
        Run(reference, state, input, 1)
        ExpectTrue(not state.IsRunning)
        ExpectTrue(state.Rpm > 100 and state.Rpm < reference.Starter.NoLoadRpm)
    end)

    test.Case("engine stays at rest with nothing driving it", function()
        local state = EngineSimulator.NewState(reference)
        local input = EngineSimulator.NewInput()
        Run(reference, state, input, 1)
        ExpectEqual(state.AngularVelocity, 0)
    end)

    test.Case("switching the ignition off stops the engine", function()
        local state, input = Idling()
        input.IgnitionOn = false
        Run(reference, state, input, 3)
        ExpectEqual(state.AngularVelocity, 0)
        ExpectTrue(not state.IsRunning)
    end)

    test.Case("a heavy load at idle stalls the engine", function()
        local state, input = Idling()
        input.LoadTorque = 100
        Run(reference, state, input, 2)
        ExpectEqual(state.AngularVelocity, 0)
        ExpectTrue(not state.IsRunning)
    end)

    test.Case("idle controller holds idle against a small load", function()
        local state, input = Idling()
        input.LoadTorque = 10
        Run(reference, state, input, 8)
        ExpectTrue(state.IsRunning)
        ExpectTrue(math.abs(state.Rpm - reference.Limits.IdleRpm) < 40, `idle under load at {state.Rpm}`)
    end)

    test.Case("rev limiter holds a free-revving engine near the limit", function()
        local state, input = Running(reference, 3000)
        input.Throttle = 1
        local peak = 0
        for _ = 1, math.floor(3 / DT) do
            EngineSimulator.Step(reference, state, input, DT)
            peak = math.max(peak, state.Rpm)
        end
        local limit = reference.Limits.RevLimitRpm
        ExpectTrue(peak < limit + 150, `peak {peak}`)
        ExpectTrue(state.Rpm > limit - 250, `rpm {state.Rpm}`)
    end)

    test.Case("drivetrain can over-rev the engine past the ECU limit", function()
        local state, input = Running(reference, 7000)
        input.LoadTorque = -400 -- engine is being driven
        Run(reference, state, input, 0.5)
        ExpectTrue(state.Rpm > reference.Limits.MechanicalMaxRpm)
        ExpectTrue(state.RevLimiterActive)
        ExpectTrue(state.CombustionTorque == 0)
    end)

    test.Case("closing the throttle produces engine braking", function()
        local state, input = Running(reference, 5000)
        Run(reference, state, input, 0.2)
        ExpectTrue(state.BrakeTorque < 0)
        ExpectTrue(state.ManifoldPressure < 30000)
    end)

    test.Case("fixed step converges: 1/240 s matches 1/2000 s within 0.5%", function()
        local function TimeTo6000(dt: number): number
            local state, input = Running(reference, 1000)
            input.Throttle = 1
            local t, previous = 0, state.Rpm
            while state.Rpm < 6000 do
                previous = state.Rpm
                EngineSimulator.Step(reference, state, input, dt)
                t += dt
            end
            return t - dt + dt * (6000 - previous) / (state.Rpm - previous)
        end
        ExpectNear(TimeTo6000(DT), TimeTo6000(1 / 2000), 0.005)
    end)

    test.Case("Advance runs whole fixed steps and carries the remainder", function()
        local state, input = Idling()
        state.TimeAccumulator = 0
        local steps = EngineSimulator.Advance(reference, state, input, 2.5 * DT)
        ExpectEqual(steps, 2)
        ExpectNear(state.TimeAccumulator, 0.5 * DT, 1e-9)
    end)

    test.Case("results do not depend on how frame time is split", function()
        local a, ai = Running(reference, 2000)
        local b, bi = Running(reference, 2000)
        ai.Throttle, bi.Throttle = 0.6, 0.6
        for _ = 1, 60 do EngineSimulator.Advance(reference, a, ai, 1 / 60) end
        for _ = 1, 144 do EngineSimulator.Advance(reference, b, bi, 1 / 144) end
        ExpectNear(a.Time, b.Time, 1e-9)
        ExpectNear(a.Rpm, b.Rpm, 1e-6)
    end)

    test.Case("simulation is deterministic", function()
        local a, ai = Running(reference, 2000)
        local b, bi = Running(reference, 2000)
        ai.Throttle, bi.Throttle = 0.7, 0.7
        Run(reference, a, ai, 2)
        Run(reference, b, bi, 2)
        ExpectEqual(a.AngularVelocity, b.AngularVelocity)
        ExpectEqual(a.FuelUsed, b.FuelUsed)
    end)

    test.Case("state stays finite through a full drive cycle", function()
        local state = EngineSimulator.NewState(reference)
        local input = EngineSimulator.NewInput()
        local schedule = {
            { 1, true, true, 0, 0 }, { 3, true, false, 0, 0 }, { 2, true, false, 1, 0 },
            { 2, true, false, 0, 0 }, { 2, true, false, 0.4, 60 }, { 1, true, false, 0, -200 },
            { 2, false, false, 0, 0 },
        }
        for _, phase in schedule do
            input.IgnitionOn = phase[2] :: any
            input.StarterEngaged = phase[3] :: any
            input.Throttle = phase[4] :: any
            input.LoadTorque = phase[5] :: any
            for _ = 1, math.floor((phase[1] :: any) / DT) do
                EngineSimulator.Step(reference, state, input, DT)
                for key, value in state :: any do
                    if type(value) == "number" then
                        ExpectFinite(value, key)
                    end
                end
                ExpectTrue(state.AngularVelocity >= 0)
                ExpectTrue(state.ManifoldPressure > 0 and state.ManifoldPressure <= 101325)
            end
        end
    end)

    test.Case("fuel is only used while running", function()
        local state, input = Running(reference, 3000)
        input.IgnitionOn = false
        Run(reference, state, input, 1)
        ExpectEqual(state.FuelUsed, 0)
    end)

    test.Case("invalid time steps are rejected", function()
        local state, input = Running(reference, 1000)
        ExpectError(function() EngineSimulator.Step(reference, state, input, 0) end)
        ExpectError(function() EngineSimulator.Step(reference, state, input, 0.5) end)
    end)
end

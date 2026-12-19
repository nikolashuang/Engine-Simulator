--!strict

local TestRunner = require("./TestRunner")
local CarFixtures = require("./CarFixtures")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local VehicleTypes = require("../src/shared/Simulation/Vehicle/VehicleTypes")
local VehicleSimulator = require("../src/shared/Simulation/Vehicle/VehicleSimulator")
local RunRecorder = require("../src/shared/Simulation/Vehicle/RunRecorder")
local VehicleConfig = require("../src/shared/Vehicle/VehicleConfig")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local Units = require("../src/shared/Utilities/Units")

-- Builds with the car family available too (tests/CarFixtures)
local function Build(assembly: any, registry: any?): any
    return EngineAssembly.Build(assembly, registry or CarFixtures.Registry)
end


local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local DT = VehicleSimulator.FIXED_DT
local GRAVITY = 9.80665
local AIR_DENSITY = 1.184

local car = CarFixtures.Hatchback
local bike = VehicleConfig.Supersport

local function Engine(key: string): EngineTypes.EngineConfiguration
    local result = Build(((CarFixtures.Presets :: any)[key] or (AssemblyConfig.Presets :: any)[key]))
    assert(result.Config, `{key} did not build`)
    return result.Config
end

local stockEngine = Engine("Stock")

local function Run(vehicle: VehicleTypes.VehicleConfiguration, engine: EngineTypes.EngineConfiguration, state: VehicleTypes.VehicleState, input: VehicleTypes.VehicleInput, seconds: number)
    for _ = 1, math.floor(seconds / DT + 0.5) do
        VehicleSimulator.Step(vehicle, engine, state, input, DT)
    end
end

local function WithBrakes(vehicle: VehicleTypes.VehicleConfiguration, abs: boolean): VehicleTypes.VehicleConfiguration
    local copy = table.clone(vehicle)
    copy.Brakes = table.clone(vehicle.Brakes)
    copy.Brakes.Abs = abs
    return copy
end

-- Engine off, coasting in neutral at a speed
local function Coasting(vehicle: VehicleTypes.VehicleConfiguration, speed: number): (VehicleTypes.VehicleState, VehicleTypes.VehicleInput)
    local state = VehicleSimulator.NewState(stockEngine)
    state.Speed = speed
    return state, VehicleSimulator.NewInput()
end

local function StoppingDistance(vehicle: VehicleTypes.VehicleConfiguration, speed: number, surface: number?): (number, boolean)
    local state, input = Coasting(vehicle, speed)
    input.Brake = 1
    input.Road = { SurfaceFriction = surface }
    local locked = false
    while state.Speed > 0 and state.Time < 30 do
        VehicleSimulator.Step(vehicle, stockEngine, state, input, DT)
        locked = locked or state.FrontLocked or state.RearLocked
    end
    return state.Distance, locked
end

-- Clutch dumped at a held engine speed in first, full throttle, automatic upshifts
local function Launch(vehicle: VehicleTypes.VehicleConfiguration, engine: EngineTypes.EngineConfiguration, launchRpm: number, road: VehicleTypes.RoadConditions?): (VehicleTypes.VehicleState, VehicleTypes.VehicleInput, VehicleTypes.RunRecorder)
    local state = VehicleSimulator.NewState(engine)
    local input = VehicleSimulator.NewInput()
    input.Road = road
    input.IgnitionOn = true
    input.StarterEngaged = true
    Run(vehicle, engine, state, input, 0.6)
    input.StarterEngaged = false
    Run(vehicle, engine, state, input, 3)
    input.ClutchPedal = 1
    VehicleSimulator.Shift(vehicle, state, 1)
    Run(vehicle, engine, state, input, 0.5)
    for _ = 1, math.floor(2 / DT) do
        input.Throttle = if state.Engine.Rpm < launchRpm then 1 else 0
        VehicleSimulator.Step(vehicle, engine, state, input, DT)
    end
    input.Throttle = 1
    input.ClutchPedal = 0
    local recorder = RunRecorder.New(state, 0)
    return state, input, recorder
end

local function Drive(vehicle: VehicleTypes.VehicleConfiguration, engine: EngineTypes.EngineConfiguration, state: VehicleTypes.VehicleState, input: VehicleTypes.VehicleInput, recorder: VehicleTypes.RunRecorder, seconds: number)
    local shiftRpm = engine.Limits.RevLimitRpm - 200
    for _ = 1, math.floor(seconds / DT + 0.5) do
        if VehicleSimulator.GetAutoShiftDirection(vehicle, state, shiftRpm) > 0 then
            VehicleSimulator.Shift(vehicle, state, 1)
        end
        VehicleSimulator.Step(vehicle, engine, state, input, DT)
        RunRecorder.Record(recorder, state)
    end
end

return function(test: TestRunner.TestContext)
    --TYRES--

    test.Case("slip ratio is bounded and signed", function()
        ExpectNear(VehicleSimulator.GetSlipRatio(10, 10), 0)
        ExpectNear(VehicleSimulator.GetSlipRatio(12, 10), 2 / 12)
        ExpectNear(VehicleSimulator.GetSlipRatio(0, 10), -1, 1e-9)
        ExpectNear(VehicleSimulator.GetSlipRatio(20, 0), 1, 1e-9)
        ExpectNear(VehicleSimulator.GetSlipRatio(0, 0), 0)
    end)

    test.Case("tyre friction is full up to the slip peak and falls to the sliding value", function()
        ExpectNear(VehicleSimulator.GetTyreFrictionFactor(car, 0), 1)
        ExpectNear(VehicleSimulator.GetTyreFrictionFactor(car, car.TireSlipPeak), 1)
        ExpectNear(VehicleSimulator.GetTyreFrictionFactor(car, 1), car.TireSlidingFactor)
        ExpectNear(VehicleSimulator.GetTyreFrictionFactor(car, -1), car.TireSlidingFactor)
        local previous = 1
        for slip = car.TireSlipPeak, 1, 0.05 do
            local factor = VehicleSimulator.GetTyreFrictionFactor(car, slip)
            ExpectTrue(factor <= previous + 1e-12, "friction must not rise past the peak")
            previous = factor
        end
    end)

    test.Case("a hard clutch dump spins the driven tyre, which later hooks up", function()
        local engine = Engine("Turbo")
        local state, input, recorder = Launch(car, engine, 4500)
        local spun = false
        local maxSlip = 0
        for _ = 1, math.floor(1 / DT) do
            VehicleSimulator.Step(car, engine, state, input, DT)
            RunRecorder.Record(recorder, state)
            if state.TyreSliding then
                spun = true
                maxSlip = math.max(maxSlip, state.SlipRatio)
                ExpectTrue(state.WheelSpeed > state.Speed, "spinning wheel turns faster than the road")
                ExpectTrue(state.DriveForce <= car.TireFriction * state.FrontLoad / car.Drivetrain.Efficiency + 1e-6)
            end
        end
        ExpectTrue(spun, "no wheelspin")
        ExpectTrue(maxSlip > car.TireSlipPeak)
        Drive(car, engine, state, input, recorder, 8)
        ExpectTrue(not state.TyreSliding, "tyre must hook up again")
        ExpectTrue(state.Engine.IsRunning)
    end)

    test.Case("a wet road means more wheelspin and a slower launch", function()
        local function TimeTo(road: VehicleTypes.RoadConditions?): (number, number)
            local state, input, recorder = Launch(car, stockEngine, 4000, road)
            local spinTime = 0
            for _ = 1, math.floor(15 / DT) do
                VehicleSimulator.Step(car, stockEngine, state, input, DT)
                RunRecorder.Record(recorder, state)
                if state.TyreSliding then spinTime += DT end
                if VehicleSimulator.GetAutoShiftDirection(car, state, stockEngine.Limits.RevLimitRpm - 200) > 0 then
                    VehicleSimulator.Shift(car, state, 1)
                end
            end
            return RunRecorder.GetTimeAtSpeed(recorder, Units.KilometersPerHourToMetersPerSecond(80)) :: number, spinTime
        end
        local dryTime, drySpin = TimeTo(nil)
        local wetTime, wetSpin = TimeTo({ SurfaceFriction = 0.7 })
        ExpectTrue(wetTime > dryTime, `wet {wetTime} s vs dry {dryTime} s`)
        ExpectTrue(wetSpin > drySpin)
    end)

    --LOADS AND AERO--

    test.Case("axle loads: static split, weight transfer, lift and grade", function()
        local weight = car.Mass * GRAVITY
        local front, rear = VehicleSimulator.GetAxleLoads(car, 0)
        ExpectNear(front + rear, weight, 1e-6)
        ExpectNear(rear, weight * car.StaticRearFraction, 1e-6)
        local frontBraking, rearBraking = VehicleSimulator.GetAxleLoads(car, -8)
        ExpectNear(frontBraking - front, car.Mass * 8 * car.CgHeight / car.Wheelbase, 1e-6)
        ExpectNear(frontBraking + rearBraking, weight, 1e-6)
        -- Lift at 50 m/s: q * ClA on each axle
        local q = 0.5 * AIR_DENSITY * 50 * 50
        local frontFast, rearFast = VehicleSimulator.GetAxleLoads(car, 0, 50)
        ExpectNear(front - frontFast, q * car.LiftAreaFront, 1e-6)
        ExpectNear(rear - rearFast, q * car.LiftAreaRear, 1e-6)
        -- 10% uphill: less total normal load, more of it on the rear
        local frontHill, rearHill = VehicleSimulator.GetAxleLoads(car, 0, 0, 0.1)
        ExpectNear(frontHill + rearHill, weight / math.sqrt(1.01), 1e-6)
        ExpectTrue(rearHill / (frontHill + rearHill) > car.StaticRearFraction)
    end)

    test.Case("coasting: drag and rolling resistance by hand, head wind adds drag", function()
        local speed = 30
        local state, input = Coasting(car, speed)
        VehicleSimulator.Step(car, stockEngine, state, input, DT)
        local expected = (0.5 * AIR_DENSITY * car.DragArea * speed * speed + car.RollingResistance * car.Mass * GRAVITY) / VehicleSimulator.GetEffectiveMass(car)
        ExpectNear(-state.Acceleration, expected, 1e-9)
        local windState, windInput = Coasting(car, speed)
        windInput.Road = { HeadWind = 10 }
        VehicleSimulator.Step(car, stockEngine, windState, windInput, DT)
        ExpectTrue(windState.Acceleration < state.Acceleration)
        ExpectNear(windState.ResistanceForce - state.ResistanceForce, 0.5 * AIR_DENSITY * car.DragArea * (40 * 40 - 30 * 30), 1e-6)
    end)

    test.Case("grade: uphill slows the car, downhill pulls it, brakes hold it on a hill", function()
        local flat, flatInput = Coasting(car, 20)
        Run(car, stockEngine, flat, flatInput, 1)
        local up, upInput = Coasting(car, 20)
        upInput.Road = { Grade = 0.08 }
        Run(car, stockEngine, up, upInput, 1)
        ExpectTrue(up.Speed < flat.Speed - 0.7, "8% grade takes about 0.78 m/s each second")
        local down, downInput = Coasting(car, 0)
        downInput.Road = { Grade = -0.08 }
        Run(car, stockEngine, down, downInput, 2)
        ExpectTrue(down.Speed > 1, "rolls away downhill")
        local held, heldInput = Coasting(car, 0)
        heldInput.Road = { Grade = -0.08 }
        heldInput.Brake = 0.5
        Run(car, stockEngine, held, heldInput, 2)
        ExpectEqual(held.Speed, 0)
    end)

    --BRAKES--

    test.Case("ABS stops in about v^2 / (2 mu g); locked wheels slide further", function()
        local speed = Units.KilometersPerHourToMetersPerSecond(100)
        local ideal = speed * speed / (2 * car.TireFriction * GRAVITY)
        local absDistance, absLocked = StoppingDistance(car, speed)
        ExpectTrue(not absLocked)
        ExpectTrue(absDistance > ideal * 0.95 and absDistance < ideal * 1.1, `ABS {absDistance} m vs {ideal} m`)
        local slideDistance, slideLocked = StoppingDistance(WithBrakes(car, false), speed)
        ExpectTrue(slideLocked, "full pedal without ABS locks the wheels")
        ExpectTrue(slideDistance > absDistance * 1.15, `locked {slideDistance} m vs ABS {absDistance} m`)
        local wetDistance = StoppingDistance(car, speed, 0.7)
        ExpectTrue(wetDistance > absDistance * 1.3)
    end)

    test.Case("light braking never locks and is split by the brake balance", function()
        local state, input = Coasting(WithBrakes(car, false), 20)
        input.Brake = 0.2
        VehicleSimulator.Step(WithBrakes(car, false), stockEngine, state, input, DT)
        ExpectTrue(not state.FrontLocked and not state.RearLocked)
        local front, rear = VehicleSimulator.GetBrakeForces(car, 0.2, 8000, 4000, 1)
        ExpectNear(front, 0.2 * car.Brakes.MaxForce * car.Brakes.FrontFraction)
        ExpectNear(rear, 0.2 * car.Brakes.MaxForce * (1 - car.Brakes.FrontFraction))
    end)

    test.Case("the bike brakes at about its tyre grip with ABS", function()
        local speed = Units.KilometersPerHourToMetersPerSecond(100)
        local distance = StoppingDistance(bike, speed)
        local ideal = speed * speed / (2 * bike.TireFriction * GRAVITY)
        ExpectTrue(distance > ideal * 0.95 and distance < ideal * 1.25, `{distance} m vs {ideal} m`)
    end)

    --RUN RECORDER--

    test.Case("run recorder: interpolated time and speed at distance and time at speed", function()
        local state, input, recorder = Launch(bike, Engine("Bike"), 9000)
        Drive(bike, Engine("Bike"), state, input, recorder, 14)
        local quarter = RunRecorder.GetTimeAtDistance(recorder, 402.336) :: number
        local trap = RunRecorder.GetSpeedAtDistance(recorder, 402.336) :: number
        local sixty = RunRecorder.GetTimeAtSpeed(recorder, Units.MilesPerHourToMetersPerSecond(60)) :: number
        ExpectTrue(quarter ~= nil and trap ~= nil and sixty ~= nil)
        ExpectTrue(sixty < quarter)
        ExpectTrue((RunRecorder.GetTimeAtDistance(recorder, 18.288) :: number) < quarter)
        -- Average speed over the quarter is below trap speed for an accelerating vehicle
        ExpectTrue(402.336 / quarter < trap)
        ExpectEqual(RunRecorder.GetTimeAtDistance(recorder, 1e6), nil)
        local last = RunRecorder.GetLast(recorder) :: VehicleTypes.RunSample
        ExpectNear(last.Distance, state.Distance - recorder.StartDistance, 1e-9)
    end)

    test.Case("run recorder samples at its interval", function()
        local state, input = Coasting(car, 20)
        local recorder = RunRecorder.New(state, 0.1)
        for _ = 1, math.floor(1 / DT + 0.5) do
            VehicleSimulator.Step(car, stockEngine, state, input, DT)
            RunRecorder.Record(recorder, state)
        end
        ExpectTrue(#recorder.Samples >= 10 and #recorder.Samples <= 11, `{#recorder.Samples} samples`)
        ExpectNear(recorder.Samples[1].Time, 0)
        ExpectNear(recorder.Samples[1].Speed, 20)
    end)
end

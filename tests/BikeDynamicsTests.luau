--!strict

local TestRunner = require("./TestRunner")
local Tyre = require("../src/shared/Simulation/Dynamics/Tyre")
local BikeSetup = require("../src/shared/Simulation/Dynamics/BikeSetup")
local BikeDynamics = require("../src/shared/Simulation/Dynamics/BikeDynamics")
local DynamicsTypes = require("../src/shared/Simulation/Dynamics/DynamicsTypes")
local VehicleTypes = require("../src/shared/Simulation/Vehicle/VehicleTypes")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local VehicleSimulator = require("../src/shared/Simulation/Vehicle/VehicleSimulator")
local DragRace = require("../src/shared/Simulation/Race/DragRace")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local VehicleAssemblyConfig = require("../src/shared/Vehicle/VehicleAssemblyConfig")
local VehicleBuild = require("../src/shared/Simulation/Vehicle/VehicleBuild")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual
local ExpectError = TestRunner.ExpectError

type BikeState = DynamicsTypes.BikeState
type BikeInput = DynamicsTypes.BikeInput
type BikeSetupData = DynamicsTypes.BikeSetup

local DT = BikeDynamics.FIXED_DT
local GRAVITY = 9.80665
local QUARTER_MILE = 402.336

type Rig = {
    Vehicle: VehicleTypes.VehicleConfiguration,
    Engine: EngineTypes.EngineConfiguration,
    ShiftRpm: number,
    Setup: BikeSetupData,
    State: BikeState,
    Input: BikeInput,
}

-- A bike preset on the line, engine idling, or rolling at a speed in the gear that suits it
local function Make(vehicleKey: string, engineKey: string, speed: number?): Rig
    local entrant = DragRace.NewEntrant(engineKey, (AssemblyConfig.Presets :: any)[engineKey], (VehicleAssemblyConfig.Presets :: any)[vehicleKey])
    local lane = DragRace.Prepare(entrant)
    assert(lane, `{vehicleKey}/{engineKey} did not prepare`)
    local setup = BikeSetup.FromVehicle(lane.Vehicle)
    local state = BikeDynamics.NewState(lane.State)
    local input = BikeDynamics.NewInput()
    input.IgnitionOn = true
    if speed then
        local powertrain = state.Powertrain
        local gearCount = #lane.Vehicle.Drivetrain.GearRatios
        local gear = gearCount
        for candidate = 1, gearCount do
            if speed / VehicleSimulator.GetSpeedAtRpm(lane.Vehicle, candidate, 1) < lane.Engine.Limits.RevLimitRpm * 0.85 then
                gear = candidate
                break
            end
        end
        powertrain.Gear = gear
        powertrain.TargetGear = gear
        powertrain.ShiftTimer = 0
        powertrain.ClutchHeld = true
        powertrain.ClutchLaunch = 1
        BikeDynamics.SetSpeed(setup, state, speed)
    end
    return { Vehicle = lane.Vehicle, Engine = lane.Engine, ShiftRpm = lane.ShiftRpm, Setup = setup, State = state, Input = input }
end

local function Step(rig: Rig)
    BikeDynamics.Step(rig.Vehicle, rig.Setup, rig.Engine, rig.State, rig.Input, DT)
end

-- Runs until the time is up or the bike crashes; control is called before each step
local function Run(rig: Rig, seconds: number, control: ((time: number) -> ())?)
    local start = rig.State.Time
    while rig.State.Time - start < seconds - DT / 2 and not rig.State.Crash do
        if control then control(rig.State.Time - start) end
        Step(rig)
    end
end

-- Holds a lean at a speed with a throttle that keeps the speed
local function Corner(rig: Rig, speed: number, lean: number, seconds: number)
    Run(rig, seconds, function(time)
        rig.Input.LeanTarget = if time > 0.2 then lean else 0
        rig.Input.Throttle = math.clamp((speed - rig.State.VelocityX) * 0.5 + 0.2, 0, 1)
    end)
end

-- Full throttle drag launch with the drag race clutch and shift points
local function Launch(rig: Rig, seconds: number?, distance: number?)
    local stepCount = 0
    while not rig.State.Crash do
        if seconds and rig.State.Time >= seconds then break end
        if distance and rig.State.Powertrain.Distance >= distance then break end
        if rig.State.Time > 30 then break end
        stepCount += 1
        rig.Input.Throttle = 1
        local pedal = DragRace.GetLaunchPedal(stepCount)
        rig.Input.ClutchPedal = if pedal > 0 then pedal else nil
        local direction = VehicleSimulator.GetAutoShiftDirection(rig.Vehicle, rig.State.Powertrain, rig.ShiftRpm)
        if direction ~= 0 then VehicleSimulator.Shift(rig.Vehicle, rig.State.Powertrain, direction) end
        Step(rig)
    end
end

return function(test: TestRunner.TestContext)
    --TYRE--

    test.Case("tyre: force peaks at the peak slip and falls toward the sliding factor", function()
        local rig = Make("Supersport", "Bike")
        local tyre = rig.Setup.RearTyre
        local load = tyre.NominalLoad
        local peakX = Tyre.GetPeakFriction(tyre, load, 1) * load
        local atPeak = Tyre.GetForces(tyre, load, 1, tyre.SlipPeak, 0)
        local below = Tyre.GetForces(tyre, load, 1, tyre.SlipPeak * 0.5, 0)
        local locked = Tyre.GetForces(tyre, load, 1, -1, 0)
        ExpectNear(atPeak, peakX, peakX * 0.01, "peak force at the peak slip")
        ExpectTrue(below < atPeak and below > 0.5 * atPeak, "rising part of the curve")
        ExpectNear(-locked, peakX * tyre.SlidingFactor, peakX * 0.02, "a locked wheel slides at the sliding factor")
    end)

    test.Case("tyre: side force uses the slip angle and camber, and spinning the tyre takes it away", function()
        local rig = Make("Supersport", "Bike")
        local tyre = rig.Setup.FrontTyre
        local load = tyre.NominalLoad
        local tanAngle = math.tan(math.rad(2))
        local _, side = Tyre.GetForces(tyre, load, 1, 0, tanAngle)
        local _, cambered = Tyre.GetForces(tyre, load, 1, 0, tanAngle, math.rad(30))
        local _, spinning = Tyre.GetForces(tyre, load, 1, 0.5, tanAngle)
        ExpectTrue(side < 0, "side force opposes the slip")
        ExpectTrue(math.abs(cambered - side) > 1, "camber adds thrust")
        ExpectTrue(math.abs(spinning) < math.abs(side), "a spinning tyre holds less sideways")
        ExpectTrue(Tyre.GetPeakSlipRatio(tyre, 0.9) < Tyre.GetPeakSlipRatio(tyre, 0), "less drive grip while cornering")
    end)

    --SETUP--

    test.Case("setup: built from each bike preset with sane numbers", function()
        for _, key in { "Supersport", "Superbike" } do
            local engineKey = if key == "Supersport" then "Bike" else "LiterCP4"
            local setup = Make(key, engineKey).Setup
            ExpectNear(setup.FrontDistance + setup.RearDistance, setup.Wheelbase, 1e-6, `{key}: axle distances`)
            ExpectTrue(setup.Mass > 150 and setup.Mass < 350, `{key}: mass {setup.Mass}`)
            ExpectTrue(setup.CgHeight > 0.4 and setup.CgHeight < 0.8, `{key}: CG height`)
            ExpectNear(setup.MaxLean, math.rad(70), 1e-6, `{key}: max lean`)
            ExpectTrue(setup.Fork.SpringRate > 0 and setup.Shock.SpringRate > 0, `{key}: springs`)
            ExpectNear(setup.FrontTyre.NominalLoad + setup.RearTyre.NominalLoad, setup.Mass * GRAVITY, 1, `{key}: static loads`)
        end
    end)

    test.Case("setup: race slicks carry the extra side grip for 70 degrees, street tyres do not", function()
        ExpectEqual((VehicleBuild.GetPart("TYRE_BIKE_SLICK") :: any).LateralFriction, 2.3)
        local rig = Make("Supersport", "Bike")
        local needed = BikeSetup.GetLateralAccelerationForLean(rig.Setup, math.rad(70), 1)
        ExpectTrue(needed < 2.3, `70 deg needs {needed} g`)
        ExpectTrue(needed > rig.Setup.RearTyre.LateralFriction, "street tyres cannot reach 70 deg")
    end)

    --STRAIGHT LINE--

    test.Case("straight line: the 2D quarter mile matches the 1D simulator within 5%", function()
        local rig = Make("Supersport", "Bike")
        Launch(rig, nil, QUARTER_MILE)
        local lane = DragRace.RunLane(DragRace.NewEntrant("Bike", AssemblyConfig.Presets.Bike, VehicleAssemblyConfig.Presets.Supersport))
        ExpectEqual(rig.State.Crash, nil)
        ExpectNear(rig.State.Time, lane.FinishTime :: number, (lane.FinishTime :: number) * 0.05, "quarter mile time")
        ExpectNear(rig.State.Y, 0, 0.05, "runs dead straight")
        ExpectNear(rig.State.Lean, 0, 1e-3, "stays upright")
    end)

    test.Case("straight line: braking from 100 km/h stops in a real distance and dives the fork", function()
        local rig = Make("Supersport", "Bike", 100 / 3.6)
        local startX = rig.State.X
        local deepest = 0
        Run(rig, 8, function()
            rig.Input.Throttle = 0
            rig.Input.Brake = 1
            rig.Input.ClutchPedal = 1
            deepest = math.max(deepest, rig.State.Pitch)
        end)
        local distance = rig.State.X - startX
        ExpectEqual(rig.State.Crash, nil)
        ExpectNear(rig.State.VelocityX, 0, 0.05, "stopped")
        ExpectTrue(distance > 30 and distance < 50, `stopped in {distance} m`)
        ExpectTrue(deepest > 0, "nose dives under braking")
    end)

    test.Case("straight line: the liter bike pulls harder than the 600", function()
        local small = Make("Supersport", "Bike")
        local big = Make("Superbike", "LiterCP4")
        Launch(small, 5)
        Launch(big, 5)
        ExpectTrue(big.State.VelocityX > small.State.VelocityX, "faster after 5 s")
        ExpectEqual(big.State.Crash, nil)
    end)

    test.Case("engine braking: off the throttle in gear the rpm stays with the road and the engine slows the bike", function()
        for _, pair in { { "Supersport", "Bike" }, { "Superbike", "LiterCP4" } } do
            local rig = Make(pair[1], pair[2], 30)
            local coast = Make(pair[1], pair[2], 30)
            coast.State.Powertrain.Gear = 0 -- neutral: only drag and rolling slow it
            coast.State.Powertrain.TargetGear = 0
            Run(rig, 3)
            Run(coast, 3)
            local powertrain = rig.State.Powertrain
            local roadRpm = rig.State.Rear.AngularVelocity * VehicleSimulator.GetOverallRatio(rig.Vehicle, powertrain.Gear) * 60 / (2 * math.pi)
            ExpectNear(powertrain.Engine.Rpm, roadRpm, roadRpm * 0.01, `{pair[1]} rpm locked to the rear wheel`)
            ExpectTrue(powertrain.ClutchSlipPower < 1, `{pair[1]} clutch not slipping`)
            ExpectTrue(rig.State.VelocityX < coast.State.VelocityX - 1.5, `{pair[1]} engine braking slows it more than coasting in neutral`)
        end
    end)

    --LEAN--

    test.Case("lean: the bike settles at the asked lean and turns at the speed it needs", function()
        for _, case in { { 15, 30 }, { 30, 40 }, { 55, 30 } } do
            local speed, lean = case[1], math.rad(case[2])
            local rig = Make("Supersport", "Bike", speed)
            Corner(rig, speed, lean, 3)
            ExpectEqual(rig.State.Crash, nil, `{speed} m/s at {case[2]} deg`)
            ExpectNear(rig.State.Lean, lean, math.rad(2.5), `{speed} m/s settles at {case[2]} deg`)
            local needed = BikeSetup.GetLateralAccelerationForLean(rig.Setup, rig.State.Lean, math.abs(rig.State.HangOff)) * GRAVITY
            ExpectNear(rig.State.AccelerationY, needed, needed * 0.1, `{speed} m/s: side acceleration fits the lean`)
            ExpectNear(rig.State.YawRate, rig.State.AccelerationY / rig.State.VelocityX, 0.05, `{speed} m/s: turns on the circle the speed gives`)
        end
    end)

    test.Case("lean: the rider countersteers to tip in", function()
        local rig = Make("Supersport", "Bike", 30)
        local lowest = 0
        Run(rig, 1, function(time)
            rig.Input.LeanTarget = if time > 0.2 then math.rad(30) else 0
            rig.Input.Throttle = 0.2
            if time > 0.2 and time < 0.4 then lowest = math.min(lowest, rig.State.SteerAngle) end
        end)
        ExpectTrue(lowest < 0, "steers away from the turn first")
        ExpectTrue(rig.State.Lean > math.rad(20), "then falls into the turn")
        ExpectTrue(rig.State.SteerAngle > 0, "and steers into it")
    end)

    test.Case("lean: street tyres stop short of 70 degrees, slicks reach it", function()
        local street = Make("Supersport", "Bike", 30)
        Corner(street, 30, math.rad(70), 3)
        ExpectEqual(street.State.Crash, nil, "lean assist keeps street tyres up")
        ExpectTrue(street.State.Lean < math.rad(55), `street lean {math.deg(street.State.Lean)}`)

        local slick = Make("Supersport", "Bike", 30)
        local lateral = (VehicleBuild.GetPart("TYRE_BIKE_SLICK") :: any).LateralFriction :: number
        slick.Setup.FrontTyre.LateralFriction = lateral
        slick.Setup.RearTyre.LateralFriction = lateral
        Corner(slick, 30, math.rad(70), 3)
        ExpectEqual(slick.State.Crash, nil, "slicks hold 70 deg")
        ExpectNear(slick.State.Lean, math.rad(70), math.rad(2), "slick lean")
        ExpectTrue(slick.State.AccelerationY > 2 * GRAVITY, "over 2 g sideways")
    end)

    test.Case("lean: without lean assist, asking for too much lean lowsides", function()
        local rig = Make("Supersport", "Bike", 30)
        rig.Setup.LeanAssist = false
        Corner(rig, 30, math.rad(60), 4)
        ExpectEqual(rig.State.Crash, "Lowside")
    end)

    --SUSPENSION--

    test.Case("suspension: weight moves to the rear under power and the front under braking", function()
        local rig = Make("Supersport", "Bike", 20)
        local staticFront = BikeDynamics.GetLoads(rig.Setup, rig.State)
        Run(rig, 1, function() rig.Input.Throttle = 1 end)
        local drivingFront = rig.State.Front.Load
        ExpectTrue(drivingFront < staticFront, "front unloads under power")
        Run(rig, 1, function() rig.Input.Throttle = 0; rig.Input.Brake = 1 end)
        ExpectTrue(rig.State.Front.Load > staticFront, "front loads under braking")
        ExpectTrue(rig.State.Front.Compression > rig.State.Rear.Compression, "fork compresses more than the shock")
    end)

    --CRASHES--

    test.Case("crashes: grabbing the front brake mid-corner without ABS lowsides", function()
        local rig = Make("Supersport", "Bike", 25)
        rig.Setup.Abs = false
        Run(rig, 4, function(time)
            rig.Input.LeanTarget = math.rad(40)
            rig.Input.Throttle = 0.25
            rig.Input.Brake = if time > 2 then 0.8 else 0
        end)
        ExpectEqual(rig.State.Crash, "Lowside")
    end)

    test.Case("crashes: cornering ABS lets the rider trail brake into a corner", function()
        local rig = Make("Supersport", "Bike", 25)
        Run(rig, 4, function(time)
            rig.Input.LeanTarget = math.rad(40)
            rig.Input.Throttle = if time > 2 then 0 else 0.25
            rig.Input.Brake = if time > 2 then 0.3 else 0
        end)
        ExpectEqual(rig.State.Crash, nil)
        ExpectTrue(rig.State.Lean > math.rad(15), "still leaned over")
    end)

    test.Case("crashes: chopping the throttle in a power slide highsides", function()
        local rig = Make("Superbike", "LiterCP4", 20)
        rig.Setup.TractionControl = false
        rig.Setup.WheelieControl = false
        rig.Setup.LeanAssist = false
        Run(rig, 5, function(time)
            rig.Input.LeanTarget = math.rad(35)
            rig.Input.Throttle = if time > 1.5 and time < 1.8 then 1 elseif time >= 1.8 then 0 else 0.08
        end)
        ExpectEqual(rig.State.Crash, "Highside")
    end)

    test.Case("crashes: traction control keeps the same throttle on the road", function()
        local rig = Make("Superbike", "LiterCP4", 20)
        Run(rig, 5, function(time)
            rig.Input.LeanTarget = math.rad(35)
            rig.Input.Throttle = if time > 1.5 and time < 1.8 then 1 elseif time >= 1.8 then 0 else 0.08
        end)
        ExpectEqual(rig.State.Crash, nil)
    end)

    test.Case("crashes: a crashed bike stops stepping", function()
        local rig = Make("Supersport", "Bike", 20)
        rig.State.Crash = "Lowside"
        local x = rig.State.X
        Run(rig, 0.5)
        ExpectEqual(rig.State.X, x)
    end)

    --STEPPING--

    test.Case("stepping: runs are deterministic", function()
        local function Trace(): string
            local rig = Make("Supersport", "Bike", 25)
            Corner(rig, 25, math.rad(35), 2)
            return string.format("%.12f %.12f %.12f %.12f", rig.State.X, rig.State.Y, rig.State.Heading, rig.State.Lean)
        end
        ExpectEqual(Trace(), Trace())
    end)

    test.Case("stepping: Advance runs whole fixed steps and carries the rest", function()
        local rig = Make("Supersport", "Bike", 20)
        local steps = BikeDynamics.Advance(rig.Vehicle, rig.Setup, rig.Engine, rig.State, rig.Input, DT * 2.5)
        ExpectEqual(steps, 2)
        ExpectNear(rig.State.TimeAccumulator, DT * 0.5, 1e-9)
        ExpectError(function()
            BikeDynamics.Step(rig.Vehicle, rig.Setup, rig.Engine, rig.State, rig.Input, 0.1)
        end, "rejects big steps")
    end)

    test.Case("stepping: lean asked for while stopped is ignored", function()
        local rig = Make("Supersport", "Bike")
        Run(rig, 1, function() rig.Input.LeanTarget = math.rad(40) end)
        ExpectNear(rig.State.Lean, 0, 1e-6)
        ExpectEqual(rig.State.Crash, nil)
    end)

end

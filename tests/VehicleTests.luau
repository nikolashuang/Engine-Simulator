--!strict

local TestRunner = require("./TestRunner")
local CarFixtures = require("./CarFixtures")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local VehicleTypes = require("../src/shared/Simulation/Vehicle/VehicleTypes")
local VehicleSimulator = require("../src/shared/Simulation/Vehicle/VehicleSimulator")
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
local ExpectError = TestRunner.ExpectError

local DT = VehicleSimulator.FIXED_DT
local GRAVITY = 9.80665

local car = CarFixtures.Hatchback
local bike = VehicleConfig.Supersport

local function Engine(key: string): EngineTypes.EngineConfiguration
    local result = Build(((CarFixtures.Presets :: any)[key] or (AssemblyConfig.Presets :: any)[key]))
    assert(result.Config, `{key} did not build`)
    return result.Config
end

local stockEngine = Engine("Stock")
local bikeEngine = Engine("Bike")

local function Run(vehicle: VehicleTypes.VehicleConfiguration, engine: EngineTypes.EngineConfiguration, state: VehicleTypes.VehicleState, input: VehicleTypes.VehicleInput, seconds: number)
    for _ = 1, math.floor(seconds / DT + 0.5) do
        VehicleSimulator.Step(vehicle, engine, state, input, DT)
    end
end

-- Started, idling in neutral
local function Idling(vehicle: VehicleTypes.VehicleConfiguration, engine: EngineTypes.EngineConfiguration): (VehicleTypes.VehicleState, VehicleTypes.VehicleInput)
    local state = VehicleSimulator.NewState(engine)
    local input = VehicleSimulator.NewInput()
    input.IgnitionOn = true
    input.StarterEngaged = true
    Run(vehicle, engine, state, input, 0.6)
    input.StarterEngaged = false
    Run(vehicle, engine, state, input, 4)
    return state, input
end

-- Rolling in a gear at an engine speed, clutch locked
local function Rolling(vehicle: VehicleTypes.VehicleConfiguration, engine: EngineTypes.EngineConfiguration, gear: number, rpm: number): (VehicleTypes.VehicleState, VehicleTypes.VehicleInput)
    local state = VehicleSimulator.NewState(engine)
    local input = VehicleSimulator.NewInput()
    input.IgnitionOn = true
    state.Gear = gear
    state.Engine.AngularVelocity = Units.RpmToRadiansPerSecond(rpm)
    state.Engine.ManifoldPressure = 50000
    state.Speed = VehicleSimulator.GetSpeedAtRpm(vehicle, gear, rpm)
    return state, input
end

return function(test: TestRunner.TestContext)
    --BIKE ENGINE--

    test.Case("supersport 600 assembles from bike parts", function()
        local result = Build(AssemblyConfig.Presets.Bike)
        ExpectEqual(result.Outcome, "Compatible")
        local derived = result.Derived :: EngineTypes.AssemblyDerived
        -- pi/4 * 66^2 * 43.8 * 4 = 599.4 cc
        ExpectNear(derived.Displacement, math.pi / 4 * 0.066 ^ 2 * 0.0438 * 4, 1e-9)
        ExpectTrue(derived.CompressionRatio > 12.5 and derived.CompressionRatio < 13.5)
        ExpectTrue(bikeEngine.VolumetricEfficiency[#bikeEngine.VolumetricEfficiency].X >= bikeEngine.Limits.MechanicalMaxRpm, "VE curve must reach the bike's mechanical max")
    end)

    test.Case("bike parts do not fit car parts", function()
        local mixed = EngineAssembly.ReplacePart(AssemblyConfig.Presets.Bike, "CylinderHead", "HEAD_I4_16V_STD")
        ExpectTrue(EngineAssembly.HasIssue(Build(mixed), "HEAD_DOES_NOT_FIT_BLOCK"))
    end)

    test.Case("shorter runners tune the intake to a higher RPM", function()
        local EngineBreathing = require("../src/shared/Simulation/Engine/EngineBreathing")
        ExpectNear(EngineBreathing.GetCamPeakRpm(220, 0.40), 4800)
        ExpectNear(EngineBreathing.GetCamPeakRpm(220, 0.10), 4800 * 2)
        ExpectNear(EngineBreathing.GetCamPeakRpm(220), 4800)
    end)

    --GEARS--

    test.Case("overall ratio and road speed per gear", function()
        ExpectNear(VehicleSimulator.GetOverallRatio(car, 1), 3.40 * 4.10)
        ExpectNear(VehicleSimulator.GetOverallRatio(car, 0), 0)
        ExpectNear(VehicleSimulator.GetOverallRatio(car, 7), 0)
        -- 6000 rpm in 1st: 628.3 rad/s / 13.94 * 0.31 m = 13.97 m/s
        ExpectNear(VehicleSimulator.GetSpeedAtRpm(car, 1, 6000), 6000 * math.pi / 30 / (3.40 * 4.10) * 0.31)
    end)

    test.Case("shifting steps one gear, waits out the shift and stops at the ends", function()
        local state = VehicleSimulator.NewState(stockEngine)
        local input = VehicleSimulator.NewInput()
        ExpectTrue(not VehicleSimulator.Shift(car, state, -1), "cannot go below neutral")
        ExpectTrue(VehicleSimulator.Shift(car, state, 1))
        ExpectTrue(not VehicleSimulator.Shift(car, state, 1), "second request during a shift is ignored")
        ExpectEqual(state.Gear, 0)
        Run(car, stockEngine, state, input, car.Drivetrain.ShiftTime + DT)
        ExpectEqual(state.Gear, 1)
        state.Gear = #car.Drivetrain.GearRatios
        ExpectTrue(not VehicleSimulator.Shift(car, state, 1), "cannot go past top gear")
    end)

    test.Case("combustion is cut and nothing drives during a shift", function()
        local state, input = Rolling(car, stockEngine, 2, 5000)
        input.Throttle = 1
        Run(car, stockEngine, state, input, 0.2)
        ExpectTrue(state.Engine.IsRunning)
        VehicleSimulator.Shift(car, state, 1)
        Run(car, stockEngine, state, input, 0.1)
        ExpectTrue(not state.Engine.IsRunning)
        ExpectNear(state.ClutchTorque, 0)
    end)

    --DRIVING--

    test.Case("idling in first gear does not creep or stall", function()
        for _, pair in { { car, "Stock" }, { car, "Track" }, { bike, "Bike" } } do
            local vehicle = pair[1] :: VehicleTypes.VehicleConfiguration
            local engine = Engine(pair[2] :: string)
            local state, input = Idling(vehicle, engine)
            VehicleSimulator.Shift(vehicle, state, 1)
            Run(vehicle, engine, state, input, 5)
            ExpectEqual(state.Speed, 0, `{pair[2]} crept`)
            ExpectTrue(state.Engine.IsRunning, `{pair[2]} stalled`)
        end
    end)

    test.Case("launch: clutch slips, then locks engine speed to road speed", function()
        local state, input = Idling(car, stockEngine)
        VehicleSimulator.Shift(car, state, 1)
        Run(car, stockEngine, state, input, 0.5)
        input.Throttle = 1
        Run(car, stockEngine, state, input, 0.3)
        ExpectTrue(not state.ClutchLocked, "should slip right after launch")
        Run(car, stockEngine, state, input, 3)
        ExpectTrue(state.ClutchLocked, "should lock once speeds match")
        local roadRpm = Units.RadiansPerSecondToRpm(state.Speed / car.WheelRadius * VehicleSimulator.GetOverallRatio(car, 1))
        ExpectNear(state.Engine.Rpm, roadRpm, 0.01)
    end)

    test.Case("pulling away: the automatic clutch locks soon and the RPM then climbs with road speed", function()
        -- Regression: the clutch used to bite by RPM alone, so the engine hung at the bite RPM
        -- (about 6,900 on the bike) while the vehicle sped up to nearly 60 km/h in 1st
        for _, case in { { bike, "Bike", 1, 1.6 }, { bike, "Bike", 0.3, 1.6 }, { car, "Stock", 0.3, 2.2 }, { car, "Stock", 1, 3.5 } } do
            local vehicle = case[1] :: VehicleTypes.VehicleConfiguration
            local engine = Engine(case[2] :: string)
            local throttle = case[3] :: number
            local name = `{case[2]} at {throttle * 100}% throttle`
            local state, input = Idling(vehicle, engine)
            VehicleSimulator.Shift(vehicle, state, 1)
            Run(vehicle, engine, state, input, 0.5)
            input.Throttle = throttle

            local lockTime: number? = nil
            for step = 1, math.floor(4 / DT) do
                VehicleSimulator.Step(vehicle, engine, state, input, DT)
                if state.ClutchHeld then
                    lockTime = step * DT
                    break
                end
            end
            ExpectTrue(lockTime ~= nil and lockTime <= (case[4] :: number), `{name}: clutch took {lockTime or "over 4"} s to lock`)
            ExpectTrue(state.Engine.IsRunning, `{name}: stalled`)

            local lockRpm = state.Engine.Rpm
            Run(vehicle, engine, state, input, 0.3)
            local roadRpm = Units.RadiansPerSecondToRpm(state.Speed / vehicle.WheelRadius * VehicleSimulator.GetOverallRatio(vehicle, 1))
            ExpectTrue(state.Engine.Rpm > lockRpm + 100, `{name}: RPM did not climb after locking`)
            ExpectNear(state.Engine.Rpm, roadRpm, roadRpm * 0.02)
        end
    end)

    test.Case("automatic clutch never takes more than the tyre can grip while pulling away", function()
        local state, input = Idling(bike, bikeEngine)
        VehicleSimulator.Shift(bike, state, 1)
        Run(bike, bikeEngine, state, input, 0.5)
        input.Throttle = 0.3
        for _ = 1, math.floor(2 / DT) do
            VehicleSimulator.Step(bike, bikeEngine, state, input, DT)
            ExpectTrue(not state.TyreSliding, "part-throttle pull-away spun the tyre")
        end
    end)

    test.Case("automatic gearbox shifts up through the gears and back down to 1st when braking", function()
        for _, pair in { { car, "Stock" }, { bike, "Bike" } } do
            local vehicle = pair[1] :: VehicleTypes.VehicleConfiguration
            local engine = Engine(pair[2] :: string)
            local state, input = Idling(vehicle, engine)
            VehicleSimulator.Shift(vehicle, state, 1)
            input.Throttle = 1
            local highest = 1
            local limiterHits = 0
            for _ = 1, math.floor(25 / DT) do
                local direction = VehicleSimulator.GetAutomaticShiftDirection(vehicle, engine, state, input.Throttle)
                if direction ~= 0 then VehicleSimulator.Shift(vehicle, state, direction) end
                VehicleSimulator.Step(vehicle, engine, state, input, DT)
                highest = math.max(highest, state.Gear)
                if state.Engine.RevLimiterActive and state.Gear < #vehicle.Drivetrain.GearRatios then limiterHits += 1 end
            end
            ExpectTrue(highest >= 4, `{pair[2]} only reached gear {highest}`)
            ExpectEqual(limiterHits, 0, `{pair[2]} hit the limiter below top gear`)

            input.Throttle = 0
            input.Brake = 1
            for _ = 1, math.floor(20 / DT) do
                local direction = VehicleSimulator.GetAutomaticShiftDirection(vehicle, engine, state, input.Throttle)
                if direction ~= 0 then VehicleSimulator.Shift(vehicle, state, direction) end
                VehicleSimulator.Step(vehicle, engine, state, input, DT)
            end
            ExpectEqual(state.Speed, 0, `{pair[2]} did not stop`)
            ExpectEqual(state.Gear, 1, `{pair[2]} did not shift down to 1st`)
            ExpectTrue(state.Engine.IsRunning, `{pair[2]} stalled coming to a stop`)
        end
    end)

    test.Case("automatic gearbox short-shifts at light throttle and never picks neutral", function()
        local state = Rolling(car, stockEngine, 2, 4000)
        state.Engine.Rpm = 4000
        ExpectEqual(VehicleSimulator.GetAutomaticShiftDirection(car, stockEngine, state, 0.2), 1)
        ExpectEqual(VehicleSimulator.GetAutomaticShiftDirection(car, stockEngine, state, 1), 0)
        local slow = Rolling(car, stockEngine, 1, 900)
        slow.Engine.Rpm = 900
        ExpectEqual(VehicleSimulator.GetAutomaticShiftDirection(car, stockEngine, slow, 0), 0)
        local neutral = Rolling(car, stockEngine, 1, 6900)
        neutral.Engine.Rpm = 6900
        neutral.Gear = 0
        ExpectEqual(VehicleSimulator.GetAutomaticShiftDirection(car, stockEngine, neutral, 1), 0)
    end)

    test.Case("manual gearbox needs the clutch pedal down to shift and has no automatic clutch", function()
        ExpectTrue(VehicleSimulator.CanShiftByHand("Sequential", nil))
        ExpectTrue(VehicleSimulator.CanShiftByHand("Automatic", nil))
        ExpectTrue(not VehicleSimulator.CanShiftByHand("Manual", nil))
        ExpectTrue(not VehicleSimulator.CanShiftByHand("Manual", 0.5))
        ExpectTrue(VehicleSimulator.CanShiftByHand("Manual", 1))
        ExpectEqual(VehicleSimulator.GetPedalForMode("Manual", nil), 0)
        ExpectEqual(VehicleSimulator.GetPedalForMode("Sequential", nil), nil)

        -- Selecting 1st at idle with the pedal up stalls a Manual, while the automatic clutch idles
        local state, input = Idling(car, stockEngine)
        VehicleSimulator.Shift(car, state, 1)
        input.ClutchPedal = VehicleSimulator.GetPedalForMode("Manual", nil)
        Run(car, stockEngine, state, input, 3)
        ExpectTrue(not state.Engine.IsRunning, "manual with the pedal up should stall at a standstill")
    end)

    test.Case("drive force never exceeds tyre grip", function()
        local state, input = Idling(car, stockEngine)
        VehicleSimulator.Shift(car, state, 1)
        Run(car, stockEngine, state, input, 0.5)
        input.Throttle = 1
        for _ = 1, 480 do
            VehicleSimulator.Step(car, stockEngine, state, input, DT)
            ExpectTrue(state.DriveForce <= car.TireFriction * car.Mass * GRAVITY + 1e-6)
        end
    end)

    test.Case("weight transfer loads the rear and unloads the front", function()
        local weight = car.Mass * GRAVITY
        ExpectNear(VehicleSimulator.GetDrivenAxleLoad(car, 0), weight * 0.6)
        ExpectTrue(VehicleSimulator.GetDrivenAxleLoad(car, 3) < weight * 0.6, "front drive loses grip accelerating")
        ExpectTrue(VehicleSimulator.GetDrivenAxleLoad(bike, 3) > bike.Mass * GRAVITY * 0.5, "rear drive gains grip accelerating")
        -- a_wheelie = g * 0.5 * 1.38 / 0.62
        ExpectNear(VehicleSimulator.GetWheelieAcceleration(bike), GRAVITY * 0.5 * 1.38 / 0.62)
    end)

    test.Case("bike never accelerates past the wheelie limit", function()
        local state, input = Idling(bike, bikeEngine)
        VehicleSimulator.Shift(bike, state, 1)
        Run(bike, bikeEngine, state, input, 0.3)
        input.Throttle = 1
        local limit = VehicleSimulator.GetWheelieAcceleration(bike)
        for _ = 1, 720 do
            VehicleSimulator.Step(bike, bikeEngine, state, input, DT)
            ExpectTrue(state.Acceleration <= limit + 1e-6)
        end
        ExpectTrue(state.Speed > 18, "bike should be well under way after 3 s") -- 20 before Phase 6 intake heating
    end)

    test.Case("engine braking slows a coasting car more than neutral", function()
        local inGear, gearInput = Rolling(car, stockEngine, 3, 4000)
        local neutral, neutralInput = Rolling(car, stockEngine, 3, 4000)
        neutral.Gear = 0
        Run(car, stockEngine, inGear, gearInput, 2)
        Run(car, stockEngine, neutral, neutralInput, 2)
        ExpectTrue(inGear.Speed < neutral.Speed)
    end)

    test.Case("brakes stop the car and it never rolls backwards", function()
        local state, input = Rolling(car, stockEngine, 2, 3000)
        input.Brake = 1
        Run(car, stockEngine, state, input, 4)
        ExpectEqual(state.Speed, 0)
        Run(car, stockEngine, state, input, 1)
        ExpectEqual(state.Speed, 0)
        ExpectTrue(state.Engine.IsRunning, "clutch should open before the engine stalls")
    end)

    test.Case("top speed is where drive force meets drag and rolling resistance", function()
        local state, input = Rolling(car, stockEngine, 5, 5000)
        input.Throttle = 1
        Run(car, stockEngine, state, input, 150)
        ExpectTrue(math.abs(state.Acceleration) < 0.02, `still accelerating at {state.Acceleration}`)
        ExpectNear(state.DriveForce, state.ResistanceForce, 0.02)
    end)

    test.Case("results do not depend on frame rate", function()
        local function Drive(frame: number): number
            local state, input = Rolling(car, stockEngine, 2, 3000)
            input.Throttle = 1
            local elapsed = 0
            while elapsed < 3 - 1e-9 do
                VehicleSimulator.Advance(car, stockEngine, state, input, frame)
                elapsed += frame
            end
            return state.Distance
        end
        ExpectEqual(Drive(1 / 60), Drive(1 / 30))
    end)

    test.Case("money shift: a downshift at speed drives the engine past the rev limiter", function()
        local state, input = Rolling(car, stockEngine, 3, 6500)
        state.ClutchHeld = true
        ExpectTrue(VehicleSimulator.Shift(car, state, -1))
        local peakRpm = 0
        for _ = 1, math.floor(1.5 / DT) do
            VehicleSimulator.Step(car, stockEngine, state, input, DT)
            peakRpm = math.max(peakRpm, state.Engine.Rpm)
        end
        local matchedRpm = Units.RadiansPerSecondToRpm(state.Speed / car.WheelRadius * VehicleSimulator.GetOverallRatio(car, 2))
        ExpectTrue(peakRpm > stockEngine.Limits.RevLimitRpm + 1000, `peak {peakRpm}`)
        ExpectTrue(state.ClutchLocked)
        ExpectNear(state.Engine.Rpm, matchedRpm, 1)
    end)

    test.Case("rev-matched downshift: the blip brings the engine to gear speed and the clutch locks at once", function()
        for _, case in { { car, stockEngine, 5, 3400 }, { bike, bikeEngine, 6, 5800 } } do
            local vehicle, engine = case[1] :: VehicleTypes.VehicleConfiguration, case[2] :: EngineTypes.EngineConfiguration
            local state, input = Rolling(vehicle, engine, case[3] :: number, case[4] :: number)
            state.Engine.IsRunning = true
            state.ClutchHeld = true
            ExpectTrue(VehicleSimulator.Shift(vehicle, state, -1))
            local blipped = false
            local lockedAfter: number? = nil
            local elapsed = 0
            while elapsed < 1 do
                VehicleSimulator.Step(vehicle, engine, state, input, DT)
                elapsed += DT
                blipped = blipped or state.RevMatching
                if not lockedAfter and state.ShiftTimer == 0 and state.ClutchLocked then lockedAfter = elapsed end
            end
            ExpectTrue(blipped, vehicle.Name)
            ExpectTrue(lockedAfter ~= nil and lockedAfter < vehicle.Drivetrain.ShiftTime + 0.1, `{vehicle.Name} locked after {lockedAfter}`)
        end
    end)

    test.Case("without rev-matching the downshift is not blipped", function()
        local manual = table.clone(car)
        manual.Drivetrain = table.clone(car.Drivetrain)
        manual.Drivetrain.RevMatchDownshifts = false
        local state, input = Rolling(manual, stockEngine, 5, 3400)
        state.Engine.IsRunning = true
        state.ClutchHeld = true
        VehicleSimulator.Shift(manual, state, -1)
        local blipped = false
        for _ = 1, math.floor(0.3 / DT) do
            VehicleSimulator.Step(manual, stockEngine, state, input, DT)
            blipped = blipped or state.RevMatching
        end
        ExpectTrue(not blipped)
        ExpectTrue(state.Engine.Rpm < 3400)
    end)

    test.Case("invalid time steps are rejected", function()
        local state, input = Rolling(car, stockEngine, 2, 3000)
        ExpectError(function()
            VehicleSimulator.Step(car, stockEngine, state, input, 0)
        end)
    end)

    test.Case("speed conversions", function()
        ExpectNear(Units.MetersPerSecondToKilometersPerHour(27.7777777778), 100, 1e-9)
        ExpectNear(Units.MetersPerSecondToMilesPerHour(26.8224), 60, 1e-9)
        ExpectNear(Units.MilesPerHourToMetersPerSecond(Units.MetersPerSecondToMilesPerHour(13)), 13)
        ExpectNear(Units.KilometersPerHourToMetersPerSecond(36), 10)
    end)
end

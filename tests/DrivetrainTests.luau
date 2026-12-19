--!strict

local TestRunner = require("./TestRunner")
local CarFixtures = require("./CarFixtures")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local VehicleTypes = require("../src/shared/Simulation/Vehicle/VehicleTypes")
local VehicleSimulator = require("../src/shared/Simulation/Vehicle/VehicleSimulator")
local Drivetrain = require("../src/shared/Simulation/Vehicle/Drivetrain")
local VehicleConfig = require("../src/shared/Vehicle/VehicleConfig")
local GearingConfig = require("../src/shared/Vehicle/GearingConfig")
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

-- Idling in first gear, automatic clutch open
local function InFirst(vehicle: VehicleTypes.VehicleConfiguration, engine: EngineTypes.EngineConfiguration): (VehicleTypes.VehicleState, VehicleTypes.VehicleInput)
    local state = VehicleSimulator.NewState(engine)
    local input = VehicleSimulator.NewInput()
    input.IgnitionOn = true
    input.StarterEngaged = true
    Run(vehicle, engine, state, input, 0.6)
    input.StarterEngaged = false
    Run(vehicle, engine, state, input, 3)
    VehicleSimulator.Shift(vehicle, state, 1)
    Run(vehicle, engine, state, input, 0.5)
    return state, input
end

local function HasCode(issues: { VehicleTypes.DrivetrainIssue }, code: string): boolean
    for _, issue in issues do
        if issue.Code == code then return true end
    end
    return false
end

return function(test: TestRunner.TestContext)
    --GEARING--

    test.Case("every offered gearset and final drive is a valid gearbox", function()
        for _, pair in { { CarFixtures.Hatchback, CarFixtures.HatchbackGearing }, { VehicleConfig.Supersport, GearingConfig.Supersport } } do
            local vehicle, options = pair[1] :: any, pair[2] :: any
            for _, gearset in options.Gearsets do
                for _, finalDrive in options.FinalDrives do
                    local geared = Drivetrain.WithGearing(vehicle, gearset.GearRatios, finalDrive.Ratio)
                    ExpectTrue(not Drivetrain.HasErrors(Drivetrain.Validate(geared.Drivetrain)), `{gearset.Id} + {finalDrive.Id}`)
                end
            end
        end
    end)

    test.Case("stock gearing is one of the offered options", function()
        local options = CarFixtures.HatchbackGearing
        ExpectEqual(options.Gearsets[GearingConfig.FindGearset(options, car.Drivetrain.GearRatios)].Id, "CAR_STOCK_6")
        ExpectEqual(options.FinalDrives[GearingConfig.FindFinalDrive(options, car.Drivetrain.FinalDriveRatio)].Id, "FD_4_10")
        local bikeOptions = GearingConfig.Supersport
        ExpectEqual(bikeOptions.FinalDrives[GearingConfig.FindFinalDrive(bikeOptions, bike.Drivetrain.FinalDriveRatio)].Id, "BIKE_STOCK_FD")
    end)

    test.Case("gearbox validation catches impossible gearing", function()
        local function Issues(ratios: { number }, finalDrive: number)
            return Drivetrain.Validate(Drivetrain.WithGearing(car, ratios, finalDrive).Drivetrain)
        end
        ExpectTrue(HasCode(Issues({ 3.0, 3.1, 1.0 }, 4.1), "GEAR_ORDER"))
        ExpectTrue(HasCode(Issues({ 3.0, 2.0 }, 9.5), "FINAL_DRIVE_RANGE"))
        ExpectTrue(HasCode(Issues({ 7.0, 2.0 }, 4.1), "GEAR_RATIO_RANGE"))
        ExpectTrue(HasCode(Issues({ 4, 3.5, 3, 2.5, 2, 1.5, 1.2, 1 }, 4.1), "GEAR_COUNT"))
        local wide = Issues({ 3.4, 1.2 }, 4.1)
        ExpectTrue(HasCode(wide, "WIDE_GEAR_STEP"))
        ExpectTrue(not Drivetrain.HasErrors(wide), "a wide step is only a warning")
    end)

    test.Case("changing gearing copies the vehicle", function()
        local geared = Drivetrain.WithGearing(car, { 3.0, 2.0, 1.4 }, 4.44)
        ExpectEqual(#geared.Drivetrain.GearRatios, 3)
        ExpectNear(geared.Drivetrain.FinalDriveRatio, 4.44)
        ExpectEqual(#car.Drivetrain.GearRatios, 6)
        ExpectNear(car.Drivetrain.FinalDriveRatio, 4.10)
        ExpectNear(geared.Mass, car.Mass)
    end)

    test.Case("gear chart: speed per gear and RPM after each upshift", function()
        local chart = Drivetrain.GetGearChart(car, 6500)
        ExpectEqual(#chart, 6)
        for _, row in chart do
            ExpectNear(row.SpeedAtRpm, VehicleSimulator.GetSpeedAtRpm(car, row.Gear, 6500), 1e-9)
        end
        -- Road speed is the same either side of the shift: rpm2 = rpm1 * r2 / r1
        ExpectNear(chart[1].RpmAfterUpshift :: number, 6500 * 2.05 / 3.40, 1e-9)
        ExpectEqual(chart[6].RpmAfterUpshift, nil)
    end)

    test.Case("a shorter final drive pulls harder in the same gear and tops out lower", function()
        local function Pull(finalDrive: number): number
            local geared = Drivetrain.WithGearing(car, nil, finalDrive)
            local state = VehicleSimulator.NewState(stockEngine)
            local input = VehicleSimulator.NewInput()
            input.IgnitionOn = true
            input.Throttle = 1
            state.Gear = 3
            state.Speed = Units.KilometersPerHourToMetersPerSecond(60)
            state.Engine.AngularVelocity = state.Speed / geared.WheelRadius * VehicleSimulator.GetOverallRatio(geared, 3)
            state.Engine.ManifoldPressure = 95000
            Run(geared, stockEngine, state, input, 0.5)
            return state.Acceleration
        end
        local short = Pull(4.77)
        local tall = Pull(3.55)
        ExpectTrue(short > tall, `4.77 {short} m/s^2 vs 3.55 {tall} m/s^2`)
        local tallChart = Drivetrain.GetGearChart(Drivetrain.WithGearing(car, nil, 3.55), 6500)
        local shortChart = Drivetrain.GetGearChart(Drivetrain.WithGearing(car, nil, 4.77), 6500)
        ExpectTrue(shortChart[6].SpeedAtRpm < tallChart[6].SpeedAtRpm)
    end)

    --SHIFT BEHAVIOUR--

    test.Case("automatic upshift only at the shift RPM, below top gear", function()
        local state = VehicleSimulator.NewState(stockEngine)
        state.Engine.Rpm = 6400
        ExpectEqual(VehicleSimulator.GetAutoShiftDirection(car, state, 6300), 0, "neutral")
        state.Gear = 3
        ExpectEqual(VehicleSimulator.GetAutoShiftDirection(car, state, 6300), 1)
        ExpectEqual(VehicleSimulator.GetAutoShiftDirection(car, state, 6500), 0, "below shift rpm")
        state.Gear = 6
        ExpectEqual(VehicleSimulator.GetAutoShiftDirection(car, state, 6300), 0, "top gear")
        state.Gear = 3
        state.ShiftTimer = 0.1
        ExpectEqual(VehicleSimulator.GetAutoShiftDirection(car, state, 6300), 0, "already shifting")
    end)

    --CLUTCH PEDAL--

    test.Case("pedal pressed: engine revs freely and nothing is driven", function()
        local state, input = InFirst(car, stockEngine)
        input.ClutchPedal = 1
        input.Throttle = 0.4
        Run(car, stockEngine, state, input, 1)
        ExpectNear(state.ClutchTorque, 0)
        ExpectEqual(state.Speed, 0)
        ExpectTrue(state.Engine.Rpm > 2500)
    end)

    test.Case("dumping the pedal at idle in second gear stalls the engine", function()
        local state, input = InFirst(car, stockEngine)
        input.ClutchPedal = 1
        VehicleSimulator.Shift(car, state, 1)
        Run(car, stockEngine, state, input, 0.5)
        ExpectEqual(state.Gear, 2)
        input.ClutchPedal = 0
        Run(car, stockEngine, state, input, 1.5)
        ExpectTrue(not state.Engine.IsRunning, "should stall")
        ExpectTrue(state.Speed < 1.5)
    end)

    test.Case("easing the pedal out with throttle pulls away and hands back to the automatic clutch", function()
        local state, input = InFirst(car, stockEngine)
        input.ClutchPedal = 1
        input.Throttle = 0.12
        Run(car, stockEngine, state, input, 0.8)
        local steps = math.floor(2 / DT)
        for step = 1, steps do
            input.ClutchPedal = 1 - step / steps
            VehicleSimulator.Step(car, stockEngine, state, input, DT)
        end
        Run(car, stockEngine, state, input, 0.5)
        ExpectTrue(state.Engine.IsRunning, "stalled")
        ExpectTrue(state.ClutchLocked, "still slipping with the pedal released")
        input.ClutchPedal = nil
        Run(car, stockEngine, state, input, 1)
        ExpectTrue(state.ClutchLocked, "automatic clutch must keep it locked")
        ExpectTrue(state.Speed > 3)
    end)

    --CLUTCH HEAT--

    test.Case("clutch fade: full grip below the fade range, the minimum above it", function()
        local drivetrain = car.Drivetrain
        ExpectNear(Drivetrain.GetClutchFadeFactor(drivetrain, 400), 1)
        ExpectNear(Drivetrain.GetClutchFadeFactor(drivetrain, drivetrain.ClutchFadeFullTemperature + 50), drivetrain.ClutchFadeMinFactor)
        local middle = (drivetrain.ClutchFadeStartTemperature + drivetrain.ClutchFadeFullTemperature) / 2
        ExpectNear(Drivetrain.GetClutchFadeFactor(drivetrain, middle), (1 + drivetrain.ClutchFadeMinFactor) / 2)
    end)

    test.Case("clutch lump settles at ambient + P / h and cools to ambient", function()
        local drivetrain = car.Drivetrain
        local temperature = Drivetrain.AMBIENT_TEMPERATURE
        for _ = 1, 20000 do
            temperature = Drivetrain.StepClutchTemperature(drivetrain, temperature, 1000, 1)
        end
        ExpectNear(temperature, Drivetrain.AMBIENT_TEMPERATURE + 1000 / drivetrain.ClutchCooling, 0.01)
        for _ = 1, 20000 do
            temperature = Drivetrain.StepClutchTemperature(drivetrain, temperature, 0, 1)
        end
        ExpectNear(temperature, Drivetrain.AMBIENT_TEMPERATURE, 0.01)
    end)

    test.Case("a launch heats the clutch by the slip energy", function()
        local state, input = InFirst(car, stockEngine)
        local before = state.ClutchTemperature
        input.Throttle = 1
        local energy = 0
        for _ = 1, math.floor(3 / DT) do
            VehicleSimulator.Step(car, stockEngine, state, input, DT)
            energy += state.ClutchSlipPower * DT
        end
        ExpectTrue(energy > 2000, `slip energy {energy} J`)
        -- Little time to cool, so the rise is close to E / C
        local rise = state.ClutchTemperature - before
        ExpectTrue(rise > 0.9 * energy / car.Drivetrain.ClutchHeatCapacity and rise <= energy / car.Drivetrain.ClutchHeatCapacity, `rise {rise} K`)
    end)

    test.Case("a faded clutch carries less torque", function()
        local function SlipTorque(temperature: number): number
            local state, input = InFirst(car, stockEngine)
            state.ClutchTemperature = temperature
            input.ClutchPedal = 0 -- Fully engaged so the facing, not engagement, is the limit
            state.Gear = 3 -- Tall enough that the tyres are not the limit
            input.Throttle = 1
            state.Engine.AngularVelocity = Units.RpmToRadiansPerSecond(5000)
            VehicleSimulator.Step(car, stockEngine, state, input, DT)
            return state.ClutchTorque
        end
        local cold = SlipTorque(Drivetrain.AMBIENT_TEMPERATURE)
        local hot = SlipTorque(car.Drivetrain.ClutchFadeFullTemperature)
        ExpectNear(cold, car.Drivetrain.ClutchMaxTorque, 1e-6)
        ExpectNear(hot, car.Drivetrain.ClutchMaxTorque * car.Drivetrain.ClutchFadeMinFactor, 1e-6)
    end)
end

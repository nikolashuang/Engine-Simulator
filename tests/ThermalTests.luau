--!strict

local TestRunner = require("./TestRunner")
local CarFixtures = require("./CarFixtures")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineThermal = require("../src/shared/Simulation/Engine/EngineThermal")
local EngineWear = require("../src/shared/Simulation/Engine/EngineWear")
local EngineSimulator = require("../src/shared/Simulation/Engine/EngineSimulator")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local EngineEcu = require("../src/shared/Simulation/Engine/EngineEcu")
local ReferenceEngineConfig = require("../src/shared/Engine/ReferenceEngineConfig")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local VehicleConfig = require("../src/shared/Vehicle/VehicleConfig")
local VehicleSimulator = require("../src/shared/Simulation/Vehicle/VehicleSimulator")
local DynoSession = require("../src/shared/Simulation/Dyno/DynoSession")

-- Builds with the car family available too (tests/CarFixtures)
local function Build(assembly: any, registry: any?): any
    return EngineAssembly.Build(assembly, registry or CarFixtures.Registry)
end


type EngineConfiguration = EngineTypes.EngineConfiguration
type EngineState = EngineTypes.EngineState
type EngineInput = EngineTypes.EngineInput

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local reference = ReferenceEngineConfig.Inline4_2000
local DT = EngineSimulator.FIXED_DT
local AMBIENT = EngineSimulator.Environment.AMBIENT_TEMPERATURE

local function Run(config: EngineConfiguration, state: EngineState, input: EngineInput, seconds: number)
    for _ = 1, math.floor(seconds / DT + 0.5) do
        EngineSimulator.Step(config, state, input, DT)
    end
end

local function Running(config: EngineConfiguration, rpm: number, temperature: number?): (EngineState, EngineInput)
    local state = EngineSimulator.NewState(config, temperature)
    state.AngularVelocity = rpm * 2 * math.pi / 60
    state.Rpm = rpm
    state.IsRunning = true
    local input = EngineSimulator.NewInput()
    input.IgnitionOn = true
    return state, input
end

-- Speed-controlled dyno: the crank is held at rpm whatever the engine makes
local function Hold(config: EngineConfiguration, state: EngineState, input: EngineInput, rpm: number, seconds: number)
    for _ = 1, math.floor(seconds / DT + 0.5) do
        state.AngularVelocity = rpm * 2 * math.pi / 60
        EngineSimulator.Step(config, state, input, DT)
        if state.Failure then return end
    end
end

local function Built(preset: string, tune: { [string]: any }?): EngineConfiguration
    local assembly = ((CarFixtures.Presets :: any)[preset] or (AssemblyConfig.Presets :: any)[preset])
    if tune then
        local full = table.clone(EngineEcu.DEFAULT_TUNE) :: any
        for key, value in tune do
            full[key] = value
        end
        assembly = EngineAssembly.WithTune(assembly, full)
    end
    local result = Build(assembly)
    assert(result.Config)
    return result.Config
end

return function(test: TestRunner.TestContext)
    --THERMAL--

    test.Case("a new engine starts warm unless a temperature is given", function()
        local warm = EngineSimulator.NewState(reference)
        ExpectEqual(warm.CoolantTemperature, reference.Thermal.OperatingTemperature)
        local cold = EngineSimulator.NewState(reference, AMBIENT)
        ExpectEqual(cold.OilTemperature, AMBIENT)
        ExpectEqual(cold.ThermostatOpening, 0)
    end)

    test.Case("thermostat opens between its temperatures and the radiator needs air", function()
        local thermal = reference.Thermal
        ExpectEqual(EngineThermal.GetThermostatOpening(thermal, thermal.ThermostatOpenTemperature - 5), 0)
        ExpectEqual(EngineThermal.GetThermostatOpening(thermal, thermal.ThermostatFullTemperature + 5), 1)
        local still = EngineThermal.GetRadiatorConductance(thermal, 1000, 1, 1)
        local moving = EngineThermal.GetRadiatorConductance(thermal, 1000, 30, 1)
        ExpectNear(moving, 1000)
        ExpectTrue(still < moving)
        ExpectNear(EngineThermal.GetRadiatorConductance(thermal, 1000, 30, 0), 1000 * thermal.ThermostatLeak)
    end)

    test.Case("cold oil adds friction that fades as it warms", function()
        local thermal = reference.Thermal
        ExpectNear(EngineThermal.GetFrictionFactor(thermal, AMBIENT, AMBIENT), 1 + thermal.ColdFrictionIncrease)
        ExpectEqual(EngineThermal.GetFrictionFactor(thermal, AMBIENT, thermal.WarmOilTemperature), 1)
    end)

    test.Case("a cold engine warms up at idle and burns more fuel while cold", function()
        local cold, coldInput = Running(reference, 900, AMBIENT)
        local warm, warmInput = Running(reference, 900)
        Run(reference, cold, coldInput, 10)
        Run(reference, warm, warmInput, 10)
        ExpectTrue(cold.CoolantTemperature > AMBIENT, "coolant warms")
        ExpectTrue(cold.FuelUsed > warm.FuelUsed, `cold {cold.FuelUsed} vs warm {warm.FuelUsed}`)
    end)

    test.Case("energy balance: with no heat in, coolant only cools toward ambient", function()
        local state = EngineSimulator.NewState(reference, 380)
        for _ = 1, 240 * 20 do
            EngineThermal.Step(reference, state, 0, 0, 0, nil, AMBIENT, DT)
        end
        ExpectTrue(state.CoolantTemperature < 380 and state.CoolantTemperature > AMBIENT)
    end)

    test.Case("hot coolant heats the intake charge", function()
        local thermal = reference.Thermal
        ExpectEqual(EngineThermal.GetIntakeTemperature(thermal, AMBIENT, AMBIENT), AMBIENT)
        ExpectTrue(EngineThermal.GetIntakeTemperature(thermal, AMBIENT, 380) > AMBIENT)
    end)

    test.Case("the car holds temperature at top speed; holding full throttle standing still overheats", function()
        local config = Built("Stock")
        local car = CarFixtures.Hatchback
        local vehicle = VehicleSimulator.NewState(config)
        local vehicleInput = VehicleSimulator.NewInput()
        vehicle.Gear = 5
        vehicle.TargetGear = 5
        vehicle.Speed = VehicleSimulator.GetSpeedAtRpm(car, 5, 5000)
        vehicle.Engine.AngularVelocity = 5000 * 2 * math.pi / 60
        vehicle.Engine.Rpm = 5000
        vehicle.Engine.IsRunning = true
        vehicleInput.IgnitionOn = true
        vehicleInput.Throttle = 1
        for _ = 1, 240 * 120 do
            VehicleSimulator.Step(car, config, vehicle, vehicleInput, DT)
        end
        ExpectTrue(vehicle.Engine.CoolantTemperature < config.Wear.OverheatTemperature, `coolant {vehicle.Engine.CoolantTemperature}`)
        ExpectEqual(vehicle.Engine.Failure, nil)

        -- Same engine on a stand at full throttle and 5000 rpm with only the fan for airflow
        local state, input = Running(config, 5000)
        input.Throttle = 1
        Hold(config, state, input, 5000, 60)
        ExpectTrue(state.FanOn)
        ExpectTrue(state.CoolantTemperature > config.Wear.OverheatTemperature, `coolant {state.CoolantTemperature}`)
        Hold(config, state, input, 5000, 300)
        ExpectEqual(state.Failure, "CylinderHead")
    end)

    --WEAR--

    test.Case("normal running inside the limits wears parts only by service wear: far too little to see in a minute", function()
        local state, input = Running(reference, 3000)
        input.Throttle = 0.4
        Hold(reference, state, input, 3000, 60)
        local _, worst = EngineWear.GetWorstPart(state.Condition)
        ExpectTrue(worst < 1 and worst > 0.9999, `worst {worst}`)
    end)

    test.Case("wear rates: knock hits pistons, over-rev hits the valvetrain, heat hits the gasket and bearings", function()
        local wear = reference.Wear
        local limits = reference.Limits
        local calm = EngineWear.GetRates(reference, 3000, 10, 0, 363, 380)
        for _, part in EngineWear.PARTS do
            ExpectEqual(calm[part], 0, part)
        end
        ExpectTrue(EngineWear.GetRates(reference, 3000, 10, 4, 363, 380).Pistons > 0)
        local overRev = EngineWear.GetRates(reference, limits.MechanicalMaxRpm * 1.2, 10, 0, 363, 380)
        ExpectTrue(overRev.Camshaft > 0 and overRev.ConnectingRods > 0)
        ExpectTrue(EngineWear.GetRates(reference, 3000, 10, 0, wear.OverheatTemperature + 10, 380).CylinderHead > 0)
        ExpectTrue(EngineWear.GetRates(reference, 3000, 10, 0, 363, wear.OilLimitTemperature + 10).Crankshaft > 0)
    end)

    test.Case("worn parts cost power and add friction", function()
        local worn = EngineWear.NewCondition()
        worn.Pistons = 0.5
        worn.Crankshaft = 0.5
        ExpectTrue(EngineWear.GetIndicatedWorkFactor(worn) < 1)
        ExpectNear(EngineWear.GetFrictionFactor(worn), 1.5)
    end)

    test.Case("sustained knock with knock control off holes a piston and the engine stops firing", function()
        local config = Built("Track", { SparkOffset = 8, KnockControl = false })
        local state, input = Running(config, 2500)
        input.Throttle = 1
        Hold(config, state, input, 2500, 240)
        ExpectEqual(state.Failure, "Pistons")
        EngineSimulator.Step(config, state, input, DT)
        ExpectTrue(not state.IsRunning)
        ExpectEqual(state.CombustionTorque, 0)
    end)

    test.Case("a money shift far past mechanical max breaks the valvetrain or rods and a thrown rod seizes the engine", function()
        local state, input = Running(reference, 0)
        input.LoadTorque = 0
        -- Hold the crank far past mechanical max as the wheels would after a missed downshift
        local overRpm = reference.Limits.MechanicalMaxRpm * 1.4
        for _ = 1, 240 * 10 do
            state.AngularVelocity = overRpm * 2 * math.pi / 60
            EngineSimulator.Step(reference, state, input, DT)
            if state.Failure then break end
        end
        ExpectTrue(state.Failure == "Camshaft" or state.Failure == "ConnectingRods", `failed {tostring(state.Failure)}`)
    end)

    test.Case("a seized engine cannot be cranked", function()
        local state, input = Running(reference, 0)
        state.AngularVelocity = 0
        state.Rpm = 0
        state.Failure = "ConnectingRods"
        input.StarterEngaged = true
        Run(reference, state, input, 1)
        ExpectEqual(state.Rpm, 0)
    end)

    test.Case("the dyno reports the heat the cooling system must remove at peak power", function()
        local assembly = AssemblyConfig.Presets.Bike
        local session = DynoSession.New()
        local response = DynoSession.Run(session, { Name = "x", Parts = table.clone(assembly.Parts), Settings = table.clone(assembly.Settings) }, 0)
        assert(response.Run)
        local run = response.Run
        ExpectTrue(run.HeatToCoolantAtPeakPower > 0.5 * run.PeakPower and run.HeatToCoolantAtPeakPower < 3 * run.PeakPower, `{run.HeatToCoolantAtPeakPower} W for {run.PeakPower} W`)
    end)
end

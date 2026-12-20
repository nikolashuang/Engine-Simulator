--!strict

local TestRunner = require("./TestRunner")
local CarFixtures = require("./CarFixtures")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local EngineCrank = require("../src/shared/Simulation/Engine/EngineCrank")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local EngineValidation = require("../src/shared/Simulation/Engine/EngineValidation")
local EngineDyno = require("../src/shared/Simulation/Engine/EngineDyno")
local EngineSimulator = require("../src/shared/Simulation/Engine/EngineSimulator")
local ComponentConfig = require("../src/shared/Components/ComponentConfig")
local ComponentRegistry = require("../src/shared/Components/ComponentRegistry")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local ReferenceEngineConfig = require("../src/shared/Engine/ReferenceEngineConfig")
local VehicleBuild = require("../src/shared/Simulation/Vehicle/VehicleBuild")
local VehicleAssemblyConfig = require("../src/shared/Vehicle/VehicleAssemblyConfig")
local DragRace = require("../src/shared/Simulation/Race/DragRace")
local VehicleSimulator = require("../src/shared/Simulation/Vehicle/VehicleSimulator")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

type CylinderPlacement = EngineTypes.CylinderPlacement

local DT = EngineSimulator.FIXED_DT
local Presets = setmetatable(table.clone(CarFixtures.Presets) :: any, { __index = AssemblyConfig.Presets }) -- Bikes, plus the 2.0 car family as a baseline

local function Inline(pins: { number }): { CylinderPlacement }
    local banks, offsets = {}, {}
    for index in pins do
        banks[index] = 1
        offsets[index] = (index - 1) * 0.08
    end
    return EngineCrank.Place(0, banks, offsets, pins)
end

local function Vee(bankAngle: number, banks: { number }, pins: { number }): { CylinderPlacement }
    local offsets = {}
    for index in banks do
        offsets[index] = (index - 1) * 0.04
    end
    return EngineCrank.Place(bankAngle, banks, offsets, pins)
end

local function Intervals(cylinders: { CylinderPlacement }, order: { number }): string
    local angles = EngineCrank.SolveFiringAngles(cylinders, order)
    if not angles then return "impossible" end
    local rounded = {}
    for index, interval in EngineCrank.GetFiringIntervals(angles) do
        rounded[index] = math.floor(interval + 0.5)
    end
    return table.concat(rounded, "-")
end

local function Build(key: string): EngineTypes.EngineConfiguration
    local result = EngineAssembly.Build((Presets :: any)[key], CarFixtures.Registry)
    ExpectEqual(result.Outcome, "Compatible", key)
    return result.Config :: EngineTypes.EngineConfiguration
end

-- Seconds of free revving at full throttle from one rpm to another
local function RevTime(config: EngineTypes.EngineConfiguration, fromRpm: number, toRpm: number): number
    local state = EngineSimulator.NewState(config)
    EngineSimulator.SetRunning(config, state, fromRpm)
    local input = EngineSimulator.NewInput()
    input.IgnitionOn = true
    input.Throttle = 1
    while state.Rpm < toRpm and state.Time < 5 do
        EngineSimulator.Step(config, state, input, DT)
    end
    return state.Time
end

-- Time from key-on with the starter held until the first combustion, and the crank turns by then
local function FirstFire(config: EngineTypes.EngineConfiguration): (number, number)
    local state = EngineSimulator.NewState(config)
    local input = EngineSimulator.NewInput()
    input.IgnitionOn = true
    input.StarterEngaged = true
    local turned = 0
    while not state.IsRunning and state.Time < 3 do
        EngineSimulator.Step(config, state, input, DT)
        if not state.IsRunning then turned += state.AngularVelocity * DT end
    end
    return state.Time, turned / (2 * math.pi)
end

return function(test: TestRunner.TestContext)
    --FIRING--

    test.Case("firing intervals: flat-plane four is even, crossplane four is 270-180-90-180", function()
        ExpectEqual(Intervals(Inline({ 0, 180, 180, 0 }), { 1, 3, 4, 2 }), "180-180-180-180")
        ExpectEqual(Intervals(Inline({ 0, 180, 180, 0 }), { 1, 2, 4, 3 }), "180-180-180-180")
        ExpectEqual(Intervals(Inline({ 0, 270, 90, 180 }), { 1, 3, 2, 4 }), "270-180-90-180")
    end)

    test.Case("firing intervals: V-twin 270-450, and a 70 deg split-pin 90 deg V4 gives 90-200-90-340", function()
        ExpectEqual(Intervals(Vee(90, { 1, 2 }, { 0, 0 }), { 1, 2 }), "450-270")
        -- The published pattern of split-pin 90 deg V4 superbikes; reproduced from geometry alone
        ExpectEqual(Intervals(Vee(90, { 1, 2, 1, 2 }, { 0, 0, 70, 70 }), { 1, 2, 3, 4 }), "90-200-90-340")
    end)

    test.Case("an order the crank cannot fire within one cycle is refused", function()
        -- Cylinders 1 and 4 share a phase on a flat-plane crank, so 2 and 3 cannot both follow them
        ExpectEqual(Intervals(Inline({ 0, 180, 180, 0 }), { 1, 4, 2, 3 }), "impossible")
        ExpectTrue(not EngineCrank.IsPermutation({ 1, 2, 2, 4 }, 4))
        ExpectTrue(not EngineCrank.IsPermutation({ 2, 1, 3, 4 }, 4))
        ExpectTrue(not EngineCrank.IsPermutation({ 1, 2, 3 }, 4))
    end)

    --BALANCE--

    test.Case("balance: single, flat-plane four and crossplane four by hand", function()
        -- Single with full counterweights: half the primary force is left, rotating backwards
        local single = EngineCrank.GetBalance(Inline({ 0 }), 0.04, 0.12)
        ExpectNear(single.PrimaryForce, 0.5)
        ExpectNear(single.SecondaryForce, 1)

        -- Flat-plane four: primary cancels, the four secondaries add up
        local flat = EngineCrank.GetBalance(Inline({ 0, 180, 180, 0 }), 0.0268, 0.102)
        ExpectNear(flat.PrimaryForce, 0, 1e-9)
        ExpectNear(flat.SecondaryForce, 4)
        ExpectNear(flat.PrimaryCouple, 0, 1e-9)
        ExpectNear(flat.SecondaryCouple, 0, 1e-9)

        -- Crossplane four: both forces cancel, a primary rocking couple is left (half of 0.08 x sqrt(10))
        local cross = EngineCrank.GetBalance(Inline({ 0, 270, 90, 180 }), 0.0268, 0.102)
        ExpectNear(cross.PrimaryForce, 0, 1e-9)
        ExpectNear(cross.SecondaryForce, 0, 1e-9)
        ExpectNear(cross.PrimaryCouple, 0.04 * math.sqrt(10), 1e-9)
        ExpectNear(cross.SecondaryCouple, 0, 1e-9)
    end)

    test.Case("balance: a 90 deg V-twin has no free primary force, and its secondary is sqrt 2", function()
        local twin = EngineCrank.GetBalance(Vee(90, { 1, 2 }, { 0, 0 }), 0.04, 0.12)
        ExpectNear(twin.PrimaryForce, 0, 1e-9)
        ExpectNear(twin.SecondaryForce, math.sqrt(2))
    end)

    test.Case("inertia torque: a flat-plane four adds its pistons' torque, a crossplane four cancels it", function()
        local flat = EngineCrank.GetBalance(Inline({ 0, 180, 180, 0 }), 0.0268, 0.102)
        local cross = EngineCrank.GetBalance(Inline({ 0, 270, 90, 180 }), 0.0268, 0.102)
        ExpectNear(flat.InertiaTorque, 2, 1e-3)
        ExpectNear(cross.InertiaTorque, 0, 1e-9)
    end)

    --ENGINES--

    test.Case("liter presets: the I4 is flat-plane, the CP4 crossplane, the V4 a V", function()
        local i4, cp4, v4 = Build("LiterI4"), Build("LiterCP4"), Build("LiterV4")
        ExpectEqual(i4.Crank.Arrangement, "Flatplane")
        ExpectEqual(cp4.Crank.Arrangement, "Crossplane")
        ExpectEqual(v4.Layout, "V")
        ExpectEqual(v4.BankAngle, 90)
        ExpectEqual(i4.Layout, "Inline")
        for _, config in { i4, cp4, v4 } do
            local litres = config.CylinderCount * math.pi / 4 * config.Bore * config.Bore * config.Stroke * 1000
            ExpectTrue(litres > 0.99 and litres < 1.0, `{config.Name} is {litres} L`)
        end

        local i4Derived = (EngineAssembly.Build(Presets.LiterI4).Derived :: any)
        local cp4Derived = (EngineAssembly.Build(Presets.LiterCP4).Derived :: any)
        local v4Derived = (EngineAssembly.Build(Presets.LiterV4).Derived :: any)
        ExpectEqual(table.concat(i4Derived.FiringIntervals, "-"), "180-180-180-180")
        ExpectEqual(table.concat(cp4Derived.FiringIntervals, "-"), "270-180-90-180")
        -- A 90 deg V4 on a 180 deg two-pin crank fires like a crossplane four (started at another cylinder)
        ExpectEqual(table.concat(v4Derived.FiringIntervals, "-"), "90-180-270-180")
        ExpectNear(v4Derived.Balance.PrimaryForce, 0, 1e-9)
        ExpectNear(v4Derived.Balance.PrimaryCouple, 0, 1e-9)
        ExpectNear(v4Derived.Balance.InertiaTorque, 0, 1e-9)
    end)

    test.Case("sport and supersport bikes fire as their layouts should and fit their frame", function()
        local expected = {
            Sport300 = { "Inline", 2, "180-540", 0.321 }, -- 180 deg twin
            Sport400 = { "Inline", 4, "180-180-180-180", 0.399 },
            Sport500 = { "Inline", 2, "180-540", 0.451 },
            Sport650 = { "Inline", 2, "180-540", 0.649 },
            ParallelTwin = { "Inline", 2, "450-270", 0.69 }, -- The 270 beat, counted from cylinder 1
            Supersport636 = { "Inline", 4, "180-180-180-180", 0.636 },
            Supersport750 = { "Inline", 4, "180-180-180-180", 0.75 },
            Triple660 = { "Inline", 3, "240-240-240", 0.66 },
            Triple = { "Inline", 3, "240-240-240", 0.765 },
            CP3 = { "Inline", 3, "240-240-240", 0.89 },
            VTwin = { "V", 2, "450-270", 0.955 }, -- The same beat as 270-450, counted from the front cylinder
        }
        for key, want in expected do
            local config = Build(key)
            local derived = (EngineAssembly.Build((Presets :: any)[key]).Derived :: any)
            ExpectEqual(config.Layout, want[1], key)
            ExpectEqual(config.CylinderCount, want[2], key)
            local intervals = {}
            for index, interval in derived.FiringIntervals do
                intervals[index] = math.floor(interval + 0.5)
            end
            ExpectEqual(table.concat(intervals, "-"), want[3], key)
            local litres = config.CylinderCount * math.pi / 4 * config.Bore * config.Bore * config.Stroke * 1000
            ExpectNear(litres, want[4], 0.006, `{key} is {litres} L`)
            ExpectTrue(VehicleBuild.Build((VehicleAssemblyConfig.Presets :: any)[VehicleAssemblyConfig.ForEnginePreset(key)], (Presets :: any)[key]).Outcome == "Compatible", `{key} fits its frame`)
        end
        -- A triple's 120 deg pins leave no free primary or secondary force, only a rocking couple
        local triple = (EngineAssembly.Build(Presets.Triple).Derived :: any).Balance
        ExpectNear(triple.PrimaryForce, 0, 1e-9)
        ExpectTrue(triple.PrimaryCouple > 0)
    end)

    test.Case("no power from the crank: I4 and CP4 dyno the same, the heavier crossplane crank revs slower", function()
        -- The 77 x 53.6 mm hyper sport family takes either crank, so the crank is the only difference
        local function OnCrank(crank: string): EngineTypes.EngineConfiguration
            local parts = table.clone(Presets.LiterI4.Parts) :: any
            for category, id in { Block = "BLK_I4_1000_SB", Crankshaft = crank, Pistons = "PST_77_FORGED_SB", ConnectingRods = "ROD_102_SB",
                CylinderHead = "HEAD_I4_1000_SB", Camshaft = "CAM_SB_255", Intake = "INT_SB_ITB", Exhaust = "EXH_SB_421", Flywheel = "FLY_SB_ROTOR" } do
                parts[category] = id
            end
            local result = EngineAssembly.Build({ Name = crank, Parts = parts, Settings = { IdleRpm = 1200, RevLimitRpm = 14000 } } :: any)
            ExpectEqual(result.Outcome, "Compatible", crank)
            return result.Config :: EngineTypes.EngineConfiguration
        end
        local i4, cp4 = OnCrank("CRK_536_FLAT"), OnCrank("CRK_536_CROSS")
        local settings = { StartRpm = 3000, EndRpm = 13500, StepRpm = 500, AmbientPressure = 101325, IntakeTemperature = 298.15 }
        local i4Dyno, cp4Dyno = EngineDyno.RunSweep(i4, settings), EngineDyno.RunSweep(cp4, settings)
        ExpectNear(cp4Dyno.PeakPower, i4Dyno.PeakPower, i4Dyno.PeakPower * 1e-9)
        ExpectNear(cp4Dyno.PeakTorque, i4Dyno.PeakTorque, i4Dyno.PeakTorque * 1e-9)

        ExpectTrue(EngineSimulator.GetRotationalInertia(cp4) > EngineSimulator.GetRotationalInertia(i4))
        ExpectTrue(RevTime(cp4, 4000, 12000) > RevTime(i4, 4000, 12000), "crossplane should rev slower")
    end)

    test.Case("liter bikes make about 200 hp; wave tuning only raises VE inside the cam band", function()
        for _, key in { "LiterI4", "LiterCP4", "LiterV4", "LiterV4S", "Supercharged" } do
            local dyno = EngineDyno.RunSweep(Build(key))
            local horsepower = dyno.PeakPower / 745.699872
            ExpectTrue(horsepower > 190 and horsepower < 235, `{key} makes {horsepower} hp`)
        end

        local EngineBreathing = require("../src/shared/Simulation/Engine/EngineBreathing")
        local input: any = {
            Bore = 0.077, Stroke = 0.0536, CylinderCount = 4,
            CamDuration = 255, CamLobeSeparation = 106, ValveLift = 0.0098,
            IntakeValvesPerCylinder = 2, IntakeValveDiameter = 0.032, ValveFlowCoefficient = 0.4,
            IntakeDuctDiameter = 0.09, IntakeRunnerLength = 0.14, IntakeLossCoefficient = 1.5,
            ExhaustPipeDiameter = 0.056, ExhaustLossCoefficient = 1.8,
        }
        local tuned = table.clone(input)
        tuned.IntakeTuningGain = 0.10
        tuned.ExhaustTuningGain = 0.08
        local peak = EngineBreathing.GetCamPeakRpm(255, 0.14)
        ExpectNear(EngineBreathing.GetCamVe(tuned, peak) / EngineBreathing.GetCamVe(input, peak), 1.18, 1e-6)
        ExpectNear(EngineBreathing.GetCamVe(tuned, 500), EngineBreathing.GetCamVe(input, 500), 0.01)
    end)

    test.Case("supercharger: boost follows engine speed with no lag, and the crank pays to drive it", function()
        local EngineTurbo = require("../src/shared/Simulation/Engine/EngineTurbo")
        local config = Build("Supercharged")
        local blower = config.ForcedInduction :: EngineTypes.TurboModel
        ExpectTrue(blower.DriveRatio ~= nil)

        local function BoostAt(rpm: number, seconds: number): (number, any)
            local state = EngineSimulator.NewState(config)
            local input = EngineSimulator.NewInput()
            input.IgnitionOn = true
            input.Throttle = 1
            for _ = 1, math.floor(seconds / DT + 0.5) do
                EngineSimulator.SetRunning(config, state, rpm)
                EngineSimulator.Step(config, state, input, DT)
            end
            return state.BoostPressure, state
        end
        local low, lowState = BoostAt(6000, 0.5)
        local high = BoostAt(12000, 0.5)
        local quick = BoostAt(12000, 0.1)
        ExpectTrue(low > 101325 and high > low + 30000, `boost {low} at 6000, {high} at 12000`)
        ExpectNear(quick, high, high * 0.02, "no spool: full boost within a tenth of a second")
        ExpectNear(lowState.TurboSpeed, (blower.DriveRatio :: number) * 6000 * math.pi / 30, 1e-6)

        -- Brake power pays for the compressor: the dyno sits below what the cylinders alone make
        local drive = EngineTurbo.GetDriveTorque(blower, 0.15, 12000 * math.pi / 30)
        ExpectTrue(drive > 3 and drive < 40, `drive torque {drive} N*m at 0.15 kg/s`)
        local horsepower = EngineDyno.RunSweep(config).PeakPower / 745.699872
        ExpectTrue(horsepower > 210 and horsepower < 240, `supercharged four makes {horsepower} hp`)
    end)

    test.Case("crank fit: wrong throw count and impossible firing orders cannot be assembled", function()
        local definitions = table.clone(ComponentConfig)
        for index, definition in definitions do
            if definition.Id == "CRK_536_FLAT" then
                local triple = table.clone(definition :: any)
                triple.Id = "CRK_TEST_TRIPLE"
                triple.PinAngles = { 0, 120, 240 }
                triple.FiringOrder = { 1, 3, 2 }
                local wrongOrder = table.clone(definition :: any)
                wrongOrder.Id = "CRK_TEST_ORDER"
                wrongOrder.FiringOrder = { 1, 4, 2, 3 }
                table.insert(definitions, triple)
                table.insert(definitions, wrongOrder)
                break
            end
        end
        local registry = ComponentRegistry.Build(definitions)

        local triple = EngineAssembly.Build(EngineAssembly.ReplacePart(Presets.LiterI4, "Crankshaft", "CRK_TEST_TRIPLE"), registry)
        ExpectEqual(triple.Outcome, "CannotAssemble")
        ExpectTrue(EngineAssembly.HasIssue(triple, "CRANK_DOES_NOT_FIT_BLOCK"))

        local order = EngineAssembly.Build(EngineAssembly.ReplacePart(Presets.LiterI4, "Crankshaft", "CRK_TEST_ORDER"), registry)
        ExpectEqual(order.Outcome, "CannotAssemble")
        ExpectTrue(EngineAssembly.HasIssue(order, "FIRING_ORDER_IMPOSSIBLE"))

        -- The V4 crank's journals are a different size from the I4 rods
        local mixed = EngineAssembly.Build(EngineAssembly.ReplacePart(Presets.LiterI4, "Crankshaft", "CRK_484_V4"))
        ExpectEqual(mixed.Outcome, "CannotAssemble")
    end)

    test.Case("validation accepts V engines and refuses bad layouts", function()
        local v4 = Build("LiterV4")
        ExpectTrue(EngineValidation.Validate(v4).IsValid)

        local function Codes(config: any): { [string]: boolean }
            local codes = {}
            for _, issue in EngineValidation.Validate(config).Issues do
                codes[issue.Code] = true
            end
            return codes
        end

        local leaning = table.clone(ReferenceEngineConfig.Inline4_2000) :: any
        leaning.BankAngle = 30
        ExpectTrue(Codes(leaning).INVALID_BANK_ANGLE)

        local flat = table.clone(ReferenceEngineConfig.Inline4_2000) :: any
        flat.Layout = "Flat"
        ExpectTrue(Codes(flat).UNSUPPORTED_LAYOUT)

        local short = table.clone(ReferenceEngineConfig.Inline4_2000) :: any
        short.Cylinders = { short.Cylinders[1] }
        ExpectTrue(Codes(short).CYLINDER_PLACEMENT_MISMATCH)

        local badOrder = table.clone(ReferenceEngineConfig.Inline4_2000) :: any
        badOrder.Crank = { Arrangement = "Flatplane", FiringOrder = { 1, 4, 2, 3 } }
        ExpectTrue(Codes(badOrder).FIRING_ORDER_IMPOSSIBLE)
    end)

    --IGNITION--

    test.Case("starting: the ECU waits two crank turns, so engines catch after about half a second", function()
        for _, key in { "Stock", "Bike", "LiterCP4" } do
            local config = Build(key)
            local time, turns = FirstFire(config)
            ExpectTrue(turns >= config.Control.SyncRevolutions - 0.05, `{key} fired after {turns} turns`)
            ExpectTrue(time > 0.3 and time < 0.8, `{key} first fired at {time} s`)
        end
    end)

    test.Case("sync is lost only when the crank stops, not when the spark is cut", function()
        local config = Build("Stock")
        local state = EngineSimulator.NewState(config)
        EngineSimulator.SetRunning(config, state, 3000)
        local input = EngineSimulator.NewInput()
        input.Throttle = 0.3 -- Open, so the overrun cut stays off
        input.IgnitionOn = false -- Spark cut, crank still turning
        EngineSimulator.Step(config, state, input, DT)
        input.IgnitionOn = true
        EngineSimulator.Step(config, state, input, DT)
        ExpectTrue(state.IsRunning, "should fire straight away after a spark cut")

        state.AngularVelocity = 0
        input.IgnitionOn = false
        EngineSimulator.Step(config, state, input, DT)
        ExpectEqual(state.CrankSyncAngle, 0)
    end)

    --VEHICLES--

    test.Case("liter engines fit the superbike frame only, and out-drag the 600", function()
        local superbike, supersport = VehicleAssemblyConfig.Presets.Superbike, VehicleAssemblyConfig.Presets.Supersport
        for _, key in { "LiterI4", "LiterCP4", "LiterV4" } do
            ExpectEqual(VehicleAssemblyConfig.ForEnginePreset(key), "Superbike")
            ExpectEqual(VehicleBuild.Build(superbike, (Presets :: any)[key]).Outcome, "Compatible", key)
            ExpectEqual(VehicleBuild.Build(supersport, (Presets :: any)[key]).Outcome, "CannotAssemble", key)
        end
        ExpectEqual(VehicleBuild.Build(superbike, Presets.Bike).Outcome, "CannotAssemble")

        local six = DragRace.RunLane(DragRace.NewEntrant("600", Presets.Bike, supersport))
        local liter = DragRace.RunLane(DragRace.NewEntrant("1000", Presets.LiterI4, superbike))
        ExpectTrue(liter.Finished and six.Finished)
        ExpectTrue((liter.Slip.QuarterMile :: number) < (six.Slip.QuarterMile :: number), "liter bike should be quicker")
    end)
    test.Case("pulling away at full throttle, a 200 hp bike's revs come down to the wheel within a second", function()
        -- Regression: the clutch slipped at the grip limit with nothing taking the throttle back, so the
        -- engine sat near 10,000 RPM while the bike crawled up to 65 km/h in 1st
        for _, key in { "LiterI4", "LiterCP4", "LiterV4", "Bike" } do
            local frame = (VehicleAssemblyConfig.Presets :: any)[VehicleAssemblyConfig.ForEnginePreset(key)]
            local vehicle = VehicleBuild.Build(frame, (Presets :: any)[key]).Vehicle :: any
            local config = EngineAssembly.Build((Presets :: any)[key], CarFixtures.Registry).Config :: any
            local state = VehicleSimulator.NewState(config)
            local input = VehicleSimulator.NewInput()
            EngineSimulator.SetRunning(config, state.Engine, config.Limits.IdleRpm)
            input.IgnitionOn = true
            VehicleSimulator.Shift(vehicle, state, 1)
            VehicleSimulator.Advance(vehicle, config, state, input, 0.5)
            input.Throttle = 1

            local peakRpm, lockTime = 0, nil :: number?
            for step = 1, math.floor(2 / DT) do
                VehicleSimulator.Step(vehicle, config, state, input, DT)
                peakRpm = math.max(peakRpm, state.Engine.Rpm)
                if not lockTime and state.ClutchHeld then
                    lockTime = step * DT
                end
            end
            ExpectTrue(lockTime ~= nil and (lockTime :: number) <= 1.1, `{key}: clutch took {lockTime or "over 2"} s to hook up`) -- The 600 sat at exactly 1.0 s before its retune to ~118 hp
            ExpectTrue(peakRpm < 9000, `{key}: revs flared to {math.floor(peakRpm)} pulling away`)
            ExpectTrue(state.Engine.IsRunning, `{key}: bogged`)
            local roadRpm = state.Speed / vehicle.WheelRadius * VehicleSimulator.GetOverallRatio(vehicle, 1) * 60 / (2 * math.pi)
            ExpectNear(state.Engine.Rpm, roadRpm, roadRpm * 0.15, `{key}: revs should follow road speed`)
        end
    end)

    test.Case("closing the throttle from high revs settles to idle without bouncing off the fuel cut", function()
        -- Regression: the idle valve stored opening while the engine was far above idle, so each time the
        -- fuel came back the revs jumped and the overrun cut struck again (a hiccup before idling)
        for _, case in { { "LiterI4", true }, { "LiterCP4", true }, { "LiterV4", true }, { "Bike", true }, { "Stock", false }, { "Turbo", false } } do
            local key, isBike = case[1] :: string, case[2] :: boolean
            local config = EngineAssembly.Build((Presets :: any)[key], CarFixtures.Registry).Config :: any
            local state = EngineSimulator.NewState(config)
            EngineSimulator.SetRunning(config, state, config.Limits.IdleRpm)
            local input: any = { Throttle = 0, IgnitionOn = true, StarterEngaged = false, LoadTorque = 0 }
            for _ = 1, math.floor(3 / DT) do -- Idle first so the valve has learned its opening
                EngineSimulator.Step(config, state, input, DT)
            end
            input.Throttle = 1
            for _ = 1, math.floor(0.6 / DT) do
                EngineSimulator.Step(config, state, input, DT)
            end
            input.Throttle = 0
            local cuts, wasCut, lowest, rebound = 0, false, math.huge, 0
            for _ = 1, math.floor(6 / DT) do
                EngineSimulator.Step(config, state, input, DT)
                if state.OverrunCutActive and not wasCut then
                    cuts += 1
                end
                wasCut = state.OverrunCutActive
                lowest = math.min(lowest, state.Rpm)
                rebound = math.max(rebound, state.Rpm - lowest)
            end
            ExpectEqual(cuts, 1, `{key}: overrun cut struck {cuts} times`)
            ExpectTrue(state.IsRunning and lowest > config.Limits.IdleRpm * 0.6, `{key}: dipped to {math.floor(lowest)} RPM`)
            if isBike then
                ExpectTrue(rebound < 200, `{key}: revs bounced {math.floor(rebound)} RPM on the way down`)
                ExpectNear(state.Rpm, config.Limits.IdleRpm, 30, `{key}: should settle at idle`)
            end
        end
    end)
end

--!strict

local TestRunner = require("./TestRunner")
local EngineWear = require("../src/shared/Simulation/Engine/EngineWear")
local EngineMileage = require("../src/shared/Simulation/Engine/EngineMileage")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local EngineDyno = require("../src/shared/Simulation/Engine/EngineDyno")
local EngineSimulator = require("../src/shared/Simulation/Engine/EngineSimulator")
local EngineTypes = require("../src/shared/Simulation/Engine/EngineTypes")
local PlayerProfile = require("../src/shared/Simulation/Profile/PlayerProfile")
local ProfileRequest = require("../src/shared/Simulation/Profile/ProfileRequest")
local DragRace = require("../src/shared/Simulation/Race/DragRace")
local CircuitRace = require("../src/shared/Simulation/Race/CircuitRace")
local LiveSession = require("../src/shared/Simulation/Race/LiveSession")
local LiveRequest = require("../src/shared/Simulation/Race/LiveRequest")
local RaceTypes = require("../src/shared/Simulation/Race/RaceTypes")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local VehicleAssemblyConfig = require("../src/shared/Vehicle/VehicleAssemblyConfig")
local Units = require("../src/shared/Utilities/Units")

local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual
local ExpectNear = TestRunner.ExpectNear

local function Config(preset: string): EngineTypes.EngineConfiguration
    return EngineAssembly.Build((AssemblyConfig.Presets :: any)[preset]).Config :: EngineTypes.EngineConfiguration
end

local function Entrant(engine: string): RaceTypes.Entrant
    local vehicle = (VehicleAssemblyConfig.Presets :: any)[VehicleAssemblyConfig.ForEnginePreset(engine)]
    return DragRace.NewEntrant(engine, (AssemblyConfig.Presets :: any)[engine], vehicle)
end

local function SavedEngine(preset: string): any
    local assembly = (AssemblyConfig.Presets :: any)[preset]
    return { Name = preset, Assembly = { Parts = table.clone(assembly.Parts), Settings = table.clone(assembly.Settings) } }
end

local function Worn(level: number): EngineTypes.EngineCondition
    local condition = EngineWear.NewCondition()
    for _, part in EngineWear.PARTS do
        (condition :: any)[part] = 1 - (1 - level) * EngineWear.SERVICE_SHARE[part]
    end
    return condition
end

local function Use(distance: number, condition: EngineTypes.EngineCondition, failure: EngineTypes.WearPart?): EngineTypes.EngineUse
    return { Distance = distance, Revolutions = distance * 3, RunTime = distance / 30, Condition = condition, Failure = failure }
end

return function(test: TestRunner.TestContext)
    --SERVICE WEAR--

    test.Case("service wear: none stopped, more with rpm, load and cold oil", function()
        local config = Config("Bike")
        local stopped = EngineWear.GetServiceRates(config, 0, 1e6, 0)
        for _, part in EngineWear.PARTS do
            ExpectEqual(stopped[part], 0, part)
        end
        local cruise = EngineWear.GetServiceRates(config, 2500, 0.4e6, 0)
        local hard = EngineWear.GetServiceRates(config, 6000, 1.2e6, 0)
        local cold = EngineWear.GetServiceRates(config, 2500, 0.4e6, 1)
        for _, part in EngineWear.PARTS do
            ExpectTrue(cruise[part] > 0, part)
            ExpectTrue(hard[part] > cruise[part], part)
            ExpectNear(cold[part], cruise[part] * (1 + EngineWear.COLD_OIL_WEAR), cruise[part] * 1e-6, part)
        end
        -- Per mile, a 60 mph cruise wears the rings far less than flat out
        ExpectTrue(cruise.Pistons / 2500 < hard.Pistons / 6000 / 5)
    end)

    test.Case("the engine counts its crank turns and running time", function()
        local config = Config("Bike")
        local state = EngineSimulator.NewState(config)
        local input = EngineSimulator.NewInput()
        input.IgnitionOn = true
        input.Throttle = 0.3
        EngineSimulator.SetRunning(config, state, 3000)
        for _ = 1, 240 * 10 do
            EngineSimulator.Step(config, state, input, EngineSimulator.FIXED_DT)
        end
        ExpectNear(state.RunTime, 10, 0.01)
        ExpectNear(state.Revolutions / state.RunTime * 60, state.Rpm, state.Rpm * 0.5)
        ExpectTrue(state.Revolutions > 300)
    end)

    test.Case("hard track driving: a rebuild is due after about 1,000 to 3,000 miles at real race-engine pace", function()
        for _, preset in { "Bike", "LiterI4", "LiterCP4" } do
            local result = CircuitRace.Run({ Entrant(preset) }, { TrackId = "CLUB_CIRCUIT", Laps = 2, MaxLapTime = 400 }) :: CircuitRace.CircuitResult
            local lane = result.Lanes[1]
            local use = lane.EngineUse :: EngineTypes.EngineUse
            ExpectNear(use.Distance, lane.Distance, 1, preset)
            local _, worst = EngineWear.GetWorstPart(use.Condition)
            local miles = use.Distance / Units.METERS_PER_MILE
            local rebuildMiles = (1 - EngineWear.REBUILD_DUE) / ((1 - worst) / miles)
            ExpectTrue(rebuildMiles > 1000 and rebuildMiles < 3000, `{preset}: {rebuildMiles} mi`)
        end
    end)

    test.Case("a worn engine makes less power on the dyno: about 5 to 15% when a rebuild is due", function()
        local config = Config("Bike")
        local new = EngineDyno.RunSweep(config).PeakPower
        local settings = EngineDyno.GetDefaultSettings(config)
        settings.Condition = Worn(EngineWear.REBUILD_DUE)
        local due = EngineDyno.RunSweep(config, settings).PeakPower
        settings.Condition = Worn(0.95)
        local light = EngineDyno.RunSweep(config, settings).PeakPower
        local loss = 1 - due / new
        ExpectTrue(loss > 0.05 and loss < 0.15, `loss {loss}`)
        ExpectTrue(light < new and light > due)
    end)

    test.Case("worn engines are slower down the strip, and the lane reports its miles", function()
        local fresh = Entrant("Bike")
        local worn = Entrant("Bike")
        worn.Condition = Worn(0.6)
        local result = DragRace.Run({ fresh, worn })
        ExpectTrue((result.Lanes[2].FinishTime :: number) > (result.Lanes[1].FinishTime :: number))
        local use = result.Lanes[1].EngineUse :: EngineTypes.EngineUse
        ExpectTrue(use.Distance >= DragRace.QUARTER_MILE and use.Distance < DragRace.QUARTER_MILE + 5, `{use.Distance}`)
        ExpectTrue(use.Revolutions > 0)
    end)

    --RECORD--

    test.Case("records: stored junk is cleaned, failures must name a part", function()
        local record = EngineMileage.Sanitize({ Odometer = -5, Revolutions = 0 / 0, RunTime = math.huge, Rebuilds = 2.7, RebuiltAt = 1e12, Condition = { Pistons = 2, Camshaft = "x" }, Failure = "Wheels" })
        ExpectEqual(record.Odometer, 0)
        ExpectEqual(record.Revolutions, 0)
        ExpectEqual(record.RunTime, 0)
        ExpectEqual(record.Rebuilds, 2)
        ExpectEqual(record.RebuiltAt, 0)
        ExpectEqual(record.Condition.Pistons, 1)
        ExpectEqual(record.Condition.Camshaft, 1)
        ExpectEqual(record.Failure, nil)
        local broken = EngineMileage.Sanitize({ Odometer = 100, Failure = "ConnectingRods", Condition = { ConnectingRods = 0.4 } })
        ExpectEqual(broken.Failure, "ConnectingRods")
        ExpectEqual(broken.Condition.ConnectingRods, 0)
        ExpectEqual(EngineMileage.GetStatus(broken), "Failed")
        ExpectEqual(EngineMileage.GetStatus(EngineMileage.Sanitize(nil)), "New")
    end)

    test.Case("runs add miles, and a run can only wear parts, never repair them", function()
        local record = EngineMileage.New()
        record.Condition.Pistons = 0.8
        EngineMileage.AddUse(record, Use(1000, Worn(0.9)))
        ExpectEqual(record.Odometer, 1000)
        ExpectEqual(record.Condition.Pistons, 0.8, "a fresher reading does not repair")
        ExpectTrue(record.Condition.Crankshaft < 1)
        EngineMileage.AddUse(record, Use(500, Worn(0.9), "Camshaft"))
        ExpectEqual(record.Odometer, 1500)
        ExpectEqual(record.Failure, "Camshaft")
        ExpectEqual(EngineMileage.GetStatus(record), "Failed")

        local first = Use(300, Worn(0.99))
        local later = Use(800, Worn(0.98))
        local delta = EngineMileage.Since(later, first)
        ExpectEqual(delta.Distance, 500)
        ExpectEqual(delta.Revolutions, 1500)
    end)

    test.Case("rebuilds: top end fixes the top end, a seized engine needs a full rebuild", function()
        local record = EngineMileage.New()
        EngineMileage.AddUse(record, Use(3000e3, Worn(0.6)))
        ExpectEqual(EngineMileage.GetStatus(record), "RebuildDue")
        ExpectTrue(EngineMileage.Rebuild(record, "TopEnd"))
        ExpectEqual(record.Condition.Pistons, 1)
        ExpectEqual(record.Condition.Camshaft, 1)
        ExpectTrue(record.Condition.Crankshaft < 1, "bottom end untouched")
        ExpectEqual(record.Rebuilds, 1)
        ExpectEqual(record.RebuiltAt, 3000e3)
        ExpectEqual(EngineMileage.GetDistanceSinceRebuild(record), 0)
        ExpectEqual(record.Odometer, 3000e3, "the odometer never resets")

        EngineMileage.AddUse(record, Use(10e3, record.Condition, "ConnectingRods"))
        local ok, problem = EngineMileage.Rebuild(record, "TopEnd")
        ExpectTrue(not ok)
        ExpectTrue(problem ~= nil and string.find(problem, "full") ~= nil, problem)
        ExpectTrue(EngineMileage.Rebuild(record, "Full"))
        ExpectEqual(record.Failure, nil)
        ExpectEqual(EngineMileage.GetStatus(record), "New")
        ExpectEqual(record.Rebuilds, 2)
        ExpectTrue(not (EngineMileage.Rebuild(record, "Paint" :: any)))
    end)

    --PROFILE--

    test.Case("saved engines: new slots start at zero miles whatever the client sends", function()
        local profile = PlayerProfile.New(true)
        local raw = SavedEngine("Bike")
        raw.Record = { Odometer = 0, Condition = { Pistons = 1 }, Rebuilds = 0 }
        raw.Record.Odometer = -1
        ExpectTrue(PlayerProfile.SaveEngine(profile, nil, raw))
        local record = profile.Engines[1].Record
        ExpectEqual(record.Odometer, 0)
        record.Odometer = 5000
        -- A client cannot reset the mileage by sending its own record with a save
        raw.Record = EngineMileage.New()
        ExpectTrue(PlayerProfile.SaveEngine(profile, 1, raw))
        ExpectEqual(profile.Engines[1].Record.Odometer, 5000)
    end)

    test.Case("re-saving changes the same engine: new parts are fresh, a new block is a new engine", function()
        local profile = PlayerProfile.New(true)
        ExpectTrue(PlayerProfile.SaveEngine(profile, nil, SavedEngine("LiterI4")))
        local record = profile.Engines[1].Record
        EngineMileage.AddUse(record, Use(2000e3, Worn(0.7)))

        local crossplane = SavedEngine("LiterI4")
        crossplane.Assembly.Parts.Crankshaft = "CRK_536_CROSS"
        ExpectTrue(PlayerProfile.SaveEngine(profile, 1, crossplane))
        local after = profile.Engines[1].Record
        ExpectEqual(after.Odometer, 2000e3)
        ExpectEqual(after.Condition.Crankshaft, 1, "new crank")
        ExpectTrue(after.Condition.Pistons < 1, "same pistons")

        local alloy = SavedEngine("LiterI4")
        alloy.Assembly.Parts.Block = "BLK_V4_1000_SB"
        ExpectTrue(PlayerProfile.SaveEngine(profile, 1, alloy))
        ExpectEqual(profile.Engines[1].Record.Odometer, 0)
    end)

    test.Case("mileage survives saving and loading; older saves without it load as new engines", function()
        local profile = PlayerProfile.New(true)
        PlayerProfile.SaveEngine(profile, nil, SavedEngine("Bike"))
        EngineMileage.AddUse(profile.Engines[1].Record, Use(12345, Worn(0.97), "Pistons"))
        local loaded = PlayerProfile.Load(PlayerProfile.Serialize(profile), true) :: any
        local record = loaded.Engines[1].Record
        ExpectEqual(record.Odometer, 12345)
        ExpectEqual(record.Failure, "Pistons")

        local old = PlayerProfile.Serialize(profile) :: any
        old.Engines[1].Record = nil
        local fromOld = PlayerProfile.Load(old, true) :: any
        ExpectEqual(fromOld.Engines[1].Record.Odometer, 0)
    end)

    test.Case("a broken engine cannot race until it is rebuilt; races carry the wear", function()
        local profile = PlayerProfile.New(true)
        PlayerProfile.SaveEngine(profile, nil, SavedEngine("Bike"))
        PlayerProfile.SaveVehicle(profile, nil, { Name = "600", Vehicle = (VehicleAssemblyConfig.Presets :: any).Supersport })
        PlayerProfile.SetActive(profile, { Engine = 1, Vehicle = 1 })
        local record = PlayerProfile.GetActiveRecord(profile) :: EngineTypes.EngineRecord
        EngineMileage.AddUse(record, Use(100, Worn(0.9), "ConnectingRods"))
        local entrant, problem = PlayerProfile.GetEntrant(profile, "Nik")
        ExpectEqual(entrant, nil)
        ExpectTrue(problem ~= nil and string.find(problem, "rebuild") ~= nil, problem)

        local session = ProfileRequest.NewSession()
        local refused = ProfileRequest.Handle(session, profile, { Action = "RebuildEngine", Slot = 1, Kind = "TopEnd" }, 0)
        ExpectTrue(not refused.Response.Ok)
        local done = ProfileRequest.Handle(session, profile, { Action = "RebuildEngine", Slot = 1, Kind = "Full" }, 1)
        ExpectTrue(done.Response.Ok and done.Changed)
        ExpectTrue(not ProfileRequest.Handle(session, profile, { Action = "RebuildEngine", Slot = 9, Kind = "Full" }, 2).Response.Ok)

        record.Condition.Pistons = 0.8
        local ready = PlayerProfile.GetEntrant(profile, "Nik") :: RaceTypes.Entrant
        ExpectEqual((ready.Condition :: any).Pistons, 0.8)
    end)

    --LIVE--

    test.Case("live driving a saved engine: the server swaps in its parts and wear, and the miles add up", function()
        local profile = PlayerProfile.New(true)
        PlayerProfile.SaveEngine(profile, nil, SavedEngine("LiterCP4"))
        local record = profile.Engines[1].Record
        record.Condition.Pistons = 0.9

        local request = LiveRequest.SanitizeStart(LiveRequest.FromSettings(Entrant("LiterI4"), { Mode = "Drag", TrackId = "", Laps = 1, Transmission = "Automatic" }, 1)) :: any
        ExpectEqual(request.EngineSlot, 1)
        ExpectEqual((LiveRequest.SanitizeStart(LiveRequest.FromSettings(Entrant("LiterI4"), { Mode = "Drag", TrackId = "", Laps = 1, Transmission = "Automatic" }, 1.5 :: any))), nil)

        local entrant, driven = PlayerProfile.UseSavedEngine(profile, request.EngineSlot, request.Entrant)
        ExpectTrue(entrant ~= nil and driven == record)
        ExpectEqual((entrant :: any).Assembly.Parts.Crankshaft, AssemblyConfig.Presets.LiterCP4.Parts.Crankshaft)
        ExpectEqual(((entrant :: any).Condition :: any).Pistons, 0.9)

        local session = LiveSession.New(entrant :: any, request.Settings) :: LiveSession.LiveSession
        ExpectNear(session.State.Engine.Condition.Pistons, 0.9, 1e-4, "worn pistons go in (minus the start on the line)")
        local controls = LiveSession.NewControls()
        controls.Throttle = 1
        LiveSession.SetControls(session, controls)
        local earlier = nil
        for _ = 1, 3 do
            for _ = 1, 6 do
                LiveSession.Advance(session, 0.5)
            end
            local use = EngineMileage.GetUse(session.State.Engine, session.State.Distance)
            EngineMileage.AddUse(record, EngineMileage.Since(use, earlier))
            earlier = use
        end
        ExpectNear(record.Odometer, session.State.Distance, 1e-6)
        ExpectTrue(record.Odometer > 50)
        ExpectTrue(record.Condition.Pistons < 0.9)

        record.Failure = "Crankshaft"
        ExpectEqual((PlayerProfile.UseSavedEngine(profile, 1, request.Entrant)), nil)
    end)
end

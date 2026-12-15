--!strict

local TestRunner = require("./TestRunner")
local Inventory = require("../src/shared/Simulation/Profile/Inventory")
local PlayerProfile = require("../src/shared/Simulation/Profile/PlayerProfile")
local ProfileRequest = require("../src/shared/Simulation/Profile/ProfileRequest")
local RaceLobby = require("../src/shared/Simulation/Race/RaceLobby")
local RaceTypes = require("../src/shared/Simulation/Race/RaceTypes")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local VehicleAssemblyConfig = require("../src/shared/Vehicle/VehicleAssemblyConfig")
local ComponentConfig = require("../src/shared/Components/ComponentConfig")
local VehiclePartConfig = require("../src/shared/Vehicle/VehiclePartConfig")

local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local function SavedEngine(preset: string): any
    local assembly = (AssemblyConfig.Presets :: any)[preset]
    return { Name = preset, Assembly = { Parts = table.clone(assembly.Parts), Settings = table.clone(assembly.Settings) } }
end

local function SavedVehicle(preset: string): any
    local vehicle = (VehicleAssemblyConfig.Presets :: any)[preset]
    return { Name = preset, Vehicle = { Parts = table.clone(vehicle.Parts), GearsetId = vehicle.GearsetId, FinalDriveId = vehicle.FinalDriveId } }
end

-- Round trip through a plain table, as DataStore would
local function Stored(profile: any): any
    return PlayerProfile.Serialize(profile)
end

local function FakeResult(winner: number?): RaceTypes.RaceResult
    local function Lane(name: string, et: number): any
        return { Name = name, VehicleName = "V", VehicleKind = "Car", Outcome = "Compatible", Finished = true, Slip = { QuarterMile = et }, PeakSpeed = 40, WheelspinTime = 0, ClutchTemperature = 300, Shifts = 3, Telemetry = {} }
    end
    return { Distance = 402.336, Lanes = { Lane("A", 15), Lane("B", 16) }, Winner = winner, Margin = 1 }
end

return function(test: TestRunner.TestContext)
    test.Case("sandbox starts with every part; otherwise only the starter presets' parts", function()
        local full = Inventory.Starter(true)
        for _, definition in ComponentConfig do
            ExpectTrue(Inventory.Owns(full, definition.Id), definition.Id)
        end
        for _, definition in VehiclePartConfig do
            ExpectTrue(Inventory.Owns(full, definition.Id), definition.Id)
        end

        local starter = Inventory.Starter(false)
        ExpectEqual(#Inventory.Missing(starter, AssemblyConfig.Presets.Stock, VehicleAssemblyConfig.Presets.Hatchback), 0)
        ExpectEqual(#Inventory.Missing(starter, AssemblyConfig.Presets.Bike, VehicleAssemblyConfig.Presets.Supersport), 0)
        ExpectTrue(#Inventory.Missing(starter, AssemblyConfig.Presets.Turbo, nil) > 0, "turbo kit is not a starter part")
        ExpectTrue(#Inventory.Missing(starter, nil, VehicleAssemblyConfig.Presets.Coupe) > 0, "coupe is not a starter part")
        ExpectTrue(not Inventory.Grant(starter, "NOT_A_PART"))
        ExpectTrue(Inventory.Grant(starter, "TURBO_SMALL"))
    end)

    test.Case("a new player gets an empty, valid profile", function()
        local profile, problems = PlayerProfile.Load(nil, true)
        ExpectTrue(profile ~= nil)
        ExpectEqual(#problems, 0)
        ExpectEqual(#(profile :: any).Engines, 0)
        ExpectEqual((profile :: any).Version, PlayerProfile.VERSION)
    end)

    test.Case("saved builds survive a storage round trip", function()
        local profile = PlayerProfile.New(true)
        ExpectTrue((PlayerProfile.SaveEngine(profile, nil, SavedEngine("Turbo"))))
        ExpectTrue((PlayerProfile.SaveVehicle(profile, nil, SavedVehicle("Coupe"))))
        ExpectTrue((PlayerProfile.SetActive(profile, { Engine = 1, Vehicle = 1, LaunchRpm = 4000 })))

        local loaded, problems = PlayerProfile.Load(Stored(profile), true)
        ExpectEqual(#problems, 0)
        local copy = loaded :: any
        ExpectEqual(copy.Engines[1].Assembly.Parts.Turbo, AssemblyConfig.Presets.Turbo.Parts.Turbo)
        ExpectEqual(copy.Engines[1].Assembly.Tune.FuelGrade, "PREMIUM_91") -- missing tune = stock tune
        ExpectEqual(copy.Vehicles[1].Vehicle.Parts.Chassis, "CHASSIS_COUPE_RWD")
        ExpectEqual(copy.Active.LaunchRpm, 4000)
    end)

    test.Case("bad stored data is dropped and reported, never trusted", function()
        local raw = {
            Version = 1,
            Inventory = { TURBO_SMALL = true, HACKED_PART = true, [5] = true },
            Engines = { SavedEngine("Stock"), { Name = "broken", Assembly = { Parts = {} } }, "junk" },
            Vehicles = { { Name = "bad", Vehicle = { Parts = { Chassis = 7 } } } },
            Active = { Engine = 9, Vehicle = 1, LaunchRpm = 1e9 },
            Record = { Races = -4, Wins = 10, BestQuarterMile = 0 / 0 },
        }
        local profile, problems = PlayerProfile.Load(raw, false)
        local p = profile :: any
        ExpectEqual(#p.Engines, 1)
        ExpectEqual(#p.Vehicles, 0)
        ExpectEqual(p.Active.Engine, nil)
        ExpectEqual(p.Active.Vehicle, nil)
        ExpectEqual(p.Active.LaunchRpm, nil)
        ExpectEqual(p.Record.Races, 0)
        ExpectEqual(p.Record.Wins, 0)
        ExpectEqual(p.Record.BestQuarterMile, nil)
        ExpectTrue(Inventory.Owns(p.Inventory, "TURBO_SMALL"))
        ExpectTrue(not Inventory.Owns(p.Inventory, "HACKED_PART"))
        ExpectTrue(#problems >= 4, `{#problems} problems`)

        local fallback = PlayerProfile.Load("not a table", true)
        ExpectTrue(fallback ~= nil)
    end)

    test.Case("data from a newer version is refused so it is not overwritten", function()
        local profile, problems = PlayerProfile.Load({ Version = PlayerProfile.VERSION + 1 }, true)
        ExpectEqual(profile, nil)
        ExpectEqual(#problems, 1)
    end)

    test.Case("saving needs owned parts and a free or existing slot", function()
        local profile = PlayerProfile.New(false)
        local ok, problem = PlayerProfile.SaveEngine(profile, nil, SavedEngine("Turbo"))
        ExpectTrue(not ok)
        ExpectTrue(string.find(problem :: string, "TURBO_SMALL", 1, true) ~= nil, problem)

        for _ = 1, PlayerProfile.MAX_ENGINES do
            ExpectTrue((PlayerProfile.SaveEngine(profile, nil, SavedEngine("Stock"))))
        end
        ExpectTrue(not PlayerProfile.SaveEngine(profile, nil, SavedEngine("Stock")), "slots full")
        ExpectTrue((PlayerProfile.SaveEngine(profile, 3, SavedEngine("Bike"))), "overwrite")
        ExpectEqual(profile.Engines[3].Name, "Bike")
        ExpectTrue(not PlayerProfile.SaveEngine(profile, 99, SavedEngine("Stock")))
        ExpectTrue(not PlayerProfile.SaveEngine(profile, 1.5, SavedEngine("Stock")))
    end)

    test.Case("deleting a slot keeps the active choice on the same build", function()
        local profile = PlayerProfile.New(true)
        for _, preset in { "Stock", "Turbo", "Bike" } do
            PlayerProfile.SaveEngine(profile, nil, SavedEngine(preset))
        end
        PlayerProfile.SetActive(profile, { Engine = 3 })
        ExpectTrue((PlayerProfile.DeleteEngine(profile, 1)))
        ExpectEqual(profile.Active.Engine, 2)
        ExpectEqual(profile.Engines[2].Name, "Bike")
        ExpectTrue((PlayerProfile.DeleteEngine(profile, 2)))
        ExpectEqual(profile.Active.Engine, nil)
        ExpectTrue(not PlayerProfile.DeleteEngine(profile, 5))
    end)

    test.Case("the race entrant comes only from saved data", function()
        local profile = PlayerProfile.New(true)
        local entrant, problem = PlayerProfile.GetEntrant(profile, "Sam")
        ExpectEqual(entrant, nil)
        ExpectTrue(problem ~= nil)

        PlayerProfile.SaveEngine(profile, nil, SavedEngine("Bike"))
        PlayerProfile.SaveVehicle(profile, nil, SavedVehicle("Supersport"))
        PlayerProfile.SetActive(profile, { Engine = 1, Vehicle = 1, ShiftRpm = 13000 })
        local ready = PlayerProfile.GetEntrant(profile, "Sam") :: any
        ExpectEqual(ready.Name, "Sam: Bike")
        ExpectEqual(ready.ShiftRpm, 13000)
        ExpectEqual(ready.Vehicle.Parts.Chassis, "CHASSIS_SUPERSPORT")

        ready.Assembly.Parts.Block = "CHANGED"
        ExpectEqual(profile.Engines[1].Assembly.Parts.Block, AssemblyConfig.Presets.Bike.Parts.Block, "entrant is a copy")
    end)

    test.Case("race record counts races, wins and the best finished ET", function()
        local profile = PlayerProfile.New(true)
        PlayerProfile.RecordRace(profile, false, 16)
        PlayerProfile.RecordRace(profile, true, 15)
        PlayerProfile.RecordRace(profile, true, nil)
        ExpectEqual(profile.Record.Races, 3)
        ExpectEqual(profile.Record.Wins, 2)
        ExpectEqual(profile.Record.BestQuarterMile, 15)
    end)

    test.Case("profile requests: dispatch, refusals, saving flag and rate limit", function()
        local profile = PlayerProfile.New(true)
        local session = ProfileRequest.NewSession()
        local got = ProfileRequest.Handle(session, profile, { Action = "Get" }, 0)
        ExpectTrue(got.Response.Ok)
        ExpectTrue(not got.Changed)

        local tooSoon = ProfileRequest.Handle(session, profile, { Action = "Get" }, 0.1)
        ExpectTrue(not tooSoon.Response.Ok)

        local saved = ProfileRequest.Handle(session, profile, { Action = "SaveEngine", Engine = SavedEngine("Stock") }, 1)
        ExpectTrue(saved.Response.Ok)
        ExpectTrue(saved.Changed)
        local returned = saved.Response.Profile :: any
        returned.Engines[1].Name = "client edit"
        ExpectEqual(profile.Engines[1].Name, "Stock", "response is a copy")

        for index, raw in { 42, {}, { Action = "Explode" }, { Action = "DeleteVehicle", Slot = 1 } } do
            local refused = ProfileRequest.Handle(session, profile, raw, 2 + index)
            ExpectTrue(not refused.Response.Ok, `request {index}`)
            ExpectTrue(not refused.Changed)
        end
    end)

    test.Case("challenges: no self races, no duplicates, expiry and accept", function()
        local lobby = RaceLobby.New()
        ExpectTrue(not RaceLobby.Challenge(lobby, 1, 1, 0))
        ExpectTrue((RaceLobby.Challenge(lobby, 1, 2, 0)))
        ExpectTrue(not RaceLobby.Challenge(lobby, 1, 2, 10), "duplicate")
        ExpectTrue(not RaceLobby.Challenge(lobby, 2, 1, 10), "reverse duplicate")
        ExpectEqual(#RaceLobby.GetIncoming(lobby, 2, 10), 1)

        local challenge = RaceLobby.Accept(lobby, 2, 1, 10)
        ExpectTrue(challenge ~= nil)
        ExpectEqual(#lobby.Challenges, 0)

        RaceLobby.Challenge(lobby, 1, 3, 20)
        local expired, problem = RaceLobby.Accept(lobby, 3, 1, 20 + RaceLobby.CHALLENGE_TIMEOUT + 1)
        ExpectEqual(expired, nil)
        ExpectTrue(problem ~= nil)
    end)

    test.Case("challenges are rate limited, capped, declinable and withdrawn when a player leaves", function()
        local lobby = RaceLobby.New()
        ExpectTrue((RaceLobby.Challenge(lobby, 1, 2, 0)))
        ExpectTrue(not RaceLobby.Challenge(lobby, 1, 3, 1), "too soon")
        ExpectTrue((RaceLobby.Challenge(lobby, 1, 3, 4)))
        ExpectTrue((RaceLobby.Challenge(lobby, 1, 4, 8)))
        ExpectTrue(not RaceLobby.Challenge(lobby, 1, 5, 12), "cap")
        ExpectTrue(RaceLobby.Decline(lobby, 2, 1))
        ExpectTrue(not RaceLobby.Decline(lobby, 2, 1))
        RaceLobby.Challenge(lobby, 5, 3, 12)
        RaceLobby.RemovePlayer(lobby, 3)
        ExpectEqual(#lobby.Challenges, 1)
    end)

    test.Case("finished races are kept newest first for spectating, without telemetry in the listing", function()
        local lobby = RaceLobby.New()
        for index = 1, RaceLobby.MAX_RECENT + 2 do
            RaceLobby.AddRace(lobby, { 1, 2 }, { "A", "B" }, FakeResult(1), index)
        end
        ExpectEqual(#lobby.Recent, RaceLobby.MAX_RECENT)
        ExpectEqual(lobby.Recent[1].Id, RaceLobby.MAX_RECENT + 2)
        ExpectEqual(RaceLobby.GetRace(lobby, 1), nil, "oldest dropped")
        local listing = RaceLobby.GetRecentListings(lobby)[1]
        ExpectEqual(listing.FinishTimes[1], 15)
        ExpectEqual((listing :: any).Result, nil)
        ExpectTrue(RaceLobby.GetRace(lobby, listing.Id) ~= nil)
    end)
end

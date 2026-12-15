--!strict

local TestRunner = require("./TestRunner")
local EngineAssembly = require("../src/shared/Simulation/Engine/EngineAssembly")
local RaceTypes = require("../src/shared/Simulation/Race/RaceTypes")
local DragRace = require("../src/shared/Simulation/Race/DragRace")
local DragRequest = require("../src/shared/Simulation/Race/DragRequest")
local DragSession = require("../src/shared/Simulation/Race/DragSession")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local VehicleAssemblyConfig = require("../src/shared/Vehicle/VehicleAssemblyConfig")
local VehicleBuild = require("../src/shared/Simulation/Vehicle/VehicleBuild")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local function Entrant(preset: string, vehiclePreset: string?): RaceTypes.Entrant
    local key = vehiclePreset or VehicleAssemblyConfig.ForEnginePreset(preset)
    return DragRace.NewEntrant(preset, (AssemblyConfig.Presets :: any)[preset], (VehicleAssemblyConfig.Presets :: any)[key])
end

local function With(entrant: RaceTypes.Entrant, changes: { [string]: any }): RaceTypes.Entrant
    local copy = table.clone(entrant)
    for key, value in changes do
        (copy :: any)[key] = value
    end
    return copy
end

-- Shared results so the suite does not race the same builds again and again
local stockLane = DragRace.RunLane(Entrant("Stock"))
local bikeLane = DragRace.RunLane(Entrant("Bike"))

return function(test: TestRunner.TestContext)
    test.Case("a lane finishes with a full, ordered timing slip", function()
        local slip = stockLane.Slip
        ExpectTrue(stockLane.Finished)
        local order = { slip.SixtyFoot, slip.ThreeThirtyFoot, slip.EighthMile, slip.ThousandFoot, slip.QuarterMile }
        for index = 2, #order do
            ExpectTrue((order[index] :: number) > (order[index - 1] :: number), `timing {index} out of order`)
        end
        ExpectTrue((slip.QuarterMileSpeed :: number) > (slip.EighthMileSpeed :: number))
        -- ET starts at the stage beam, so it is shorter than green-to-finish by the rollout time
        local rollout = (stockLane.FinishTime :: number) - (slip.QuarterMile :: number)
        ExpectTrue(rollout > 0 and rollout < 1, `rollout time {rollout} s`)
    end)

    test.Case("races are deterministic and lanes do not affect each other", function()
        local first = DragRace.Run({ Entrant("Stock"), Entrant("Bike") })
        local second = DragRace.Run({ Entrant("Bike"), Entrant("Stock") })
        ExpectEqual(first.Lanes[1].FinishTime, stockLane.FinishTime)
        ExpectEqual(first.Lanes[2].FinishTime, second.Lanes[1].FinishTime)
        ExpectEqual(first.Lanes[1].FinishTime, second.Lanes[2].FinishTime)
        ExpectEqual(#first.Lanes[1].Telemetry, #stockLane.Telemetry)
    end)

    test.Case("first to the line wins by the difference in finish times", function()
        local result = DragRace.Run({ Entrant("Stock"), Entrant("Bike") })
        ExpectEqual(result.Winner, 2)
        ExpectNear(result.Margin :: number, (stockLane.FinishTime :: number) - (bikeLane.FinishTime :: number), 1e-9)
        ExpectNear(result.Distance, DragRace.QUARTER_MILE)
    end)

    test.Case("identical builds tie", function()
        local result = DragRace.Run({ Entrant("Stock"), Entrant("Stock") })
        ExpectEqual(result.Winner, nil)
        ExpectNear(result.Margin :: number, 0)
    end)

    test.Case("a build that cannot be assembled does not finish and the other lane wins", function()
        local broken = EngineAssembly.ReplacePart(AssemblyConfig.Presets.Stock, "Crankshaft", "CRANK_NOT_A_PART")
        local result = DragRace.Run({ With(Entrant("Stock"), { Assembly = broken }), Entrant("Stock") })
        ExpectTrue(not result.Lanes[1].Finished)
        ExpectEqual(result.Lanes[1].Outcome, "CannotAssemble")
        ExpectEqual(result.Winner, 2)
        ExpectEqual(result.Margin, nil)
    end)

    test.Case("unknown gearing for the vehicle is refused", function()
        local entrant = Entrant("Stock")
        local lane = DragRace.RunLane(With(entrant, { Vehicle = VehicleBuild.WithGearing(entrant.Vehicle, "BIKE_STOCK_6") }))
        ExpectTrue(not lane.Finished)
        ExpectTrue(string.find(lane.DidNotFinish :: string, "Gearset", 1, true) ~= nil)
        local bikeEngine = DragRace.RunLane(Entrant("Bike", "Hatchback"))
        ExpectTrue(not bikeEngine.Finished, "the bike engine has no mounts in a car")
    end)

    test.Case("a lane that runs out of time is a DNF", function()
        local lane = DragRace.RunLane(Entrant("Stock"), { Distance = DragRace.QUARTER_MILE, MaxTime = 3 })
        ExpectTrue(not lane.Finished)
        ExpectEqual(lane.DidNotFinish, "Ran out of time.")
        ExpectEqual(lane.Slip.QuarterMile, nil)
    end)

    test.Case("launch and shift points are kept within the engine's range", function()
        local engine = EngineAssembly.Build(AssemblyConfig.Presets.Stock).Config :: any
        local launch, shift = DragRace.GetLaunchPoints(With(Entrant("Stock"), { LaunchRpm = 100, ShiftRpm = 99999 }), engine)
        ExpectEqual(launch, engine.Limits.IdleRpm + DragRace.MIN_LAUNCH_ABOVE_IDLE)
        ExpectEqual(shift, engine.Limits.RevLimitRpm)
        local highLaunch, lowShift = DragRace.GetLaunchPoints(With(Entrant("Stock"), { LaunchRpm = 99999, ShiftRpm = 1500 }), engine)
        ExpectEqual(highLaunch, engine.Limits.RevLimitRpm - 100)
        ExpectEqual(lowShift, highLaunch)
    end)

    test.Case("launching at the limiter spins the tyres into an early shift and loses time", function()
        local soft = DragRace.RunLane(With(Entrant("Stock"), { LaunchRpm = 2200 }))
        local hard = DragRace.RunLane(With(Entrant("Stock"), { LaunchRpm = 6000 }))
        ExpectTrue(hard.WheelspinTime > 0.5, `{hard.WheelspinTime} s of wheelspin`)
        ExpectTrue((hard.Slip.SixtyFoot :: number) > (soft.Slip.SixtyFoot :: number))
        ExpectTrue((hard.Slip.QuarterMile :: number) > (soft.Slip.QuarterMile :: number))
    end)

    test.Case("short-shifting far below peak power is slower", function()
        local early = DragRace.RunLane(With(Entrant("Stock"), { ShiftRpm = 4000 }))
        ExpectTrue((early.Slip.QuarterMile :: number) > (stockLane.Slip.QuarterMile :: number))
        ExpectTrue(early.Shifts >= stockLane.Shifts)
    end)

    test.Case("telemetry is evenly spaced and ends past the finish line", function()
        local telemetry = stockLane.Telemetry
        ExpectNear(telemetry[1].Time, 0)
        ExpectNear(telemetry[2].Time - telemetry[1].Time, DragRace.TELEMETRY_INTERVAL, 1e-6)
        for index = 2, #telemetry do
            ExpectTrue(telemetry[index].Distance >= telemetry[index - 1].Distance)
        end
        ExpectTrue(telemetry[#telemetry].Distance >= DragRace.QUARTER_MILE)
    end)

    --REQUESTS--

    test.Case("a race request round-trips and extra fields are dropped", function()
        local raw = { Lanes = { DragRequest.FromEntrant(Entrant("Turbo")), DragRequest.FromEntrant(Entrant("Bike")) }, Cheat = true }
        raw.Lanes[1].FinishTime = 1
        local entrants = DragRequest.Sanitize(raw) :: { RaceTypes.Entrant }
        ExpectEqual(#entrants, 2)
        ExpectEqual(entrants[1].Vehicle.Parts.Chassis, "CHASSIS_HATCH_FWD")
        ExpectEqual(entrants[2].Vehicle.GearsetId, "BIKE_STOCK_6")
        ExpectEqual((entrants[1] :: any).FinishTime, nil)
        ExpectEqual(entrants[1].Assembly.Parts.Turbo, "TURBO_SMALL")
    end)

    test.Case("malformed race requests are refused with a reason", function()
        local good = DragRequest.FromEntrant(Entrant("Stock"))
        local function Refused(lane: any): boolean
            local entrants, problem = DragRequest.Sanitize({ Lanes = { lane, good } })
            return entrants == nil and type(problem) == "string"
        end
        ExpectTrue(Refused(nil))
        ExpectTrue(Refused(With(good, { Vehicle = "Truck" })))
        ExpectTrue(Refused(With(good, { Vehicle = { Parts = { Chassis = "CHASSIS_HATCH_FWD" }, GearsetId = "CAR_STOCK_6", FinalDriveId = "FD_4_10" } })))
        ExpectTrue(Refused(With(good, { Vehicle = With(good.Vehicle, { FinalDriveId = 4.1 }) })))
        ExpectTrue(Refused(With(good, { LaunchRpm = 0 / 0 })))
        ExpectTrue(Refused(With(good, { ShiftRpm = 1e9 })))
        ExpectTrue(Refused(With(good, { Build = { Parts = {} } })))
        local entrants = DragRequest.Sanitize({ Lanes = { good } })
        ExpectEqual(entrants, nil)
    end)

    test.Case("drag sessions are rate limited", function()
        local session = DragSession.New()
        local raw = { Lanes = { DragRequest.FromEntrant(Entrant("Bike")), DragRequest.FromEntrant(Entrant("Bike")) } }
        local first = DragSession.Run(session, raw, 100)
        ExpectTrue(first.Ok)
        ExpectTrue(not DragSession.Run(session, raw, 101).Ok)
        ExpectTrue(not DragSession.Run(session, { Lanes = {} }, 200).Ok)
        ExpectEqual(session.Races, 1)
    end)
end

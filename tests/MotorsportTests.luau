--!strict

local TestRunner = require("./TestRunner")
local Track = require("../src/shared/Simulation/Race/Track")
local TrackConfig = require("../src/shared/Race/TrackConfig")
local RaceDriver = require("../src/shared/Simulation/Race/RaceDriver")
local CircuitRace = require("../src/shared/Simulation/Race/CircuitRace")
local RollRace = require("../src/shared/Simulation/Race/RollRace")
local TopSpeed = require("../src/shared/Simulation/Race/TopSpeed")
local TeamStandings = require("../src/shared/Simulation/Race/TeamStandings")
local MotorsportRequest = require("../src/shared/Simulation/Race/MotorsportRequest")
local DragRace = require("../src/shared/Simulation/Race/DragRace")
local DragRequest = require("../src/shared/Simulation/Race/DragRequest")
local RaceTypes = require("../src/shared/Simulation/Race/RaceTypes")
local VehicleSimulator = require("../src/shared/Simulation/Vehicle/VehicleSimulator")
local VehicleBuild = require("../src/shared/Simulation/Vehicle/VehicleBuild")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local VehicleAssemblyConfig = require("../src/shared/Vehicle/VehicleAssemblyConfig")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local GRAVITY = 9.80665

local function Entrant(engine: string, vehicle: string, name: string?): RaceTypes.Entrant
    return DragRace.NewEntrant(name or engine, (AssemblyConfig.Presets :: any)[engine], (VehicleAssemblyConfig.Presets :: any)[vehicle])
end

local function WithPart(entrant: RaceTypes.Entrant, category: string, id: string, name: string): RaceTypes.Entrant
    local copy = table.clone(entrant)
    copy.Vehicle = VehicleBuild.ReplacePart(entrant.Vehicle, category, id)
    copy.Name = name
    return copy
end

local function Built(entrant: RaceTypes.Entrant): any
    return (DragRace.GetVehicle(entrant))
end

local club = Track.Build(TrackConfig.Tracks.CLUB_CIRCUIT)
local stock = Entrant("Bike", "Supersport") -- The 600
local clubRace = CircuitRace.Run({ stock, Entrant("LiterI4", "Superbike"), Entrant("LiterCP4", "Superbike") }, { TrackId = "CLUB_CIRCUIT", Laps = 2, MaxLapTime = 300 }) :: CircuitRace.CircuitResult

return function(test: TestRunner.TestContext)
    test.Case("every circuit closes on itself and its length is the sum of its segments", function()
        for id, definition in TrackConfig.Tracks do
            local track = Track.Build(definition)
            local sum = 0
            for _, segment in definition.Segments do
                sum += segment.Length
            end
            ExpectNear(track.Length, sum, 1e-6, id)
            ExpectTrue(track.ClosureError < 1e-3, `{id} closure {track.ClosureError}`)
        end
    end)

    test.Case("bike circuits: corners 45 m or wider, a full turn, and run-off never meets another part of the lap", function()
        for _, id in { "VALLEY_GP", "COASTLINE_GP", "HARBOUR_PARK" } do
            local track = Track.Build(TrackConfig.Get(id) :: any)
            ExpectTrue(table.find(TrackConfig.CIRCUIT_ORDER, id) ~= nil, `{id} is listed`)
            ExpectTrue(track.ClosureError < 1e-6, `{id} closure {track.ClosureError}`)
            local _, _, heading = Track.GetPosition(Track.Build({ Id = id, Name = id, Kind = "Straight", DefaultLaps = 1, Segments = (TrackConfig.Get(id) :: any).Segments }), track.Length)
            ExpectNear(heading, 2 * math.pi, 1e-9, `{id} ends heading along the start straight`)
            for _, segment in track.Segments do
                ExpectTrue(segment.Radius == nil or (segment.Radius :: number) >= 45, `{id} radius {segment.Radius}`)
            end
            -- Points more than 150 m apart along the lap stay further apart on the map than two
            -- run-off areas and the road, so barriers never cross and projection stays unambiguous
            local clearance = track.Width + 2 * track.RunOff
            local points = {}
            for distance = 0, track.Length, 10 do
                local x, y = Track.GetPosition(track, distance)
                table.insert(points, { distance, x, y })
            end
            local closest = math.huge
            for i, a in points do
                for j = i + 1, #points do
                    local b = points[j]
                    local along = b[1] - a[1]
                    if math.min(along, track.Length - along) > 150 then
                        closest = math.min(closest, math.sqrt((a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2))
                    end
                end
            end
            ExpectTrue(closest > clearance, `{id} closest {closest} m, needs {clearance}`)
        end
    end)

    test.Case("bike circuits: the 600 and a liter bike both finish a lap, and the liter bike is quicker", function()
        for _, id in { "VALLEY_GP", "COASTLINE_GP", "HARBOUR_PARK" } do
            local race = CircuitRace.Run({ stock, Entrant("LiterI4", "Superbike") }, { TrackId = id, Laps = 1, MaxLapTime = 400 }) :: CircuitRace.CircuitResult
            ExpectTrue(race.Lanes[1].Finished and race.Lanes[2].Finished, id)
            ExpectTrue((race.Lanes[2].FinishTime :: number) < (race.Lanes[1].FinishTime :: number), id)
        end
    end)

    test.Case("track position: straight then a quarter circle by hand", function()
        local track = Track.Build({ Id = "T", Name = "T", Kind = "Straight", DefaultLaps = 1, Segments = { { Length = 100 }, { Length = 50 * math.pi / 2, Radius = 50, Turn = 1 } } })
        local x, y = Track.GetPosition(track, 60)
        ExpectNear(x, 60, 1e-9)
        ExpectNear(y, 0, 1e-9)
        local endX, endY, heading = Track.GetPosition(track, 100 + 50 * math.pi / 2)
        ExpectNear(endX, 150, 1e-6)
        ExpectNear(endY, 50, 1e-6)
        ExpectNear(heading, math.pi / 2, 1e-9)
        ExpectEqual(Track.GetRadius(track, 99), nil)
        ExpectEqual(Track.GetRadius(track, 101), 50)
        ExpectNear(Track.GetLapDistance(club, club.Length + 10), 10, 1e-9, "circuits wrap")
    end)

    test.Case("corner speed: sqrt(mu g R) without lift, downforce raises it", function()
        local vehicle = Built(stock)
        local noLift = table.clone(vehicle)
        noLift.LiftAreaFront = 0
        noLift.LiftAreaRear = 0
        ExpectNear(VehicleSimulator.GetCornerSpeed(noLift, 40), math.sqrt(noLift.TireFriction * GRAVITY * 40), 1e-9)
        ExpectNear(VehicleSimulator.GetCornerSpeed(noLift, 40, 0.7), math.sqrt(0.7 * noLift.TireFriction * GRAVITY * 40), 1e-9, "wet")
        local winged = Built(WithPart(stock, "Aero", "AERO_BIKE_WINGLETS", "Winglets"))
        local plain = Built(stock)
        ExpectTrue(VehicleSimulator.GetCornerSpeed(winged, 150) > VehicleSimulator.GetCornerSpeed(plain, 150), "winglets")
        ExpectEqual(VehicleSimulator.GetCornerSpeed(noLift, 0), math.huge)
    end)

    test.Case("friction circle: cornering leaves less grip to drive and brake; past the limit it scrubs speed", function()
        ExpectEqual(VehicleSimulator.GetLongitudinalGripFactor(0), 1)
        ExpectNear(VehicleSimulator.GetLongitudinalGripFactor(0.6), 0.8, 1e-12)
        ExpectEqual(VehicleSimulator.GetLongitudinalGripFactor(1.2), 0)

        local entrant = stock
        local function Coast(radius: number?): number
            local prepared = DragRace.Prepare(entrant) :: DragRace.PreparedLane
            local state = prepared.State
            local input = prepared.Input
            input.ClutchPedal = nil
            input.Throttle = 0
            for _ = 1, 240 * 8 do
                input.Throttle = 1
                VehicleSimulator.Step(prepared.Vehicle, prepared.Engine, state, input, VehicleSimulator.FIXED_DT)
            end
            local start = state.Speed
            input.Throttle = 0
            input.Road = { CornerRadius = radius }
            for _ = 1, 240 do
                VehicleSimulator.Step(prepared.Vehicle, prepared.Engine, state, input, VehicleSimulator.FIXED_DT)
            end
            ExpectTrue(radius == nil or state.GripUsage > 0, "usage reported")
            return start - state.Speed
        end
        local straight = Coast(nil)
        local overLimit = Coast(10)
        ExpectTrue(overLimit > straight + 1, `scrub {overLimit} vs {straight}`)
    end)

    test.Case("the driver's plan never asks for more than the corner allows and brakes before corners", function()
        local vehicle = Built(stock)
        local profile = RaceDriver.BuildProfile(vehicle, club)
        for index, speed in profile.Speeds do
            local distance = (index - 1) * profile.Step
            local radius = Track.GetRadius(club, distance)
            if radius then
                ExpectTrue(speed <= VehicleSimulator.GetCornerSpeed(vehicle, radius) * RaceDriver.CORNER_MARGIN + 1e-9, `corner at {distance}`)
            end
        end
        -- Approaching the first corner (end of the 700 m straight) the target falls
        local before = RaceDriver.GetProfileSpeed(profile, 600)
        local entry = RaceDriver.GetProfileSpeed(profile, 699)
        ExpectTrue(before > entry, "braking zone")
        local deceleration = RaceDriver.BRAKE_FRACTION * vehicle.TireFriction * GRAVITY
        ExpectTrue(before * before - entry * entry <= 2 * deceleration * 99 + 1, "braking within the planned deceleration")
    end)

    test.Case("a circuit race: laps add up, the flying lap is quicker and a liter bike beats the 600", function()
        for _, lane in clubRace.Lanes do
            ExpectTrue(lane.Finished, lane.Name)
            local total = 0
            for _, lapTime in lane.LapTimes do
                total += lapTime
            end
            ExpectNear(total, lane.FinishTime :: number, 1e-6, lane.Name)
            ExpectTrue(lane.LapTimes[2] < lane.LapTimes[1], `{lane.Name} standing start`)
            ExpectEqual(lane.BestLap, lane.LapTimes[2])
            ExpectTrue(lane.FuelUsed > 0)
        end
        ExpectTrue(clubRace.Lanes[clubRace.Order[1]].Name ~= "Bike", "a liter bike wins")
        ExpectEqual(clubRace.Winner, clubRace.Order[1])
        local first = clubRace.Lanes[clubRace.Order[1]].FinishTime :: number
        local second = clubRace.Lanes[clubRace.Order[2]].FinishTime :: number
        ExpectNear(clubRace.Margin :: number, second - first, 1e-9)
    end)

    test.Case("circuit lanes are deterministic and independent", function()
        local again = CircuitRace.Run({ stock }, { TrackId = "CLUB_CIRCUIT", Laps = 2, MaxLapTime = 300 }) :: CircuitRace.CircuitResult
        ExpectEqual(again.Lanes[1].FinishTime, clubRace.Lanes[1].FinishTime)
    end)

    test.Case("slicks lap faster; sport-touring tyres lap slower", function()
        local function Lap(entrant: RaceTypes.Entrant): number
            local result = CircuitRace.Run({ entrant }, { TrackId = "CLUB_CIRCUIT", Laps = 1, MaxLapTime = 300 }) :: CircuitRace.CircuitResult
            return result.Lanes[1].FinishTime :: number
        end
        local base = Lap(stock)
        ExpectTrue(Lap(WithPart(stock, "Tyres", "TYRE_BIKE_SLICK", "Slicks")) < base, "slicks")
        ExpectTrue(Lap(WithPart(stock, "Tyres", "TYRE_BIKE_STREET", "Touring")) > base, "sport-touring tyres")
    end)

    test.Case("a wet track is slower; unknown circuits and lap counts are refused", function()
        local wet = CircuitRace.Run({ stock }, { TrackId = "CLUB_CIRCUIT", Laps = 2, MaxLapTime = 300, Surface = 0.7 }) :: CircuitRace.CircuitResult
        ExpectTrue((wet.Lanes[1].FinishTime :: number) > (clubRace.Lanes[1].FinishTime :: number))
        ExpectEqual((CircuitRace.Run({ stock }, { TrackId = "NOPE", Laps = 1, MaxLapTime = 300 })), nil)
        ExpectEqual((CircuitRace.Run({ stock }, { TrackId = "TOP_SPEED_STRAIGHT", Laps = 1, MaxLapTime = 300 })), nil)
        ExpectEqual((CircuitRace.Run({ stock }, { TrackId = "CLUB_CIRCUIT", Laps = 0, MaxLapTime = 300 })), nil)
    end)

    test.Case("endurance: fuel grows with distance and a healthy engine finishes with only service wear", function()
        local short = CircuitRace.Run({ stock }, { TrackId = "SPEED_OVAL", Laps = 2, MaxLapTime = 300 }) :: CircuitRace.CircuitResult
        local long = CircuitRace.Run({ stock }, { TrackId = "SPEED_OVAL", Laps = 4, MaxLapTime = 300 }) :: CircuitRace.CircuitResult
        local ratio = long.Lanes[1].FuelUsed / short.Lanes[1].FuelUsed
        ExpectTrue(ratio > 1.8 and ratio < 2.2, `fuel ratio {ratio}`)
        ExpectTrue(long.Lanes[1].MinCondition < 1 and long.Lanes[1].MinCondition > 0.999, `{long.Lanes[1].MinCondition}`)
        ExpectTrue(long.Lanes[1].MaxCoolantTemperature < 383.15, "below 110 C")
    end)

    test.Case("a lane that runs out of time ranks behind finishers by distance", function()
        local result = CircuitRace.Run({ stock, Entrant("LiterCP4", "Superbike") }, { TrackId = "CLUB_CIRCUIT", Laps = 1, MaxLapTime = 20 }) :: CircuitRace.CircuitResult
        ExpectEqual(result.Winner, nil)
        ExpectEqual(result.Order[1], 2, "the liter bike covered more distance")
        ExpectEqual(result.Lanes[1].DidNotFinish, "Ran out of time.")
    end)

    test.Case("roll race: green in the lowest gear under the shift point, more power wins", function()
        local result = RollRace.Run({ stock, Entrant("LiterCP4", "Superbike") })
        for _, lane in result.Lanes do
            ExpectTrue(lane.Finished, lane.Name)
            ExpectTrue((lane.TrapSpeed :: number) > result.RollSpeed)
            ExpectNear(lane.Telemetry[1].Speed, result.RollSpeed, RollRace.HOLD_TOLERANCE + 0.2, "rolling start")
        end
        ExpectEqual(result.Winner, 2)
        local vehicle = Built(stock)
        local gear = RollRace.GetGreenGear(vehicle, result.RollSpeed, 12000)
        ExpectTrue(gear >= 1)
        if gear > 1 then
            local rpmBelow = result.RollSpeed / vehicle.WheelRadius * VehicleSimulator.GetOverallRatio(vehicle, gear - 1) * 60 / (2 * math.pi)
            ExpectTrue(rpmBelow >= 12000 - RollRace.GEAR_HEADROOM, "lower gear would be too close to the shift point")
        end
    end)

    test.Case("top speed: the winglets' drag lowers it", function()
        local plain = TopSpeed.Run(stock)
        local winged = TopSpeed.Run(WithPart(stock, "Aero", "AERO_BIKE_WINGLETS", "Winglets"))
        ExpectTrue(plain.Finished)
        ExpectEqual(plain.Limit, "Drag")
        ExpectTrue(winged.TopSpeed < plain.TopSpeed, `{winged.TopSpeed} vs {plain.TopSpeed}`)
        ExpectTrue((plain.TimeTo100 :: number) < (plain.TimeTo200 or math.huge))
        ExpectTrue(plain.DistanceToTop > 0)
    end)

    test.Case("team standings: points by position, wins, joining and leaving", function()
        local standings = TeamStandings.New()
        ExpectTrue((TeamStandings.Join(standings, 1, "Red")))
        ExpectTrue((TeamStandings.Join(standings, 2, "Blue")))
        ExpectTrue((TeamStandings.Join(standings, 3, "Red")))
        ExpectTrue(not TeamStandings.Join(standings, 4, "Purple"))
        TeamStandings.AddRace(standings, { 2, 1 })
        TeamStandings.AddRace(standings, { 3 }, { 2 })
        local table1 = TeamStandings.GetTable(standings)
        ExpectEqual(table1[1].Team, "Red")
        ExpectEqual(table1[1].Points, TeamStandings.POINTS[2] + TeamStandings.POINTS[1])
        ExpectEqual(table1[1].Wins, 1)
        ExpectEqual(table1[2].Team, "Blue")
        ExpectEqual(table1[2].Races, 2)
        TeamStandings.RemovePlayer(standings, 3)
        ExpectEqual(TeamStandings.GetTeam(standings, 3), nil)
        ExpectEqual(standings.Teams.Red.Members, 1)
    end)

    test.Case("motorsport requests are checked and rate limited", function()
        local lane = DragRequest.FromEntrant(stock)
        local ok = MotorsportRequest.Sanitize({ Event = "Circuit", TrackId = "CLUB_CIRCUIT", Laps = 3, Lanes = { lane, lane }, Extra = true })
        ExpectTrue(ok ~= nil)
        ExpectEqual((ok :: any).Extra, nil)
        local top = MotorsportRequest.Sanitize({ Event = "TopSpeed", Lanes = { lane } })
        ExpectEqual(#(top :: any).Entrants, 1)
        local roll = MotorsportRequest.Sanitize({ Event = "Roll", Lanes = { lane, lane } }) :: any
        ExpectEqual(roll.RollSpeed, RollRace.DEFAULT_SETTINGS.RollSpeed)

        for index, raw in {
            { Event = "Rally", Lanes = { lane, lane } },
            { Event = "Circuit", TrackId = "TOP_SPEED_STRAIGHT", Laps = 2, Lanes = { lane, lane } },
            { Event = "Circuit", TrackId = "CLUB_CIRCUIT", Laps = 9, Lanes = { lane, lane } },
            { Event = "Endurance", TrackId = "CLUB_CIRCUIT", Laps = 2, Lanes = { lane, lane } },
            { Event = "Roll", RollSpeed = 500, Lanes = { lane, lane } },
            { Event = "Circuit", TrackId = "CLUB_CIRCUIT", Laps = 2, Lanes = { lane } },
            "junk",
        } do
            ExpectEqual((MotorsportRequest.Sanitize(raw)), nil, `request {index}`)
        end

        local session = MotorsportRequest.NewSession()
        ExpectTrue(MotorsportRequest.TryStart(session, 0))
        ExpectTrue(not MotorsportRequest.TryStart(session, 1))
        ExpectTrue(MotorsportRequest.TryStart(session, MotorsportRequest.MIN_INTERVAL))
    end)
end

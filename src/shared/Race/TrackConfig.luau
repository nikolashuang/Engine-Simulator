--!strict

--[[
    Fictional tracks (Phase 13). Each circuit is laid out as four 90 degree left corners joined by
    straights, with chicanes (left, right, left at the same radius) that have no net heading or
    offset, so the loop closes exactly:

        x:  s1 + r1 - r2 - s3 - r3 + r4 = 0         y:  r1 + s2 + r2 - r3 - s4 - r4 = 0

    Lengths and radii are design choices, not copies of real venues. Ids are permanent. Road widths
    match the road models (TrackPlacement.RoadWidth).
]]

local TrackTypes = require("../Simulation/Race/TrackTypes")

type SegmentDefinition = TrackTypes.SegmentDefinition

local QUARTER = math.pi / 2

local function Corner(radius: number, angle: number, turn: number): SegmentDefinition
    return { Length = radius * angle, Radius = radius, Turn = turn }
end

local function Straight(length: number): SegmentDefinition
    return { Length = length }
end

-- Left, right, left: zero net heading and offset; advances 4 R sin(angle) along the straight
local function Chicane(radius: number, angle: number): { SegmentDefinition }
    return { Corner(radius, angle, 1), Corner(radius, 2 * angle, -1), Corner(radius, angle, 1) }
end

local function ChicaneAdvance(radius: number, angle: number): number
    return 4 * radius * math.sin(angle)
end

local function Join(...: any): { SegmentDefinition }
    local segments: { SegmentDefinition } = {}
    for _, item in { ... } do
        if item.Length then
            table.insert(segments, item)
        else
            for _, segment in item do
                table.insert(segments, segment)
            end
        end
    end
    return segments
end

-- Club circuit: tight hairpin-like corners and one chicane, about 2.4 km
local CLUB = { r1 = 30, r2 = 60, r3 = 25, r4 = 90, s1 = 700, s2 = 300 }
local CLUB_S3 = CLUB.s1 + CLUB.r1 - CLUB.r2 - CLUB.r3 + CLUB.r4
local CLUB_S4 = CLUB.r1 + CLUB.s2 + CLUB.r2 - CLUB.r3 - CLUB.r4
local CLUB_CHICANE_RADIUS, CLUB_CHICANE_ANGLE = 25, math.rad(40)

-- Road course: faster sweepers and a chicane on the main straight, about 3.2 km
local ROAD = { r1 = 50, r2 = 120, r3 = 40, r4 = 150, s1 = 900, s2 = 400 }
local ROAD_S3 = ROAD.s1 + ROAD.r1 - ROAD.r2 - ROAD.r3 + ROAD.r4
local ROAD_S4 = ROAD.r1 + ROAD.s2 + ROAD.r2 - ROAD.r3 - ROAD.r4
local ROAD_CHICANE_RADIUS, ROAD_CHICANE_ANGLE = 35, math.rad(30)

local TrackConfig = {}

TrackConfig.Tracks = table.freeze({
    CLUB_CIRCUIT = {
        Id = "CLUB_CIRCUIT",
        Name = "Club circuit",
        Kind = "Circuit",
        DefaultLaps = 3,
        Width = 12,
        Segments = Join(
            Straight(CLUB.s1), Corner(CLUB.r1, QUARTER, 1),
            Straight(CLUB.s2), Corner(CLUB.r2, QUARTER, 1),
            Straight(300), Chicane(CLUB_CHICANE_RADIUS, CLUB_CHICANE_ANGLE),
            Straight(CLUB_S3 - 300 - ChicaneAdvance(CLUB_CHICANE_RADIUS, CLUB_CHICANE_ANGLE)), Corner(CLUB.r3, QUARTER, 1),
            Straight(CLUB_S4), Corner(CLUB.r4, QUARTER, 1)
        ),
    },
    ROAD_COURSE = {
        Id = "ROAD_COURSE",
        Name = "Road course",
        Kind = "Circuit",
        DefaultLaps = 3,
        Width = 14,
        Segments = Join(
            Straight(400), Chicane(ROAD_CHICANE_RADIUS, ROAD_CHICANE_ANGLE),
            Straight(ROAD.s1 - 400 - ChicaneAdvance(ROAD_CHICANE_RADIUS, ROAD_CHICANE_ANGLE)), Corner(ROAD.r1, QUARTER, 1),
            Straight(ROAD.s2), Corner(ROAD.r2, QUARTER, 1),
            Straight(ROAD_S3), Corner(ROAD.r3, QUARTER, 1),
            Straight(ROAD_S4), Corner(ROAD.r4, QUARTER, 1)
        ),
    },
    SPEED_OVAL = {
        Id = "SPEED_OVAL",
        Name = "Speed oval",
        Kind = "Circuit",
        DefaultLaps = 5,
        Width = 16,
        Segments = Join(Straight(800), Corner(150, math.pi, 1), Straight(800), Corner(150, math.pi, 1)),
    },
    TOP_SPEED_STRAIGHT = {
        Id = "TOP_SPEED_STRAIGHT",
        Name = "Top speed straight (8 km)",
        Kind = "Straight",
        DefaultLaps = 1,
        Width = 16,
        Segments = { Straight(8000) },
    },
} :: { [string]: TrackTypes.TrackDefinition })

TrackConfig.CIRCUIT_ORDER = table.freeze({ "CLUB_CIRCUIT", "ROAD_COURSE", "SPEED_OVAL" })

function TrackConfig.Get(id: string): TrackTypes.TrackDefinition?
    return TrackConfig.Tracks[id]
end

return TrackConfig

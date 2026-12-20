--!strict

--[[
    Fictional tracks (Phase 13). Each circuit is laid out as four 90 degree left corners joined by
    straights, with chicanes (left, right, left at the same radius) that have no net heading or
    offset, so the loop closes exactly:

        x:  s1 + r1 - r2 - s3 - r3 + r4 = 0         y:  r1 + s2 + r2 - r3 - s4 - r4 = 0

    The bike circuits (Valley GP, Coastline GP, Harbour Park) are free-form instead: straights and
    arcs written as a lap, with two straights left open and solved so the loop closes (Layout below).
    They keep corners at 45 m radius or more, mostly fast sweepers, with long straights, wide
    tarmac, kerbs and deep gravel run-off on the outside of every corner. Where the road
    flicks from one direction to the other there is a short straight so the rider has time to
    pick the bike up and lay it over the other way.

    Lengths and radii are design choices, not copies of real venues. Ids are permanent. Road widths
    match the road models (TrackPlacement.RoadWidth) and art/blender/revforge_tracks.py.
]]

local Track = require("../Simulation/Race/Track")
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

-- Free-form laps: Run(m), Arc(radius m, degrees; positive turns left) and FILL, a straight whose
-- length is solved. Exactly two FILLs, not parallel, and the arcs must turn one full lap (+360).
type LayoutItem = { Length: number?, Radius: number?, Degrees: number?, Fill: boolean? }

local FILL: LayoutItem = table.freeze({ Fill = true })
local MIN_FILL = 50 -- m; a shorter solved straight means the layout needs redrawing

local function Run(length: number): LayoutItem
    return { Length = length }
end

local function Arc(radius: number, degrees: number): LayoutItem
    return { Radius = radius, Degrees = degrees }
end

local function LayoutSegments(items: { LayoutItem }, fills: { number }): { SegmentDefinition }
    local segments: { SegmentDefinition } = {}
    local fillIndex = 0
    for _, item in items do
        if item.Fill then
            fillIndex += 1
            table.insert(segments, Straight(fills[fillIndex]))
        elseif item.Radius then
            local degrees = item.Degrees :: number
            table.insert(segments, Corner(item.Radius, math.rad(math.abs(degrees)), if degrees > 0 then 1 else -1))
        else
            table.insert(segments, Straight(item.Length :: number))
        end
    end
    return segments
end

local function EndOf(items: { LayoutItem }, fills: { number }): (number, number)
    local track = Track.Build({ Id = "Layout", Name = "Layout", Kind = "Straight", DefaultLaps = 1, Segments = LayoutSegments(items, fills) })
    local x, y = Track.GetPosition(track, track.Length)
    return x, y
end

-- The end point moves linearly with the two open straights, so one 2x2 solve closes the loop
local function Layout(id: string, items: { LayoutItem }): { SegmentDefinition }
    local degrees, fillCount = 0, 0
    for _, item in items do
        degrees += item.Degrees or 0
        if item.Fill then fillCount += 1 end
    end
    assert(math.abs(degrees - 360) < 1e-9, `{id}: arcs turn {degrees} degrees, not 360`)
    assert(fillCount == 2, `{id}: needs exactly two FILL straights`)

    local baseX, baseY = EndOf(items, { 1, 1 })
    local aX, aY = EndOf(items, { 2, 1 })
    local bX, bY = EndOf(items, { 1, 2 })
    local uX, uY, vX, vY = aX - baseX, aY - baseY, bX - baseX, bY - baseY
    local determinant = uX * vY - uY * vX
    assert(math.abs(determinant) > 1e-6, `{id}: the FILL straights are parallel`)
    local first = 1 + (-baseX * vY + baseY * vX) / determinant
    local second = 1 + (-uX * baseY + uY * baseX) / determinant
    assert(first >= MIN_FILL and second >= MIN_FILL, `{id}: solved straights {first} and {second} m are too short`)
    return LayoutSegments(items, { first, second })
end

local TrackConfig = {}

TrackConfig.Tracks = table.freeze({
    -- About 4.9 km: a 850 m main straight into a 75 m left, fast esses up the hill, a long back
    -- straight and a run of sweepers home
    VALLEY_GP = {
        Id = "VALLEY_GP",
        Name = "Valley GP",
        Kind = "Circuit",
        DefaultLaps = 3,
        Width = 15,
        KerbWidth = 1.5,
        RunOff = 28,
        Segments = Layout("VALLEY_GP", {
            Run(850),
            Arc(75, 90), Run(200), Arc(200, -40), Run(40), Arc(140, 60), FILL,
            Arc(350, -15), Run(50), Arc(350, 15), Run(250),
            Arc(90, 100), Run(200),
            Arc(160, -45), Run(40), Arc(160, 45),
            FILL, Run(250),
            Arc(60, 75), Run(150), Arc(260, -35), Run(90), Arc(160, 60), Run(250), Arc(200, 50), Run(150),
        }),
    },
    -- About 3.9 km: 900 m straight, a double-apex left onto the top straight, the slow 60 m Crest
    -- left, then two long fast sweepers back onto the straight
    COASTLINE_GP = {
        Id = "COASTLINE_GP",
        Name = "Coastline GP",
        Kind = "Circuit",
        DefaultLaps = 3,
        Width = 15,
        KerbWidth = 1.5,
        RunOff = 28,
        Segments = Layout("COASTLINE_GP", {
            Run(900),
            Arc(120, 60), Arc(300, 25), Run(300), Arc(75, 95), FILL,
            Arc(200, -55), Run(40), Arc(200, 55), Run(200),
            Arc(90, -60), Run(150), Arc(60, 130),
            FILL,
            Arc(260, -30), Run(90), Arc(160, 60), Run(150), Arc(150, 80), Run(100),
        }),
    },
    -- About 3.0 km: the short, technical one. A 45 m hairpin is the slowest corner; quick esses
    -- into it and a long back straight out of it
    HARBOUR_PARK = {
        Id = "HARBOUR_PARK",
        Name = "Harbour Park",
        Kind = "Circuit",
        DefaultLaps = 4,
        Width = 13,
        KerbWidth = 1.5,
        RunOff = 22,
        Segments = Layout("HARBOUR_PARK", {
            Run(600),
            Arc(60, 85), Run(80), Arc(200, -25), Run(120), Arc(85, 120), FILL,
            Arc(70, -35), Run(30), Arc(70, 35), Run(150),
            Arc(45, 150), Run(120), Arc(130, -80), FILL,
            Arc(70, 110), Run(150),
        }),
    },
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

-- Bike circuits first; the original tight layouts stay for their records and saved challenges
TrackConfig.CIRCUIT_ORDER = table.freeze({ "VALLEY_GP", "COASTLINE_GP", "HARBOUR_PARK", "CLUB_CIRCUIT", "ROAD_COURSE", "SPEED_OVAL" })

function TrackConfig.Get(id: string): TrackTypes.TrackDefinition?
    return TrackConfig.Tracks[id]
end

return TrackConfig

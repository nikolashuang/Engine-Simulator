--!strict

-- Builds a track from its definition: segment start distances and map positions, then answers
-- "where am I" for a distance along it. Pure.

local TrackTypes = require("./TrackTypes")

type Track = TrackTypes.Track
type Segment = TrackTypes.Segment

local Track = {}

-- Position and heading after travelling `distance` into a segment
local function Advance(x: number, y: number, heading: number, radius: number?, turn: number, distance: number): (number, number, number)
    if not radius then
        return x + distance * math.cos(heading), y + distance * math.sin(heading), heading
    end
    local angle = distance / radius * turn
    local centreX = x - radius * turn * math.sin(heading)
    local centreY = y + radius * turn * math.cos(heading)
    local newHeading = heading + angle
    return centreX + radius * turn * math.sin(newHeading), centreY - radius * turn * math.cos(newHeading), newHeading
end

function Track.Build(definition: TrackTypes.TrackDefinition): Track
    local segments: { Segment } = {}
    local start = 0
    local x, y, heading = 0, 0, 0
    for _, item in definition.Segments do
        assert(item.Length > 0, `{definition.Id}: segment length must be positive`)
        assert(item.Radius == nil or item.Radius > 0, `{definition.Id}: radius must be positive`)
        local turn = item.Turn or 1
        table.insert(segments, { Start = start, Length = item.Length, Radius = item.Radius, Turn = turn, X = x, Y = y, Heading = heading })
        x, y, heading = Advance(x, y, heading, item.Radius, turn, item.Length)
        start += item.Length
    end
    return {
        Id = definition.Id,
        Name = definition.Name,
        Kind = definition.Kind,
        DefaultLaps = definition.DefaultLaps,
        Length = start,
        Segments = segments,
        ClosureError = if definition.Kind == "Circuit" then math.sqrt(x * x + y * y) else 0,
    }
end

-- Distance on the current lap (circuits wrap; straights clamp)
function Track.GetLapDistance(track: Track, distance: number): number
    if track.Kind == "Circuit" then return distance % track.Length end
    return math.clamp(distance, 0, track.Length)
end

function Track.GetSegment(track: Track, distance: number): Segment
    local lapDistance = Track.GetLapDistance(track, distance)
    local segments = track.Segments
    local low, high = 1, #segments
    while low < high do
        local middle = (low + high + 1) // 2
        if segments[middle].Start <= lapDistance then low = middle else high = middle - 1 end
    end
    return segments[low]
end

function Track.GetRadius(track: Track, distance: number): number?
    return Track.GetSegment(track, distance).Radius
end

-- Map position (m) and heading (rad) at a distance along the track
function Track.GetPosition(track: Track, distance: number): (number, number, number)
    local segment = Track.GetSegment(track, distance)
    local into = Track.GetLapDistance(track, distance) - segment.Start
    return Advance(segment.X, segment.Y, segment.Heading, segment.Radius, segment.Turn, into)
end

return Track

--!strict

-- Builds a track from its definition: segment start distances and map positions, then answers
-- "where am I" for a distance along it, and the other way round for a point on the map (live
-- riding): distance along the lap, offset from the centreline and the surface under it. Pure.

local TrackTypes = require("./TrackTypes")

type Track = TrackTypes.Track
type Segment = TrackTypes.Segment
type TrackPoint = TrackTypes.TrackPoint

local Track = {}

Track.DEFAULT_WIDTH = 12 -- m
Track.DEFAULT_KERB = 1 -- m
Track.DEFAULT_RUN_OFF = 15 -- m
Track.HINT_SLACK = 30 -- m a projection may jump from its hint before the jump costs anything
Track.HINT_WEIGHT = 0.1 -- m of distance from the centreline that each metre of jump past the slack is worth

-- Grip and drag of each surface (estimates: wet grass and loose gravel give about half the grip of
-- tarmac, and gravel traps are made to sink and slow)
Track.SURFACES = table.freeze({
    Tarmac = table.freeze({ Friction = 1, Drag = 0 }),
    Kerb = table.freeze({ Friction = 0.9, Drag = 0.005 }),
    Grass = table.freeze({ Friction = 0.5, Drag = 0.04 }),
    Gravel = table.freeze({ Friction = 0.45, Drag = 0.2 }),
    Barrier = table.freeze({ Friction = 0.45, Drag = 0.2 }),
} :: { [string]: TrackTypes.Surface })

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
        Width = definition.Width or Track.DEFAULT_WIDTH,
        KerbWidth = definition.KerbWidth or Track.DEFAULT_KERB,
        RunOff = definition.RunOff or Track.DEFAULT_RUN_OFF,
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

-- Nearest point of one segment's centreline: distance into it (clamped), offset (positive left)
-- and how far the point is from that centreline point
local function ProjectOnSegment(segment: Segment, x: number, y: number): (number, number, number)
    local heading = segment.Heading
    local radius = segment.Radius
    if not radius then
        local dx, dy = x - segment.X, y - segment.Y
        local along = dx * math.cos(heading) + dy * math.sin(heading)
        local offset = -dx * math.sin(heading) + dy * math.cos(heading)
        local clamped = math.clamp(along, 0, segment.Length)
        return clamped, offset, math.sqrt((along - clamped) ^ 2 + offset * offset)
    end

    local turn = segment.Turn
    local centreX = segment.X - radius * turn * math.sin(heading)
    local centreY = segment.Y + radius * turn * math.cos(heading)
    local dx, dy = x - centreX, y - centreY
    local distanceFromCentre = math.sqrt(dx * dx + dy * dy)
    local startAngle = math.atan2(segment.Y - centreY, segment.X - centreX)
    local swept = (math.atan2(dy, dx) - startAngle) * turn
    -- Into [-pi, pi) around the start so a point just before the segment reads as negative
    swept = (swept + math.pi) % (2 * math.pi) - math.pi
    local span = segment.Length / radius
    -- Past the end: measure from whichever end is nearer in angle
    if swept < 0 and -swept > (2 * math.pi - span) / 2 then swept += 2 * math.pi end
    local clampedAngle = math.clamp(swept, 0, span)
    local offset = turn * (radius - distanceFromCentre)
    if clampedAngle == swept then return swept * radius, offset, math.abs(offset) end
    local endX, endY = Advance(segment.X, segment.Y, heading, radius, turn, clampedAngle * radius)
    return clampedAngle * radius, offset, math.sqrt((x - endX) ^ 2 + (y - endY) ^ 2)
end

-- Where a map point is on the track. hint (m along the lap, from the last step) keeps the answer
-- on the same stretch where two parts of the track pass close to each other.
function Track.Project(track: Track, x: number, y: number, hint: number?): TrackPoint
    local best: Segment = track.Segments[1]
    local bestInto, bestOffset, bestScore = 0, 0, math.huge
    for _, segment in track.Segments do
        local into, offset, away = ProjectOnSegment(segment, x, y)
        local score = away
        if hint then
            local jump = math.abs(segment.Start + into - Track.GetLapDistance(track, hint))
            if track.Kind == "Circuit" then jump = math.min(jump, track.Length - jump) end
            score += math.max(jump - Track.HINT_SLACK, 0) * Track.HINT_WEIGHT
        end
        if score < bestScore then
            best, bestInto, bestOffset, bestScore = segment, into, offset, score
        end
    end
    local heading = best.Heading + (if best.Radius then bestInto / best.Radius * best.Turn else 0)
    return { Distance = best.Start + bestInto, Offset = bestOffset, Heading = heading, Segment = best }
end

-- The surface at an offset from the centreline of a segment. Gravel traps sit on the outside of
-- corners, grass everywhere else; the barrier is RunOff beyond the road edge.
function Track.GetSurface(track: Track, segment: Segment, offset: number): TrackTypes.SurfaceKind
    local fromEdge = math.abs(offset) - track.Width / 2
    if fromEdge <= 0 then return "Tarmac" end
    if fromEdge <= track.KerbWidth then return "Kerb" end
    if fromEdge >= track.RunOff then return "Barrier" end
    local outside = segment.Radius ~= nil and offset * segment.Turn < 0
    return if outside then "Gravel" else "Grass"
end

-- Map point at a distance along the track and an offset (positive left), with the heading there
function Track.GetPoint(track: Track, distance: number, offset: number): (number, number, number)
    local x, y, heading = Track.GetPosition(track, distance)
    return x - math.sin(heading) * offset, y + math.cos(heading) * offset, heading
end

return Track

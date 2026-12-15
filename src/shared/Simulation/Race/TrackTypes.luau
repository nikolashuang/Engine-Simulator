--!strict

-- Tracks for circuit events (Phase 13). A track is a centreline of straights and constant-radius
-- arcs; the vehicle model is one-dimensional along it, so only length and radius matter for the
-- physics. Turn direction is only used to draw the map.

export type SegmentDefinition = {
    Length: number, -- m along the centreline
    Radius: number?, -- m; nil = straight
    Turn: number?, -- +1 left, -1 right (drawing only)
}

export type TrackDefinition = {
    Id: string,
    Name: string,
    Kind: "Circuit" | "Straight", -- A circuit is a closed loop
    DefaultLaps: number,
    Segments: { SegmentDefinition },
}

export type Segment = {
    Start: number, -- m from the start line
    Length: number,
    Radius: number?,
    Turn: number,
    -- Map position and heading at the start of the segment
    X: number,
    Y: number,
    Heading: number, -- rad, 0 = +X
}

export type Track = {
    Id: string,
    Name: string,
    Kind: "Circuit" | "Straight",
    DefaultLaps: number,
    Length: number, -- m, one lap
    Segments: { Segment },
    ClosureError: number, -- m between the end and the start of the drawn loop
}

return {}

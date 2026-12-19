--!strict

-- Tracks for circuit events (Phase 13). A track is a centreline of straights and constant-radius
-- arcs. The AI and the 1D races only use length and radius; live riding moves on the map plane,
-- so it also uses the turn direction, the road width and the run-off beyond it.

export type SegmentDefinition = {
    Length: number, -- m along the centreline
    Radius: number?, -- m; nil = straight
    Turn: number?, -- +1 left, -1 right
}

export type TrackDefinition = {
    Id: string,
    Name: string,
    Kind: "Circuit" | "Straight", -- A circuit is a closed loop
    DefaultLaps: number,
    Segments: { SegmentDefinition },
    Width: number?, -- m of tarmac, edge to edge (default Track.DEFAULT_WIDTH)
    KerbWidth: number?, -- m of kerb on each side (default Track.DEFAULT_KERB)
    RunOff: number?, -- m from the road edge out to the barrier (default Track.DEFAULT_RUN_OFF)
}

export type SurfaceKind = "Tarmac" | "Kerb" | "Grass" | "Gravel" | "Barrier"

export type Surface = {
    Friction: number, -- Multiplies tyre friction
    Drag: number, -- Extra rolling resistance coefficient (sinks in)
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
    Width: number, -- m of tarmac
    KerbWidth: number, -- m each side
    RunOff: number, -- m from the road edge to the barrier
}

-- Where a point on the map is relative to the track
export type TrackPoint = {
    Distance: number, -- m along the lap to the nearest centreline point
    Offset: number, -- m from the centreline, positive to the left
    Heading: number, -- rad, the centreline's heading there
    Segment: Segment,
}

return {}

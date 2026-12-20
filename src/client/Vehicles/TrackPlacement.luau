--!strict

-- Where each track model sits in the world and how wide its driving area is. Track models are
-- built in Blender in the simulator's map frame (metres, +X east, +Y north, start line at the
-- origin heading +X) and imported at 1 m = 1 stud, then scaled by STUDS_PER_METER and placed with
-- their Anchor at Origin. Map (x, y) becomes world Origin + (x, 0, -y) studs.

local TrackPlacement = {}

TrackPlacement.STUDS_PER_METER = 1 / 0.28
TrackPlacement.FOLDER = "Tracks" -- Workspace folder the track models live in

export type Placement = {
    ModelName: string, -- Child of Workspace.Tracks
    Origin: Vector3, -- World position of the start line, studs
    HalfWidth: number, -- m either side of the centreline the lane may move
    LaneBase: number, -- m to the right of the centreline that lane 0 sits on (drag lanes)
    RoadWidth: number, -- m, for the placeholder road
}

-- Circuits are spread out so none overlaps another or the bench area around the world origin
TrackPlacement.Tracks = table.freeze({
    CLUB_CIRCUIT = table.freeze({ ModelName = "CLUB_CIRCUIT", Origin = Vector3.new(1500, 0, -600), HalfWidth = 4.5, LaneBase = 0, RoadWidth = 12 }),
    ROAD_COURSE = table.freeze({ ModelName = "ROAD_COURSE", Origin = Vector3.new(1500, 0, -3800), HalfWidth = 5.5, LaneBase = 0, RoadWidth = 14 }),
    VALLEY_GP = table.freeze({ ModelName = "VALLEY_GP", Origin = Vector3.new(2500, 0, -8000), HalfWidth = 7, LaneBase = 0, RoadWidth = 15 }),
    COASTLINE_GP = table.freeze({ ModelName = "COASTLINE_GP", Origin = Vector3.new(8000, 0, -3000), HalfWidth = 7, LaneBase = 0, RoadWidth = 15 }),
    HARBOUR_PARK = table.freeze({ ModelName = "HARBOUR_PARK", Origin = Vector3.new(9000, 0, -8000), HalfWidth = 6, LaneBase = 0, RoadWidth = 13 }),
    SPEED_OVAL = table.freeze({ ModelName = "SPEED_OVAL", Origin = Vector3.new(6200, 0, -600), HalfWidth = 6.5, LaneBase = 0, RoadWidth = 16 }),
    TOP_SPEED_STRAIGHT = table.freeze({ ModelName = "TOP_SPEED_STRAIGHT", Origin = Vector3.new(-1500, 0, 3000), HalfWidth = 6.5, LaneBase = 0, RoadWidth = 16 }),
    -- Same place as DragController's strip, so its playback and live passes share one model
    DRAG_STRIP = table.freeze({ ModelName = "DRAG_STRIP", Origin = Vector3.new(-200, 0, 300), HalfWidth = 1.2, LaneBase = -2.24, RoadWidth = 9 }),
} :: { [string]: Placement })

-- Which placement a live mode uses
function TrackPlacement.ForMode(mode: string, trackId: string): Placement?
    if mode == "Drag" then return TrackPlacement.Tracks.DRAG_STRIP end
    if mode == "TopSpeed" then return TrackPlacement.Tracks.TOP_SPEED_STRAIGHT end
    return TrackPlacement.Tracks[trackId]
end

-- Map point (m) to world (studs) on a placement
function TrackPlacement.ToWorld(placement: Placement, x: number, y: number, height: number?): Vector3
    local scale = TrackPlacement.STUDS_PER_METER
    return placement.Origin + Vector3.new(x * scale, (height or 0) * scale, -y * scale)
end

-- World frame for a vehicle on the map, facing along heading (rad, 0 = +X, counter-clockwise)
function TrackPlacement.ToFrame(placement: Placement, x: number, y: number, heading: number): CFrame
    local position = TrackPlacement.ToWorld(placement, x, y)
    local forward = Vector3.new(math.cos(heading), 0, -math.sin(heading))
    return CFrame.lookAt(position, position + forward)
end

return TrackPlacement

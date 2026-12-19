--!strict

-- Poses a built motorcycle (VehicleModelBuilder) from live riding: position and heading on the
-- track, lean about the tyres' contact line, pitch and heave on the fork and shock, wheelies and
-- stoppies about the wheel left on the ground, and each wheel spinning at its own speed. The
-- chassis mesh is one piece, so the forks do not slide or steer; the body moves over the wheels.

local VehicleModelBuilder = require(script.Parent.VehicleModelBuilder)

export type Pose = {
    Lean: number, -- rad, positive left
    Pitch: number, -- rad on the suspension, nose down
    Wheelie: number, -- rad, front up positive, rear up negative
    FrontTravel: number, -- m of fork compression
    RearTravel: number, -- m of shock compression
    FrontSpin: number, -- rad/s
    RearSpin: number,
}

local BikePose = {}

BikePose.STATIC_TRAVEL = 0.03 -- m of sag the meshes are modelled at (estimate): travel above it lowers the body

-- frame: world frame on the ground under the bike, facing its heading (TrackPlacement.ToFrame).
-- dt: s since the last call, for the wheel spin.
function BikePose.Place(vehicle: VehicleModelBuilder.BuiltVehicle, frame: CFrame, pose: Pose, dt: number)
    local scale = VehicleModelBuilder.STUDS_PER_METER
    local front, rear
    for _, wheel in vehicle.Wheels do
        if wheel.Part.Name == "WheelF" then front = wheel else rear = wheel end
    end

    -- Lean about the line along the ground (the model faces -Z, so a left lean turns about +Z)
    local leaned = frame * CFrame.Angles(0, 0, pose.Lean)

    -- Wheelie about the rear contact patch, stoppie about the front one
    if pose.Wheelie > 0 and rear then
        local pivot = CFrame.new(0, 0, rear.Position.Z)
        leaned = leaned * pivot * CFrame.Angles(pose.Wheelie, 0, 0) * pivot:Inverse()
    elseif pose.Wheelie < 0 and front then
        local pivot = CFrame.new(0, 0, front.Position.Z)
        leaned = leaned * pivot * CFrame.Angles(pose.Wheelie, 0, 0) * pivot:Inverse()
    end

    -- Body on the springs: heave from the mean travel, nose down from the pitch
    local heave = ((pose.FrontTravel + pose.RearTravel) / 2 - BikePose.STATIC_TRAVEL) * scale
    local body = leaned * CFrame.new(0, -heave, 0) * CFrame.Angles(-pose.Pitch, 0, 0)
    vehicle.Model:PivotTo(body)

    for _, wheel in vehicle.Wheels do
        local spin = if wheel == front then pose.FrontSpin else pose.RearSpin
        wheel.Spin = (wheel.Spin + spin * dt) % (2 * math.pi)
        -- Rolling forward (-Z) carries the top of the wheel forward: a negative turn about the axle (+X)
        wheel.Part:PivotTo(leaned * CFrame.new(wheel.Position) * CFrame.Angles(-wheel.Spin, 0, 0) * wheel.Outward)
    end
end

return BikePose

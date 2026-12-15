--!strict

-- Builds a 3D vehicle from its part ids: chassis shell, tyres and rims on the chassis mounts, and
-- the aero kit made for that chassis. Meshes come from ReplicatedStorage.VehicleAssets (imported
-- from art/export, see art/blender/README); when a part is missing there a plain stand-in is used,
-- so live driving works before the meshes are in the place.
--
-- VehicleAssets layout (every model's pivot is its Blender origin):
--   Chassis/<CHASSIS_ID>            origin on the ground between the axles, facing -Z
--   Tyres/<TYRE_ID>                 car tyre, axle along X, centred on the wheel
--   Tyres/<TYRE_ID>_F, _R           motorcycle tyres
--   Rims/<RIM_ID> (or _F, _R)       rims, same frame as the tyres
--   Aero/<AERO_ID>@<CHASSIS_ID>     aero kit for one chassis, chassis frame

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local VehicleModelConfig = require(script.Parent.VehicleModelConfig)

local VehicleModelBuilder = {}

VehicleModelBuilder.ASSETS_FOLDER = "VehicleAssets"
VehicleModelBuilder.STUDS_PER_METER = 1 / 0.28

export type VehicleParts = {
    Chassis: string,
    Tyres: string,
    Suspension: string,
    Aero: string,
}

export type BuiltVehicle = {
    Model: Model,
    Root: BasePart, -- Pivot: on the ground between the axles, facing -Z
    Wheels: { { Part: Model, Position: Vector3, Outward: CFrame, Radius: number, Spin: number } },
}

-- Chassis without their own meshes yet use the nearest shell
local CHASSIS_STAND_IN = {
    CHASSIS_SUPERBIKE = "CHASSIS_SUPERSPORT",
}

local STAND_IN_COLORS = {
    Body = Color3.fromRGB(200, 70, 50),
    Tyre = Color3.fromRGB(25, 25, 28),
}

local function Assets(): Instance?
    return ReplicatedStorage:FindFirstChild(VehicleModelBuilder.ASSETS_FOLDER)
end

local function FindAsset(group: string, name: string): Model?
    local assets = Assets()
    local folder = assets and assets:FindFirstChild(group)
    local found = folder and folder:FindFirstChild(name)
    return if found and found:IsA("Model") then found else nil
end

-- Blender chassis frame (m, +X right, +Y forward, +Z up) to the model's frame (studs, forward -Z)
local function MountOffset(mount: Vector3): Vector3
    local scale = VehicleModelBuilder.STUDS_PER_METER
    return Vector3.new(mount.X, mount.Z, -mount.Y) * scale
end

local function Anchor(model: Instance)
    for _, item in model:GetDescendants() do
        if item:IsA("BasePart") then
            item.Anchored = true
            item.CanCollide = false
            item.CanQuery = false
            item.CanTouch = false
        end
    end
end

local function StandInPart(name: string, size: Vector3, color: Color3, shape: Enum.PartType?): Part
    local part = Instance.new("Part")
    part.Name = name
    part.Size = size
    part.Color = color
    part.Material = Enum.Material.SmoothPlastic
    part.TopSurface = Enum.SurfaceType.Smooth
    part.BottomSurface = Enum.SurfaceType.Smooth
    if shape then part.Shape = shape end
    return part
end

local function IsMotorcycle(chassisId: string): boolean
    return VehicleModelConfig.Mounts[chassisId] ~= nil and VehicleModelConfig.Mounts[chassisId].WheelF ~= nil
        or chassisId == "CHASSIS_SUPERBIKE"
end

local function StandInBody(motorcycle: boolean): Model
    local scale = VehicleModelBuilder.STUDS_PER_METER
    local model = Instance.new("Model")
    local size = if motorcycle then Vector3.new(0.35, 0.6, 1.5) else Vector3.new(1.7, 0.8, 3.9)
    local body = StandInPart("Body", size * scale, STAND_IN_COLORS.Body)
    body.CFrame = CFrame.new(0, (if motorcycle then 0.75 else 0.75) * scale, 0)
    body.Parent = model
    model.PrimaryPart = body
    model:PivotTo(CFrame.new())
    model.WorldPivot = CFrame.new()
    return model
end

local function StandInWheel(radius: number, width: number): Part
    local scale = VehicleModelBuilder.STUDS_PER_METER
    -- A cylinder's axis is its X axis, which is already the axle
    return StandInPart("Wheel", Vector3.new(width, radius * 2, radius * 2) * scale, STAND_IN_COLORS.Tyre, Enum.PartType.Cylinder)
end

-- Every mesh of a wheel (tyre and rim) in one model, pivot on the axle
local function BuildWheel(tyreId: string, rimId: string, suffix: string, radius: number): Model
    local wheel = Instance.new("Model")
    wheel.Name = "Wheel"
    local tyre = FindAsset("Tyres", tyreId .. suffix)
    local rim = FindAsset("Rims", rimId .. suffix) or FindAsset("Rims", rimId)
    if tyre then
        local copy = tyre:Clone()
        copy:PivotTo(CFrame.new())
        copy.Parent = wheel
    else
        local tyreSizes = VehicleModelConfig.Tyres[tyreId]
        local width = if tyreSizes then (if suffix == "_F" and tyreSizes.FrontWidth then tyreSizes.FrontWidth else tyreSizes.Width) else 0.2
        StandInWheel(radius, width).Parent = wheel
    end
    if rim then
        local copy = rim:Clone()
        copy:PivotTo(CFrame.new())
        copy.Parent = wheel
    end
    wheel.WorldPivot = CFrame.new()
    return wheel
end

-- Builds the vehicle at the origin. rimId nil = the chassis's default rims.
function VehicleModelBuilder.Build(parts: VehicleParts, rimId: string?, name: string?): BuiltVehicle
    local chassisId = parts.Chassis
    local shellId = CHASSIS_STAND_IN[chassisId] or chassisId
    local motorcycle = IsMotorcycle(chassisId)
    local mounts = VehicleModelConfig.Mounts[shellId]
        or (if motorcycle then VehicleModelConfig.Mounts.CHASSIS_SUPERSPORT else VehicleModelConfig.Mounts.CHASSIS_HATCH_FWD)
    local rims = rimId or VehicleModelConfig.DefaultRims[shellId] or (if motorcycle then "RIM_BIKE_SPLIT" else "RIM_CAR_SPOKE5")

    local model = Instance.new("Model")
    model.Name = name or "Vehicle"

    local root = StandInPart("Root", Vector3.new(0.2, 0.2, 0.2), STAND_IN_COLORS.Body)
    root.Transparency = 1
    root.CFrame = CFrame.new()
    root.Parent = model
    model.PrimaryPart = root

    local shell = FindAsset("Chassis", shellId)
    local body = if shell then shell:Clone() else StandInBody(motorcycle)
    body.Name = "Chassis"
    body:PivotTo(CFrame.new())
    body.Parent = model

    if parts.Aero and not string.find(parts.Aero, "NONE", 1, true) then
        local aero = FindAsset("Aero", `{parts.Aero}@{shellId}`)
        if aero then
            local copy = aero:Clone()
            copy.Name = "Aero"
            copy:PivotTo(CFrame.new())
            copy.Parent = model
        end
    end

    local wheels = {}
    for mountName, mount in mounts do
        local suffix = if motorcycle then (if mountName == "WheelF" then "_F" else "_R") else ""
        local radius = mount.Z
        local wheel = BuildWheel(parts.Tyres, rims, suffix, radius)
        wheel.Name = mountName
        -- Rims face outwards: left-side wheels turn round
        local left = mount.X < 0
        local position = MountOffset(mount)
        local outward = if left then CFrame.Angles(0, math.pi, 0) else CFrame.new()
        wheel:PivotTo(CFrame.new(position) * outward)
        wheel.Parent = model
        table.insert(wheels, { Part = wheel, Position = position, Outward = outward, Radius = radius, Spin = 0 })
    end

    Anchor(model)
    model.WorldPivot = CFrame.new()
    return { Model = model, Root = root, Wheels = wheels }
end

-- Moves the whole vehicle and turns its wheels for the distance (m) covered since the last call
function VehicleModelBuilder.Place(vehicle: BuiltVehicle, frame: CFrame, travelled: number)
    vehicle.Model:PivotTo(frame)
    for _, wheel in vehicle.Wheels do
        wheel.Spin = (wheel.Spin + travelled / math.max(wheel.Radius, 0.05)) % (2 * math.pi)
        -- Rolling forward (-Z) carries the top of the wheel forward: a negative turn about the axle (+X)
        wheel.Part:PivotTo(frame * CFrame.new(wheel.Position) * CFrame.Angles(-wheel.Spin, 0, 0) * wheel.Outward)
    end
end

return VehicleModelBuilder

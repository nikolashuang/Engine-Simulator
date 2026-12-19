--!strict

-- Builds a 3D motorcycle engine from its part ids and turns it over: one mesh model per catalogue
-- part, from ReplicatedStorage.EngineAssets (imported from art/export/engines, made by
-- art/blender/revforge_engine.py). Parts without meshes are left out; with no block mesh the engine
-- gets a plain stand-in block, so a bench still shows something before the meshes are imported.
--
-- EngineAssets layout (every model's pivot is its Blender origin, scaled to studs at import):
--   <Category>/<PART_ID>       static parts and the crank, engine frame, origin on the crank axis
--   Pistons/<PST_ID>           one piston, pivot on the wrist pin, cylinder axis up
--   ConnectingRods/<ROD_ID>    one rod, pivot on the big end, pointing up
-- Engine frame in Roblox: +X along the crank (the bike's right), +Y up, forward -Z.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ComponentRegistry = require(Shared.Components.ComponentRegistry)
local EngineTypes = require(Shared.Simulation.Engine.EngineTypes)

local EngineModelConfig = require(script.Parent.EngineModelConfig)

local EngineModelBuilder = {}

EngineModelBuilder.ASSETS_FOLDER = "EngineAssets"
EngineModelBuilder.STUDS_PER_METER = 1 / 0.28

type AssemblyParts = EngineTypes.AssemblyParts

export type Cylinder = {
    Piston: Model?,
    Rod: Model?,
    X: number, -- m along the crank
    Axis: Vector3, -- unit, Blender engine frame
    AxisAngle: number, -- rad from +Z toward +Y
    PinAngle: number, -- rad, this cylinder's crank pin relative to pin 1
}

export type BuiltEngine = {
    Model: Model,
    Static: { PVInstance }, -- block, head, cams, intake, exhaust, clutch

    Rotating: { Model }, -- crank and alternator rotor
    Cylinders: { Cylinder },
    Throw: number, -- m
    RodLength: number, -- m
    CrankExportAngle: number, -- rad, where pin 1 points in the crank mesh
    Scale: number, -- studs per metre in this model
}

local STATIC_SLOTS = { "Block", "CylinderHead", "Camshaft", "Intake", "Exhaust", "Turbo" }
local ROTOR_PREFIX = "Rotor" -- Flywheel pieces that turn with the crank; the clutch basket stays put

local STAND_IN_COLOR = Color3.fromRGB(60, 62, 66)

local function FindAsset(category: string, id: string): Model?
    local assets = ReplicatedStorage:FindFirstChild(EngineModelBuilder.ASSETS_FOLDER)
    local folder = assets and assets:FindFirstChild(category)
    local found = folder and folder:FindFirstChild(id)
    return if found and found:IsA("Model") then found else nil
end

-- Blender engine frame (m, +Z up, +Y forward) to Roblox (+Y up, forward -Z)
local function ToRoblox(vector: Vector3): Vector3
    return Vector3.new(vector.X, vector.Z, -vector.Y)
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

local function Place(asset: Model, size: number, parent: Instance): Model
    local copy = asset:Clone()
    copy:PivotTo(CFrame.new())
    if size ~= 1 then copy:ScaleTo(size) end
    copy.Parent = parent
    return copy
end

local function StandInBlock(scale: number): Part
    local part = Instance.new("Part")
    part.Name = "StandInBlock"
    part.Size = Vector3.new(0.40, 0.42, 0.45) * scale
    part.CFrame = CFrame.new(0, 0.10 * scale, 0)
    part.PivotOffset = CFrame.new(0, -0.10 * scale, 0)
    part.Color = STAND_IN_COLOR
    part.Material = Enum.Material.Metal
    part.TopSurface = Enum.SurfaceType.Smooth
    part.BottomSurface = Enum.SurfaceType.Smooth
    return part
end

-- Slider-crank for one cylinder, in the plane across the crank. Angles are measured from +Z toward
-- +Y. Returns the wrist pin's distance from the crank axis along the cylinder, then the big end's
-- offset along and across the cylinder axis.
function EngineModelBuilder.SliderCrank(throw: number, rodLength: number, axisAngle: number, pinAngle: number): (number, number, number)
    local relative = pinAngle - axisAngle
    local along = throw * math.cos(relative)
    local across = throw * math.sin(relative)
    local distance = along + math.sqrt(math.max(rodLength * rodLength - across * across, 0))
    return distance, along, across
end

-- Builds the engine at the origin. size scales the whole model (1 = true size).
function EngineModelBuilder.Build(parts: AssemblyParts, size: number?, registry: any?): BuiltEngine?
    local catalogue = registry or ComponentRegistry.Default
    local crank = ComponentRegistry.GetCrankshaft(catalogue, parts.Crankshaft)
    local rods = ComponentRegistry.GetConnectingRods(catalogue, parts.ConnectingRods)
    local blockInfo = EngineModelConfig.Parts[parts.Block]
    local family = blockInfo and EngineModelConfig.Families[blockInfo.Family]
    if not crank or not rods or not family then return nil end

    local scaleFactor = size or 1
    local scale = EngineModelBuilder.STUDS_PER_METER * scaleFactor
    local model = Instance.new("Model")
    model.Name = "Engine"

    local static: { PVInstance } = {}
    for _, slot in STATIC_SLOTS do
        local id = (parts :: any)[slot]
        local asset = id and FindAsset(slot, id)
        if asset then
            local copy = Place(asset, scaleFactor, model)
            copy.Name = slot
            table.insert(static, copy)
        elseif slot == "Block" then
            local standIn = StandInBlock(scale)
            standIn.Parent = model
            table.insert(static, standIn)
        end
    end

    local rotating = {}
    local crankAsset = FindAsset("Crankshaft", parts.Crankshaft)
    if crankAsset then
        table.insert(rotating, Place(crankAsset, scaleFactor, model))
    end
    local flywheelAsset = FindAsset("Flywheel", parts.Flywheel)
    if flywheelAsset then
        local flywheel = Place(flywheelAsset, scaleFactor, model)
        flywheel.Name = "Flywheel"
        local rotor = Instance.new("Model")
        rotor.Name = "Rotor"
        for _, piece in flywheel:GetChildren() do
            if string.sub(piece.Name, 1, #ROTOR_PREFIX) == ROTOR_PREFIX then piece.Parent = rotor end
        end
        rotor.WorldPivot = CFrame.new()
        rotor.Parent = model
        table.insert(rotating, rotor)
        table.insert(static, flywheel)
    end

    local pistonAsset = FindAsset("Pistons", parts.Pistons)
    local rodAsset = FindAsset("ConnectingRods", parts.ConnectingRods)
    local cylinders = {}
    for index, frame in family.Cylinders do
        local pin = crank.PinAngles[index] or 0
        table.insert(cylinders, {
            Piston = if pistonAsset then Place(pistonAsset, scaleFactor, model) else nil,
            Rod = if rodAsset then Place(rodAsset, scaleFactor, model) else nil,
            X = frame.X,
            Axis = frame.Axis,
            AxisAngle = math.atan2(frame.Axis.Y, frame.Axis.Z),
            PinAngle = math.rad(pin - crank.PinAngles[1]),
        })
    end

    Anchor(model)
    model.WorldPivot = CFrame.new()
    local engine: BuiltEngine = {
        Model = model,
        Static = static,
        Rotating = rotating,
        Cylinders = cylinders,
        Throw = crank.Stroke / 2,
        RodLength = rods.Length,
        CrankExportAngle = math.rad(family.CrankExportAngle),
        Scale = scale,
    }
    EngineModelBuilder.Pose(engine, model:GetPivot(), 0)
    return engine
end

-- Puts the engine at frame with the crank turned to crankAngle (rad; 0 = cylinder 1 at top dead centre)
function EngineModelBuilder.Pose(engine: BuiltEngine, frame: CFrame, crankAngle: number)
    engine.Model.WorldPivot = frame
    for _, part in engine.Static do
        part:PivotTo(frame)
    end
    local first = engine.Cylinders[1]
    local pinOne = (if first then first.AxisAngle else 0) + crankAngle

    -- A pin turning from +Z toward +Y is a negative turn about +X, in Blender and in Roblox alike
    local turn = CFrame.Angles(-(pinOne - engine.CrankExportAngle), 0, 0)
    for _, part in engine.Rotating do
        part:PivotTo(frame * turn)
    end

    local scale = engine.Scale
    for _, cylinder in engine.Cylinders do
        local axisAngle = cylinder.AxisAngle
        local distance, along, across = EngineModelBuilder.SliderCrank(engine.Throw, engine.RodLength, axisAngle, pinOne + cylinder.PinAngle)
        local axis = cylinder.Axis
        local acrossAxis = Vector3.new(0, math.cos(axisAngle), -math.sin(axisAngle))
        local base = Vector3.new(cylinder.X, 0, 0)
        local wrist = base + axis * distance
        local bigEnd = base + axis * along + acrossAxis * across
        if cylinder.Piston then
            cylinder.Piston:PivotTo(frame * CFrame.fromMatrix(ToRoblox(wrist) * scale, Vector3.xAxis, ToRoblox(axis)))
        end
        if cylinder.Rod then
            local up = ToRoblox((wrist - bigEnd).Unit)
            cylinder.Rod:PivotTo(frame * CFrame.fromMatrix(ToRoblox(bigEnd) * scale, Vector3.xAxis, up))
        end
    end
end

return EngineModelBuilder

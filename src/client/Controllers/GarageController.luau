--!strict

--[[
    Garage (Phase 11). Builds the player's vehicle from parts: chassis, tyres, suspension and aero,
    plus gearing. Shows what the build weighs, where the weight sits and anything wrong with it.
    The bench owns the vehicle and the engine; this controller only edits the assembly and shows
    the result the bench hands back (VehicleBuild runs there, with the engine that goes in).

    V opens and closes the garage.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local VehiclePartTypes = require(Shared.Simulation.Vehicle.VehiclePartTypes)
local VehicleBuild = require(Shared.Simulation.Vehicle.VehicleBuild)
local VehicleAssemblyConfig = require(Shared.Vehicle.VehicleAssemblyConfig)
local GearingConfig = require(Shared.Vehicle.GearingConfig)
local Widgets = require(script.Parent.Parent.UI.Widgets)

type VehicleAssembly = VehiclePartTypes.VehicleAssembly
type VehicleBuildResult = VehiclePartTypes.VehicleBuildResult

local COLORS = Widgets.COLORS
local Label = Widgets.Label
local Button = Widgets.Button
local Panel = Widgets.Panel

local DESIGN_SIZE = Vector2.new(900, 600)
local CATEGORY_TITLES = { Chassis = "Chassis", Tyres = "Tyres", Suspension = "Suspension", Aero = "Aero" }

local GarageController = {}

local gui: ScreenGui? = nil
local assembly: VehicleAssembly = VehicleAssemblyConfig.Presets.Supersport
local changeListener: ((VehicleAssembly) -> ())? = nil
local rowLabels: { [string]: TextLabel } = {}
local outcomeLabel: TextLabel? = nil
local derivedLabel: TextLabel? = nil
local issuesLabel: TextLabel? = nil
local presetLabel: TextLabel? = nil

local function KindOf(vehicle: VehicleAssembly): string
    local chassis = VehicleBuild.GetPart(vehicle.Parts.Chassis)
    return if chassis then (chassis :: any).Kind else "Motorcycle"
end

local function PartName(id: string): string
    local part = VehicleBuild.GetPart(id)
    return if part then part.Name else id
end

local function OptionName(list: { any }, id: string): string
    for _, option in list do
        if option.Id == id then return option.Name end
    end
    return id
end

local function Change(newAssembly: VehicleAssembly)
    assembly = newAssembly
    local listener = changeListener
    if listener then listener(newAssembly) end
end

-- Swapping to a chassis of the other kind also swaps every other part to that kind's first option
local function CyclePart(category: string, direction: number)
    local kind = KindOf(assembly)
    local options = VehicleBuild.GetOptions(category, if category == "Chassis" then nil else kind :: any)
    if #options == 0 then return end
    local current = 1
    for index, option in options do
        if option.Id == (assembly.Parts :: any)[category] then current = index end
    end
    local nextPart = options[(current - 1 + direction) % #options + 1]
    local updated = VehicleBuild.ReplacePart(assembly, category, nextPart.Id)

    local newKind = KindOf(updated)
    if newKind ~= kind then
        for _, other in VehicleBuild.CATEGORIES do
            if other == "Chassis" then continue end
            updated = VehicleBuild.ReplacePart(updated, other, VehicleBuild.GetOptions(other, newKind :: any)[1].Id)
        end
        local gearing = GearingConfig.ForKind(newKind)
        updated = VehicleBuild.WithGearing(updated, gearing.Gearsets[1].Id, gearing.FinalDrives[math.ceil(#gearing.FinalDrives / 2)].Id)
    end
    updated.Name = "Custom"
    Change(updated)
end

local function CycleGearing(field: "GearsetId" | "FinalDriveId", direction: number)
    local options = GearingConfig.ForKind(KindOf(assembly))
    local list: { any } = if field == "GearsetId" then options.Gearsets else options.FinalDrives
    local current = 1
    for index, option in list do
        if option.Id == (assembly :: any)[field] then current = index end
    end
    local nextId = list[(current - 1 + direction) % #list + 1].Id
    Change(if field == "GearsetId" then VehicleBuild.WithGearing(assembly, nextId) else VehicleBuild.WithGearing(assembly, nil, nextId))
end

local function CyclePreset(direction: number)
    local order = VehicleAssemblyConfig.PRESET_ORDER
    local current = table.find(order, assembly.Name) or 1
    Change((VehicleAssemblyConfig.Presets :: any)[order[(current - 1 + direction) % #order + 1]])
end

--RENDER--

-- Shows the bench's latest build of the vehicle with its engine
function GarageController.Render(vehicle: VehicleAssembly, result: VehicleBuildResult)
    assembly = vehicle
    for category, label in rowLabels do
        if category == "GearsetId" or category == "FinalDriveId" then continue end
        label.Text = PartName((vehicle.Parts :: any)[category])
    end
    local gearing = GearingConfig.ForKind(KindOf(vehicle))
    if rowLabels.GearsetId then rowLabels.GearsetId.Text = OptionName(gearing.Gearsets, vehicle.GearsetId) end
    if rowLabels.FinalDriveId then rowLabels.FinalDriveId.Text = OptionName(gearing.FinalDrives, vehicle.FinalDriveId) end
    if presetLabel then presetLabel.Text = `Vehicle: {vehicle.Name}` end

    if outcomeLabel then
        outcomeLabel.Text = result.Outcome
        outcomeLabel.TextColor3 = Widgets.OUTCOME_COLORS[result.Outcome]
    end
    local derived = result.Derived
    local built = result.Vehicle
    if derivedLabel then
        derivedLabel.Text = if derived and built then string.format(
            "Mass %.0f kg (engine %.0f kg)\nWeight %.0f%% front / %.0f%% rear, CG %.0f mm\nDrag area %.3f m², lift F/R %.2f / %.2f m²\nTyre grip μ %.2f, rolling resistance %.3f\n%s-wheel drive, clutch %.0f N·m",
            derived.TotalMass, derived.EngineMass, (1 - derived.RearFraction) * 100, derived.RearFraction * 100, derived.CgHeight * 1000,
            derived.DragArea, built.LiftAreaFront, built.LiftAreaRear, built.TireFriction, built.RollingResistance,
            if built.DrivenAxle == "Rear" then "Rear" else "Front", built.Drivetrain.ClutchMaxTorque
        ) else "This vehicle cannot be built with the bench engine."
    end
    if issuesLabel then
        local lines = {}
        for _, issue in result.Issues do
            table.insert(lines, `• {issue.Message}`)
        end
        issuesLabel.Text = if #lines > 0 then table.concat(lines, "\n") else "No problems."
    end
end

function GarageController.SetChangeListener(listener: ((VehicleAssembly) -> ())?)
    changeListener = listener
end

function GarageController.IsOpen(): boolean
    return gui ~= nil and (gui :: ScreenGui).Enabled
end

function GarageController.Toggle()
    if not gui then return end
    (gui :: ScreenGui).Enabled = not (gui :: ScreenGui).Enabled
end

--BUILD UI--

local function SmallButton(parent: Instance, text: string, position: UDim2, onActivated: () -> ())
    local button = Button(parent, text, COLORS.Track)
    button.TextSize = 13
    button.Size = UDim2.fromOffset(28, 26)
    button.Position = position
    button.Activated:Connect(onActivated)
end

local function Row(parent: Instance, order: number, caption: string, key: string, onStep: (number) -> ())
    local row = Instance.new("Frame")
    row.BackgroundTransparency = 1
    row.Size = UDim2.new(1, 0, 0, 26)
    row.LayoutOrder = order
    row.Parent = parent
    local title = Label(row, caption, 12, COLORS.Muted)
    title.Size = UDim2.new(0, 90, 1, 0)
    local value = Label(row, "", 13, COLORS.Text)
    value.Size = UDim2.new(1, -160, 1, 0)
    value.Position = UDim2.fromOffset(92, 0)
    value.TextTruncate = Enum.TextTruncate.AtEnd
    rowLabels[key] = value
    SmallButton(row, "<", UDim2.new(1, -60, 0, 0), function() onStep(-1) end)
    SmallButton(row, ">", UDim2.new(1, -28, 0, 0), function() onStep(1) end)
end

local function BuildGui(playerGui: PlayerGui)
    local screen = Instance.new("ScreenGui")
    screen.Name = "Garage"
    screen.ResetOnSpawn = false
    screen.IgnoreGuiInset = false
    screen.DisplayOrder = 12
    screen.Enabled = false
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local root = Widgets.ScaledRoot(screen, DESIGN_SIZE)
    root.BackgroundTransparency = 0

    local parts = Panel(root, "Parts", UDim2.fromOffset(12, 12), UDim2.fromOffset(470, 576))
    local title = Label(parts, "Garage", 22, COLORS.Text, Enum.Font.GothamBlack)
    title.LayoutOrder = 1
    local note = Label(parts, "Every part changes mass, weight distribution, grip or drag. The engine comes from the bench; the bench and lane A of the drag strip drive this vehicle.", 11, COLORS.Muted)
    note.TextWrapped = true
    note.Size = UDim2.new(1, 0, 0, 30)
    note.LayoutOrder = 2

    local presetRow = Instance.new("Frame")
    presetRow.BackgroundTransparency = 1
    presetRow.Size = UDim2.new(1, 0, 0, 26)
    presetRow.LayoutOrder = 3
    presetRow.Parent = parts
    local preset = Label(presetRow, "", 14, COLORS.Accent, Enum.Font.GothamBold)
    preset.Size = UDim2.new(1, -66, 1, 0)
    presetLabel = preset
    SmallButton(presetRow, "<", UDim2.new(1, -60, 0, 0), function() CyclePreset(-1) end)
    SmallButton(presetRow, ">", UDim2.new(1, -28, 0, 0), function() CyclePreset(1) end)

    for order, category in VehicleBuild.CATEGORIES do
        Row(parts, 10 + order, CATEGORY_TITLES[category], category, function(direction) CyclePart(category, direction) end)
    end
    Row(parts, 20, "Gearset", "GearsetId", function(direction) CycleGearing("GearsetId", direction) end)
    Row(parts, 21, "Final drive", "FinalDriveId", function(direction) CycleGearing("FinalDriveId", direction) end)

    local close = Button(parts, "Close  [V]", COLORS.Track)
    close.LayoutOrder = 30
    close.Activated:Connect(GarageController.Toggle)

    local info = Panel(root, "Build", UDim2.fromOffset(494, 12), UDim2.fromOffset(394, 576))
    local outcome = Label(info, "", 18, COLORS.Muted, Enum.Font.GothamBold)
    outcome.LayoutOrder = 1
    outcomeLabel = outcome
    local derived = Label(info, "", 13, COLORS.Text)
    derived.TextWrapped = true
    derived.TextYAlignment = Enum.TextYAlignment.Top
    derived.Size = UDim2.new(1, 0, 0, 110)
    derived.LayoutOrder = 2
    derivedLabel = derived
    local issues = Label(info, "", 12, COLORS.Accent)
    issues.TextWrapped = true
    issues.TextYAlignment = Enum.TextYAlignment.Top
    issues.Size = UDim2.new(1, 0, 0, 200)
    issues.LayoutOrder = 3
    issuesLabel = issues

    screen.Parent = playerGui
    gui = screen
end

local function OnGarageKey(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
    if inputState ~= Enum.UserInputState.Begin then return Enum.ContextActionResult.Pass end
    GarageController.Toggle()
    return Enum.ContextActionResult.Sink
end

local init = false
function GarageController.Init()
    if init then return end
    init = true

    BuildGui(Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui)
    ContextActionService:BindActionAtPriority("Garage", OnGarageKey, false, Enum.ContextActionPriority.High.Value + 2, Enum.KeyCode.V)
end

return GarageController

--!strict

--[[----------------------------------------------------------------------------------------

ENGINE TEST BENCH

Client-side, non-authoritative preview of the engine simulation for testing: pick a build
from parts, then ignition, starter, throttle and load in; RPM, torque, power, manifold
pressure and fuel flow out, plus a steady-state dyno sweep graph. Everything shown comes from
EngineAssembly, VehicleSimulator (which runs EngineSimulator) and EngineDyno; this controller only reads inputs and draws numbers.

The engine drives a test vehicle through a clutch and gearbox (VehicleSimulator). In neutral
the dyno load slider loads the engine directly, like a bench dyno.

Keys: I ignition, R (hold) starter, W (hold) full throttle, S (hold) brake, E shift up,
Q shift down, U speed units, T reset

]]------------------------------------------------------------------------------------------

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EngineDyno = require(Shared.Simulation.Engine.EngineDyno)
local EngineGeometry = require(Shared.Simulation.Engine.EngineGeometry)
local EngineWear = require(Shared.Simulation.Engine.EngineWear)
local EngineValidation = require(Shared.Simulation.Engine.EngineValidation)
local EngineAssembly = require(Shared.Simulation.Engine.EngineAssembly)
local EngineTypes = require(Shared.Simulation.Engine.EngineTypes)
local EngineCrank = require(Shared.Simulation.Engine.EngineCrank)
local ComponentRegistry = require(Shared.Components.ComponentRegistry)
local ComponentTypes = require(Shared.Components.ComponentTypes)
local AssemblyConfig = require(Shared.Engine.AssemblyConfig)
local VehicleSimulator = require(Shared.Simulation.Vehicle.VehicleSimulator)
local VehicleTypes = require(Shared.Simulation.Vehicle.VehicleTypes)
local GearingConfig = require(Shared.Vehicle.GearingConfig)
local VehicleAssemblyConfig = require(Shared.Vehicle.VehicleAssemblyConfig)
local VehiclePartTypes = require(Shared.Simulation.Vehicle.VehiclePartTypes)
local VehicleBuild = require(Shared.Simulation.Vehicle.VehicleBuild)
local Drivetrain = require(Shared.Simulation.Vehicle.Drivetrain)
local Units = require(Shared.Utilities.Units)
local DynoGraph = require(script.Parent.Parent.UI.DynoGraph)
local Tachometer = require(script.Parent.Parent.UI.Tachometer)
local Widgets = require(script.Parent.Parent.UI.Widgets)
local DynoController = require(script.Parent.DynoController)
local DragController = require(script.Parent.DragController)
local GarageController = require(script.Parent.GarageController)
local ProfileController = require(script.Parent.ProfileController)
local MotorsportController = require(script.Parent.MotorsportController)
local LiveRaceController = require(script.Parent.LiveRaceController)
local EngineAudio = require(script.Parent.Parent.Audio.EngineAudio)
local EngineSoundConfig = require(script.Parent.Parent.Audio.EngineSoundConfig)

local COLORS = Widgets.COLORS

local OUTCOME_COLORS: { [EngineTypes.AssemblyOutcome]: Color3 } = Widgets.OUTCOME_COLORS

local SLOT_TITLES: { [ComponentTypes.ComponentCategory]: string } = {
    Block = "Block",
    Crankshaft = "Crank",
    Pistons = "Pistons",
    ConnectingRods = "Rods",
    CylinderHead = "Head",
    Camshaft = "Cam",
    Intake = "Intake",
    Exhaust = "Exhaust",
    Flywheel = "Flywheel",
    Turbo = "Turbo",
}

local DESIGN_SIZE = Vector2.new(1480, 880)
local PRESETS_PER_ROW = 4
local PRESET_LABELS: { [string]: string } = {
    Sport300 = "300",
    Sport400 = "400 I4",
    Sport500 = "500",
    Sport650 = "650 I4",
    ParallelTwin = "689",
    Bike = "600",
    Supersport636 = "636",
    Supersport750 = "750",
    Triple660 = "660 I3",
    Triple = "765 I3",
    CP3 = "890 CP3",
    VTwin = "V2 955",
    LiterCP4 = "HS CP4",
    LiterI4 = "HS I4",
    LiterV4 = "HS V4",
    LiterV4S = "V4 1103",
    Supercharged = "HS SC",
}
local AMBIENT_PRESSURE = 101325 -- Pa, matches EngineSimulator.Environment
local REV_LIMIT_STEP = 100
local MAX_ISSUES_SHOWN = 4

local MAX_LOAD_TORQUE = 200 -- N*m, load slider range
local MIN_GAUGE_MAX_RPM = 9500
local TACHOMETER_SIZE = 240 -- px
local GAUGE_HEADROOM = 1.3 -- Gauge end as a multiple of mechanical max
local OVER_REV_MARGIN_RPM = 300 -- Above the limiter by more than this, the wheels are driving the engine
local LAUNCH_SPEED = 0.1 -- m/s, the launch timer starts once the vehicle moves faster than this

-- Speed units the player can pick; the simulation stays in m/s
local SPEED_UNITS = {
    { Name = "km/h", Convert = Units.MetersPerSecondToKilometersPerHour, LaunchTarget = Units.KilometersPerHourToMetersPerSecond(100), LaunchName = "0-100 km/h" },
    { Name = "mph", Convert = Units.MetersPerSecondToMilesPerHour, LaunchTarget = Units.MilesPerHourToMetersPerSecond(60), LaunchName = "0-60 mph" },
}
local KEY_THROTTLE_RATE = 4 -- Throttle travel per second when using W
local CLUTCH_PRESS_RATE = 8 -- Pedal travel per second while Shift is held
local CLUTCH_RELEASE_RATE = 2 -- Pedal travel per second after Shift is released (0.5 s to fully out)
local GEARBOX_NAMES = {
    Automatic = "Automatic (shifts itself)",
    Sequential = "Sequential (E/Q, auto clutch)",
    Manual = "Manual (Shift + E/Q, can stall)",
}

local EngineBenchController = {}

local registry = ComponentRegistry.Default
local currentAssembly: EngineTypes.EngineAssembly? = AssemblyConfig.Presets.Bike -- The game is motorcycles only: the bench starts on the 600
local config: EngineTypes.EngineConfiguration = EngineAssembly.Build(AssemblyConfig.Presets.Bike, registry).Config :: EngineTypes.EngineConfiguration
local vehicleAssembly: VehiclePartTypes.VehicleAssembly = VehicleAssemblyConfig.Presets.Supersport
local vehicle: VehicleTypes.VehicleConfiguration = VehicleBuild.Build(vehicleAssembly, currentAssembly, registry).Vehicle :: VehicleTypes.VehicleConfiguration
local vehicleProblem: string? = nil -- Why the chosen vehicle cannot take this engine (the last good one is kept)
local vehicleState = VehicleSimulator.NewState(config)
local state = vehicleState.Engine
local input = VehicleSimulator.NewInput()
local clutchKeyHeld = false
local clutchPedal: number? = nil -- nil = pedal up (automatic clutch, except in Manual)
local transmissionMode: VehicleTypes.TransmissionMode = "Sequential"

local gaugeMaxRpm = MIN_GAUGE_MAX_RPM
local speedUnitIndex = 1
local launchStartTime: number? = nil
local launchResult: number? = nil
local launchArmed = true
local engineVoice: EngineAudio.Voice? = nil
local buildListener: (() -> ())? = nil
local IDLE_MANIFOLD_FRACTION = 0.2 -- Manifold pressure / ambient heard as no load

local sliderThrottle = 0
local keyThrottleHeld = false
local keyThrottle = 0

local readouts: { [string]: TextLabel } = {}
local ignitionButton: TextButton? = nil
local starterButton: TextButton? = nil
local statusLabel: TextLabel? = nil
local rpmLabel: TextLabel? = nil
local rpmFill: Frame? = nil
local graph: DynoGraph.Graph? = nil
local tachometer: Tachometer.Dial? = nil
local peaksLabel: TextLabel? = nil
local titleLabel: TextLabel? = nil
local subtitleLabel: TextLabel? = nil
local gaugeFrame: Frame? = nil
local gaugeCaptionLabel: TextLabel? = nil
local gaugeTicks: { Frame } = {}
local speedLabel: TextLabel? = nil
local driveInfoLabel: TextLabel? = nil
local vehicleButton: TextButton? = nil
local unitsButton: TextButton? = nil
local gearboxButton: TextButton? = nil
local gearsetButton: TextButton? = nil
local finalDriveButton: TextButton? = nil
local gearChartLabel: TextLabel? = nil
local slotLabels: { [string]: TextLabel } = {}
local revLimitLabel: TextLabel? = nil
local outcomeLabel: TextLabel? = nil
local derivedLabel: TextLabel? = nil
local issuesLabel: TextLabel? = nil

--UI HELPERS--

local Corner = Widgets.Corner

local Label = Widgets.Label

local Button = Widgets.Button

local Panel = Widgets.Panel

-- Horizontal 0..1 slider. Returns a setter so keys can move it too.
local function Slider(parent: Instance, layoutOrder: number, title: string, format: (number) -> string, onChanged: (number) -> ()): (number) -> ()
    local container = Instance.new("Frame")
    container.BackgroundTransparency = 1
    container.Size = UDim2.new(1, 0, 0, 44)
    container.LayoutOrder = layoutOrder
    container.Parent = parent

    local caption = Label(container, title, 13, COLORS.Muted)
    caption.Size = UDim2.new(1, 0, 0, 16)

    local track = Instance.new("Frame")
    track.BackgroundColor3 = COLORS.Track
    track.BorderSizePixel = 0
    track.Position = UDim2.fromOffset(0, 22)
    track.Size = UDim2.new(1, 0, 0, 16)
    track.Active = true
    track.Parent = container
    Corner(track, 8)

    local fill = Instance.new("Frame")
    fill.BackgroundColor3 = COLORS.Accent
    fill.BorderSizePixel = 0
    fill.Size = UDim2.fromScale(0, 1)
    fill.Parent = track
    Corner(fill, 8)

    local function Set(value: number)
        local clamped = math.clamp(value, 0, 1)
        fill.Size = UDim2.fromScale(clamped, 1)
        caption.Text = `{title}: {format(clamped)}`
        onChanged(clamped)
    end

    local dragging = false
    local function FromScreenX(x: number)
        Set((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1))
    end

    track.InputBegan:Connect(function(inputObject: InputObject)
        if inputObject.UserInputType ~= Enum.UserInputType.MouseButton1 and inputObject.UserInputType ~= Enum.UserInputType.Touch then return end
        dragging = true
        FromScreenX(inputObject.Position.X)
    end)

    UserInputService.InputChanged:Connect(function(inputObject: InputObject)
        if not dragging then return end
        if inputObject.UserInputType ~= Enum.UserInputType.MouseMovement and inputObject.UserInputType ~= Enum.UserInputType.Touch then return end
        FromScreenX(inputObject.Position.X)
    end)

    UserInputService.InputEnded:Connect(function(inputObject: InputObject)
        if inputObject.UserInputType == Enum.UserInputType.MouseButton1 or inputObject.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)

    Set(0)
    return Set
end

local function Readout(parent: Instance, layoutOrder: number, key: string, title: string)
    local row = Instance.new("Frame")
    row.LayoutOrder = layoutOrder
    row.BackgroundTransparency = 1
    row.Size = UDim2.new(1, 0, 0, 20)
    row.Parent = parent

    local name = Label(row, title, 14, COLORS.Muted)
    name.Size = UDim2.new(0.55, 0, 1, 0)

    local value = Label(row, "-", 14, COLORS.Text, Enum.Font.GothamBold)
    value.Size = UDim2.new(0.45, 0, 1, 0)
    value.Position = UDim2.fromScale(0.55, 0)
    value.TextXAlignment = Enum.TextXAlignment.Right

    readouts[key] = value
end

--ACTIONS--

local function RefreshButtons()
    if ignitionButton then
        ignitionButton.Text = if input.IgnitionOn then "Ignition: ON  [I]" else "Ignition: OFF  [I]"
        ignitionButton.BackgroundColor3 = if input.IgnitionOn then COLORS.On else COLORS.Off
    end
    if starterButton then
        starterButton.BackgroundColor3 = if input.StarterEngaged then COLORS.Accent else COLORS.Track
    end
end

local function ToggleIgnition()
    input.IgnitionOn = not input.IgnitionOn
    RefreshButtons()
end

local function SetStarter(engaged: boolean)
    input.StarterEngaged = engaged
    RefreshButtons()
end

local function ResetEngine()
    vehicleState = VehicleSimulator.NewState(config)
    state = vehicleState.Engine
    input.IgnitionOn = false
    input.StarterEngaged = false
    launchStartTime = nil
    launchResult = nil
    launchArmed = true
    RefreshButtons()
end

local function RunDyno()
    if not graph then return end

    local result = EngineDyno.RunSweep(config)
    local torquePoints = {}
    local powerPoints = {}
    for _, row in result.Rows do
        table.insert(torquePoints, Vector2.new(row.Rpm, row.Torque))
        table.insert(powerPoints, Vector2.new(row.Rpm, Units.WattsToHorsepower(row.Power)))
    end

    DynoGraph.Draw(graph,
        { { Name = "Torque (N·m)", Color = COLORS.Torque, Points = torquePoints } },
        { { Name = "Power (hp)", Color = COLORS.Power, Points = powerPoints } },
        result.Settings.StartRpm, result.Settings.EndRpm
    )

    if peaksLabel then
        peaksLabel.Text = string.format(
            "Peak torque %.1f N·m (%.1f lb-ft) @ %d   |   Peak power %.1f hp (%.1f kW) @ %d   |   %d warnings",
            result.PeakTorque, Units.NewtonMetersToPoundFeet(result.PeakTorque), result.PeakTorqueRpm,
            Units.WattsToHorsepower(result.PeakPower), result.PeakPower / 1000, result.PeakPowerRpm, #result.Warnings
        )
    end
end

--ENGINE INFO--

local function RefreshEngineInfo()
    local displacement = EngineGeometry.GetDisplacement(config)
    local validation = EngineValidation.Validate(config)
    local limits = config.Limits

    if titleLabel then titleLabel.Text = config.Name end
    if subtitleLabel then
        subtitleLabel.Text = string.format("%d cyl  %.0f cc  CR %.1f  |  %s", config.CylinderCount, Units.CubicMetersToCc(displacement), config.CompressionRatio, if validation.IsValid then "config valid" else "CONFIG INVALID")
    end
    if gaugeCaptionLabel then
        gaugeCaptionLabel.Text = string.format("idle %d | rec. max %d | limiter %d | mech. max %d", limits.IdleRpm, limits.RecommendedMaxRpm, limits.RevLimitRpm, limits.MechanicalMaxRpm)
    end

    -- Headroom above mechanical max so a money shift's over-rev stays visible
    gaugeMaxRpm = math.max(MIN_GAUGE_MAX_RPM, math.ceil(limits.MechanicalMaxRpm * GAUGE_HEADROOM / 500) * 500)
    if tachometer then Tachometer.SetRange(tachometer, gaugeMaxRpm, limits.RevLimitRpm) end

    for _, tick in gaugeTicks do
        tick:Destroy()
    end
    table.clear(gaugeTicks)

    local gauge = gaugeFrame
    if not gauge then return end
    for _, mark in { { limits.IdleRpm, COLORS.Muted }, { limits.RecommendedMaxRpm, COLORS.Accent }, { limits.RevLimitRpm, COLORS.Off }, { limits.MechanicalMaxRpm, Color3.new(1, 1, 1) } } do
        local tick = Instance.new("Frame")
        tick.BorderSizePixel = 0
        tick.BackgroundColor3 = mark[2] :: Color3
        tick.Size = UDim2.new(0, 2, 1, 6)
        tick.AnchorPoint = Vector2.new(0.5, 0.5)
        tick.Position = UDim2.fromScale(math.min((mark[1] :: number) / gaugeMaxRpm, 1), 0.5)
        tick.ZIndex = 2
        tick.Parent = gauge
        table.insert(gaugeTicks, tick)
    end
end

local function ApplyConfig(newConfig: EngineTypes.EngineConfiguration)
    config = newConfig
    ResetEngine()
    RefreshEngineInfo()
    RunDyno()
end

--DRIVING--

local function OptionName(list: { any }, id: string): string
    for _, option in list do
        if option.Id == id then return option.Name end
    end
    return id
end

local function RefreshDriveButtons()
    local options = GearingConfig.ForKind(vehicle.Kind)
    if vehicleButton then vehicleButton.Text = `Vehicle: {vehicleAssembly.Name}  [V garage]` end
    if unitsButton then unitsButton.Text = `Units: {SPEED_UNITS[speedUnitIndex].Name}  [U]` end
    if gearboxButton then gearboxButton.Text = `Gearbox: {GEARBOX_NAMES[transmissionMode]}  [B]` end
    if gearsetButton then gearsetButton.Text = OptionName(options.Gearsets, vehicleAssembly.GearsetId) end
    if finalDriveButton then finalDriveButton.Text = `Final {OptionName(options.FinalDrives, vehicleAssembly.FinalDriveId)}` end
    local label = gearChartLabel
    if not label then return end
    if vehicleProblem then
        label.Text = `{vehicleProblem} (driving the last vehicle that fit)`
        label.TextColor3 = COLORS.Off
        return
    end
    local unit = SPEED_UNITS[speedUnitIndex]
    local rpm = config.Limits.RevLimitRpm
    local parts = {}
    for _, row in Drivetrain.GetGearChart(vehicle, rpm) do
        table.insert(parts, string.format("%d: %d", row.Gear, math.floor(unit.Convert(row.SpeedAtRpm) + 0.5)))
    end
    label.Text = string.format("%.0f kg, %.0f%% rear. %s at %d rpm   ", vehicle.Mass, vehicle.StaticRearFraction * 100, unit.Name, rpm) .. table.concat(parts, "  ")
    label.TextColor3 = COLORS.Muted
end

local function NotifyDragStrip()
    DragController.SetBench(currentAssembly, vehicleAssembly, DynoController.GetTune())
    ProfileController.SetBench(currentAssembly, vehicleAssembly, DynoController.GetTune())
    MotorsportController.SetBench(currentAssembly, vehicleAssembly, DynoController.GetTune())
    LiveRaceController.SetBench(currentAssembly, vehicleAssembly, DynoController.GetTune())
    if buildListener then buildListener() end
end

-- Builds the vehicle around the current engine; a vehicle the engine does not fit keeps the last good one
local function RebuildVehicle()
    local result = VehicleBuild.Build(vehicleAssembly, currentAssembly, registry)
    local previousKind = vehicle.Kind
    local built = result.Vehicle
    if built then
        vehicle = built
        vehicleProblem = nil
    else
        local first = result.Issues[1]
        vehicleProblem = if first then first.Message else "The vehicle cannot be built."
    end
    if vehicleState.Gear > #vehicle.Drivetrain.GearRatios then
        vehicleState.Gear = #vehicle.Drivetrain.GearRatios
    end
    if vehicle.Kind ~= previousKind then
        ResetEngine()
    end
    RefreshDriveButtons()
    GarageController.Render(vehicleAssembly, result)
    NotifyDragStrip()
end

local function SetVehicleAssembly(assembly: VehiclePartTypes.VehicleAssembly)
    vehicleAssembly = assembly
    RebuildVehicle()
end

local function CycleGearing(field: "GearsetId" | "FinalDriveId")
    local options = GearingConfig.ForKind(vehicle.Kind)
    local list: { any } = if field == "GearsetId" then options.Gearsets else options.FinalDrives
    local current = 1
    for position, option in list do
        if option.Id == (vehicleAssembly :: any)[field] then current = position end
    end
    local nextId = list[current % #list + 1].Id
    SetVehicleAssembly(if field == "GearsetId" then VehicleBuild.WithGearing(vehicleAssembly, nextId) else VehicleBuild.WithGearing(vehicleAssembly, nil, nextId))
end

local function CycleGearset()
    CycleGearing("GearsetId")
end

local function CycleFinalDrive()
    CycleGearing("FinalDriveId")
end

local function CycleVehicle()
    local order = VehicleAssemblyConfig.PRESET_ORDER
    local index = table.find(order, vehicleAssembly.Name) or 0
    SetVehicleAssembly((VehicleAssemblyConfig.Presets :: any)[order[index % #order + 1]])
end

local function ToggleSpeedUnits()
    speedUnitIndex = speedUnitIndex % #SPEED_UNITS + 1
    launchResult = nil
    RefreshDriveButtons()
end

local function Shift(direction: number)
    if VehicleSimulator.Shift(vehicle, vehicleState, direction) and engineVoice then
        EngineAudio.PlayShift(engineVoice)
    end
end

-- E/Q: a Manual gearbox only changes gear with the clutch pedal down
local function ShiftByHand(direction: number)
    if not VehicleSimulator.CanShiftByHand(transmissionMode, clutchPedal) then return end
    Shift(direction)
end

local function CycleGearbox()
    local modes = VehicleSimulator.TRANSMISSION_MODES
    local index = table.find(modes, transmissionMode) or 0
    transmissionMode = modes[index % #modes + 1]
    RefreshDriveButtons()
end

-- Times from pulling away to the launch target speed of the selected units
local function UpdateLaunchTimer()
    local speed = vehicleState.Speed
    if speed <= LAUNCH_SPEED then
        launchStartTime = nil
        launchArmed = true
        return
    end

    if launchArmed and not launchStartTime then
        launchStartTime = vehicleState.Time
        launchResult = nil
    end

    local start = launchStartTime
    if start and speed >= SPEED_UNITS[speedUnitIndex].LaunchTarget then
        launchResult = vehicleState.Time - start
        launchStartTime = nil
        launchArmed = false
    end
end

--ASSEMBLY--

local function ShowAssemblyResult(result: EngineTypes.AssemblyResult?)
    local assembly = currentAssembly

    for category, label in slotLabels do
        local id = if assembly then (assembly.Parts :: any)[category] else nil
        local definition = if id then ComponentRegistry.Get(registry, id) else nil
        label.Text = if definition then (definition :: any).Name
            elseif assembly and ComponentRegistry.OPTIONAL_CATEGORIES[category] then "none (naturally aspirated)"
            else "-"
    end

    if revLimitLabel then
        revLimitLabel.Text = if assembly then `Rev limit: {assembly.Settings.RevLimitRpm} rpm` else "Rev limit: -"
    end

    if not outcomeLabel or not derivedLabel or not issuesLabel then return end

    if not result then
        outcomeLabel.Text = "No engine"
        outcomeLabel.TextColor3 = COLORS.Muted
        derivedLabel.Text = "Pick a preset or change a part to build from components."
        issuesLabel.Text = ""
        return
    end

    local outcomeText = result.Outcome
    if result.Outcome == "CannotAssemble" then
        outcomeText ..= "  (still running the last build)"
    end
    outcomeLabel.Text = outcomeText
    outcomeLabel.TextColor3 = OUTCOME_COLORS[result.Outcome]

    local derived = result.Derived
    local text = ""
    if derived then
        text = string.format("%.0f cc  CR %.2f  piston-head %.1f mm\nmech. max %d rpm (%s)", Units.CubicMetersToCc(derived.Displacement), derived.CompressionRatio, derived.PistonToHeadClearance * 1000, math.floor(derived.MechanicalMaxRpm), derived.MechanicalLimitedBy)
        local built = result.Config
        if built then
            -- Free shaking at the rev limit: what the frame and the rider feel, not power
            local revLimit = built.Limits.RevLimitRpm
            local primary, secondary, rocking, secondaryRocking, inertiaTorque = EngineCrank.GetShaking(built, revLimit)
            text ..= string.format("\n%s %s%d, fires %s\nshake @ limit: %.1f kN, rock %.2f kN·m, inertia torque %.0f N·m",
                string.lower(built.Crank.Arrangement), if built.Layout == "V" then "V" else "I", built.CylinderCount,
                table.concat(derived.FiringIntervals, "-"), (primary + secondary) / 1000, (rocking + secondaryRocking) / 1000, inertiaTorque)
        end
    end
    derivedLabel.Text = text

    local lines = {}
    for _, issue in result.Issues do
        if issue.Outcome == "Compatible" then continue end
        if #lines >= MAX_ISSUES_SHOWN then break end
        table.insert(lines, `• {issue.Message}`)
    end
    issuesLabel.Text = table.concat(lines, "\n")
end

local function SetAssembly(assembly: EngineTypes.EngineAssembly)
    currentAssembly = assembly
    DynoController.SetAssembly(assembly)
    local result = EngineAssembly.Build(EngineAssembly.WithTune(assembly, DynoController.GetTune()), registry)

    if result.Config then
        ApplyConfig(result.Config)
    end
    RebuildVehicle()
    ShowAssemblyResult(result)
end

local function CyclePart(category: ComponentTypes.ComponentCategory, direction: number)
    local assembly = currentAssembly or AssemblyConfig.Presets.Bike
    local options = ComponentRegistry.GetCategory(registry, category)
    if #options == 0 then return end

    -- Optional parts cycle through "none" as well
    local ids: { string | false } = {}
    if ComponentRegistry.OPTIONAL_CATEGORIES[category] then table.insert(ids, false) end
    for _, definition in options do
        table.insert(ids, (definition :: any).Id)
    end

    local currentId = (assembly.Parts :: any)[category] or false
    local index = table.find(ids, currentId) or 1
    local nextId = ids[(index - 1 + direction) % #ids + 1]
    SetAssembly(EngineAssembly.ReplacePart(assembly, category, if nextId then nextId else nil))
end

local function StepRevLimit(direction: number)
    local assembly = currentAssembly or AssemblyConfig.Presets.Bike
    local settings = assembly.Settings
    SetAssembly(EngineAssembly.WithSettings(assembly, settings.IdleRpm, math.max(settings.IdleRpm + 1000, settings.RevLimitRpm + direction * REV_LIMIT_STEP)))
end

local function SmallButton(parent: Instance, text: string, size: UDim2, position: UDim2, onActivated: () -> ()): TextButton
    local button = Button(parent, text, COLORS.Track)
    button.TextSize = 13
    button.Size = size
    button.Position = position
    button.Activated:Connect(onActivated)
    return button
end

local function BuildAssemblyPanel(root: Instance)
    local panel = Panel(root, "Build", UDim2.fromOffset(12, 12), UDim2.fromOffset(290, 650))

    local heading = Label(panel, "Engine build", 18, COLORS.Text, Enum.Font.GothamBold)
    heading.LayoutOrder = 1

    local presetNames = {}
    for _, key in AssemblyConfig.PRESET_ORDER do
        table.insert(presetNames, key)
    end
    local rows = math.ceil(#presetNames / PRESETS_PER_ROW)

    local presets = Instance.new("Frame")
    presets.BackgroundTransparency = 1
    presets.Size = UDim2.new(1, 0, 0, rows * 26 + (rows - 1) * 4)
    presets.LayoutOrder = 2
    presets.Parent = panel
    local presetLayout = Instance.new("UIGridLayout")
    presetLayout.CellSize = UDim2.fromOffset((266 - 4 * (PRESETS_PER_ROW - 1)) / PRESETS_PER_ROW, 26)
    presetLayout.CellPadding = UDim2.fromOffset(4, 4)
    presetLayout.SortOrder = Enum.SortOrder.LayoutOrder
    presetLayout.Parent = presets

    for order, key in presetNames do
        local button = Button(presets, PRESET_LABELS[key] or key, COLORS.Track)
        button.TextSize = 12
        button.LayoutOrder = order
        button.Activated:Connect(function()
            -- A bike engine only fits its own frame, and each preset bike comes with its own stock gearing
            local target = (VehicleAssemblyConfig.Presets :: any)[VehicleAssemblyConfig.ForEnginePreset(key)]
            if vehicleAssembly.Parts.Chassis ~= target.Parts.Chassis or vehicleAssembly.GearsetId ~= target.GearsetId or vehicleAssembly.FinalDriveId ~= target.FinalDriveId then
                vehicleAssembly = target
            end
            SetAssembly((AssemblyConfig.Presets :: any)[key])
        end)
    end

    for order, category in ComponentRegistry.CATEGORIES do
        local row = Instance.new("Frame")
        row.BackgroundTransparency = 1
        row.Size = UDim2.new(1, 0, 0, 24)
        row.LayoutOrder = 10 + order
        row.Parent = panel

        local caption = Label(row, SLOT_TITLES[category], 11, COLORS.Muted)
        caption.Size = UDim2.new(0, 52, 1, 0)

        local name = Label(row, "-", 12, COLORS.Text)
        name.Size = UDim2.new(1, -110, 1, 0)
        name.Position = UDim2.fromOffset(54, 0)
        name.TextTruncate = Enum.TextTruncate.AtEnd
        slotLabels[category] = name

        SmallButton(row, "<", UDim2.fromOffset(24, 24), UDim2.new(1, -52, 0, 0), function() CyclePart(category, -1) end)
        SmallButton(row, ">", UDim2.fromOffset(24, 24), UDim2.new(1, -24, 0, 0), function() CyclePart(category, 1) end)
    end

    local revRow = Instance.new("Frame")
    revRow.BackgroundTransparency = 1
    revRow.Size = UDim2.new(1, 0, 0, 24)
    revRow.LayoutOrder = 30
    revRow.Parent = panel
    local revText = Label(revRow, "Rev limit", 12, COLORS.Text)
    revText.Size = UDim2.new(1, -56, 1, 0)
    revLimitLabel = revText
    SmallButton(revRow, "-", UDim2.fromOffset(24, 24), UDim2.new(1, -52, 0, 0), function() StepRevLimit(-1) end)
    SmallButton(revRow, "+", UDim2.fromOffset(24, 24), UDim2.new(1, -24, 0, 0), function() StepRevLimit(1) end)

    local outcome = Label(panel, "", 14, COLORS.Muted, Enum.Font.GothamBold)
    outcome.LayoutOrder = 31
    outcomeLabel = outcome

    local derived = Label(panel, "", 11, COLORS.Muted)
    derived.TextWrapped = true
    derived.Size = UDim2.new(1, 0, 0, 58)
    derived.LayoutOrder = 32
    derivedLabel = derived

    local issues = Label(panel, "", 11, COLORS.Text)
    issues.TextWrapped = true
    issues.TextYAlignment = Enum.TextYAlignment.Top
    issues.Size = UDim2.new(1, 0, 0, 96)
    issues.LayoutOrder = 33
    issuesLabel = issues
end

--BUILD--

local function BuildGui(playerGui: PlayerGui)
    local gui = Instance.new("ScreenGui")
    gui.Name = "EngineBench"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = false -- Keep panels clear of the Roblox top bar
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local root = Widgets.ScaledRoot(gui, DESIGN_SIZE)

    BuildAssemblyPanel(root)

    -- Controls
    local controls = Panel(root, "Controls", UDim2.fromOffset(314, 12), UDim2.fromOffset(280, 576))

    local title = Label(controls, "", 18, COLORS.Text, Enum.Font.GothamBold)
    title.LayoutOrder = 1
    title.TextTruncate = Enum.TextTruncate.AtEnd
    titleLabel = title
    local subtitle = Label(controls, "", 12, COLORS.Muted)
    subtitle.LayoutOrder = 2
    subtitleLabel = subtitle

    local ignition = Button(controls, "", COLORS.Off)
    ignition.LayoutOrder = 3
    ignition.Activated:Connect(ToggleIgnition)
    ignitionButton = ignition

    local starter = Button(controls, "Starter (hold)  [R]", COLORS.Track)
    starter.LayoutOrder = 4
    starter.MouseButton1Down:Connect(function() SetStarter(true) end)
    starter.MouseButton1Up:Connect(function() SetStarter(false) end)
    starter.MouseLeave:Connect(function()
        if input.StarterEngaged and not UserInputService:IsKeyDown(Enum.KeyCode.R) then SetStarter(false) end
    end)
    starterButton = starter

    Slider(controls, 5, "Throttle", function(value) return string.format("%d%%", value * 100) end, function(value)
        sliderThrottle = value
    end)
    Slider(controls, 6, "Dyno load (neutral only)", function(value) return string.format("%d N·m", value * MAX_LOAD_TORQUE) end, function(value)
        input.DynoLoadTorque = value * MAX_LOAD_TORQUE
    end)

    local dynoRow = Instance.new("Frame")
    dynoRow.BackgroundTransparency = 1
    dynoRow.Size = UDim2.new(1, 0, 0, 34)
    dynoRow.LayoutOrder = 20
    dynoRow.Parent = controls

    local dyno = Button(dynoRow, "Quick sweep", COLORS.Torque)
    dyno.Size = UDim2.new(0.5, -4, 1, 0)
    dyno.Activated:Connect(RunDyno)

    local dynoRoom = Button(dynoRow, "Dyno room  [G]", COLORS.Power)
    dynoRoom.Size = UDim2.new(0.5, -4, 1, 0)
    dynoRoom.Position = UDim2.new(0.5, 4, 0, 0)
    dynoRoom.Activated:Connect(DynoController.Toggle)

    local reset = Button(controls, "Reset engine  [T]", COLORS.Track)
    reset.LayoutOrder = 21
    reset.Activated:Connect(ResetEngine)

    local hints = Label(controls, "Start: ignition on, hold R until it fires. W throttle, S brake, E/Q shift up/down, hold Shift for the clutch pedal, B gearbox mode.", 12, COLORS.Muted)
    hints.TextWrapped = true
    hints.Size = UDim2.new(1, 0, 0, 34)
    hints.LayoutOrder = 22

    local gearboxToggle = Button(controls, "", COLORS.Track)
    gearboxToggle.TextSize = 12
    gearboxToggle.TextTruncate = Enum.TextTruncate.AtEnd
    gearboxToggle.LayoutOrder = 23
    gearboxToggle.Activated:Connect(CycleGearbox)
    gearboxButton = gearboxToggle

    local speedText = Label(controls, "", 30, COLORS.Text, Enum.Font.GothamBlack)
    speedText.LayoutOrder = 30
    speedLabel = speedText

    local driveInfo = Label(controls, "", 12, COLORS.Muted)
    driveInfo.TextWrapped = true
    driveInfo.Size = UDim2.new(1, 0, 0, 30)
    driveInfo.LayoutOrder = 31
    driveInfoLabel = driveInfo

    local driveButtons = Instance.new("Frame")
    driveButtons.BackgroundTransparency = 1
    driveButtons.Size = UDim2.new(1, 0, 0, 28)
    driveButtons.LayoutOrder = 32
    driveButtons.Parent = controls

    local vehicleToggle = Button(driveButtons, "", COLORS.Track)
    vehicleToggle.TextSize = 12
    vehicleToggle.TextTruncate = Enum.TextTruncate.AtEnd
    vehicleToggle.Size = UDim2.new(0.62, -4, 1, 0)
    vehicleToggle.Activated:Connect(CycleVehicle)
    vehicleButton = vehicleToggle

    local unitsToggle = Button(driveButtons, "", COLORS.Track)
    unitsToggle.TextSize = 12
    unitsToggle.Size = UDim2.new(0.38, 0, 1, 0)
    unitsToggle.Position = UDim2.fromScale(0.62, 0)
    unitsToggle.Activated:Connect(ToggleSpeedUnits)
    unitsButton = unitsToggle

    local gearingButtons = Instance.new("Frame")
    gearingButtons.BackgroundTransparency = 1
    gearingButtons.Size = UDim2.new(1, 0, 0, 28)
    gearingButtons.LayoutOrder = 33
    gearingButtons.Parent = controls

    local gearsetToggle = Button(gearingButtons, "", COLORS.Track)
    gearsetToggle.TextSize = 12
    gearsetToggle.TextTruncate = Enum.TextTruncate.AtEnd
    gearsetToggle.Size = UDim2.new(0.58, -4, 1, 0)
    gearsetToggle.Activated:Connect(CycleGearset)
    gearsetButton = gearsetToggle

    local finalDriveToggle = Button(gearingButtons, "", COLORS.Track)
    finalDriveToggle.TextSize = 12
    finalDriveToggle.TextTruncate = Enum.TextTruncate.AtEnd
    finalDriveToggle.Size = UDim2.new(0.42, 0, 1, 0)
    finalDriveToggle.Position = UDim2.fromScale(0.58, 0)
    finalDriveToggle.Activated:Connect(CycleFinalDrive)
    finalDriveButton = finalDriveToggle

    local gearChart = Label(controls, "", 11, COLORS.Muted)
    gearChart.TextWrapped = true
    gearChart.Size = UDim2.new(1, 0, 0, 28)
    gearChart.LayoutOrder = 34
    gearChartLabel = gearChart

    -- Live readouts
    local live = Panel(root, "Live", UDim2.fromOffset(606, 12), UDim2.fromOffset(280, 576))

    local status = Label(live, "STOPPED", 14, COLORS.Off, Enum.Font.GothamBold)
    status.LayoutOrder = 1
    statusLabel = status

    local rpmText = Label(live, "0", 44, COLORS.Text, Enum.Font.GothamBlack)
    rpmText.LayoutOrder = 2
    rpmLabel = rpmText

    local gauge = Instance.new("Frame")
    gauge.BackgroundColor3 = COLORS.Track
    gauge.BorderSizePixel = 0
    gauge.Size = UDim2.new(1, 0, 0, 14)
    gauge.LayoutOrder = 3
    gauge.Parent = live
    Corner(gauge, 4)
    gaugeFrame = gauge

    local fill = Instance.new("Frame")
    fill.BackgroundColor3 = COLORS.Accent
    fill.BorderSizePixel = 0
    fill.Size = UDim2.fromScale(0, 1)
    fill.Parent = gauge
    Corner(fill, 4)
    rpmFill = fill

    local gaugeCaption = Label(live, "", 11, COLORS.Muted)
    gaugeCaption.LayoutOrder = 4
    gaugeCaptionLabel = gaugeCaption

    local readoutList = Instance.new("Frame")
    readoutList.BackgroundTransparency = 1
    readoutList.Size = UDim2.new(1, 0, 0, 380)
    readoutList.LayoutOrder = 5
    readoutList.Parent = live
    local listLayout = Instance.new("UIListLayout")
    listLayout.Padding = UDim.new(0, 4)
    listLayout.SortOrder = Enum.SortOrder.LayoutOrder
    listLayout.Parent = readoutList

    for _, entry in {
        { "BrakeTorque", "Brake torque" },
        { "Power", "Brake power" },
        { "CombustionTorque", "Combustion torque" },
        { "LossTorque", "Friction + pumping" },
        { "LoadTorque", "Load (clutch / dyno)" },
        { "NetTorque", "Net torque" },
        { "ManifoldPressure", "Manifold / boost" },
        { "AirFlow", "Air flow" },
        { "FuelFlow", "Fuel flow" },
        { "FuelUsed", "Fuel used (since reset)" },
        { "EconomyNow", "Economy (now)" },
        { "EconomyTrip", "Economy (since reset)" },
        { "Temperatures", "Coolant / oil" },
        { "PistonSpeed", "Mean piston speed" },
        { "Ecu", "Spark / lambda" },
        { "Condition", "Engine condition" },
        { "Clutch", "Clutch temp / pedal" },
        { "Tyre", "Tyre slip / axle load F-R" },
    } do
        Readout(readoutList, #readoutList:GetChildren(), entry[1], entry[2])
    end

    -- Analog tachometer, under the controls (the pit box button sits at the bottom centre)
    local tachPanel = Panel(root, "Tachometer", UDim2.fromOffset(314, 600), UDim2.fromOffset(280, 268))
    local dialHolder = Instance.new("Frame")
    dialHolder.BackgroundTransparency = 1
    dialHolder.Size = UDim2.new(1, 0, 1, 0)
    dialHolder.Parent = tachPanel
    local dial = Tachometer.New(dialHolder, TACHOMETER_SIZE)
    dial.Frame.AnchorPoint = Vector2.new(0.5, 0.5)
    dial.Frame.Position = UDim2.fromScale(0.5, 0.5)
    tachometer = dial

    -- Dyno graph
    local dynoPanel = Panel(root, "Dyno", UDim2.fromOffset(898, 12), UDim2.fromOffset(570, 576))
    local dynoTitle = Label(dynoPanel, "Steady-state dyno (wide open throttle)", 16, COLORS.Text, Enum.Font.GothamBold)
    dynoTitle.LayoutOrder = 1

    local graphHolder = Instance.new("Frame")
    graphHolder.BackgroundTransparency = 1
    graphHolder.Size = UDim2.fromOffset(546, 420)
    graphHolder.LayoutOrder = 2
    graphHolder.Parent = dynoPanel
    graph = DynoGraph.Create(graphHolder, Vector2.new(546, 420))

    local peaks = Label(dynoPanel, "Press Run dyno sweep", 12, COLORS.Muted)
    peaks.TextWrapped = true
    peaks.Size = UDim2.new(1, 0, 0, 34)
    peaks.LayoutOrder = 3
    peaksLabel = peaks

    local note = Label(dynoPanel, "White line = live RPM. Curves come from EngineDyno.RunSweep; live numbers from VehicleSimulator + EngineSimulator at 1/240 s fixed steps.", 11, COLORS.Muted)
    note.TextWrapped = true
    note.Size = UDim2.new(1, 0, 0, 30)
    note.LayoutOrder = 4

    gui.Parent = playerGui
    RefreshButtons()
    RefreshEngineInfo()
    RefreshDriveButtons()
end

--LIVE UPDATE--

-- Distance (or speed) over fuel volume (or volume flow), in the chosen unit system
local function FormatEconomy(distance: number, fuelVolume: number): string
    if distance < 1e-3 or fuelVolume <= 0 then return "-" end

    local metersPerCubicMeter = distance / fuelVolume
    if SPEED_UNITS[speedUnitIndex].Name == "mph" then
        return string.format("%.1f mpg (US)", Units.MetersPerCubicMeterToMilesPerGallon(metersPerCubicMeter))
    end
    return string.format("%.1f L/100 km", Units.MetersPerCubicMeterToLitersPer100Km(metersPerCubicMeter))
end

local function UpdateReadouts()
    local rpm = state.Rpm
    local power = state.BrakeTorque * state.AngularVelocity

    if rpmLabel then rpmLabel.Text = string.format("%d rpm", math.floor(rpm + 0.5)) end
    if rpmFill then
        rpmFill.Size = UDim2.fromScale(math.clamp(rpm / gaugeMaxRpm, 0, 1), 1)
        rpmFill.BackgroundColor3 = if rpm > config.Limits.MechanicalMaxRpm then COLORS.Off elseif rpm > config.Limits.RecommendedMaxRpm then COLORS.Accent else COLORS.On
    end
    if statusLabel then
        if state.Failure then
            statusLabel.Text = `{string.upper(EngineWear.FAILURE_NAMES[state.Failure] or "Broken")} (T rebuilds)`
            statusLabel.TextColor3 = COLORS.Off
        elseif state.CoolantTemperature > config.Wear.OverheatTemperature then
            statusLabel.Text = "OVERHEATING"
            statusLabel.TextColor3 = COLORS.Off
        elseif rpm > config.Limits.RevLimitRpm + OVER_REV_MARGIN_RPM then
            statusLabel.Text = "OVER-REV"
            statusLabel.TextColor3 = COLORS.Off
        elseif state.RevLimiterActive and input.IgnitionOn then
            statusLabel.Text = "REV LIMITER"
            statusLabel.TextColor3 = COLORS.Off
        elseif state.IsRunning then
            statusLabel.Text = "RUNNING"
            statusLabel.TextColor3 = COLORS.On
        elseif rpm > 1 then
            statusLabel.Text = if input.StarterEngaged then "CRANKING" else "SPINNING DOWN"
            statusLabel.TextColor3 = COLORS.Accent
        else
            statusLabel.Text = "STOPPED"
            statusLabel.TextColor3 = COLORS.Off
        end
    end

    readouts.BrakeTorque.Text = string.format("%.1f N·m", state.BrakeTorque)
    readouts.Power.Text = string.format("%.1f hp", Units.WattsToHorsepower(power))
    readouts.CombustionTorque.Text = string.format("%.1f N·m", state.CombustionTorque)
    readouts.LossTorque.Text = string.format("%.1f N·m", state.LossTorque)
    local engagedGear = vehicleState.Gear > 0 and vehicleState.ShiftTimer == 0
    readouts.LoadTorque.Text = string.format("%.1f N·m", if engagedGear then vehicleState.ClutchTorque else input.DynoLoadTorque)
    readouts.NetTorque.Text = string.format("%.1f N·m", state.NetTorque)
    if config.ForcedInduction then
        local boost = state.ManifoldPressure - AMBIENT_PRESSURE
        local boostText = if SPEED_UNITS[speedUnitIndex].Name == "mph" then string.format("%+.1f psi", Units.PascalsToPsi(boost)) else string.format("%+.2f bar", Units.PascalsToBar(boost))
        readouts.ManifoldPressure.Text = `{boostText} ({string.format("%.0fk", state.TurboSpeed * 30 / math.pi / 1000)} rpm)`
    else
        readouts.ManifoldPressure.Text = string.format("%.1f kPa", state.ManifoldPressure / 1000)
    end
    readouts.AirFlow.Text = string.format("%.1f g/s", Units.KilogramsPerSecondToGramsPerSecond(state.AirMassFlow))
    readouts.FuelFlow.Text = string.format("%.2f g/s", Units.KilogramsPerSecondToGramsPerSecond(state.FuelMassFlow))
    local fuelDensity = config.Fuel.Density
    local fuelVolume = state.FuelUsed / fuelDensity
    readouts.FuelUsed.Text = if SPEED_UNITS[speedUnitIndex].Name == "mph"
        then string.format("%.4f gal (%.1f g)", Units.CubicMetersToUsGallons(fuelVolume), state.FuelUsed * 1000)
        else string.format("%.3f L (%.1f g)", Units.CubicMetersToLiters(fuelVolume), state.FuelUsed * 1000)
    readouts.EconomyNow.Text = FormatEconomy(vehicleState.Speed, state.FuelMassFlow / fuelDensity)
    readouts.EconomyTrip.Text = FormatEconomy(vehicleState.Distance, state.FuelUsed / fuelDensity)
    local useFahrenheit = SPEED_UNITS[speedUnitIndex].Name == "mph"
    local function Temperature(kelvin: number): string
        return if useFahrenheit then string.format("%.0f°F", Units.KelvinToFahrenheit(kelvin)) else string.format("%.0f°C", Units.KelvinToCelsius(kelvin))
    end
    readouts.Temperatures.Text = `{Temperature(state.CoolantTemperature)} / {Temperature(state.OilTemperature)}{if state.FanOn then " fan" else ""}`
    readouts.Temperatures.TextColor3 = if state.CoolantTemperature > config.Wear.OverheatTemperature or state.OilTemperature > config.Wear.OilLimitTemperature then COLORS.Off else COLORS.Text
    readouts.PistonSpeed.Text = string.format("%.1f m/s", EngineGeometry.GetMeanPistonSpeed(config.Stroke, rpm))
    if state.RevLimiterActive then
        readouts.Ecu.Text = "LIMITER CUT"
    elseif state.OverrunCutActive then
        readouts.Ecu.Text = "OVERRUN CUT"
    else
        local knock = if state.KnockIntensity > 0.05 then string.format(" KNOCK +%.0f°", state.KnockIntensity)
            elseif state.KnockRetard > 0.05 then string.format(" (-%.0f°)", state.KnockRetard)
            else ""
        readouts.Ecu.Text = string.format("%.0f° / %.2f%s", state.SparkAdvance, state.Lambda, knock)
    end
    readouts.Ecu.TextColor3 = if state.KnockIntensity > 0.05 then COLORS.Off else COLORS.Text
    if state.Failure then
        readouts.Condition.Text = `FAILED: {state.Failure}`
        readouts.Condition.TextColor3 = COLORS.Off
    else
        local worst, condition = EngineWear.GetWorstPart(state.Condition)
        readouts.Condition.Text = if condition >= 0.9995 then "100%" else string.format("%.1f%% (%s)", condition * 100, worst)
        readouts.Condition.TextColor3 = if condition < 0.5 then COLORS.Off elseif condition < 0.9995 then COLORS.Accent else COLORS.Text
    end

    local pedal = input.ClutchPedal
    local clutchTemperature = Temperature(vehicleState.ClutchTemperature)
    readouts.Clutch.Text = if pedal then string.format("%s / pedal %d%%", clutchTemperature, pedal * 100) else `{clutchTemperature} / auto`
    readouts.Clutch.TextColor3 = if vehicleState.ClutchTemperature > vehicle.Drivetrain.ClutchFadeStartTemperature then COLORS.Off else COLORS.Text

    local tyreState = if vehicleState.FrontLocked or vehicleState.RearLocked then "LOCKED"
        elseif vehicleState.TyreSliding then string.format("%.0f%% spin", vehicleState.SlipRatio * 100)
        else "grip"
    local totalLoad = vehicleState.FrontLoad + vehicleState.RearLoad
    readouts.Tyre.Text = if totalLoad > 0 then string.format("%s / %.0f-%.0f%%", tyreState, vehicleState.FrontLoad / totalLoad * 100, vehicleState.RearLoad / totalLoad * 100) else tyreState
    readouts.Tyre.TextColor3 = if tyreState ~= "grip" then COLORS.Off else COLORS.Text

    if graph then DynoGraph.SetMarker(graph, rpm) end

    local unit = SPEED_UNITS[speedUnitIndex]
    if speedLabel then
        local gearText = if vehicleState.ShiftTimer > 0 then "-" elseif vehicleState.Gear == 0 then "N" else tostring(vehicleState.Gear)
        speedLabel.Text = string.format("%d %s   Gear %s", math.floor(unit.Convert(vehicleState.Speed) + 0.5), unit.Name, gearText)
    end
    if driveInfoLabel then
        local clutchText
        if vehicleState.RevMatching then
            clutchText = "Rev-matching (blip)"
        elseif vehicleState.Gear == 0 or vehicleState.ShiftTimer > 0 then
            clutchText = "Neutral"
        elseif vehicleState.ClutchLocked then
            clutchText = "Clutch locked"
        elseif vehicleState.DriveLimit == "Traction" then
            clutchText = if vehicleState.ClutchTorque < 0 then "Wheel skid (engine braking)" else "Wheelspin"
        elseif vehicleState.DriveLimit == "Wheelie" then
            clutchText = "Wheelie limit"
        elseif vehicleState.ClutchEngagement > 0 then
            clutchText = "Clutch slipping"
        else
            clutchText = "Clutch open"
        end
        local launchText = if launchResult then string.format("%.2f s", launchResult) elseif launchStartTime then "timing..." else "-"
        driveInfoLabel.Text = string.format("%s  |  %s: %s  |  %.2f km", clutchText, unit.LaunchName, launchText, vehicleState.Distance / 1000)
    end
end

local function OnHeartbeat(frameTime: number)
    -- Keyboard throttle ramps toward 100% while W is held, and back to the slider value when released
    local target = if keyThrottleHeld then 1 else 0
    keyThrottle = math.clamp(keyThrottle + math.sign(target - keyThrottle) * KEY_THROTTLE_RATE * frameTime, 0, 1)
    input.Throttle = math.max(sliderThrottle, keyThrottle)

    -- Clutch pedal: pressed while Shift is held, eased out after release, then back to the automatic clutch
    -- (a Manual gearbox has none, so the released pedal stays fully in)
    if clutchKeyHeld then
        clutchPedal = math.min((clutchPedal or 0) + CLUTCH_PRESS_RATE * frameTime, 1)
    elseif clutchPedal then
        local released = clutchPedal - CLUTCH_RELEASE_RATE * frameTime
        clutchPedal = if released > 0 then released else nil
    end
    input.ClutchPedal = VehicleSimulator.GetPedalForMode(transmissionMode, clutchPedal)

    if transmissionMode == "Automatic" and not clutchPedal then
        local direction = VehicleSimulator.GetAutomaticShiftDirection(vehicle, config, vehicleState, input.Throttle)
        if direction ~= 0 then Shift(direction) end
    end

    VehicleSimulator.Advance(vehicle, config, vehicleState, input, frameTime)
    UpdateLaunchTimer()
    UpdateReadouts()
    if tachometer then Tachometer.Update(tachometer, state.Rpm, frameTime) end

    if engineVoice and LiveRaceController.IsDriving() then
        -- Riding live: that controller plays the bike's engine, so the bench fades out
        EngineAudio.Update(engineVoice, { Rpm = 0, IsRunning = false, LoadFraction = 0, MaxRpm = config.Limits.RevLimitRpm }, frameTime)
    elseif engineVoice then
        -- Returns at once unless the engine or vehicle kind changed
        EngineAudio.SetProfile(engineVoice, EngineSoundConfig.ForEngine(vehicle.Kind, config.Layout, config.CylinderCount, EngineGeometry.GetDisplacement(config) * 1000, config.Crank.Arrangement == "Crossplane"))
        local turbo = config.ForcedInduction
        EngineAudio.Update(engineVoice, {
            Rpm = state.Rpm,
            -- The limiter cuts fuel on and off faster than the ear hears; treat it as running
            IsRunning = state.IsRunning or ((state.RevLimiterActive or state.OverrunCutActive) and input.IgnitionOn),
            -- Exhaust loudness follows the charge in each cylinder, which follows manifold pressure
            LoadFraction = (state.ManifoldPressure / 101325 - IDLE_MANIFOLD_FRACTION) / (1 - IDLE_MANIFOLD_FRACTION),
            MaxRpm = config.Limits.RevLimitRpm,
            StarterEngaged = input.StarterEngaged,
            Throttle = input.Throttle,
            TurboSpeedFraction = if turbo then state.TurboSpeed / turbo.MaxShaftSpeed else nil,
            BoostPressure = state.BoostPressure - AMBIENT_PRESSURE,
        }, frameTime)
    end
end

-- Bound above the default character controls and sunk, so W and S drive the bench instead of walking
local function OnBenchKey(_actionName: string, inputState: Enum.UserInputState, inputObject: InputObject): Enum.ContextActionResult
    local pressed = inputState == Enum.UserInputState.Begin
    local released = inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel
    local key = inputObject.KeyCode

    if key == Enum.KeyCode.I then
        if pressed then ToggleIgnition() end
    elseif key == Enum.KeyCode.R then
        if pressed then SetStarter(true) elseif released then SetStarter(false) end
    elseif key == Enum.KeyCode.W then
        if pressed then keyThrottleHeld = true elseif released then keyThrottleHeld = false end
    elseif key == Enum.KeyCode.S then
        if pressed then input.Brake = 1 elseif released then input.Brake = 0 end
    elseif key == Enum.KeyCode.T then
        if pressed then ResetEngine() end
    elseif key == Enum.KeyCode.E then
        if pressed then ShiftByHand(1) end
    elseif key == Enum.KeyCode.Q then
        if pressed then ShiftByHand(-1) end
    elseif key == Enum.KeyCode.U then
        if pressed then ToggleSpeedUnits() end
    elseif key == Enum.KeyCode.LeftShift or key == Enum.KeyCode.RightShift then
        if pressed then clutchKeyHeld = true elseif released then clutchKeyHeld = false end
    elseif key == Enum.KeyCode.B then
        if pressed then CycleGearbox() end
    end

    return Enum.ContextActionResult.Sink
end

--PUBLIC--

function EngineBenchController.GetBuild(): (EngineTypes.EngineAssembly?, VehiclePartTypes.VehicleAssembly)
    return currentAssembly, vehicleAssembly
end

-- Puts a whole bike on the bench; the dyno, drag strip and live riding follow it
function EngineBenchController.SetBuild(assembly: EngineTypes.EngineAssembly, newVehicle: VehiclePartTypes.VehicleAssembly)
    vehicleAssembly = newVehicle
    SetAssembly(assembly)
end

-- Called whenever the engine, vehicle or tune on the bench changes
function EngineBenchController.SetBuildListener(listener: (() -> ())?)
    buildListener = listener
end

local init = false
function EngineBenchController.Init()
    if init then return end
    init = true

    local player = Players.LocalPlayer
    BuildGui(player:WaitForChild("PlayerGui") :: PlayerGui)
    SetAssembly(AssemblyConfig.Presets.Bike)
    GarageController.SetChangeListener(SetVehicleAssembly)
    ProfileController.SetLoadListeners(function(assembly: EngineTypes.EngineAssembly)
        if assembly.Tune then DynoController.SetTune(assembly.Tune :: EngineTypes.EcuTune) end
        SetAssembly(assembly)
    end, SetVehicleAssembly)
    RebuildVehicle()
    DynoController.SetTuneListener(function()
        local assembly = currentAssembly
        if assembly then SetAssembly(assembly) end
    end)

    local voice = EngineAudio.New(game:GetService("SoundService"))
    EngineAudio.SetProfile(voice, EngineSoundConfig.Motorcycle)
    engineVoice = voice

    ContextActionService:BindActionAtPriority("EngineBench", OnBenchKey, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.I, Enum.KeyCode.R, Enum.KeyCode.W, Enum.KeyCode.S, Enum.KeyCode.E, Enum.KeyCode.Q, Enum.KeyCode.U, Enum.KeyCode.T, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.B)
    RunService.Heartbeat:Connect(OnHeartbeat)
end

return EngineBenchController

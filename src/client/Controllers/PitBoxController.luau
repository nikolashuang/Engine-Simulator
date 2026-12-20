--!strict

--[[
    Pit box: one menu to tune the bike and go riding. The left half picks the bike and changes its
    ECU tune, with the server dyno under it; the right half picks the ride and starts it.

    It owns no build, tune or session: the bike is the bench's (EngineBenchController), the tune and
    the dyno runs are the dyno room's (DynoController) and the ride is LiveRaceController's, so every
    other panel shows the same thing. Simple mode explains each setting; Expert shows the numbers.

    The RIDE / TUNE button at the bottom of the screen or L opens it.
]]

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EngineTypes = require(Shared.Simulation.Engine.EngineTypes)
local EngineEcu = require(Shared.Simulation.Engine.EngineEcu)
local DynoTypes = require(Shared.Simulation.Dyno.DynoTypes)
local LiveSession = require(Shared.Simulation.Race.LiveSession)
local VehiclePartTypes = require(Shared.Simulation.Vehicle.VehiclePartTypes)
local AssemblyConfig = require(Shared.Engine.AssemblyConfig)
local FuelConfig = require(Shared.Engine.FuelConfig)
local TrackConfig = require(Shared.Race.TrackConfig)
local VehicleAssemblyConfig = require(Shared.Vehicle.VehicleAssemblyConfig)
local Units = require(Shared.Utilities.Units)
local Widgets = require(script.Parent.Parent.UI.Widgets)
local PitBoxRow = require(script.Parent.Parent.UI.PitBoxRow)
local DynoController = require(script.Parent.DynoController)
local EngineBenchController = require(script.Parent.EngineBenchController)
local LiveRaceController = require(script.Parent.LiveRaceController)

type Build = { Assembly: EngineTypes.EngineAssembly, Vehicle: VehiclePartTypes.VehicleAssembly }
type Half = { Heading: TextLabel, List: ScrollingFrame, Footer: Frame, Button: TextButton?, ButtonHeight: number, Texts: { TextLabel } }
type Row = { View: PitBoxRow.Row, Describe: (boolean) -> PitBoxRow.Content? }

local COLORS = Widgets.COLORS
local Label = Widgets.Label
local Button = Widgets.Button

local OPEN_KEY = Enum.KeyCode.L -- Not Tab: Roblox keeps that one for its player list
local MAX_SIZE = Vector2.new(1040, 700) -- px; smaller screens get a smaller panel whose halves scroll
local SCREEN_MARGIN = 10 -- px kept free around the panel
local PADDING = 12
local HEADER_HEIGHT = 44
local FOOTER_HEIGHT = 112
local COMPACT_HEIGHT = 480 -- px; a shorter panel (a phone) drops the titles and puts footer text beside the button
local COMPACT_FOOTER_HEIGHT = 56
local COMPACT_BUTTON_SHARE = 0.42 -- Of the footer's width
local LAUNCHER_SIZE = Vector2.new(240, 64)
local SPARK_STEP = 1 -- deg
local LAMBDA_STEP = 0.02
local BOOST_STEP = 10000 -- Pa (0.1 bar)
local LAUNCHER_ORDER = 5 -- Above the bench, under the full-screen rooms
local PANEL_ORDER = 20 -- Above everything

local GEARBOX_HINTS: { [string]: string } = {
    Automatic = "Shifts for you. You ride.",
    Sequential = "You choose the gear. The clutch works itself.",
    Manual = "You work the gears and the clutch. The engine can stall.",
}
local MODE_HINTS: { [string]: string } = {
    TimeTrial = "Ride laps and chase your best time.",
    Drag = "A quarter mile from a standing start.",
    TopSpeed = "A long straight to find out how fast the bike goes.",
}

local PitBoxController = {}

local panelGui: ScreenGui? = nil
local backdrop: Frame? = nil
local launcher: TextButton? = nil
local rows: { Row } = {}
local halves: { Half } = {}
local simpleButton: TextButton? = nil
local expertButton: TextButton? = nil
local powerLabel: TextLabel? = nil
local dynoLabel: TextLabel? = nil
local dynoButton: TextButton? = nil
local rideLabel: TextLabel? = nil
local rideButton: TextButton? = nil

local expert = false
local ride: LiveSession.LiveSettings = LiveRaceController.GetSettings()
local customBuild: Build? = nil -- The player's own build, kept so browsing presets does not lose it
local starting = false
local rideProblem: string? = nil

--BIKE--

local function GetPreset(key: string): Build
    return {
        Assembly = (AssemblyConfig.Presets :: any)[key],
        Vehicle = (VehicleAssemblyConfig.Presets :: any)[VehicleAssemblyConfig.ForEnginePreset(key)],
    }
end

-- Position in PRESET_ORDER of the bike on the bench; nil when it is the player's own build
local function FindPresetIndex(): number?
    local assembly, vehicle = EngineBenchController.GetBuild()
    for index, key in AssemblyConfig.PRESET_ORDER do
        local preset = GetPreset(key)
        if preset.Assembly == assembly and preset.Vehicle == vehicle then return index end
    end
    return nil
end

local function RememberCustomBuild()
    if FindPresetIndex() then return end
    local assembly, vehicle = EngineBenchController.GetBuild()
    if assembly then customBuild = { Assembly = assembly, Vehicle = vehicle } end
end

-- Own build (when there is one) first, then the presets
local function StepBike(direction: number)
    local first = if customBuild then 0 else 1
    local count = #AssemblyConfig.PRESET_ORDER - first + 1
    local index = ((FindPresetIndex() or first) - first + direction) % count + first
    local build = if index == 0 then customBuild :: Build else GetPreset(AssemblyConfig.PRESET_ORDER[index])
    EngineBenchController.SetBuild(build.Assembly, build.Vehicle)
end

local function GetClassName(presetKey: string): string
    for _, class in AssemblyConfig.CLASSES do
        if table.find(class.Presets, presetKey) then return class.Name end
    end
    return ""
end

local function HasBoost(): boolean
    local assembly = EngineBenchController.GetBuild()
    return assembly ~= nil and assembly.Parts.Turbo ~= nil
end

--DESCRIPTIONS--

-- "Stock", or how many steps away from the stock tune
local function Steps(difference: number, step: number, more: string, less: string): string
    local count = math.floor(math.abs(difference) / step + 0.5)
    if count == 0 then return "Stock" end
    return `{count} {if count == 1 then "step" else "steps"} {if difference > 0 then more else less}`
end

local function DescribeBike(_isExpert: boolean): PitBoxRow.Content
    local index = FindPresetIndex()
    if not index then
        local assembly = EngineBenchController.GetBuild()
        return { Caption = "Bike", Value = `{if assembly then assembly.Name else "-"} (your build)`, Hint = "The bike you built on the bench." }
    end
    local key = AssemblyConfig.PRESET_ORDER[index]
    return { Caption = "Bike", Value = GetPreset(key).Assembly.Name, Hint = `{GetClassName(key)} class. Bike {index} of {#AssemblyConfig.PRESET_ORDER}.` }
end

local function DescribeFuel(isExpert: boolean): PitBoxRow.Content
    local fuel = FuelConfig.Get(DynoController.GetTune().FuelGrade)
    local name = if not fuel then "?" elseif isExpert then `{fuel.Name} ({fuel.Octane} AKI)` else fuel.Name
    return { Caption = if isExpert then "Fuel grade" else "Fuel", Value = name, Hint = "A higher number resists knock, so the engine can take more spark." }
end

local function DescribeSpark(isExpert: boolean): PitBoxRow.Content
    local offset = DynoController.GetTune().SparkOffset
    return {
        Caption = if isExpert then "Spark offset" else "Spark",
        Value = if isExpert then string.format("%+.0f°", offset) else Steps(offset, SPARK_STEP, "more", "less"),
        Hint = "Stock is close to the best. Too much makes the engine knock and lose power.",
    }
end

local function DescribeLambda(isExpert: boolean): PitBoxRow.Content
    local tune = DynoController.GetTune()
    local fuel = FuelConfig.Get(tune.FuelGrade) or FuelConfig.Gasoline
    return {
        Caption = if isExpert then "Full-load lambda" else "Fuel mixture",
        Value = if isExpert
            then string.format("%.2f (AFR %.1f)", tune.WotLambda, tune.WotLambda * fuel.StoichiometricAfr)
            else Steps(tune.WotLambda - EngineEcu.DEFAULT_TUNE.WotLambda, LAMBDA_STEP, "leaner", "richer"),
        Hint = "Slightly rich makes the most power. Leaner saves fuel but knocks sooner.",
    }
end

local function DescribeBoost(isExpert: boolean): PitBoxRow.Content?
    if not HasBoost() then return nil end
    local boost = DynoController.GetTune().BoostTarget or 0
    return {
        Caption = if isExpert then "Boost target" else "Boost",
        Value = if isExpert
            then string.format("%.1f bar (%.1f psi)", Units.PascalsToBar(boost), Units.PascalsToPsi(boost))
            else string.format("%.0f%% of maximum", boost / EngineEcu.MAX_BOOST_TARGET * 100),
        Hint = "More boost = more power, but more heat and more knock.",
    }
end

local function DescribeKnock(isExpert: boolean): PitBoxRow.Content
    return {
        Caption = if isExpert then "Knock control" else "Engine protection",
        Value = if DynoController.GetTune().KnockControl then "On" else "OFF",
        Hint = "Takes spark away when the engine knocks. Off can break the engine.",
    }
end

local function DescribeOverrun(isExpert: boolean): PitBoxRow.Content
    return {
        Caption = if isExpert then "Overrun fuel cut" else "Fuel saver",
        Value = if DynoController.GetTune().OverrunFuelCut then "On" else "Off",
        Hint = "Stops the fuel while you slow down with the throttle closed.",
    }
end

local function DescribeMode(_isExpert: boolean): PitBoxRow.Content
    return { Caption = "Mode", Value = LiveRaceController.MODE_NAMES[ride.Mode], Hint = MODE_HINTS[ride.Mode] }
end

local function DescribeTrack(isExpert: boolean): PitBoxRow.Content?
    if ride.Mode ~= "TimeTrial" then return nil end
    local track = LiveSession.GetTrack(ride)
    if not track then return nil end
    local length = string.format("%.2f km", track.Length / 1000)
    local name = (TrackConfig.Get(ride.TrackId) :: any).Name
    return { Caption = "Track", Value = if isExpert then `{name} ({length})` else name, Hint = `One lap is {length}.` }
end

local function DescribeLaps(_isExpert: boolean): PitBoxRow.Content?
    if ride.Mode ~= "TimeTrial" then return nil end
    return { Caption = "Laps", Value = tostring(ride.Laps), Hint = "Your best lap counts." }
end

local function DescribeGearbox(_isExpert: boolean): PitBoxRow.Content
    return { Caption = "Gearbox", Value = ride.Transmission, Hint = GEARBOX_HINTS[ride.Transmission] }
end

local function FindAidsIndex(): number
    for index, aids in LiveRaceController.AIDS do
        if aids.Steering == ride.SteeringAssist and aids.Braking == ride.BrakingAssist then return index end
    end
    return 1
end

local function DescribeAids(_isExpert: boolean): PitBoxRow.Content
    local aids = LiveRaceController.AIDS[FindAidsIndex()]
    local hint = if aids.Steering then "The bike follows the track and slows for corners. You pick the line."
        elseif aids.Braking then "You steer. The bike slows for corners."
        else "You do it all. Brake before the corners."
    return { Caption = "Rider aids", Value = aids.Name, Hint = hint }
end

--CHANGES--

local function Cycle(list: { any }, current: any, direction: number): any
    local index = table.find(list, current) or 1
    return list[(index - 1 + direction) % #list + 1]
end

local function ChangeTune(change: (EngineTypes.EcuTune) -> ())
    local tune = DynoController.GetTune()
    change(tune)
    DynoController.SetTune(tune) -- Clamps it, and passes it to the bench and live riding
end

local function StepAids(direction: number)
    local list = LiveRaceController.AIDS
    local aids = list[(FindAidsIndex() - 1 + direction) % #list + 1]
    ride.SteeringAssist = aids.Steering
    ride.BrakingAssist = aids.Braking
end

--RENDER--

local function SameTable(a: any, b: any): boolean
    for key, value in a do
        if b[key] ~= value then return false end
    end
    for key in b do
        if a[key] == nil then return false end
    end
    return true
end

-- True while the run was made with the parts, settings and tune the bike has now
local function IsCurrent(run: DynoTypes.DynoRun): boolean
    local assembly = EngineBenchController.GetBuild()
    if not assembly then return false end
    return SameTable(run.Parts, assembly.Parts) and SameTable(run.Settings, assembly.Settings) and SameTable(run.Tune, DynoController.GetTune())
end

local function RenderDyno()
    local power, detail, button = powerLabel, dynoLabel, dynoButton
    if not power or not detail or not button then return end
    local status = DynoController.GetStatus()
    local run, previous = status.LastRun, status.PreviousRun

    button.Text = if status.Running then "Running..." else "Run dyno"
    button.BackgroundColor3 = if status.Running then COLORS.Track else COLORS.Torque
    button.TextColor3 = if status.Running then COLORS.Text else COLORS.Background

    if not run or not run.HasCurve then
        power.Text = "- hp   - N·m"
        detail.Text = if status.Text ~= "" then status.Text else "Run the dyno to see what this tune makes."
        detail.TextColor3 = status.Color
        return
    end

    power.Text = if expert
        then string.format("%.1f hp @ %.0f   %.1f N·m @ %.0f", Units.WattsToHorsepower(run.PeakPower), run.PeakPowerRpm, run.PeakTorque, run.PeakTorqueRpm)
        else string.format("%.0f hp   %.0f N·m", Units.WattsToHorsepower(run.PeakPower), run.PeakTorque)

    if status.Running then
        detail.Text = "The server is running the engine up to its rev limit."
        detail.TextColor3 = COLORS.Muted
    elseif status.Color == COLORS.Off or status.Color == COLORS.Accent then
        detail.Text = status.Text -- The last press was refused; the figures are from the run before it
        detail.TextColor3 = status.Color
    elseif not IsCurrent(run) then
        detail.Text = `From {run.Name} before your last change. Run the dyno again.`
        detail.TextColor3 = COLORS.Accent
    else
        local warnings = 0
        for _, warning in run.Warnings do
            if warning.Severity ~= "Info" then warnings += 1 end
        end
        local parts = {}
        if previous and previous.HasCurve and SameTable(previous.Parts, run.Parts) then
            table.insert(parts, string.format("%+.1f hp against the run before.", Units.WattsToHorsepower(run.PeakPower - previous.PeakPower)))
        end
        table.insert(parts, if warnings == 0 then "No warnings." else `{warnings} {if warnings == 1 then "warning" else "warnings"}: see the dyno room (G).`)
        detail.Text = table.concat(parts, " ")
        detail.TextColor3 = if warnings == 0 then COLORS.On else COLORS.Accent
    end
end

local function GetControlsText(): string
    if UserInputService.PreferredInput == Enum.PreferredInput.Touch then return "Use the buttons on the screen to ride." end
    if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then return "RT throttle, LT brake, left stick leans, RB / LB gears." end
    local clutch = if ride.Transmission == "Manual" then "Shift clutch, " else ""
    local gears = if ride.Transmission == "Automatic" then "" else "E / Q gears, "
    return `W throttle, S brake, A / D lean, {gears}{clutch}X leaves the track.`
end

local function ShowChoice(button: TextButton?, chosen: boolean)
    if not button then return end
    button.BackgroundColor3 = if chosen then COLORS.Accent else COLORS.Track
    button.TextColor3 = if chosen then COLORS.Background else COLORS.Text
end

local function Render()
    if not backdrop or not backdrop.Visible then return end

    for _, row in rows do
        PitBoxRow.Show(row.View, row.Describe(expert), not expert)
    end
    ShowChoice(simpleButton, not expert)
    ShowChoice(expertButton, expert)
    RenderDyno()

    if rideLabel then
        rideLabel.Text = rideProblem or GetControlsText()
        rideLabel.TextColor3 = if rideProblem then COLORS.Off else COLORS.Muted
    end
    if rideButton then
        rideButton.Text = if starting then "Starting..." else "RIDE NOW"
        rideButton.BackgroundColor3 = if starting then COLORS.Track else COLORS.On
        rideButton.TextColor3 = if starting then COLORS.Text else COLORS.Background
    end
end

--RIDE--

-- Riding hides every other screen and brings them back after, so leaving the track returns here
local function RideNow()
    if starting then return end
    starting = true
    rideProblem = nil
    Render()
    local ok, started, problem = pcall(LiveRaceController.StartWith, ride)
    starting = false
    if not ok then
        warn(`PitBoxController: {started}`)
        rideProblem = "Could not start the ride. Try again."
    elseif not started then
        rideProblem = problem or "Could not start the ride."
    end
    Render()
end

--OPEN AND CLOSE--

function PitBoxController.IsOpen(): boolean
    return backdrop ~= nil and (backdrop :: Frame).Visible
end

function PitBoxController.SetOpen(open: boolean)
    if not panelGui or not backdrop or not launcher then return end
    -- The panel's screen is off while riding and during a drag strip playback
    if open and (LiveRaceController.IsDriving() or not panelGui.Enabled) then return end
    if open then
        ride = LiveRaceController.GetSettings()
        rideProblem = nil
    end
    backdrop.Visible = open
    launcher.Visible = not open
    Render()
end

function PitBoxController.Toggle()
    PitBoxController.SetOpen(not PitBoxController.IsOpen())
end

--BUILD UI--

-- One half: a title, rows that scroll when they do not fit, and a footer that always stays in view
local function BuildHalf(parent: Instance, name: string, title: string, position: UDim2): Half
    local half = Instance.new("Frame")
    half.Name = name
    half.BackgroundColor3 = COLORS.Panel
    half.BorderSizePixel = 0
    half.Position = position
    half.Size = UDim2.new(0.5, -PADDING * 1.5, 1, -(HEADER_HEIGHT + PADDING * 3))
    half.Parent = parent
    Widgets.Corner(half, 8)

    local heading = Label(half, title, 18, COLORS.Accent, Enum.Font.GothamBlack)
    heading.Position = UDim2.fromOffset(PADDING, 8)
    heading.Size = UDim2.new(1, -PADDING * 2, 0, 24)

    local list = Instance.new("ScrollingFrame")
    list.Name = "Rows"
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.CanvasSize = UDim2.new()
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.ScrollingDirection = Enum.ScrollingDirection.Y
    list.ScrollBarThickness = 4
    list.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
    list.Parent = half
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 8)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = list

    local footer = Instance.new("Frame")
    footer.Name = "Footer"
    footer.BackgroundTransparency = 1
    footer.AnchorPoint = Vector2.new(0, 1)
    footer.Position = UDim2.new(0, PADDING, 1, -PADDING)
    footer.Parent = half

    local built: Half = { Heading = heading, List = list, Footer = footer, Button = nil, ButtonHeight = 0, Texts = {} }
    table.insert(halves, built)
    return built
end

local function ApplyLayout(height: number)
    local compact = height < COMPACT_HEIGHT
    local top = if compact then 8 else 38
    local footerHeight = if compact then COMPACT_FOOTER_HEIGHT else FOOTER_HEIGHT
    for _, half in halves do
        half.Heading.Visible = not compact
        half.List.Position = UDim2.fromOffset(PADDING, top)
        half.List.Size = UDim2.new(1, -PADDING * 2, 1, -(top + footerHeight + PADDING * 2))
        half.Footer.Size = UDim2.new(1, -PADDING * 2, 0, footerHeight)
        for _, text in half.Texts do
            text.Size = UDim2.new(if compact then UDim.new(1 - COMPACT_BUTTON_SHARE, -8) else UDim.new(1, 0), text.Size.Y)
        end
        local button = half.Button
        if button then
            button.Size = if compact then UDim2.fromScale(COMPACT_BUTTON_SHARE, 1) else UDim2.new(1, 0, 0, half.ButtonHeight)
        end
    end
end

local function AddRow(list: Instance, name: string, describe: (boolean) -> PitBoxRow.Content?, onStep: (number) -> ())
    local view = PitBoxRow.New(list, name, #rows + 1, function(direction)
        onStep(direction)
        Render()
    end)
    table.insert(rows, { View = view, Describe = describe })
end

local function BuildHeader(root: Frame)
    local title = Label(root, "PIT BOX", 24, COLORS.Text, Enum.Font.GothamBlack)
    title.Position = UDim2.fromOffset(PADDING, PADDING)
    title.Size = UDim2.new(1, -280, 0, HEADER_HEIGHT)

    local right = PADDING
    local function HeaderButton(name: string, text: string, width: number, gap: number, onActivated: () -> ()): TextButton
        local button = Button(root, text, COLORS.Track)
        button.Name = name
        button.AnchorPoint = Vector2.new(1, 0)
        button.Position = UDim2.new(1, -right, 0, PADDING)
        button.Size = UDim2.fromOffset(width, HEADER_HEIGHT)
        button.Activated:Connect(onActivated)
        right += width + gap
        return button
    end
    HeaderButton("Close", "X", HEADER_HEIGHT, 16, function() PitBoxController.SetOpen(false) end)
    expertButton = HeaderButton("Expert", "Expert", 90, 4, function()
        expert = true
        Render()
    end)
    simpleButton = HeaderButton("Simple", "Simple", 90, 0, function()
        expert = false
        Render()
    end)
end

local function BuildTuneHalf(root: Frame)
    local half = BuildHalf(root, "Tune", "TUNE", UDim2.fromOffset(PADDING, HEADER_HEIGHT + PADDING * 2))
    local list, footer = half.List, half.Footer

    AddRow(list, "Bike", DescribeBike, StepBike)
    AddRow(list, "Fuel", DescribeFuel, function(direction)
        ChangeTune(function(tune) tune.FuelGrade = Cycle(FuelConfig.GRADE_ORDER, tune.FuelGrade, direction) end)
    end)
    AddRow(list, "Spark", DescribeSpark, function(direction)
        ChangeTune(function(tune) tune.SparkOffset += direction * SPARK_STEP end)
    end)
    AddRow(list, "Lambda", DescribeLambda, function(direction)
        ChangeTune(function(tune) tune.WotLambda += direction * LAMBDA_STEP end)
    end)
    AddRow(list, "Boost", DescribeBoost, function(direction)
        ChangeTune(function(tune) tune.BoostTarget = (tune.BoostTarget or 0) + direction * BOOST_STEP end)
    end)
    AddRow(list, "Knock", DescribeKnock, function()
        ChangeTune(function(tune) tune.KnockControl = not tune.KnockControl end)
    end)
    AddRow(list, "Overrun", DescribeOverrun, function()
        ChangeTune(function(tune) tune.OverrunFuelCut = not tune.OverrunFuelCut end)
    end)

    local power = Label(footer, "", 20, COLORS.Text, Enum.Font.GothamBlack)
    power.Name = "Power"
    power.Size = UDim2.new(1, 0, 0, 26)
    power.TextScaled = true
    local limit = Instance.new("UITextSizeConstraint")
    limit.MaxTextSize = 20
    limit.Parent = power
    powerLabel = power

    local detail = Label(footer, "", 13, COLORS.Muted)
    detail.Name = "Detail"
    detail.Position = UDim2.fromOffset(0, 26)
    detail.Size = UDim2.new(1, 0, 0, 32)
    detail.TextWrapped = true
    detail.TextTruncate = Enum.TextTruncate.AtEnd
    dynoLabel = detail

    local run = Button(footer, "Run dyno", COLORS.Torque)
    run.Name = "RunDyno"
    run.TextSize = 17
    run.AnchorPoint = Vector2.new(1, 1)
    run.Position = UDim2.fromScale(1, 1)
    run.Activated:Connect(function() DynoController.RunDyno() end)
    dynoButton = run
    half.Button, half.ButtonHeight, half.Texts = run, 48, { power, detail }
end

local function BuildRideHalf(root: Frame)
    local half = BuildHalf(root, "Ride", "RIDE", UDim2.new(0.5, PADDING * 0.5, 0, HEADER_HEIGHT + PADDING * 2))
    local list, footer = half.List, half.Footer

    AddRow(list, "Mode", DescribeMode, function(direction) ride.Mode = Cycle(LiveRaceController.MODES, ride.Mode, direction) end)
    AddRow(list, "Track", DescribeTrack, function(direction) ride.TrackId = Cycle(TrackConfig.CIRCUIT_ORDER, ride.TrackId, direction) end)
    AddRow(list, "Laps", DescribeLaps, function(direction) ride.Laps = math.clamp(ride.Laps + direction, 1, LiveSession.MAX_LAPS) end)
    AddRow(list, "Gearbox", DescribeGearbox, function(direction) ride.Transmission = Cycle(LiveRaceController.TRANSMISSIONS, ride.Transmission, direction) end)
    AddRow(list, "Aids", DescribeAids, StepAids)

    local text = Label(footer, "", 13, COLORS.Muted)
    text.Name = "Status"
    text.Size = UDim2.new(1, 0, 0, 36)
    text.TextWrapped = true
    text.TextTruncate = Enum.TextTruncate.AtEnd
    rideLabel = text

    local start = Button(footer, "RIDE NOW", COLORS.On)
    start.Name = "RideNow"
    start.Font = Enum.Font.GothamBlack
    start.TextSize = 24
    start.TextColor3 = COLORS.Background
    start.AnchorPoint = Vector2.new(1, 1)
    start.Position = UDim2.fromScale(1, 1)
    start.Activated:Connect(RideNow)
    rideButton = start
    half.Button, half.ButtonHeight, half.Texts = start, 68, { text }
end

local function BuildPanel(playerGui: PlayerGui)
    local screen = Instance.new("ScreenGui")
    screen.Name = "PitBox"
    screen.ResetOnSpawn = false
    screen.DisplayOrder = PANEL_ORDER
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    panelGui = screen

    local shade = Instance.new("Frame")
    shade.Name = "Backdrop"
    shade.BackgroundColor3 = Color3.new(0, 0, 0)
    shade.BackgroundTransparency = 0.4
    shade.BorderSizePixel = 0
    shade.Size = UDim2.fromScale(1, 1)
    shade.Active = true -- Clicks do not reach the bench behind it
    shade.Visible = false
    shade.Parent = screen
    backdrop = shade

    local root = Instance.new("Frame")
    root.Name = "Root"
    root.BackgroundColor3 = COLORS.Background
    root.BorderSizePixel = 0
    root.AnchorPoint = Vector2.new(0.5, 0.5)
    root.Position = UDim2.fromScale(0.5, 0.5)
    root.Size = UDim2.new(1, -SCREEN_MARGIN * 2, 1, -SCREEN_MARGIN * 2)
    root.Parent = shade
    Widgets.Corner(root, 10)
    local limit = Instance.new("UISizeConstraint")
    limit.MaxSize = MAX_SIZE
    limit.Parent = root

    BuildHeader(root)
    BuildTuneHalf(root)
    BuildRideHalf(root)
    root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() ApplyLayout(root.AbsoluteSize.Y) end)
    ApplyLayout(MAX_SIZE.Y)
    screen.Parent = playerGui
end

local function BuildLauncher(playerGui: PlayerGui)
    local screen = Instance.new("ScreenGui")
    screen.Name = "PitBoxLauncher"
    screen.ResetOnSpawn = false
    screen.DisplayOrder = LAUNCHER_ORDER
    screen.Parent = playerGui

    local button = Button(screen, "", COLORS.Accent)
    button.Name = "Open"
    button.Font = Enum.Font.GothamBlack
    button.TextSize = 20
    button.TextColor3 = COLORS.Background
    button.AnchorPoint = Vector2.new(0.5, 1)
    button.Position = UDim2.new(0.5, 0, 1, -14)
    button.Size = UDim2.fromOffset(LAUNCHER_SIZE.X, LAUNCHER_SIZE.Y)
    button.Activated:Connect(function() PitBoxController.SetOpen(true) end)
    launcher = button

    local function ShowKey()
        local keyboard = UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
        button.Text = if keyboard then `RIDE / TUNE  [{OPEN_KEY.Name}]` else "RIDE / TUNE"
        Render()
    end
    UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(ShowKey)
    ShowKey()
end

local function OnOpenKey(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
    if LiveRaceController.IsDriving() or UserInputService:GetFocusedTextBox() or GuiService.MenuIsOpen then return Enum.ContextActionResult.Pass end
    if inputState == Enum.UserInputState.Begin then PitBoxController.Toggle() end
    return Enum.ContextActionResult.Sink
end

local init = false
function PitBoxController.Init()
    if init then return end
    init = true

    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
    BuildPanel(playerGui)
    BuildLauncher(playerGui)
    RememberCustomBuild()
    DynoController.SetChangeListener(Render)
    EngineBenchController.SetBuildListener(function()
        RememberCustomBuild()
        Render()
    end)
    ContextActionService:BindActionAtPriority("PitBox", OnOpenKey, false, Enum.ContextActionPriority.High.Value + 3, OPEN_KEY)
end

return PitBoxController

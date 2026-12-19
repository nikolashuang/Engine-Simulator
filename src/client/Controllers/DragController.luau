--!strict

--[[
    Drag strip (Phase 10). Two lanes: A is the bench build with the player's tune, B is any preset.
    Each lane picks a vehicle, gearing, launch rpm and shift rpm. The server runs the race
    (DragService) and returns the timing slip and telemetry; this controller only shows them,
    as a slip table, a speed/rpm graph and a 3D playback on a strip built in the workspace.

    H opens and closes the strip, Enter races, P plays the last race back in 3D.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EngineTypes = require(Shared.Simulation.Engine.EngineTypes)
local EngineAssembly = require(Shared.Simulation.Engine.EngineAssembly)
local RaceTypes = require(Shared.Simulation.Race.RaceTypes)
local DragRace = require(Shared.Simulation.Race.DragRace)
local DragRequest = require(Shared.Simulation.Race.DragRequest)
local AssemblyConfig = require(Shared.Engine.AssemblyConfig)
local VehiclePartTypes = require(Shared.Simulation.Vehicle.VehiclePartTypes)
local VehicleBuild = require(Shared.Simulation.Vehicle.VehicleBuild)
local VehicleAssemblyConfig = require(Shared.Vehicle.VehicleAssemblyConfig)
local GearingConfig = require(Shared.Vehicle.GearingConfig)
local Units = require(Shared.Utilities.Units)
local DynoGraph = require(script.Parent.Parent.UI.DynoGraph)
local Widgets = require(script.Parent.Parent.UI.Widgets)

type Entrant = RaceTypes.Entrant
type RaceResult = RaceTypes.RaceResult
type LaneResult = RaceTypes.LaneResult

local COLORS = Widgets.COLORS
local Label = Widgets.Label
local Button = Widgets.Button
local Panel = Widgets.Panel

local DESIGN_SIZE = Vector2.new(1480, 880)
local GRAPH_SIZE = Vector2.new(560, 330)
local REMOTE_TIMEOUT = 10 -- s
local RPM_STEP = 250
local LANE_COLORS = { Color3.fromRGB(90, 170, 255), Color3.fromRGB(255, 150, 70) }
local LANE_COMPARE_COLORS = { Color3.fromRGB(150, 205, 255), Color3.fromRGB(255, 200, 150) }

-- 3D strip (presentation only)
local STUDS_PER_METER = 1 / 0.28
local STRIP_ORIGIN = Vector3.new(-200, 0.6, 300) -- Start line, lanes run along +X
local LANE_OFFSET = 8 -- studs from the centre line
local SHUTDOWN_LENGTH = 120 -- m past the finish
local PLAYBACK_HOLD = 2.5 -- s to stay on the finish before handing the camera back

local DragController = {}

local gui: ScreenGui? = nil
local root: Frame? = nil
local runRemote: RemoteFunction? = nil
local running = false
local lastResult: RaceResult? = nil
local playing = false

local benchAssembly: EngineTypes.EngineAssembly = AssemblyConfig.Presets.Bike
local benchVehicle: VehiclePartTypes.VehicleAssembly = VehicleAssemblyConfig.Presets.Supersport
local benchTune: EngineTypes.EcuTune? = nil
local opponentPresetIndex = 1
local lanes: { Entrant } = {}

local laneLabels: { { [string]: TextLabel } } = { {}, {} }
local statusLabel: TextLabel? = nil
local winnerLabel: TextLabel? = nil
local slipGrid: Frame? = nil
local graph: DynoGraph.Graph? = nil
local playbackLabel: TextLabel? = nil
local strip: Folder? = nil

--LANES--

local function PresetKey(): string
    return AssemblyConfig.PRESET_ORDER[opponentPresetIndex]
end

local function NewLane(index: number): Entrant
    if index == 1 then
        local assembly = if benchTune then EngineAssembly.WithTune(benchAssembly, benchTune) else benchAssembly
        return DragRace.NewEntrant(assembly.Name, assembly, benchVehicle)
    end
    local key = PresetKey()
    local vehicle = (VehicleAssemblyConfig.Presets :: any)[VehicleAssemblyConfig.ForEnginePreset(key)]
    return DragRace.NewEntrant(key, (AssemblyConfig.Presets :: any)[key], vehicle)
end

local function Kind(entrant: Entrant): string
    local chassis = VehicleBuild.GetPart(entrant.Vehicle.Parts.Chassis)
    return if chassis then (chassis :: any).Kind else "Motorcycle"
end

local function Options(entrant: Entrant): GearingConfig.GearingOptions
    return GearingConfig.ForKind(Kind(entrant))
end

local function OptionName(list: { any }, id: string): string
    for _, option in list do
        if option.Id == id then return option.Name end
    end
    return id
end

local function RenderLanes()
    for index, entrant in lanes do
        local labels = laneLabels[index]
        local options = Options(entrant)
        local build = VehicleBuild.Build(entrant.Vehicle, entrant.Assembly)
        if labels.Build then labels.Build.Text = entrant.Name end
        if labels.Vehicle then
            labels.Vehicle.Text = if build.Vehicle then string.format("%s, %.0f kg", entrant.Vehicle.Name, build.Vehicle.Mass) else `{entrant.Vehicle.Name}: does not fit`
            labels.Vehicle.TextColor3 = if build.Vehicle then COLORS.Text else COLORS.Off
        end
        if labels.Gearset then labels.Gearset.Text = OptionName(options.Gearsets, entrant.Vehicle.GearsetId) end
        if labels.FinalDrive then labels.FinalDrive.Text = `Final drive {OptionName(options.FinalDrives, entrant.Vehicle.FinalDriveId)}` end
        if labels.Launch then labels.Launch.Text = `Launch {entrant.LaunchRpm} rpm` end
        if labels.Shift then labels.Shift.Text = `Shift {entrant.ShiftRpm} rpm (limit {entrant.Assembly.Settings.RevLimitRpm})` end
    end
end

local function ResetLane(index: number)
    lanes[index] = NewLane(index)
    RenderLanes()
end

local function CycleVehicle(index: number)
    local entrant = lanes[index]
    local order = VehicleAssemblyConfig.PRESET_ORDER
    local current = table.find(order, entrant.Vehicle.Name) or 0
    entrant.Vehicle = (VehicleAssemblyConfig.Presets :: any)[order[current % #order + 1]]
    RenderLanes()
end

local function CycleOption(index: number, field: "GearsetId" | "FinalDriveId")
    local entrant = lanes[index]
    local options = Options(entrant)
    local list: { any } = if field == "GearsetId" then options.Gearsets else options.FinalDrives
    local current = 1
    for position, option in list do
        if option.Id == (entrant.Vehicle :: any)[field] then current = position end
    end
    local nextId = list[current % #list + 1].Id
    entrant.Vehicle = if field == "GearsetId" then VehicleBuild.WithGearing(entrant.Vehicle, nextId) else VehicleBuild.WithGearing(entrant.Vehicle, nil, nextId)
    RenderLanes()
end

local function StepRpm(index: number, field: "LaunchRpm" | "ShiftRpm", direction: number)
    local entrant = lanes[index]
    local limit = entrant.Assembly.Settings.RevLimitRpm
    local value = (entrant :: any)[field] + direction * RPM_STEP
    ;(entrant :: any)[field] = math.clamp(value, DragRequest.RPM_RANGE.MIN, limit)
    RenderLanes()
end

local function CycleOpponent(direction: number)
    opponentPresetIndex = (opponentPresetIndex - 1 + direction) % #AssemblyConfig.PRESET_ORDER + 1
    ResetLane(2)
end

--RESULTS--

local function SetStatus(text: string, color: Color3)
    if not statusLabel then return end
    statusLabel.Text = text
    statusLabel.TextColor3 = color
end

local function Seconds(value: number?): string
    return if value then string.format("%.3f s", value) else "-"
end

local function Speed(value: number?): string
    if not value then return "-" end
    return string.format("%.1f km/h (%.1f mph)", Units.MetersPerSecondToKilometersPerHour(value), Units.MetersPerSecondToMilesPerHour(value))
end

local function RenderSlip(result: RaceResult)
    local grid = slipGrid
    if not grid then return end
    grid:ClearAllChildren()

    local layout = Instance.new("UIGridLayout")
    layout.CellSize = UDim2.fromOffset(186, 19)
    layout.CellPadding = UDim2.fromOffset(4, 3)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = grid

    local order = 0
    local function Cell(text: string, color: Color3)
        order += 1
        local cell = Label(grid, text, 12, color)
        cell.LayoutOrder = order
        cell.TextTruncate = Enum.TextTruncate.AtEnd
    end

    local a = result.Lanes[1]
    local b = result.Lanes[2]
    Cell("", COLORS.Muted)
    Cell(`A: {a.Name}`, LANE_COLORS[1])
    Cell(`B: {b.Name}`, LANE_COLORS[2])

    local function Row(title: string, format: (LaneResult) -> string)
        Cell(title, COLORS.Muted)
        Cell(format(a), COLORS.Text)
        Cell(format(b), COLORS.Text)
    end
    Row("Vehicle", function(lane) return lane.VehicleName end)
    Row("Build", function(lane) return lane.Outcome end)
    Row("60 ft", function(lane) return Seconds(lane.Slip.SixtyFoot) end)
    Row("330 ft", function(lane) return Seconds(lane.Slip.ThreeThirtyFoot) end)
    Row("1/8 mile", function(lane) return Seconds(lane.Slip.EighthMile) end)
    Row("1/8 mile trap", function(lane) return Speed(lane.Slip.EighthMileSpeed) end)
    Row("1000 ft", function(lane) return Seconds(lane.Slip.ThousandFoot) end)
    Row("1/4 mile ET", function(lane) return Seconds(lane.Slip.QuarterMile) end)
    Row("1/4 mile trap", function(lane) return Speed(lane.Slip.QuarterMileSpeed) end)
    Row("Green to finish", function(lane) return if lane.FinishTime then Seconds(lane.FinishTime) else `DNF: {lane.DidNotFinish or "?"}` end)
    Row("Wheelspin", function(lane) return Seconds(lane.WheelspinTime) end)
    Row("Shifts", function(lane) return tostring(lane.Shifts) end)
    Row("Clutch at finish", function(lane) return string.format("%.0f°C", Units.KelvinToCelsius(lane.ClutchTemperature)) end)

    if winnerLabel then
        local winner = result.Winner
        if winner then
            winnerLabel.Text = string.format("Lane %s wins by %.3f s", if winner == 1 then "A" else "B", result.Margin or 0)
            winnerLabel.TextColor3 = LANE_COLORS[winner]
        elseif result.Lanes[1].Finished or result.Lanes[2].Finished then
            winnerLabel.Text = "Dead heat"
            winnerLabel.TextColor3 = COLORS.Text
        else
            winnerLabel.Text = "Nobody finished"
            winnerLabel.TextColor3 = COLORS.Off
        end
    end
end

local function RenderGraph(result: RaceResult)
    if not graph then return end

    local speedSeries: { DynoGraph.Series } = {}
    local rpmSeries: { DynoGraph.Series } = {}
    local maxTime = 1
    for index, lane in result.Lanes do
        local speeds, rpms = {}, {}
        for _, sample in lane.Telemetry do
            table.insert(speeds, Vector2.new(sample.Time, Units.MetersPerSecondToKilometersPerHour(sample.Speed)))
            table.insert(rpms, Vector2.new(sample.Time, sample.Rpm))
            maxTime = math.max(maxTime, sample.Time)
        end
        local dashed = index == 2
        table.insert(speedSeries, { Name = "Speed (km/h)", Color = LANE_COLORS[index], Points = speeds, Dashed = dashed })
        table.insert(rpmSeries, { Name = "RPM", Color = LANE_COMPARE_COLORS[index], Points = rpms, Dashed = dashed })
    end
    DynoGraph.Draw(graph, speedSeries, rpmSeries, 0, maxTime, { Name = "Time from green (s)", Step = 2, Divisor = 1 })
end

function DragController.Race()
    if running or playing then return end
    local remote = runRemote
    if not remote then
        SetStatus("The drag strip server is not ready.", COLORS.Off)
        return
    end

    running = true
    SetStatus("Racing on the server...", COLORS.Accent)
    local request = { Lanes = { DragRequest.FromEntrant(lanes[1]), DragRequest.FromEntrant(lanes[2]) } }
    local ok, response = pcall(function()
        return remote:InvokeServer(request)
    end)
    running = false

    if not ok or type(response) ~= "table" then
        SetStatus("The race request failed.", COLORS.Off)
        return
    end
    if not response.Ok then
        SetStatus(response.Error or "The race was refused.", COLORS.Off)
        return
    end

    local result = response.Result :: RaceResult
    lastResult = result
    RenderSlip(result)
    RenderGraph(result)
    SetStatus("Done. Press P (or Watch) to see it on the strip.", COLORS.On)
end

--3D PLAYBACK--

local function Block(parent: Instance, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?): Part
    local part = Instance.new("Part")
    part.Anchored = true
    part.CanCollide = false
    part.CastShadow = false
    part.Size = size
    part.CFrame = cframe
    part.Color = color
    part.Material = material or Enum.Material.SmoothPlastic
    part.TopSurface = Enum.SurfaceType.Smooth
    part.BottomSurface = Enum.SurfaceType.Smooth
    part.Parent = parent
    return part
end

local function StripPoint(distance: number, lane: number): Vector3
    local side = if lane == 1 then -LANE_OFFSET else LANE_OFFSET
    return STRIP_ORIGIN + Vector3.new(distance * STUDS_PER_METER, 0, side)
end

local function BuildStrip(): Folder
    local existing = strip
    if existing and existing.Parent then return existing end

    local folder = Instance.new("Folder")
    folder.Name = "DragStrip"
    local length = (DragRace.QUARTER_MILE + SHUTDOWN_LENGTH) * STUDS_PER_METER
    local tarmac = Color3.fromRGB(45, 45, 50)
    Block(folder, Vector3.new(length + 60, 1, LANE_OFFSET * 4), CFrame.new(STRIP_ORIGIN + Vector3.new(length / 2 - 30, -0.6, 0)), tarmac, Enum.Material.Asphalt)
    Block(folder, Vector3.new(length + 60, 1.2, 0.6), CFrame.new(STRIP_ORIGIN + Vector3.new(length / 2 - 30, -0.4, 0)), Color3.new(1, 1, 1))

    local marks = {
        { 0, Color3.fromRGB(80, 200, 120) },
        { 60 * 0.3048, Color3.fromRGB(200, 200, 200) },
        { DragRace.EIGHTH_MILE, Color3.fromRGB(255, 220, 90) },
        { DragRace.QUARTER_MILE, Color3.fromRGB(220, 60, 60) },
    }
    for _, mark in marks do
        local x = (mark[1] :: number) * STUDS_PER_METER
        Block(folder, Vector3.new(1.2, 1.2, LANE_OFFSET * 4), CFrame.new(STRIP_ORIGIN + Vector3.new(x, -0.35, 0)), mark[2] :: Color3)
        Block(folder, Vector3.new(1, 14, 1), CFrame.new(STRIP_ORIGIN + Vector3.new(x, 7, -LANE_OFFSET * 2 - 1)), mark[2] :: Color3)
        Block(folder, Vector3.new(1, 14, 1), CFrame.new(STRIP_ORIGIN + Vector3.new(x, 7, LANE_OFFSET * 2 + 1)), mark[2] :: Color3)
    end

    folder.Parent = workspace
    strip = folder
    return folder
end

-- A plain body and wheels; size from the vehicle kind
local function BuildVehicleModel(parent: Instance, lane: number, motorcycle: boolean): Model
    local model = Instance.new("Model")
    model.Name = `Lane{lane}`
    local color = LANE_COLORS[lane]
    local wheelColor = Color3.fromRGB(25, 25, 28)
    if motorcycle then
        Block(model, Vector3.new(7.5, 3, 1.6), CFrame.new(0, 3.2, 0), color)
        Block(model, Vector3.new(1.4, 4.4, 4.4), CFrame.new(-2.9, 2.2, 0) * CFrame.Angles(0, math.rad(90), 0), wheelColor)
        Block(model, Vector3.new(1.4, 4.4, 4.4), CFrame.new(2.9, 2.2, 0) * CFrame.Angles(0, math.rad(90), 0), wheelColor)
    else
        Block(model, Vector3.new(14.5, 4, 6.4), CFrame.new(0, 3.2, 0), color)
        Block(model, Vector3.new(7, 2.4, 5.6), CFrame.new(-1, 6.4, 0), color:Lerp(Color3.new(0, 0, 0), 0.3))
        for _, x in { -4.8, 4.8 } do
            for _, z in { -3.3, 3.3 } do
                Block(model, Vector3.new(2.2, 2.2, 0.9), CFrame.new(x, 1.1, z), wheelColor)
            end
        end
    end
    model.WorldPivot = CFrame.new() -- Pivot on the ground under the vehicle's middle (no PrimaryPart, which would override it)
    model.Parent = parent
    return model
end

-- Distance at a playback time, interpolated between telemetry samples
local function DistanceAt(telemetry: { RaceTypes.TelemetrySample }, time: number): (number, number)
    if #telemetry == 0 then return 0, 0 end
    for index = 2, #telemetry do
        local b = telemetry[index]
        if b.Time >= time then
            local a = telemetry[index - 1]
            local fraction = if b.Time > a.Time then (time - a.Time) / (b.Time - a.Time) else 1
            return a.Distance + fraction * (b.Distance - a.Distance), a.Speed + fraction * (b.Speed - a.Speed)
        end
    end
    local last = telemetry[#telemetry]
    return last.Distance, last.Speed
end

function DragController.Playback()
    local result = lastResult
    if not result or playing then return end
    playing = true

    local folder = BuildStrip()
    local models: { Model } = {}
    for index, lane in result.Lanes do
        local motorcycle = lane.VehicleKind == "Motorcycle"
        models[index] = BuildVehicleModel(folder, index, motorcycle)
    end

    local camera = workspace.CurrentCamera
    local previousType = camera.CameraType
    camera.CameraType = Enum.CameraType.Scriptable
    if root then (root :: Frame).Visible = false end
    if playbackLabel then (playbackLabel :: TextLabel).Visible = true end
    -- Clear the view: hide every other screen (bench, dyno room) until playback ends
    local hidden: { ScreenGui } = {}
    for _, other in Players.LocalPlayer.PlayerGui:GetChildren() do
        if other:IsA("ScreenGui") and other ~= gui and other.Enabled then
            other.Enabled = false
            table.insert(hidden, other)
        end
    end

    local endTime = 0
    for _, lane in result.Lanes do
        local last = lane.Telemetry[#lane.Telemetry]
        if last then endTime = math.max(endTime, last.Time) end
    end

    local clock = 0
    local connection: RBXScriptConnection? = nil
    connection = RunService.RenderStepped:Connect(function(frameTime: number)
        clock += frameTime
        local time = math.min(clock, endTime)
        local lead = 0
        local texts = {}
        for index, lane in result.Lanes do
            local distance, speed = DistanceAt(lane.Telemetry, time)
            lead = math.max(lead, distance)
            local position = StripPoint(distance, index)
            models[index]:PivotTo(CFrame.new(position - Vector3.new(7, 0.1, 0)))
            table.insert(texts, string.format("%s %s: %.0f m  %.0f km/h", if index == 1 then "A" else "B", lane.Name, math.min(distance, DragRace.QUARTER_MILE), Units.MetersPerSecondToKilometersPerHour(speed)))
        end
        if playbackLabel then (playbackLabel :: TextLabel).Text = string.format("%.2f s   ", time) .. table.concat(texts, "     ") end

        local focus = StripPoint(lead, 1) + Vector3.new(-10, 0, LANE_OFFSET)
        camera.CFrame = CFrame.lookAt(focus + Vector3.new(-45, 22, 55), focus + Vector3.new(15, 0, 0))

        if clock >= endTime + PLAYBACK_HOLD then
            if connection then connection:Disconnect() end
            for _, model in models do
                model:Destroy()
            end
            camera.CameraType = previousType
            if root then (root :: Frame).Visible = true end
            if playbackLabel then (playbackLabel :: TextLabel).Visible = false end
            for _, other in hidden do
                other.Enabled = true
            end
            playing = false
        end
    end)
end

-- Spectating: show a race someone else ran (from the race lobby) and play it on the strip
function DragController.Watch(result: RaceResult, title: string)
    if playing or not gui then return end
    lastResult = result
    RenderSlip(result)
    RenderGraph(result)
    SetStatus(`Replay: {title}`, COLORS.Accent);
    (gui :: ScreenGui).Enabled = true
    DragController.Playback()
end

--OPEN AND CLOSE--

function DragController.IsOpen(): boolean
    return gui ~= nil and (gui :: ScreenGui).Enabled
end

function DragController.SetOpen(open: boolean)
    if not gui or playing then return end
    if open then ResetLane(1) end
    (gui :: ScreenGui).Enabled = open
end

function DragController.Toggle()
    DragController.SetOpen(not DragController.IsOpen())
end

-- Called by the bench when its build, vehicle or tune changes; lane A follows it
function DragController.SetBench(assembly: EngineTypes.EngineAssembly?, vehicle: VehiclePartTypes.VehicleAssembly, tune: EngineTypes.EcuTune?)
    benchAssembly = assembly or AssemblyConfig.Presets.Bike
    benchVehicle = vehicle
    benchTune = tune
    if gui then ResetLane(1) end
end

--BUILD UI--

local function SmallButton(parent: Instance, text: string, onActivated: () -> ()): TextButton
    local button = Button(parent, text, COLORS.Track)
    button.TextSize = 13
    button.Size = UDim2.fromOffset(28, 26)
    button.Activated:Connect(onActivated)
    return button
end

-- A row: caption on the left, optional < > or - + buttons on the right
local function Row(parent: Instance, order: number, onLeft: (() -> ())?, onRight: (() -> ())?, symbols: { string }?): TextLabel
    local row = Instance.new("Frame")
    row.BackgroundTransparency = 1
    row.Size = UDim2.new(1, 0, 0, 26)
    row.LayoutOrder = order
    row.Parent = parent
    local text = Label(row, "", 13, COLORS.Text)
    text.Size = UDim2.new(1, -66, 1, 0)
    text.TextTruncate = Enum.TextTruncate.AtEnd
    local labels = symbols or { "<", ">" }
    if onLeft then
        local left = SmallButton(row, labels[1], onLeft)
        left.Position = UDim2.new(1, -60, 0, 0)
    end
    if onRight then
        local right = SmallButton(row, labels[2], onRight)
        right.Position = UDim2.new(1, -28, 0, 0)
    end
    return text
end

local function BuildLanePanel(parent: Instance, index: number, position: UDim2)
    local panel = Panel(parent, `Lane{index}`, position, UDim2.fromOffset(340, 300))
    local title = Label(panel, if index == 1 then "Lane A: your bench build" else "Lane B: opponent", 17, LANE_COLORS[index], Enum.Font.GothamBold)
    title.LayoutOrder = 1

    local labels = laneLabels[index]
    if index == 1 then
        labels.Build = Row(panel, 2)
    else
        labels.Build = Row(panel, 2, function() CycleOpponent(-1) end, function() CycleOpponent(1) end)
    end
    labels.Vehicle = if index == 1 then Row(panel, 3) else Row(panel, 3, nil, function() CycleVehicle(index) end)
    labels.Gearset = Row(panel, 4, nil, function() CycleOption(index, "GearsetId") end)
    labels.FinalDrive = Row(panel, 5, nil, function() CycleOption(index, "FinalDriveId") end)
    labels.Launch = Row(panel, 6, function() StepRpm(index, "LaunchRpm", -1) end, function() StepRpm(index, "LaunchRpm", 1) end, { "-", "+" })
    labels.Shift = Row(panel, 7, function() StepRpm(index, "ShiftRpm", -1) end, function() StepRpm(index, "ShiftRpm", 1) end, { "-", "+" })

    local note = Label(panel, if index == 1 then "Change the engine on the bench, the tune in the dyno room (G) and the vehicle in the garage (V)." else "Any preset engine in any preset vehicle it fits.", 11, COLORS.Muted)
    note.TextWrapped = true
    note.Size = UDim2.new(1, 0, 0, 30)
    note.LayoutOrder = 8
end

local function BuildGui(playerGui: PlayerGui)
    local screen = Instance.new("ScreenGui")
    screen.Name = "DragStrip"
    screen.ResetOnSpawn = false
    screen.IgnoreGuiInset = false
    screen.DisplayOrder = 11
    screen.Enabled = false
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local scaled = Widgets.ScaledRoot(screen, DESIGN_SIZE)
    scaled.BackgroundTransparency = 0
    root = scaled

    local header = Panel(scaled, "Header", UDim2.fromOffset(12, 12), UDim2.fromOffset(340, 196))
    local title = Label(header, "Drag strip: quarter mile", 22, COLORS.Text, Enum.Font.GothamBlack)
    title.LayoutOrder = 1
    local rules = Label(header, "Same launch for both: launch control at the launch rpm, clutch out in 0.2 s, full throttle, upshift at the shift rpm. ET starts at the stage beam.", 11, COLORS.Muted)
    rules.TextWrapped = true
    rules.Size = UDim2.new(1, 0, 0, 44)
    rules.LayoutOrder = 2
    local race = Button(header, "Race  [Enter]", COLORS.On)
    race.LayoutOrder = 3
    race.Activated:Connect(function() task.spawn(DragController.Race) end)
    local watch = Button(header, "Watch on the strip  [P]", COLORS.Torque)
    watch.LayoutOrder = 4
    watch.Activated:Connect(DragController.Playback)

    BuildLanePanel(scaled, 1, UDim2.fromOffset(12, 220))
    BuildLanePanel(scaled, 2, UDim2.fromOffset(12, 532))

    local results = Panel(scaled, "Results", UDim2.fromOffset(364, 12), UDim2.fromOffset(600, 856))
    local status = Label(results, "Set up both lanes and race.", 13, COLORS.Muted)
    status.LayoutOrder = 1
    statusLabel = status
    local winner = Label(results, "", 22, COLORS.Text, Enum.Font.GothamBlack)
    winner.LayoutOrder = 2
    winnerLabel = winner
    local grid = Instance.new("Frame")
    grid.BackgroundTransparency = 1
    grid.Size = UDim2.new(1, 0, 0, 340)
    grid.LayoutOrder = 3
    grid.Parent = results
    slipGrid = grid
    local graphHolder = Instance.new("Frame")
    graphHolder.BackgroundTransparency = 1
    graphHolder.Size = UDim2.fromOffset(GRAPH_SIZE.X, GRAPH_SIZE.Y + 40)
    graphHolder.LayoutOrder = 4
    graphHolder.Parent = results
    graph = DynoGraph.Create(graphHolder, GRAPH_SIZE)
    local legend = Label(results, "Solid = lane A, dashed = lane B. Light lines are engine rpm.", 11, COLORS.Muted)
    legend.LayoutOrder = 5

    local help = Panel(scaled, "Help", UDim2.fromOffset(976, 12), UDim2.fromOffset(492, 856))
    local helpTitle = Label(help, "Reading the slip", 16, COLORS.Text, Enum.Font.GothamBold)
    helpTitle.LayoutOrder = 1
    local helpText = Label(help, table.concat({
        "60 ft is the launch: traction, launch rpm and first gear decide it.",
        "",
        "Wheelspin is time with the driven tyre sliding. A sliding tyre grips about 25% less, so launching too high loses time; too low bogs the engine.",
        "",
        "Trap speed follows power; ET follows power, traction and gearing together.",
        "",
        "Shifting near the rev limit keeps the engine in its power band. A shift that drops it far below peak power is slow.",
        "",
        "Shorter final drives pull harder in each gear but need more shifts and may top out before the line.",
        "",
        "Clutch temperature rises with slip. Above its fade temperature it holds less torque.",
        "",
        "Every number comes from the same engine and vehicle model as the bench, run on the server at 1/240 s.",
    }, "\n"), 13, COLORS.Muted)
    helpText.TextWrapped = true
    helpText.TextYAlignment = Enum.TextYAlignment.Top
    helpText.Size = UDim2.new(1, 0, 0, 600)
    helpText.LayoutOrder = 2

    local overlay = Instance.new("TextLabel")
    overlay.Name = "Playback"
    overlay.BackgroundColor3 = COLORS.Background
    overlay.BackgroundTransparency = 0.2
    overlay.TextColor3 = COLORS.Text
    overlay.Font = Enum.Font.GothamBold
    overlay.TextSize = 18
    overlay.AnchorPoint = Vector2.new(0.5, 0)
    overlay.Position = UDim2.new(0.5, 0, 0, 12)
    overlay.Size = UDim2.fromOffset(900, 40)
    overlay.Visible = false
    overlay.Parent = screen
    Widgets.Corner(overlay, 8)
    playbackLabel = overlay

    screen.Parent = playerGui
    gui = screen
    lanes = { NewLane(1), NewLane(2) }
    RenderLanes()
end

local function OnDragKey(_actionName: string, inputState: Enum.UserInputState, inputObject: InputObject): Enum.ContextActionResult
    if inputState ~= Enum.UserInputState.Begin then return Enum.ContextActionResult.Pass end

    local key = inputObject.KeyCode
    if key == Enum.KeyCode.H then
        DragController.Toggle()
        return Enum.ContextActionResult.Sink
    end
    if not DragController.IsOpen() then return Enum.ContextActionResult.Pass end
    if key == Enum.KeyCode.Return then
        task.spawn(DragController.Race)
        return Enum.ContextActionResult.Sink
    end
    if key == Enum.KeyCode.P then
        DragController.Playback()
        return Enum.ContextActionResult.Sink
    end
    return Enum.ContextActionResult.Pass
end

local init = false
function DragController.Init()
    if init then return end
    init = true

    BuildGui(Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui)
    ContextActionService:BindActionAtPriority("DragStrip", OnDragKey, false, Enum.ContextActionPriority.High.Value + 2, Enum.KeyCode.H, Enum.KeyCode.Return, Enum.KeyCode.P)

    task.spawn(function()
        local remotes = ReplicatedStorage:WaitForChild("Remotes", REMOTE_TIMEOUT)
        local remote = if remotes then remotes:WaitForChild("RunDragRace", REMOTE_TIMEOUT) else nil
        if remote and remote:IsA("RemoteFunction") then
            runRemote = remote
        else
            SetStatus("The drag strip server did not start.", COLORS.Off)
        end
    end)
end

return DragController

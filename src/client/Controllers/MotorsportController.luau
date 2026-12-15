--!strict

--[[
    Motorsport events (Phase 13): circuit races, endurance, roll races and top speed runs.
    Lane A is the bench's build, tune and vehicle; lane B is a preset opponent. The server runs
    the event; this controller shows the results, a speed graph and, for circuits, a track map
    that replays the race from the telemetry. Spectated player races on a circuit open here too.

    K opens and closes it.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EngineTypes = require(Shared.Simulation.Engine.EngineTypes)
local EngineAssembly = require(Shared.Simulation.Engine.EngineAssembly)
local VehiclePartTypes = require(Shared.Simulation.Vehicle.VehiclePartTypes)
local DragRace = require(Shared.Simulation.Race.DragRace)
local DragRequest = require(Shared.Simulation.Race.DragRequest)
local Track = require(Shared.Simulation.Race.Track)
local RollRace = require(Shared.Simulation.Race.RollRace)
local MotorsportRequest = require(Shared.Simulation.Race.MotorsportRequest)
local TrackConfig = require(Shared.Race.TrackConfig)
local FuelConfig = require(Shared.Engine.FuelConfig)
local AssemblyConfig = require(Shared.Engine.AssemblyConfig)
local VehicleAssemblyConfig = require(Shared.Vehicle.VehicleAssemblyConfig)
local DynoGraph = require(script.Parent.Parent.UI.DynoGraph)
local Widgets = require(script.Parent.Parent.UI.Widgets)

local COLORS = Widgets.COLORS
local Label = Widgets.Label
local Button = Widgets.Button
local Panel = Widgets.Panel

local DESIGN_SIZE = Vector2.new(900, 600)
local MAP_SIZE = 260
local GRAPH_SIZE = Vector2.new(220, 200)
local LANE_COLORS = { Color3.fromRGB(90, 170, 255), Color3.fromRGB(255, 120, 90) }
local RPM_COLORS = { Color3.fromRGB(150, 205, 255), Color3.fromRGB(255, 185, 160) }
local EVENT_NAMES = { Circuit = "Circuit race", Endurance = "Endurance", Roll = "Roll race", TopSpeed = "Top speed run" }
local OPPONENTS = { { "Stock", "Hatchback" }, { "Turbo", "Coupe" }, { "Bike", "Supersport" }, { "LiterCP4", "Superbike" }, { "Turbo", "Hatchback" } }
local ROLL_SPEEDS = { 40, 60, 80, 100 } -- mph
local REPLAY_SPEED = 4 -- x real time for circuit replays
local KMH = 3.6
local FUEL_DENSITY = (FuelConfig.Get(FuelConfig.GRADE_ORDER[1]) :: any).Density -- kg/m^3, for litres shown
local MPH = 1 / 0.44704

local MotorsportController = {}

local gui: ScreenGui? = nil
local runRemote: RemoteFunction? = nil
local running = false
local eventIndex = 1
local trackIndex = 1
local laps: { [string]: number } = { Circuit = 3, Endurance = 10 }
local rollIndex = 2
local opponentIndex = 2

local benchAssembly: EngineTypes.EngineAssembly = AssemblyConfig.Presets.Stock
local benchVehicle: VehiclePartTypes.VehicleAssembly = VehicleAssemblyConfig.Presets.Hatchback
local benchTune: EngineTypes.EcuTune? = nil

local rowLabels: { [string]: TextLabel } = {}
local laneLabel: TextLabel? = nil
local statusLabel: TextLabel? = nil
local resultsLabel: TextLabel? = nil
local map: Frame? = nil
local graph: DynoGraph.Graph? = nil
local lastResult: any = nil
local replayConnection: RBXScriptConnection? = nil

local function EventKey(): string
    return MotorsportRequest.EVENTS[eventIndex]
end

local function TrackId(): string
    return TrackConfig.CIRCUIT_ORDER[trackIndex]
end

local function SetStatus(text: string, color: Color3?)
    if not statusLabel then return end
    (statusLabel :: TextLabel).Text = text;
    (statusLabel :: TextLabel).TextColor3 = color or COLORS.Muted
end

local function BenchEntrant(): any
    local assembly = if benchTune then EngineAssembly.WithTune(benchAssembly, benchTune) else benchAssembly
    return DragRace.NewEntrant(assembly.Name, assembly, benchVehicle)
end

local function OpponentEntrant(): any
    local pick = OPPONENTS[opponentIndex]
    local name = `{pick[1]} {pick[2]}`
    return DragRace.NewEntrant(name, (AssemblyConfig.Presets :: any)[pick[1]], (VehicleAssemblyConfig.Presets :: any)[pick[2]])
end

local function Seconds(value: number?): string
    if not value then return "-" end
    if value >= 60 then return string.format("%d:%05.2f", value // 60, value % 60) end
    return string.format("%.2f s", value)
end

local function RenderSetup()
    local event = EventKey()
    local circuit = event == "Circuit" or event == "Endurance"
    local function Set(key: string, text: string, visible: boolean)
        local label = rowLabels[key]
        if not label then return end
        label.Text = text
        local row = label.Parent :: GuiObject
        row.Visible = visible
    end
    Set("Event", EVENT_NAMES[event], true)
    local definition = TrackConfig.Get(TrackId())
    Set("Track", if definition then definition.Name else TrackId(), circuit)
    Set("Laps", `{laps[event] or 0} laps`, circuit)
    Set("Roll", `{ROLL_SPEEDS[rollIndex]} mph, half a mile`, event == "Roll")
    local opponent = OPPONENTS[opponentIndex]
    Set("Opponent", `{opponent[1]} engine, {opponent[2]}`, event ~= "TopSpeed")
    if laneLabel then
        (laneLabel :: TextLabel).Text = `You: {benchAssembly.Name} engine in {benchVehicle.Name} (from the bench and garage)`
    end
end

--RESULTS--

local function StopReplay()
    if replayConnection then
        replayConnection:Disconnect()
        replayConnection = nil
    end
end

local function DrawMap(trackId: string?): Track.Track?
    local frame = map
    if not frame then return nil end
    frame:ClearAllChildren()
    if not trackId then return nil end
    local definition = TrackConfig.Get(trackId)
    if not definition or definition.Kind ~= "Circuit" then return nil end
    local track = Track.Build(definition)

    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    local points = {}
    for distance = 0, track.Length, 12 do
        local x, y = Track.GetPosition(track, distance)
        table.insert(points, Vector2.new(x, y))
        minX, maxX = math.min(minX, x), math.max(maxX, x)
        minY, maxY = math.min(minY, y), math.max(maxY, y)
    end
    local scale = (MAP_SIZE - 20) / math.max(maxX - minX, maxY - minY)
    local function ToPixel(x: number, y: number): UDim2
        local width, height = (maxX - minX) * scale, (maxY - minY) * scale
        return UDim2.fromOffset(10 + (x - minX) * scale + (MAP_SIZE - 20 - width) / 2, 10 + (maxY - y) * scale + (MAP_SIZE - 20 - height) / 2)
    end
    for _, point in points do
        local dot = Instance.new("Frame")
        dot.BorderSizePixel = 0
        dot.BackgroundColor3 = COLORS.Track
        dot.AnchorPoint = Vector2.new(0.5, 0.5)
        dot.Size = UDim2.fromOffset(4, 4)
        dot.Position = ToPixel(point.X, point.Y)
        dot.Parent = frame
    end
    local startX, startY = Track.GetPosition(track, 0)
    local line = Instance.new("Frame")
    line.BorderSizePixel = 0
    line.BackgroundColor3 = COLORS.Text
    line.AnchorPoint = Vector2.new(0.5, 0.5)
    line.Size = UDim2.fromOffset(3, 12)
    line.Position = ToPixel(startX, startY)
    line.Parent = frame

    for index, color in LANE_COLORS do
        local car = Instance.new("Frame")
        car.Name = `Car{index}`
        car.BorderSizePixel = 0
        car.BackgroundColor3 = color
        car.AnchorPoint = Vector2.new(0.5, 0.5)
        car.Size = UDim2.fromOffset(10, 10)
        car.Position = ToPixel(startX, startY)
        car.Parent = frame
        Widgets.Corner(car, 5)
    end
    frame:SetAttribute("Scale", scale)
    frame:SetAttribute("MinX", minX)
    frame:SetAttribute("MaxY", maxY)
    frame:SetAttribute("OffsetX", (MAP_SIZE - 20 - (maxX - minX) * scale) / 2)
    frame:SetAttribute("OffsetY", (MAP_SIZE - 20 - (maxY - minY) * scale) / 2)
    return track
end

local function SampleAt(telemetry: { any }, time: number): any?
    if #telemetry == 0 then return nil end
    if time <= telemetry[1].Time then return telemetry[1] end
    for index = 2, #telemetry do
        local b = telemetry[index]
        if b.Time >= time then
            local a = telemetry[index - 1]
            local fraction = (time - a.Time) / math.max(b.Time - a.Time, 1e-9)
            return { Distance = a.Distance + (b.Distance - a.Distance) * fraction, Speed = a.Speed + (b.Speed - a.Speed) * fraction }
        end
    end
    return telemetry[#telemetry]
end

function MotorsportController.Replay()
    StopReplay()
    local result = lastResult
    local frame = map
    if not result or not frame or not result.TrackId then return end
    local track = DrawMap(result.TrackId)
    if not track then return end

    local scale = frame:GetAttribute("Scale") :: number
    local minX = frame:GetAttribute("MinX") :: number
    local maxY = frame:GetAttribute("MaxY") :: number
    local offsetX = frame:GetAttribute("OffsetX") :: number
    local offsetY = frame:GetAttribute("OffsetY") :: number
    local endTime = 0
    for _, lane in result.Lanes do
        local last = lane.Telemetry[#lane.Telemetry]
        if last then endTime = math.max(endTime, last.Time) end
    end

    local time = 0
    replayConnection = RunService.Heartbeat:Connect(function(frameTime: number)
        time += frameTime * REPLAY_SPEED
        for index, lane in result.Lanes do
            local car = frame:FindFirstChild(`Car{index}`) :: Frame?
            local sample = SampleAt(lane.Telemetry, time)
            if car and sample then
                local x, y = Track.GetPosition(track, sample.Distance)
                car.Position = UDim2.fromOffset(10 + (x - minX) * scale + offsetX, 10 + (maxY - y) * scale + offsetY)
            end
        end
        SetStatus(string.format("Replay %s (x%d)", Seconds(math.min(time, endTime)), REPLAY_SPEED), COLORS.Accent)
        if time >= endTime then StopReplay() end
    end)
end

local function DrawGraph(lanes: { any }, useDistance: boolean)
    if not graph then return end
    local speedSeries, rpmSeries = {}, {}
    local maxX = 0
    for index, lane in lanes do
        local speeds, rpms = {}, {}
        for _, sample in lane.Telemetry do
            local x = if useDistance then sample.Distance else sample.Time
            table.insert(speeds, Vector2.new(x, sample.Speed * KMH))
            table.insert(rpms, Vector2.new(x, sample.Rpm))
            maxX = math.max(maxX, x)
        end
        table.insert(speedSeries, { Name = "km/h", Color = LANE_COLORS[index], Points = speeds, Dashed = index == 2 })
        table.insert(rpmSeries, { Name = "rpm", Color = RPM_COLORS[index], Points = rpms, Dashed = index == 2 })
    end
    local axis = if useDistance
        then { Name = "Distance (km)", Step = if maxX > 6000 then 2000 else 1000, Divisor = 1000 }
        else { Name = "Time (s)", Step = if maxX > 60 then 20 else 5, Divisor = 1 }
    DynoGraph.Draw(graph, speedSeries, rpmSeries, 0, math.max(maxX, 1), axis)
end

local function Finish(lane: any): string
    if lane.Finished then return "" end
    return `  DNF: {lane.DidNotFinish or "did not finish"}`
end

function MotorsportController.ShowResult(event: string, result: any)
    StopReplay()
    lastResult = result
    local lines: { string } = {}

    if event == "Circuit" or event == "Endurance" then
        table.insert(lines, `{EVENT_NAMES[event] or "Circuit race"}: {result.TrackName}, {result.Laps} laps`)
        for position, index in result.Order do
            local lane = result.Lanes[index]
            table.insert(lines, string.format("%d. %s (%s)  %s  best lap %s  top %.0f km/h  ran wide %d%s",
                position, lane.Name, lane.VehicleName, Seconds(lane.FinishTime), Seconds(lane.BestLap), lane.TopSpeed * KMH, lane.RanWide, Finish(lane)))
            table.insert(lines, string.format("    fuel %.2f kg (%.2f L)  coolant max %.0f °C  worst part %.0f%%  slowest corner %.0f km/h",
                lane.FuelUsed, lane.FuelUsed / FUEL_DENSITY * 1000, lane.MaxCoolantTemperature - 273.15, lane.MinCondition * 100, lane.MinCornerSpeed * KMH))
        end
        if result.Winner and result.Margin then table.insert(lines, string.format("Won by %.3f s", result.Margin)) end
        DrawMap(result.TrackId)
        DrawGraph(result.Lanes, true)
    elseif event == "Roll" then
        table.insert(lines, string.format("Roll race from %.0f mph over %.0f m", result.RollSpeed * MPH, result.Distance))
        for index, lane in result.Lanes do
            table.insert(lines, string.format("%s %s (%s)  %s  trap %.0f km/h  green in gear %d%s",
                if result.Winner == index then "WIN" else "   ", lane.Name, lane.VehicleName, Seconds(lane.FinishTime), (lane.TrapSpeed or 0) * KMH, lane.GreenGear, Finish(lane)))
        end
        if result.Winner and result.Margin then table.insert(lines, string.format("Won by %.3f s", result.Margin)) end
        DrawMap(nil)
        DrawGraph(result.Lanes, false)
    else
        local limit = if result.Limit == "Drag" then "drag (power meets air and rolling resistance)"
            elseif result.Limit == "Gearing" then "gearing (on the limiter in top gear)"
            else "the end of the straight (still accelerating)"
        table.insert(lines, `Top speed run: {result.Name} ({result.VehicleName}){Finish(result)}`)
        table.insert(lines, string.format("Top speed %.1f km/h (%.1f mph) in gear %d at %.0f rpm", result.TopSpeed * KMH, result.TopSpeed * MPH, result.Gear, result.Rpm))
        table.insert(lines, `Limited by {limit}`)
        table.insert(lines, string.format("0-100 km/h %s   0-200 km/h %s   99%% of top speed after %.0f m", Seconds(result.TimeTo100), Seconds(result.TimeTo200), result.DistanceToTop))
        DrawMap(nil)
        DrawGraph({ result }, false)
    end
    if resultsLabel then (resultsLabel :: TextLabel).Text = table.concat(lines, "\n") end
end

function MotorsportController.Run()
    if running then return end
    local remote = runRemote
    if not remote then
        SetStatus("The server is not ready.", COLORS.Off)
        return
    end
    local event = EventKey()
    local request: any = { Event = event, Lanes = { DragRequest.FromEntrant(BenchEntrant()) } }
    if event ~= "TopSpeed" then table.insert(request.Lanes, DragRequest.FromEntrant(OpponentEntrant())) end
    if event == "Circuit" or event == "Endurance" then
        request.TrackId = TrackId()
        request.Laps = laps[event]
    elseif event == "Roll" then
        request.RollSpeed = ROLL_SPEEDS[rollIndex] / MPH
        request.Distance = RollRace.DEFAULT_SETTINGS.Distance
    end

    running = true
    SetStatus(if event == "Endurance" then "Running the endurance race on the server (this takes a while)..." else "Running on the server...", COLORS.Accent)
    local ok, response = pcall(function()
        return remote:InvokeServer(request)
    end)
    running = false
    if not ok or type(response) ~= "table" then
        SetStatus("The request failed.", COLORS.Off)
        return
    end
    if not response.Ok then
        SetStatus(response.Error or "Refused.", COLORS.Off)
        return
    end
    MotorsportController.ShowResult(response.Event, response.Result)
    SetStatus(if response.Result.TrackId then "Done. Press Replay to watch it on the map." else "Done.", COLORS.On)
end

-- Spectating a player race on a circuit (from the race lobby)
function MotorsportController.Watch(result: any, title: string)
    MotorsportController.SetOpen(true)
    MotorsportController.ShowResult("Circuit", result)
    SetStatus(`Watching: {title}`, COLORS.Accent)
    MotorsportController.Replay()
end

--SETUP CONTROLS--

local function Cycle(key: string, direction: number)
    if key == "Event" then
        eventIndex = (eventIndex - 1 + direction) % #MotorsportRequest.EVENTS + 1
    elseif key == "Track" then
        trackIndex = (trackIndex - 1 + direction) % #TrackConfig.CIRCUIT_ORDER + 1
    elseif key == "Laps" then
        local event = EventKey()
        local range = if event == "Endurance" then MotorsportRequest.ENDURANCE_LAPS else MotorsportRequest.SPRINT_LAPS
        laps[event] = math.clamp((laps[event] or range.MIN) + direction * (if event == "Endurance" then 2 else 1), range.MIN, range.MAX)
    elseif key == "Roll" then
        rollIndex = (rollIndex - 1 + direction) % #ROLL_SPEEDS + 1
    elseif key == "Opponent" then
        opponentIndex = (opponentIndex - 1 + direction) % #OPPONENTS + 1
    end
    RenderSetup()
end

-- Called by the bench when its build, vehicle or tune changes
function MotorsportController.SetBench(assembly: EngineTypes.EngineAssembly?, vehicle: VehiclePartTypes.VehicleAssembly, tune: EngineTypes.EcuTune?)
    benchAssembly = assembly or AssemblyConfig.Presets.Stock
    benchVehicle = vehicle
    benchTune = tune
    if gui then RenderSetup() end
end

function MotorsportController.IsOpen(): boolean
    return gui ~= nil and (gui :: ScreenGui).Enabled
end

function MotorsportController.SetOpen(open: boolean)
    if not gui then return end
    (gui :: ScreenGui).Enabled = open
    if open then RenderSetup() else StopReplay() end
end

function MotorsportController.Toggle()
    MotorsportController.SetOpen(not MotorsportController.IsOpen())
end

--BUILD UI--

local function SmallButton(parent: Instance, text: string, position: UDim2, onActivated: () -> ())
    local button = Button(parent, text, COLORS.Track)
    button.TextSize = 13
    button.Size = UDim2.fromOffset(28, 26)
    button.Position = position
    button.Activated:Connect(onActivated)
end

local function Row(parent: Instance, order: number, caption: string, key: string)
    local row = Instance.new("Frame")
    row.BackgroundTransparency = 1
    row.Size = UDim2.new(1, 0, 0, 26)
    row.LayoutOrder = order
    row.Parent = parent
    local title = Label(row, caption, 12, COLORS.Muted)
    title.Size = UDim2.new(0, 70, 1, 0)
    local value = Label(row, "", 13, COLORS.Text)
    value.Size = UDim2.new(1, -140, 1, 0)
    value.Position = UDim2.fromOffset(72, 0)
    value.TextTruncate = Enum.TextTruncate.AtEnd
    rowLabels[key] = value
    SmallButton(row, "<", UDim2.new(1, -60, 0, 0), function() Cycle(key, -1) end)
    SmallButton(row, ">", UDim2.new(1, -28, 0, 0), function() Cycle(key, 1) end)
end

local function BuildGui(playerGui: PlayerGui)
    local screen = Instance.new("ScreenGui")
    screen.Name = "Motorsport"
    screen.ResetOnSpawn = false
    screen.DisplayOrder = 14
    screen.Enabled = false
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local root = Widgets.ScaledRoot(screen, DESIGN_SIZE)
    root.BackgroundTransparency = 0

    local setup = Panel(root, "Setup", UDim2.fromOffset(12, 12), UDim2.fromOffset(300, 576))
    local title = Label(setup, "Motorsport", 22, COLORS.Text, Enum.Font.GothamBlack)
    title.LayoutOrder = 1
    Row(setup, 2, "Event", "Event")
    Row(setup, 3, "Track", "Track")
    Row(setup, 4, "Laps", "Laps")
    Row(setup, 5, "Roll", "Roll")
    Row(setup, 6, "Opponent", "Opponent")
    local lane = Label(setup, "", 12, LANE_COLORS[1])
    lane.TextWrapped = true
    lane.Size = UDim2.new(1, 0, 0, 30)
    lane.LayoutOrder = 7
    laneLabel = lane
    local run = Button(setup, "Run event", COLORS.Accent)
    run.LayoutOrder = 8
    run.Activated:Connect(MotorsportController.Run)
    local replay = Button(setup, "Replay on the map", COLORS.Track)
    replay.LayoutOrder = 9
    replay.Activated:Connect(MotorsportController.Replay)
    local status = Label(setup, "", 12, COLORS.Muted)
    status.TextWrapped = true
    status.Size = UDim2.new(1, 0, 0, 44)
    status.LayoutOrder = 10
    statusLabel = status
    local help = Label(setup, "Same driver for everyone: lap times compare grip, downforce, mass, power and gearing. Lanes do not block each other.", 11, COLORS.Muted)
    help.TextWrapped = true
    help.Size = UDim2.new(1, 0, 0, 44)
    help.LayoutOrder = 11
    local close = Button(setup, "Close  [K]", COLORS.Track)
    close.Size = UDim2.new(1, 0, 0, 28)
    close.LayoutOrder = 12
    close.Activated:Connect(MotorsportController.Toggle)

    local results = Panel(root, "Results", UDim2.fromOffset(324, 12), UDim2.fromOffset(564, 576))
    local resultText = Label(results, "Pick an event and press Run.", 12, COLORS.Text)
    resultText.TextWrapped = true
    resultText.TextYAlignment = Enum.TextYAlignment.Top
    resultText.Size = UDim2.new(1, 0, 0, 150)
    resultText.LayoutOrder = 1
    resultsLabel = resultText

    local bottom = Instance.new("Frame")
    bottom.BackgroundTransparency = 1
    bottom.Size = UDim2.new(1, 0, 0, MAP_SIZE + 40)
    bottom.LayoutOrder = 2
    bottom.Parent = results
    local mapFrame = Instance.new("Frame")
    mapFrame.BackgroundColor3 = COLORS.Background
    mapFrame.BorderSizePixel = 0
    mapFrame.Size = UDim2.fromOffset(MAP_SIZE, MAP_SIZE)
    mapFrame.Parent = bottom
    Widgets.Corner(mapFrame, 6)
    map = mapFrame
    local graphHolder = Instance.new("Frame")
    graphHolder.BackgroundTransparency = 1
    graphHolder.Position = UDim2.fromOffset(MAP_SIZE + 4, 20)
    graphHolder.Size = UDim2.fromOffset(GRAPH_SIZE.X, GRAPH_SIZE.Y + 40)
    graphHolder.Parent = bottom
    graph = DynoGraph.Create(graphHolder, GRAPH_SIZE)
    local legend = Label(results, "Blue = you (solid), orange = opponent (dashed). Light lines are rpm.", 11, COLORS.Muted)
    legend.LayoutOrder = 3

    screen.Parent = playerGui
    gui = screen
    RenderSetup()
end

local function OnKey(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
    if inputState ~= Enum.UserInputState.Begin then return Enum.ContextActionResult.Pass end
    MotorsportController.Toggle()
    return Enum.ContextActionResult.Sink
end

local init = false
function MotorsportController.Init()
    if init then return end
    init = true

    BuildGui(Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui)
    local remotes = ReplicatedStorage:WaitForChild("Remotes")
    runRemote = remotes:WaitForChild("RunMotorsport") :: RemoteFunction
    ContextActionService:BindActionAtPriority("Motorsport", OnKey, false, Enum.ContextActionPriority.High.Value + 2, Enum.KeyCode.K)
end

return MotorsportController

--!strict

--[[
    Dyno room (Phase 4). Runs the current bench build on the server's dyno and shows the result:
    torque and power curves, peak figures, power and torque bands, a comparison of two runs
    (A solid, B dashed) and every engineering warning in one list.

    ECU tune (Phase 5): fuel grade, spark offset, full-load lambda, knock control and overrun
    fuel cut. The tune belongs to the player, so it stays when the build changes, and the bench
    engine runs it too.

    The client only sends parts, settings and tune. All numbers shown come back from DynoService.
    G opens and closes the room, Enter runs the dyno.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EngineTypes = require(Shared.Simulation.Engine.EngineTypes)
local DynoTypes = require(Shared.Simulation.Dyno.DynoTypes)
local DynoReport = require(Shared.Simulation.Dyno.DynoReport)
local EngineEcu = require(Shared.Simulation.Engine.EngineEcu)
local EngineAssembly = require(Shared.Simulation.Engine.EngineAssembly)
local FuelConfig = require(Shared.Engine.FuelConfig)
local Units = require(Shared.Utilities.Units)
local DynoGraph = require(script.Parent.Parent.UI.DynoGraph)
local Widgets = require(script.Parent.Parent.UI.Widgets)

type DynoRun = DynoTypes.DynoRun

local COLORS = Widgets.COLORS
local Label = Widgets.Label
local Button = Widgets.Button
local Panel = Widgets.Panel
local Corner = Widgets.Corner

local DESIGN_SIZE = Vector2.new(1480, 880)
local GRAPH_SIZE = Vector2.new(676, 470)
local HISTORY_SIZE = 8 -- Matches DynoSession.HISTORY_SIZE on the server
local REMOTE_TIMEOUT = 10 -- s to wait for the server's remote at start
local SPARK_STEP = 1 -- deg
local LAMBDA_STEP = 0.02
local BOOST_STEP = 10000 -- Pa (0.1 bar)
local VISIBLE_HISTORY_ROWS = 5 -- The rest scroll

local SEVERITY_COLORS: { [EngineTypes.ValidationSeverity]: Color3 } = {
    Error = COLORS.Off,
    Warning = COLORS.Accent,
    Info = COLORS.Muted,
}

local DynoController = {}

local gui: ScreenGui? = nil
local runRemote: RemoteFunction? = nil
local currentAssembly: EngineTypes.EngineAssembly? = nil
local runs: { DynoRun } = {} -- Newest last
local selectedA: number? = nil
local selectedB: number? = nil
local running = false
local currentTune: EngineTypes.EcuTune = table.clone(EngineEcu.DEFAULT_TUNE)
local tuneListener: ((EngineTypes.EcuTune) -> ())? = nil
local changeListener: (() -> ())? = nil
local tuneLabels: { [string]: TextLabel } = {}

local graph: DynoGraph.Graph? = nil
local buildLabel: TextLabel? = nil
local statusLabel: TextLabel? = nil
local statusText, statusColor = "", COLORS.Muted
local runButton: TextButton? = nil
local historyList: Frame? = nil
local legendLabel: TextLabel? = nil
local statsGrid: Frame? = nil
local warningsList: ScrollingFrame? = nil

--HELPERS--

local function FindRun(id: number?): DynoRun?
    if not id then return nil end
    for _, run in runs do
        if run.Id == id then return run end
    end
    return nil
end

local function Hp(watts: number): string
    return string.format("%.1f hp", Units.WattsToHorsepower(watts))
end

local function Rpm(rpm: number): string
    return string.format("%d rpm", math.floor(rpm + 0.5))
end

local function BandText(band: DynoTypes.Band): string
    return string.format("%d-%d", math.floor(band.LowRpm + 0.5), math.floor(band.HighRpm + 0.5))
end

local function Signed(value: number, format: string): string
    return (if value >= 0 then "+" else "") .. string.format(format, value)
end

--RENDER--

local function RenderGraph(a: DynoRun?, b: DynoRun?)
    if not graph then return end

    local torqueSeries: { DynoGraph.Series } = {}
    local powerSeries: { DynoGraph.Series } = {}
    local minRpm, maxRpm = math.huge, -math.huge

    for _, entry in { { a, false }, { b, true } } do
        local run = entry[1] :: DynoRun?
        local dashed = entry[2] :: boolean
        if run and run.HasCurve then
            local torquePoints, powerPoints = {}, {}
            for _, point in run.Points do
                table.insert(torquePoints, Vector2.new(point.Rpm, point.Torque))
                table.insert(powerPoints, Vector2.new(point.Rpm, Units.WattsToHorsepower(point.Power)))
                minRpm = math.min(minRpm, point.Rpm)
                maxRpm = math.max(maxRpm, point.Rpm)
            end
            table.insert(torqueSeries, { Name = "Torque (N·m)", Color = if dashed then COLORS.TorqueCompare else COLORS.Torque, Points = torquePoints, Dashed = dashed })
            table.insert(powerSeries, { Name = "Power (hp)", Color = if dashed then COLORS.PowerCompare else COLORS.Power, Points = powerPoints, Dashed = dashed })
        end
    end

    DynoGraph.Draw(graph, torqueSeries, powerSeries, if minRpm < math.huge then minRpm else 0, if maxRpm > -math.huge then maxRpm else 1)

    if legendLabel then
        local parts = {}
        if a then table.insert(parts, `A (solid): #{a.Id} {a.Name}`) end
        if b then table.insert(parts, `B (dashed): #{b.Id} {b.Name}`) end
        legendLabel.Text = if #parts > 0 then table.concat(parts, "     ") else "Run the dyno to see curves."
    end
end

local function RenderStats(a: DynoRun?, b: DynoRun?)
    local grid = statsGrid
    if not grid then return end
    grid:ClearAllChildren()

    local layout = Instance.new("UIGridLayout")
    layout.CellSize = UDim2.fromOffset(166, 17)
    layout.CellPadding = UDim2.fromOffset(4, 3)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = grid

    local order = 0
    local function Cell(text: string, color: Color3, bold: boolean?)
        order += 1
        local label = Label(grid, text, 13, color, if bold then Enum.Font.GothamBold else nil)
        label.LayoutOrder = order
        label.TextTruncate = Enum.TextTruncate.AtEnd
    end

    local comparison = if a and b and a.HasCurve and b.HasCurve then DynoReport.Compare(a, b) else nil
    local function Row(title: string, value: (DynoRun) -> string, delta: string?)
        Cell(title, COLORS.Muted)
        Cell(if a then value(a) else "-", COLORS.Text)
        Cell(if b then value(b) else "-", COLORS.Text)
        Cell(delta or "", COLORS.Accent)
    end

    Cell("", COLORS.Muted)
    Cell("A", COLORS.Text, true)
    Cell("B", COLORS.Text, true)
    Cell("B - A", COLORS.Text, true)

    Row("Outcome", function(run) return run.Outcome end)
    Row("Disp. / CR / boost", function(run)
        if not run.HasCurve then return "-" end
        local boost = if run.PeakBoost > 1000 then string.format(" / %+.2f bar", Units.PascalsToBar(run.PeakBoost)) else ""
        return string.format("%.0f cc / %.2f%s", Units.CubicMetersToCc(run.Displacement), run.CompressionRatio, boost)
    end)
    Row("Peak torque", function(run)
        if not run.HasCurve then return "-" end
        return string.format("%.1f N·m (%.0f lb-ft)", run.PeakTorque, Units.NewtonMetersToPoundFeet(run.PeakTorque))
    end, if comparison then Signed(comparison.PeakTorqueDelta, "%.1f N·m") else nil)
    Row("  at", function(run) return if run.HasCurve then Rpm(run.PeakTorqueRpm) else "-" end,
        if a and b and comparison then Signed(b.PeakTorqueRpm - a.PeakTorqueRpm, "%d rpm") else nil)
    Row("Peak power", function(run)
        if not run.HasCurve then return "-" end
        return string.format("%s (%.1f kW)", Hp(run.PeakPower), run.PeakPower / 1000)
    end, if comparison then Signed(Units.WattsToHorsepower(comparison.PeakPowerDelta), "%.1f hp") else nil)
    Row("  at", function(run) return if run.HasCurve then Rpm(run.PeakPowerRpm) else "-" end,
        if a and b and comparison then Signed(b.PeakPowerRpm - a.PeakPowerRpm, "%d rpm") else nil)
    Row("Power band (90%)", function(run) return if run.HasCurve then BandText(run.PowerBand) else "-" end)
    Row("Torque band (90%)", function(run) return if run.HasCurve then BandText(run.TorqueBand) else "-" end)
    Row("Avg power in band", function(run) return if run.HasCurve then Hp(run.AveragePowerInBand) else "-" end,
        if comparison then Signed(Units.WattsToHorsepower(comparison.AveragePowerInBandDelta), "%.1f hp") else nil)
    Row("Heat to coolant @ peak", function(run) return if run.HasCurve then string.format("%.0f kW", run.HeatToCoolantAtPeakPower / 1000) else "-" end)
    Row("Rev limit", function(run) return Rpm(run.Settings.RevLimitRpm) end)
    Row("Tune", function(run)
        local fuel = FuelConfig.Get(run.Tune.FuelGrade)
        local octane = if fuel then tostring(fuel.Octane) else "?"
        local boost = if run.Parts.Turbo then string.format(", %.1f bar", Units.PascalsToBar(run.Tune.BoostTarget or 0)) else ""
        return string.format("%s AKI, %+.0f°, λ %.2f%s%s", octane, run.Tune.SparkOffset, run.Tune.WotLambda, boost, if run.Tune.KnockControl then "" else ", no KC")
    end)
end

local function RenderWarnings(a: DynoRun?, b: DynoRun?)
    local list = warningsList
    if not list then return end
    list:ClearAllChildren()

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = list

    local order = 0
    local function Add(text: string, color: Color3, size: number, bold: boolean?)
        order += 1
        local label = Label(list, text, size, color, if bold then Enum.Font.GothamBold else nil)
        label.LayoutOrder = order
        label.TextWrapped = true
        label.AutomaticSize = Enum.AutomaticSize.Y
        label.Size = UDim2.new(1, -8, 0, 0)
    end

    for _, entry in { { a, "A" }, { b, "B" } } do
        local run = entry[1] :: DynoRun?
        if run then
            Add(`{entry[2]}: #{run.Id} {run.Name}`, COLORS.Text, 14, true)
            if #run.Warnings == 0 then
                Add("No warnings.", COLORS.On, 13)
            end
            for _, warning in run.Warnings do
                local text = `[{warning.Severity}] {warning.Message}`
                if warning.Suggestion then text ..= `\n  {warning.Suggestion}` end
                Add(text, SEVERITY_COLORS[warning.Severity], 13)
            end
        end
    end
    if order == 0 then
        Add("Warnings from the build and the dyno pull show up here.", COLORS.Muted, 13)
    end
end

local RenderHistory: () -> ()

local function Render()
    local a = FindRun(selectedA)
    local b = FindRun(selectedB)
    RenderGraph(a, b)
    RenderStats(a, b)
    RenderWarnings(a, b)
    RenderHistory()
end

RenderHistory = function()
    local list = historyList
    if not list then return end
    list:ClearAllChildren()

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = list

    for index = #runs, 1, -1 do
        local run = runs[index]
        local row = Instance.new("Frame")
        row.BackgroundColor3 = COLORS.Track
        row.BorderSizePixel = 0
        row.Size = UDim2.new(1, 0, 0, 46)
        row.LayoutOrder = #runs - index
        row.Parent = list
        Corner(row, 6)

        local summary = if run.HasCurve
            then string.format("%s @ %d", Hp(run.PeakPower), math.floor(run.PeakPowerRpm + 0.5))
            else "cannot assemble"
        local text = Label(row, `#{run.Id} {run.Name}\n{summary}`, 13, Widgets.OUTCOME_COLORS[run.Outcome] or COLORS.Text)
        text.Position = UDim2.fromOffset(8, 4)
        text.Size = UDim2.new(1, -92, 1, -8)
        text.TextYAlignment = Enum.TextYAlignment.Top
        text.TextTruncate = Enum.TextTruncate.AtEnd

        for slot, letter in { "A", "B" } do
            local isSelected = (if letter == "A" then selectedA else selectedB) == run.Id
            local pick = Instance.new("TextButton")
            pick.Text = letter
            pick.Font = Enum.Font.GothamBold
            pick.TextSize = 14
            pick.TextColor3 = COLORS.Text
            pick.BackgroundColor3 = if isSelected then (if letter == "A" then COLORS.Torque else COLORS.Power) else COLORS.Panel
            pick.Size = UDim2.fromOffset(36, 30)
            pick.AnchorPoint = Vector2.new(1, 0.5)
            pick.Position = UDim2.new(1, -6 - (2 - slot) * 42, 0.5, 0)
            pick.Parent = row
            Corner(pick, 6)
            pick.Activated:Connect(function()
                if letter == "A" then
                    selectedA = if selectedA == run.Id then nil else run.Id
                else
                    selectedB = if selectedB == run.Id then nil else run.Id
                end
                Render()
            end)
        end
    end
end

local function NotifyChanged()
    if changeListener then changeListener() end
end

local function SetStatus(text: string, color: Color3)
    statusText, statusColor = text, color
    if statusLabel then
        statusLabel.Text = text
        statusLabel.TextColor3 = color
    end
    NotifyChanged()
end

local function RenderBuild()
    if buildLabel then
        buildLabel.Text = if currentAssembly
            then `Build: {currentAssembly.Name}  (rev limit {currentAssembly.Settings.RevLimitRpm})`
            else "Build: reference engine (pick a build on the bench to dyno it)"
    end
    if runButton then
        runButton.BackgroundColor3 = if currentAssembly and not running then COLORS.On else COLORS.Track
    end
end

--RUN--

function DynoController.RunDyno()
    local assembly = currentAssembly
    local remote = runRemote
    if running then return end
    if not assembly then
        SetStatus("Pick a build on the bench first: the reference engine has no parts to send.", COLORS.Accent)
        return
    end
    if not remote then
        SetStatus("The dyno server is not available.", COLORS.Off)
        return
    end

    running = true
    RenderBuild()
    SetStatus("Running the dyno pull on the server...", COLORS.Muted)

    task.spawn(function()
        local ok, response = pcall(function()
            return remote:InvokeServer({
                Name = assembly.Name,
                Parts = assembly.Parts,
                Settings = assembly.Settings,
                Tune = currentTune,
            })
        end)
        running = false

        if not ok or type(response) ~= "table" then
            SetStatus("The dyno run failed. Try again.", COLORS.Off)
        elseif not response.Ok then
            SetStatus(tostring(response.Error), COLORS.Accent)
        else
            local run = response.Run :: DynoRun
            table.insert(runs, run)
            while #runs > HISTORY_SIZE do
                table.remove(runs, 1)
            end
            -- The new run becomes A and the previous A becomes B, so the last two runs compare
            if selectedA ~= run.Id then selectedB = if FindRun(selectedA) then selectedA else nil end
            selectedA = run.Id
            if run.HasCurve then
                SetStatus(string.format("Run #%d: %s @ %d rpm, %.1f N·m @ %d rpm.", run.Id, Hp(run.PeakPower), run.PeakPowerRpm, run.PeakTorque, run.PeakTorqueRpm), COLORS.On)
            else
                SetStatus(`Run #{run.Id}: the build cannot be assembled. See the warnings.`, COLORS.Off)
            end
            Render()
        end
        RenderBuild()
        NotifyChanged()
    end)
end

--TUNE--

local function RenderTune()
    local tune = currentTune
    local fuel = FuelConfig.Get(tune.FuelGrade)
    local function Set(key: string, text: string)
        local label = tuneLabels[key]
        if label then label.Text = text end
    end
    Set("Fuel", if fuel then `Fuel: {fuel.Name}` else "Fuel: ?")
    Set("Spark", string.format("Spark offset: %+.0f°", tune.SparkOffset))
    Set("Lambda", string.format("Full-load lambda: %.2f (AFR %.1f)", tune.WotLambda, tune.WotLambda * (if fuel then fuel.StoichiometricAfr else 14.7)))
    Set("Knock", `Knock control: {if tune.KnockControl then "on" else "OFF"}`)
    Set("Overrun", `Overrun fuel cut: {if tune.OverrunFuelCut then "on" else "off"}`)
    local boost = tune.BoostTarget or 0
    Set("Boost", string.format("Boost target: %.1f bar (%.1f psi)", Units.PascalsToBar(boost), Units.PascalsToPsi(boost)))
end

local function ChangeTune(change: (EngineTypes.EcuTune) -> ())
    local tune = table.clone(currentTune)
    change(tune)
    tune.SparkOffset = math.clamp(tune.SparkOffset, -EngineAssembly.MAX_SPARK_OFFSET, EngineAssembly.MAX_SPARK_OFFSET)
    tune.WotLambda = math.clamp(math.floor(tune.WotLambda * 100 + 0.5) / 100, EngineAssembly.WOT_LAMBDA_MIN, EngineAssembly.WOT_LAMBDA_MAX)
    tune.BoostTarget = math.clamp(tune.BoostTarget or 0, 0, EngineEcu.MAX_BOOST_TARGET)
    currentTune = tune
    RenderTune()
    if tuneListener then tuneListener(table.clone(tune)) end
    NotifyChanged()
end

local function CycleFuel(direction: number)
    ChangeTune(function(tune)
        local order = FuelConfig.GRADE_ORDER
        local index = table.find(order, tune.FuelGrade) or 1
        tune.FuelGrade = order[(index - 1 + direction) % #order + 1]
    end)
end

function DynoController.GetTune(): EngineTypes.EcuTune
    return table.clone(currentTune)
end

-- Loading a saved build brings its tune with it
function DynoController.SetTune(newTune: EngineTypes.EcuTune)
    ChangeTune(function(tune)
        for key, value in newTune :: any do
            (tune :: any)[key] = value
        end
    end)
end

-- The bench listens so its engine runs the same tune
function DynoController.SetTuneListener(listener: ((EngineTypes.EcuTune) -> ())?)
    tuneListener = listener
end

-- Called after the tune, a dyno run or the status changes (the pit box shows all three)
function DynoController.SetChangeListener(listener: (() -> ())?)
    changeListener = listener
end

export type DynoStatus = { Running: boolean, LastRun: DynoRun?, PreviousRun: DynoRun?, Text: string, Color: Color3 }

function DynoController.GetStatus(): DynoStatus
    return { Running = running, LastRun = runs[#runs], PreviousRun = runs[#runs - 1], Text = statusText, Color = statusColor }
end

--OPEN AND CLOSE--

function DynoController.IsOpen(): boolean
    return gui ~= nil and (gui :: ScreenGui).Enabled
end

function DynoController.SetOpen(open: boolean)
    if not gui then return end
    (gui :: ScreenGui).Enabled = open
end

function DynoController.Toggle()
    DynoController.SetOpen(not DynoController.IsOpen())
end

-- Called by the bench whenever the build changes; nil for the reference engine
function DynoController.SetAssembly(assembly: EngineTypes.EngineAssembly?)
    currentAssembly = assembly
    RenderBuild()
end

--BUILD UI--

local function BuildGui(playerGui: PlayerGui)
    local screen = Instance.new("ScreenGui")
    screen.Name = "DynoRoom"
    screen.ResetOnSpawn = false
    screen.IgnoreGuiInset = false -- Keep panels clear of the Roblox top bar
    screen.DisplayOrder = 10 -- Above the bench
    screen.Enabled = false
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local root = Widgets.ScaledRoot(screen, DESIGN_SIZE)
    root.BackgroundTransparency = 0

    -- Runs
    local runPanel = Panel(root, "Runs", UDim2.fromOffset(12, 12), UDim2.fromOffset(330, 856))
    local title = Label(runPanel, "Dyno room", 22, COLORS.Text, Enum.Font.GothamBlack)
    title.LayoutOrder = 1
    local build = Label(runPanel, "", 13, COLORS.Muted)
    build.LayoutOrder = 2
    build.TextWrapped = true
    build.Size = UDim2.new(1, 0, 0, 34)
    buildLabel = build

    local run = Button(runPanel, "Run dyno  [Enter]", COLORS.On)
    run.LayoutOrder = 3
    run.Activated:Connect(DynoController.RunDyno)
    runButton = run

    local status = Label(runPanel, "Wide open throttle pull from 1000 rpm to the rev limit, 25 °C, sea level.", 12, COLORS.Muted)
    status.LayoutOrder = 4
    status.TextWrapped = true
    status.Size = UDim2.new(1, 0, 0, 48)
    statusLabel = status

    local back = Button(runPanel, "Back to bench  [G]", COLORS.Track)
    back.LayoutOrder = 5
    back.Activated:Connect(function() DynoController.SetOpen(false) end)

    local historyTitle = Label(runPanel, "Recent runs (A solid, B dashed)", 14, COLORS.Text, Enum.Font.GothamBold)
    historyTitle.LayoutOrder = 6

    local history = Instance.new("ScrollingFrame")
    history.BackgroundTransparency = 1
    history.BorderSizePixel = 0
    history.Size = UDim2.new(1, 0, 0, VISIBLE_HISTORY_ROWS * 52)
    history.CanvasSize = UDim2.new()
    history.AutomaticCanvasSize = Enum.AutomaticSize.Y
    history.ScrollBarThickness = 4
    history.LayoutOrder = 7
    history.Parent = runPanel
    historyList = history

    local tuneTitle = Label(runPanel, "ECU tune (applies to the bench too)", 14, COLORS.Text, Enum.Font.GothamBold)
    tuneTitle.LayoutOrder = 8
    local tuneRows: { { any } } = {
        { "Fuel", function() CycleFuel(-1) end, function() CycleFuel(1) end },
        { "Spark", function() ChangeTune(function(tune) tune.SparkOffset -= SPARK_STEP end) end, function() ChangeTune(function(tune) tune.SparkOffset += SPARK_STEP end) end },
        { "Lambda", function() ChangeTune(function(tune) tune.WotLambda -= LAMBDA_STEP end) end, function() ChangeTune(function(tune) tune.WotLambda += LAMBDA_STEP end) end },
        { "Knock", nil, function() ChangeTune(function(tune) tune.KnockControl = not tune.KnockControl end) end },
        { "Overrun", nil, function() ChangeTune(function(tune) tune.OverrunFuelCut = not tune.OverrunFuelCut end) end },
        { "Boost", function() ChangeTune(function(tune) tune.BoostTarget = (tune.BoostTarget or 0) - BOOST_STEP end) end, function() ChangeTune(function(tune) tune.BoostTarget = (tune.BoostTarget or 0) + BOOST_STEP end) end },
    }
    for index, entry in tuneRows do
        local row = Instance.new("Frame")
        row.BackgroundTransparency = 1
        row.Size = UDim2.new(1, 0, 0, 28)
        row.LayoutOrder = 8 + index
        row.Parent = runPanel

        local text = Label(row, "", 13, COLORS.Text)
        text.Size = UDim2.new(1, -96, 1, 0)
        text.TextTruncate = Enum.TextTruncate.AtEnd
        tuneLabels[entry[1]] = text

        local minus, plus = entry[2], entry[3]
        local function Small(caption: string, x: number, width: number, onActivated: () -> ())
            local button = Button(row, caption, COLORS.Track)
            button.TextSize = 14
            button.AnchorPoint = Vector2.new(1, 0)
            button.Size = UDim2.fromOffset(width, 28)
            button.Position = UDim2.new(1, x, 0, 0)
            button.Activated:Connect(onActivated)
        end
        if minus then
            Small("-", -48, 42, minus)
            Small("+", 0, 42, plus)
        else
            Small("Toggle", 0, 90, plus)
        end
    end
    RenderTune()

    -- Curves
    local curvePanel = Panel(root, "Curves", UDim2.fromOffset(354, 12), UDim2.fromOffset(700, 560))
    local curveTitle = Label(curvePanel, "Torque and power at wide open throttle", 16, COLORS.Text, Enum.Font.GothamBold)
    curveTitle.LayoutOrder = 1
    local graphHolder = Instance.new("Frame")
    graphHolder.BackgroundTransparency = 1
    graphHolder.Size = UDim2.fromOffset(GRAPH_SIZE.X, GRAPH_SIZE.Y)
    graphHolder.LayoutOrder = 2
    graphHolder.Parent = curvePanel
    graph = DynoGraph.Create(graphHolder, GRAPH_SIZE)
    local legend = Label(curvePanel, "", 13, COLORS.Muted)
    legend.LayoutOrder = 3
    legend.TextTruncate = Enum.TextTruncate.AtEnd
    legendLabel = legend

    -- Figures
    local statsPanel = Panel(root, "Figures", UDim2.fromOffset(354, 584), UDim2.fromOffset(700, 284))
    local grid = Instance.new("Frame")
    grid.BackgroundTransparency = 1
    grid.Size = UDim2.new(1, 0, 1, 0)
    grid.Parent = statsPanel
    statsGrid = grid

    -- Warnings
    local warningsPanel = Panel(root, "Warnings", UDim2.fromOffset(1066, 12), UDim2.fromOffset(402, 856))
    local warningsTitle = Label(warningsPanel, "Engineering warnings", 16, COLORS.Text, Enum.Font.GothamBold)
    warningsTitle.LayoutOrder = 1
    local scroll = Instance.new("ScrollingFrame")
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.Size = UDim2.new(1, 0, 1, -34)
    scroll.CanvasSize = UDim2.new()
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.ScrollBarThickness = 6
    scroll.LayoutOrder = 2
    scroll.Parent = warningsPanel
    warningsList = scroll

    screen.Parent = playerGui
    gui = screen
    RenderBuild()
    Render()
end

local function OnDynoKey(_actionName: string, inputState: Enum.UserInputState, inputObject: InputObject): Enum.ContextActionResult
    if inputState ~= Enum.UserInputState.Begin then return Enum.ContextActionResult.Pass end

    if inputObject.KeyCode == Enum.KeyCode.G then
        DynoController.Toggle()
        return Enum.ContextActionResult.Sink
    end
    if inputObject.KeyCode == Enum.KeyCode.Return and DynoController.IsOpen() then
        DynoController.RunDyno()
        return Enum.ContextActionResult.Sink
    end
    return Enum.ContextActionResult.Pass
end

local init = false
function DynoController.Init()
    if init then return end
    init = true

    local player = Players.LocalPlayer
    BuildGui(player:WaitForChild("PlayerGui") :: PlayerGui)
    ContextActionService:BindActionAtPriority("DynoRoom", OnDynoKey, false, Enum.ContextActionPriority.High.Value + 1, Enum.KeyCode.G, Enum.KeyCode.Return)

    task.spawn(function()
        local remotes = ReplicatedStorage:WaitForChild("Remotes", REMOTE_TIMEOUT)
        local remote = if remotes then remotes:WaitForChild("RunDyno", REMOTE_TIMEOUT) else nil
        if remote and remote:IsA("RemoteFunction") then
            runRemote = remote
        else
            SetStatus("The dyno server did not start.", COLORS.Off)
        end
    end)
end

return DynoController

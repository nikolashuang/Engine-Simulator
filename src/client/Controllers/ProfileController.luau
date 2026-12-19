--!strict

--[[
    Saved builds and multiplayer racing (Phase 12). Left: the player's saved engines and vehicles
    (save the bench's current build, load one back into the bench, choose what to race with) and
    their race record. Right: other players (view their garage, challenge them), incoming
    challenges and recent races anyone can watch.

    Everything here asks the server; the profile shown is the copy the server sends back. The
    race itself uses the saved setups on the server, never what this client holds.

    M opens and closes it.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EngineTypes = require(Shared.Simulation.Engine.EngineTypes)
local VehiclePartTypes = require(Shared.Simulation.Vehicle.VehiclePartTypes)
local ProfileTypes = require(Shared.Simulation.Profile.ProfileTypes)
local EngineMileage = require(Shared.Simulation.Engine.EngineMileage)
local EngineWear = require(Shared.Simulation.Engine.EngineWear)
local EngineAssembly = require(Shared.Simulation.Engine.EngineAssembly)
local EngineDyno = require(Shared.Simulation.Engine.EngineDyno)
local Units = require(Shared.Utilities.Units)
local DragController = require(script.Parent.DragController)
local MotorsportController = require(script.Parent.MotorsportController)
local TrackConfig = require(Shared.Race.TrackConfig)
local TeamStandings = require(Shared.Simulation.Race.TeamStandings)
local Widgets = require(script.Parent.Parent.UI.Widgets)

type Profile = ProfileTypes.Profile

local COLORS = Widgets.COLORS
local Label = Widgets.Label
local Button = Widgets.Button
local Panel = Widgets.Panel

local DESIGN_SIZE = Vector2.new(900, 600)
local ROW_HEIGHT = 26
local RPM_STEP = 250
local CHALLENGE_EVENTS = { "Drag", "CLUB_CIRCUIT", "ROAD_COURSE", "SPEED_OVAL" }

local ProfileController = {}

local gui: ScreenGui? = nil
local profileRemote: RemoteFunction? = nil
local lobbyRemote: RemoteFunction? = nil
local profile: Profile? = nil
local benchAssembly: EngineTypes.EngineAssembly? = nil
local benchVehicle: VehiclePartTypes.VehicleAssembly? = nil
local benchTune: EngineTypes.EcuTune? = nil
local loadEngineListener: ((EngineTypes.EngineAssembly) -> ())? = nil
local loadVehicleListener: ((VehiclePartTypes.VehicleAssembly) -> ())? = nil
local busy = false
local challengeEventIndex = 1

local persistenceLabel: TextLabel? = nil
local statusLabel: TextLabel? = nil
local recordLabel: TextLabel? = nil
local setupLabel: TextLabel? = nil
local engineList: ScrollingFrame? = nil
local vehicleList: ScrollingFrame? = nil
local playerList: ScrollingFrame? = nil
local challengeList: ScrollingFrame? = nil
local raceList: ScrollingFrame? = nil
local garageLabel: TextLabel? = nil
local eventButton: TextButton? = nil
local teamLabel: TextLabel? = nil
local standingsLabel: TextLabel? = nil

local function SetStatus(text: string, color: Color3?)
    if not statusLabel then return end
    (statusLabel :: TextLabel).Text = text;
    (statusLabel :: TextLabel).TextColor3 = color or COLORS.Muted
end

local function Invoke(remote: RemoteFunction?, request: any): any
    if not remote then return { Ok = false, Error = "The server is not ready." } end
    local ok, response = pcall(function()
        return (remote :: RemoteFunction):InvokeServer(request)
    end)
    if not ok or type(response) ~= "table" then return { Ok = false, Error = "The request failed." } end
    return response
end

--LISTS--

local function ClearList(list: ScrollingFrame?)
    if not list then return end
    for _, child in (list :: ScrollingFrame):GetChildren() do
        if child:IsA("Frame") then child:Destroy() end
    end
end

local function ListRow(list: ScrollingFrame?, order: number, text: string, color: Color3?): Frame?
    if not list then return nil end
    local row = Instance.new("Frame")
    row.BackgroundTransparency = 1
    row.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
    row.LayoutOrder = order
    row.Parent = list
    local label = Label(row, text, 13, color or COLORS.Text)
    label.Size = UDim2.new(1, 0, 1, 0)
    label.TextTruncate = Enum.TextTruncate.AtEnd
    return row
end

-- Buttons are laid out from the right edge; the row's label shrinks to fit
local function RowButtons(row: Frame?, buttons: { { any } })
    if not row then return end
    local right = 0
    for index = #buttons, 1, -1 do
        local spec = buttons[index]
        local width = spec[3] or 58
        right += width + 4
        local button = Button(row, spec[1], spec[4] or COLORS.Track)
        button.TextSize = 12
        button.Size = UDim2.fromOffset(width, ROW_HEIGHT - 2)
        button.Position = UDim2.new(1, -right, 0, 1)
        button.Activated:Connect(spec[2])
    end
    local label = row:FindFirstChildOfClass("TextLabel")
    if label then label.Size = UDim2.new(1, -right - 4, 1, 0) end
end

local function Request(request: any, success: string?)
    if busy then return end
    busy = true
    local response = Invoke(profileRemote, request)
    busy = false
    if not response.Ok then
        SetStatus(response.Error or "Refused.", COLORS.Off)
        return
    end
    if response.Profile then
        profile = response.Profile
        ProfileController.RenderProfile()
    end
    if response.Persistence and persistenceLabel then
        (persistenceLabel :: TextLabel).Text = response.Persistence
    end
    if success then SetStatus(success, COLORS.On) end
end

--MILEAGE--

local STATUS_COLORS = {
    New = COLORS.On,
    Good = COLORS.Text,
    Worn = COLORS.Accent,
    RebuildDue = COLORS.Off,
    Failed = COLORS.Off,
}
local powerCache: { [string]: { number } } = {}

local function FormatMiles(meters: number): string
    local miles = meters / Units.METERS_PER_MILE
    if miles < 100 then return string.format("%.1f mi", miles) end
    local grouped = (string.gsub(string.reverse(tostring(math.floor(miles + 0.5))), "(%d%d%d)", "%1,"))
    return (string.gsub(string.reverse(grouped), "^,", "")) .. " mi"
end

-- Peak hp of the engine new and as worn now, from the dyno model (cached per build and wear)
local function GetPower(saved: any): (number?, number?)
    local record = saved.Record
    local key = `{saved.Name}|{table.concat({ saved.Assembly.Parts.Block, saved.Assembly.Parts.Pistons, saved.Assembly.Parts.CylinderHead, saved.Assembly.Parts.Camshaft, tostring(saved.Assembly.Parts.Turbo) }, ",")}|{saved.Assembly.Settings.RevLimitRpm}`
    local wearKey = key
    for _, part in EngineWear.PARTS do
        wearKey ..= string.format("|%.3f", record.Condition[part])
    end
    local cached = powerCache[wearKey]
    if cached then return cached[1], cached[2] end

    local build = EngineAssembly.Build(saved.Assembly)
    local config = build.Config
    if not config then return nil, nil end
    local settings = EngineDyno.GetDefaultSettings(config)
    local newPower = if powerCache[key] then powerCache[key][1] else EngineDyno.RunSweep(config, settings).PeakPower
    powerCache[key] = { newPower, newPower }
    settings.Condition = record.Condition
    local nowPower = EngineDyno.RunSweep(config, settings).PeakPower
    powerCache[wearKey] = { newPower, nowPower }
    return newPower, nowPower
end

local function MileageText(saved: any): (string, Color3)
    local record = saved.Record
    if not record then return "No mileage record", COLORS.Muted end
    local status = EngineMileage.GetStatus(record)
    local worst, condition = EngineWear.GetWorstPart(record.Condition)
    local parts = { `   {FormatMiles(record.Odometer)}` }
    if record.Rebuilds > 0 then table.insert(parts, `{FormatMiles(EngineMileage.GetDistanceSinceRebuild(record))} since rebuild`) end
    if record.Failure then
        table.insert(parts, EngineWear.FAILURE_NAMES[record.Failure] or "Failed")
    else
        table.insert(parts, `{EngineMileage.STATUS_NAMES[status]} ({string.lower(worst)} {math.floor(condition * 100 + 0.5)}%)`)
        local ok, newPower, nowPower = pcall(GetPower, saved)
        if ok and newPower and nowPower then
            table.insert(parts, `{math.floor(Units.WattsToHorsepower(nowPower) + 0.5)} of {math.floor(Units.WattsToHorsepower(newPower) + 0.5)} hp`)
        end
    end
    return table.concat(parts, " · "), STATUS_COLORS[status] or COLORS.Muted
end

local function Rebuild(slot: number, saved: any, kind: string)
    Request({ Action = "RebuildEngine", Slot = slot, Kind = kind }, `{EngineMileage.REBUILD_NAMES[kind]} done on "{saved.Name}" (free in sandbox).`)
end

function ProfileController.RenderProfile()
    local current = profile
    if not current then return end

    ClearList(engineList)
    for slot, saved in current.Engines do
        local active = current.Active.Engine == slot
        local turbo = if saved.Assembly.Parts.Turbo then ", turbo" else ""
        local row = ListRow(engineList, slot * 2 - 1, `{if active then "★ " else ""}{saved.Name}{turbo}`, if active then COLORS.Accent else nil)
        RowButtons(row, {
            { "Load", function()
                if loadEngineListener then loadEngineListener(saved.Assembly) end
                SetStatus(`Loaded engine "{saved.Name}" into the bench.`, COLORS.On)
            end },
            { "Race", function() Request({ Action = "SetActive", Setup = { Engine = slot } }, `Racing with engine "{saved.Name}".`) end },
            { "Save", function()
                if not benchAssembly then SetStatus("Pick a parts build on the bench first.", COLORS.Off) return end
                Request({ Action = "SaveEngine", Slot = slot, Engine = { Name = (benchAssembly :: any).Name, Assembly = { Parts = (benchAssembly :: any).Parts, Settings = (benchAssembly :: any).Settings, Tune = benchTune } } }, "Overwritten.")
            end, 44 },
            { "Del", function() Request({ Action = "DeleteEngine", Slot = slot }, "Deleted.") end, 38, COLORS.Off },
        })
        local text, color = MileageText(saved)
        local mileageRow = ListRow(engineList, slot * 2, text, color)
        if mileageRow then (mileageRow:FindFirstChildOfClass("TextLabel") :: TextLabel).TextSize = 12 end
        RowButtons(mileageRow, {
            { "Top end", function() Rebuild(slot, saved, "TopEnd") end, 58 },
            { "Full", function() Rebuild(slot, saved, "Full") end, 44 },
        })
    end

    ClearList(vehicleList)
    for slot, saved in current.Vehicles do
        local active = current.Active.Vehicle == slot
        local row = ListRow(vehicleList, slot, `{if active then "★ " else ""}{saved.Name}`, if active then COLORS.Accent else nil)
        RowButtons(row, {
            { "Load", function()
                if loadVehicleListener then loadVehicleListener(saved.Vehicle) end
                SetStatus(`Loaded vehicle "{saved.Name}" into the garage.`, COLORS.On)
            end },
            { "Race", function() Request({ Action = "SetActive", Setup = { Vehicle = slot } }, `Racing with vehicle "{saved.Name}".`) end },
            { "Save", function()
                if not benchVehicle then return end
                Request({ Action = "SaveVehicle", Slot = slot, Vehicle = { Name = (benchVehicle :: any).Name, Vehicle = benchVehicle } }, "Overwritten.")
            end, 44 },
            { "Del", function() Request({ Action = "DeleteVehicle", Slot = slot }, "Deleted.") end, 38, COLORS.Off },
        })
    end

    if setupLabel then
        local launch = current.Active.LaunchRpm
        local shift = current.Active.ShiftRpm;
        (setupLabel :: TextLabel).Text = `Launch {if launch then `{launch} rpm` else "default"}   Shift {if shift then `{shift} rpm` else "default"}`
    end
    if recordLabel then
        local record = current.Record
        local best = if record.BestQuarterMile then string.format("%.2f s", record.BestQuarterMile :: number) else "none";
        (recordLabel :: TextLabel).Text = `Races {record.Races}   Wins {record.Wins}   Best 1/4 mile {best}`
    end
end

local function StepRpm(field: "LaunchRpm" | "ShiftRpm", direction: number)
    local current = profile
    if not current then return end
    local value = (current.Active :: any)[field]
    if not value then
        value = if field == "LaunchRpm" then 4000 else 6500
    else
        value += direction * RPM_STEP
    end
    Request({ Action = "SetActive", Setup = { [field] = value } })
end

local function SaveNewEngine()
    local assembly = benchAssembly
    if not assembly then
        SetStatus("Pick a parts build on the bench first (the reference engine cannot be saved).", COLORS.Off)
        return
    end
    Request({ Action = "SaveEngine", Engine = { Name = assembly.Name, Assembly = { Parts = assembly.Parts, Settings = assembly.Settings, Tune = benchTune } } }, `Saved engine "{assembly.Name}".`)
end

local function SaveNewVehicle()
    local vehicle = benchVehicle
    if not vehicle then return end
    Request({ Action = "SaveVehicle", Vehicle = { Name = vehicle.Name, Vehicle = vehicle } }, `Saved vehicle "{vehicle.Name}".`)
end

--LOBBY--

local function ShowGarage(userId: number, name: string)
    local response = Invoke(profileRemote, { Action = "GetGarage", UserId = userId })
    if not garageLabel then return end
    if not response.Ok then
        (garageLabel :: TextLabel).Text = response.Error or "Could not load that garage."
        return
    end
    local garage = response.Garage :: ProfileTypes.PublicGarage
    local lines = { `{name}'s garage   (races {garage.Record.Races}, wins {garage.Record.Wins})` }
    for slot, saved in garage.Engines do
        local active = if garage.Active.Engine == slot then "★ " else ""
        local miles = if saved.Record then `, {FormatMiles(saved.Record.Odometer)}` else ""
        table.insert(lines, `{active}Engine: {saved.Name}{if saved.Assembly.Parts.Turbo then " (turbo)" else ""}{miles}`)
    end
    for slot, saved in garage.Vehicles do
        local active = if garage.Active.Vehicle == slot then "★ " else ""
        table.insert(lines, `{active}Vehicle: {saved.Name} ({saved.Vehicle.Parts.Chassis})`)
    end
    (garageLabel :: TextLabel).Text = table.concat(lines, "\n")
end

local function EventName(event: string?): string
    if event == nil or event == "Drag" then return "drag race" end
    local track = TrackConfig.Get(event)
    return if track then track.Name else event
end

local function CycleChallengeEvent()
    challengeEventIndex = challengeEventIndex % #CHALLENGE_EVENTS + 1
    if eventButton then (eventButton :: TextButton).Text = `Race: {EventName(CHALLENGE_EVENTS[challengeEventIndex])}` end
end

local function Watch(id: number, title: string)
    local response = Invoke(lobbyRemote, { Action = "GetRace", Id = id })
    if not response.Ok then
        SetStatus(response.Error or "That race is gone.", COLORS.Off)
        return
    end
    ProfileController.SetOpen(false)
    if response.Event == "Drag" then
        DragController.Watch(response.Result, title)
    else
        MotorsportController.Watch(response.Result, title)
    end
end

local function JoinTeam(team: string?)
    local response = Invoke(lobbyRemote, { Action = "JoinTeam", Team = team })
    if not response.Ok then SetStatus(response.Error or "Refused.", COLORS.Off) end
    ProfileController.RefreshLobby()
end

local function LobbyAction(action: string, userId: number, success: string)
    if busy then return end
    busy = true
    if action == "Accept" then SetStatus("Racing on the server...", COLORS.Accent) end
    local response = Invoke(lobbyRemote, { Action = action, UserId = userId, Event = if action == "Challenge" then CHALLENGE_EVENTS[challengeEventIndex] else nil })
    busy = false
    if not response.Ok then
        SetStatus(response.Error or "Refused.", COLORS.Off)
    else
        SetStatus(success, COLORS.On)
    end
    ProfileController.RefreshLobby()
    if action == "Accept" and response.Ok and response.RaceId then
        Request({ Action = "Get" })
    end
end

local function RaceTitle(listing: any): string
    local names = listing.Names
    if listing.Winner then
        return string.format("%s beat %s by %.3f s", names[listing.Winner], names[3 - listing.Winner], listing.Margin or 0)
    end
    return `{names[1]} vs {names[2]}: no winner`
end

local function ListingTitle(listing: any): string
    return `{RaceTitle(listing)} ({EventName(listing.Event)})`
end

function ProfileController.RefreshLobby()
    local response = Invoke(lobbyRemote, { Action = "GetLobby" })
    if not response.Ok then return end

    ClearList(playerList)
    if #response.Players == 0 then ListRow(playerList, 1, "Nobody else is here yet.", COLORS.Muted) end
    for order, other in response.Players do
        local team = if other.Team then ` [{other.Team}]` else ""
        local row = ListRow(playerList, order, `{other.Name}{team}{if other.Ready then "" else "  (no race setup)"}`, if other.Ready then COLORS.Text else COLORS.Muted)
        RowButtons(row, {
            { "View", function() ShowGarage(other.UserId, other.Name) end, 46 },
            { "Challenge", function() LobbyAction("Challenge", other.UserId, `Challenged {other.Name}.`) end, 76, COLORS.Accent },
        })
    end

    ClearList(challengeList)
    if #response.Incoming == 0 then ListRow(challengeList, 1, "No challenges.", COLORS.Muted) end
    for order, challenge in response.Incoming do
        local row = ListRow(challengeList, order, `{challenge.Name}: {EventName(challenge.Event)}`, COLORS.Accent)
        RowButtons(row, {
            { "Accept", function() LobbyAction("Accept", challenge.UserId, "Race finished. Watch it below.") end, 58, COLORS.On },
            { "Decline", function() LobbyAction("Decline", challenge.UserId, "Declined.") end, 58 },
        })
    end

    ClearList(raceList)
    if #response.Recent == 0 then ListRow(raceList, 1, "No races yet.", COLORS.Muted) end
    for order, listing in response.Recent do
        local title = ListingTitle(listing)
        local row = ListRow(raceList, order, title)
        RowButtons(row, { { "Watch", function() Watch(listing.Id, title) end } })
    end

    if teamLabel then (teamLabel :: TextLabel).Text = `Team: {response.MyTeam or "none"}` end
    if standingsLabel and response.Teams then
        local parts = {}
        for _, row in response.Teams do
            table.insert(parts, `{row.Team} {row.Points} pts`)
        end
        (standingsLabel :: TextLabel).Text = `Team points this server: {table.concat(parts, "  ")}`
    end
end

local function OnLobbyEvent(message: any)
    if type(message) ~= "table" then return end
    if message.Type == "Challenge" then
        SetStatus(`{message.Name} challenged you to a {EventName(message.Event)}. Press M to accept.`, COLORS.Accent)
    elseif message.Type == "Declined" then
        SetStatus(`{message.Name} declined.`, COLORS.Muted)
    elseif message.Type == "Failed" then
        SetStatus(message.Error or "The race could not run.", COLORS.Off)
    elseif message.Type == "RaceFinished" then
        SetStatus(`Race finished: {ListingTitle(message.Race)}`, COLORS.On)
        if profile then Request({ Action = "Get" }) end
    end
    if ProfileController.IsOpen() then ProfileController.RefreshLobby() end
end

--API--

-- The bench tells this controller what is on it, so it can be saved
function ProfileController.SetBench(assembly: EngineTypes.EngineAssembly?, vehicle: VehiclePartTypes.VehicleAssembly, tune: EngineTypes.EcuTune?)
    benchAssembly = assembly
    benchVehicle = vehicle
    benchTune = tune
end

function ProfileController.SetLoadListeners(engine: ((EngineTypes.EngineAssembly) -> ())?, vehicle: ((VehiclePartTypes.VehicleAssembly) -> ())?)
    loadEngineListener = engine
    loadVehicleListener = vehicle
end

function ProfileController.IsOpen(): boolean
    return gui ~= nil and (gui :: ScreenGui).Enabled
end

function ProfileController.SetOpen(open: boolean)
    if not gui then return end
    (gui :: ScreenGui).Enabled = open
    if not open then return end
    task.spawn(function()
        Request({ Action = "Get" })
        ProfileController.RefreshLobby()
    end)
end

function ProfileController.Toggle()
    ProfileController.SetOpen(not ProfileController.IsOpen())
end

--BUILD UI--

local function ScrollList(parent: Instance, order: number, height: number): ScrollingFrame
    local list = Instance.new("ScrollingFrame")
    list.BackgroundColor3 = COLORS.Background
    list.BackgroundTransparency = 0.4
    list.BorderSizePixel = 0
    list.Size = UDim2.new(1, 0, 0, height)
    list.LayoutOrder = order
    list.ScrollBarThickness = 4
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.CanvasSize = UDim2.new()
    list.Parent = parent
    Widgets.Corner(list, 6)
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 2)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = list
    local padding = Instance.new("UIPadding")
    padding.PaddingLeft = UDim.new(0, 6)
    padding.PaddingTop = UDim.new(0, 3)
    padding.Parent = list
    return list
end

local function Header(parent: Instance, order: number, text: string, buttonText: string?, onActivated: (() -> ())?): TextButton?
    local row = Instance.new("Frame")
    row.BackgroundTransparency = 1
    row.Size = UDim2.new(1, 0, 0, 24)
    row.LayoutOrder = order
    row.Parent = parent
    local title = Label(row, text, 14, COLORS.Text, Enum.Font.GothamBold)
    title.Size = UDim2.new(1, 0, 1, 0)
    if buttonText and onActivated then
        local button = Button(row, buttonText, COLORS.Accent)
        button.TextSize = 12
        button.Size = UDim2.fromOffset(150, 24)
        button.Position = UDim2.new(1, -150, 0, 0)
        button.Activated:Connect(onActivated)
        return button
    end
    return nil
end

local function BuildGui(playerGui: PlayerGui)
    local screen = Instance.new("ScreenGui")
    screen.Name = "Profile"
    screen.ResetOnSpawn = false
    screen.DisplayOrder = 13
    screen.Enabled = false
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local root = Widgets.ScaledRoot(screen, DESIGN_SIZE)
    root.BackgroundTransparency = 0

    local mine = Panel(root, "Mine", UDim2.fromOffset(12, 12), UDim2.fromOffset(470, 576))
    local title = Label(mine, "My builds", 22, COLORS.Text, Enum.Font.GothamBlack)
    title.LayoutOrder = 1
    local persistence = Label(mine, "Loading...", 11, COLORS.Muted)
    persistence.TextWrapped = true
    persistence.Size = UDim2.new(1, 0, 0, 28)
    persistence.LayoutOrder = 2
    persistenceLabel = persistence

    Header(mine, 3, "Engines", "Save bench engine", SaveNewEngine)
    engineList = ScrollList(mine, 4, 170)
    Header(mine, 5, "Vehicles", "Save garage vehicle", SaveNewVehicle)
    vehicleList = ScrollList(mine, 6, 110)

    local setupRow = Instance.new("Frame")
    setupRow.BackgroundTransparency = 1
    setupRow.Size = UDim2.new(1, 0, 0, 26)
    setupRow.LayoutOrder = 7
    setupRow.Parent = mine
    local setup = Label(setupRow, "", 13, COLORS.Text)
    setup.Size = UDim2.new(1, -190, 1, 0)
    setupLabel = setup
    RowButtons(setupRow, {
        { "L-", function() StepRpm("LaunchRpm", -1) end, 40 },
        { "L+", function() StepRpm("LaunchRpm", 1) end, 40 },
        { "S-", function() StepRpm("ShiftRpm", -1) end, 40 },
        { "S+", function() StepRpm("ShiftRpm", 1) end, 40 },
    })

    local record = Label(mine, "", 13, COLORS.Muted)
    record.LayoutOrder = 8
    recordLabel = record
    local teamRow = Instance.new("Frame")
    teamRow.BackgroundTransparency = 1
    teamRow.Size = UDim2.new(1, 0, 0, 26)
    teamRow.LayoutOrder = 9
    teamRow.Parent = mine
    local team = Label(teamRow, "Team: none", 13, COLORS.Text)
    teamLabel = team
    local teamButtons = {}
    for _, name in TeamStandings.TEAMS do
        table.insert(teamButtons, { name, function() JoinTeam(name) end, 50 })
    end
    table.insert(teamButtons, { "Leave", function() JoinTeam(nil) end, 50 })
    RowButtons(teamRow, teamButtons)
    local standings = Label(mine, "", 11, COLORS.Muted)
    standings.LayoutOrder = 10
    standingsLabel = standings

    local others = Panel(root, "Others", UDim2.fromOffset(494, 12), UDim2.fromOffset(394, 576))
    eventButton = Header(others, 1, "Players", "Race: drag race", CycleChallengeEvent)
    playerList = ScrollList(others, 2, 100)
    Header(others, 3, "Challenges to you")
    challengeList = ScrollList(others, 4, 70)
    Header(others, 5, "Recent races (anyone can watch)")
    raceList = ScrollList(others, 6, 110)
    local garage = Label(others, "View a player to see their saved builds.", 12, COLORS.Muted)
    garage.TextWrapped = true
    garage.TextYAlignment = Enum.TextYAlignment.Top
    garage.Size = UDim2.new(1, 0, 0, 70)
    garage.LayoutOrder = 7
    garageLabel = garage
    local status = Label(others, "", 12, COLORS.Muted)
    status.TextWrapped = true
    status.Size = UDim2.new(1, 0, 0, 30)
    status.LayoutOrder = 8
    statusLabel = status

    local close = Button(others, "Close  [M]", COLORS.Track)
    close.Size = UDim2.new(1, 0, 0, 28)
    close.LayoutOrder = 9
    close.Activated:Connect(ProfileController.Toggle)

    screen.Parent = playerGui
    gui = screen
end

local function OnProfileKey(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
    if inputState ~= Enum.UserInputState.Begin then return Enum.ContextActionResult.Pass end
    ProfileController.Toggle()
    return Enum.ContextActionResult.Sink
end

local init = false
function ProfileController.Init()
    if init then return end
    init = true

    BuildGui(Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui)
    local remotes = ReplicatedStorage:WaitForChild("Remotes")
    profileRemote = remotes:WaitForChild("Profile") :: RemoteFunction
    lobbyRemote = remotes:WaitForChild("RaceLobby") :: RemoteFunction
    local events = remotes:WaitForChild("RaceLobbyEvent") :: RemoteEvent
    events.OnClientEvent:Connect(OnLobbyEvent)

    ContextActionService:BindActionAtPriority("Profile", OnProfileKey, false, Enum.ContextActionPriority.High.Value + 2, Enum.KeyCode.M)
end

return ProfileController

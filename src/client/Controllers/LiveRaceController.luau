--!strict

-- Live riding on the client (pit box on L, dev panel on J). The player picks a mode (circuit time trial, drag pass,
-- top speed run), a track, laps and a gearbox, then rides with the keyboard or a gamepad. The
-- server runs the session and owns every time; this controller sends controls, predicts the bike
-- with the same LiveSession so it responds at once, nudges the prediction toward the server's
-- snapshots (compared at the moment the server had then), and draws everyone riding as 3D bikes
-- built from their parts, leaning, pitching on their suspension and lifting wheels.
--
-- Keys while riding: W/S throttle and brake, A/D lean left and right (the longer it is held, the
-- further; with steering assist the bike follows the track and A/D move its line across it), Shift
-- clutch, E/Q gear up and down, X leave. Gamepad: RT/LT, left stick, RB/LB, X clutch.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EngineTypes = require(Shared.Simulation.Engine.EngineTypes)
local EngineAssembly = require(Shared.Simulation.Engine.EngineAssembly)
local RaceTypes = require(Shared.Simulation.Race.RaceTypes)
local DragRace = require(Shared.Simulation.Race.DragRace)
local LiveSession = require(Shared.Simulation.Race.LiveSession)
local LiveRequest = require(Shared.Simulation.Race.LiveRequest)
local TrackTypes = require(Shared.Simulation.Race.TrackTypes)
local Track = require(Shared.Simulation.Race.Track)
local TrackConfig = require(Shared.Race.TrackConfig)
local AssemblyConfig = require(Shared.Engine.AssemblyConfig)
local VehiclePartTypes = require(Shared.Simulation.Vehicle.VehiclePartTypes)
local VehicleAssemblyConfig = require(Shared.Vehicle.VehicleAssemblyConfig)
local Units = require(Shared.Utilities.Units)
local VehicleSimulator = require(Shared.Simulation.Vehicle.VehicleSimulator)
local Widgets = require(script.Parent.Parent.UI.Widgets)
local RaceHud = require(script.Parent.Parent.UI.RaceHud)
local TrackPlacement = require(script.Parent.Parent.Vehicles.TrackPlacement)
local VehicleModelBuilder = require(script.Parent.Parent.Vehicles.VehicleModelBuilder)
local BikePose = require(script.Parent.Parent.Vehicles.BikePose)
local EngineAudio = require(script.Parent.Parent.Audio.EngineAudio)
local EngineSoundConfig = require(script.Parent.Parent.Audio.EngineSoundConfig)
local EngineGeometry = require(Shared.Simulation.Engine.EngineGeometry)

type Entrant = RaceTypes.Entrant
type LiveSession = LiveSession.LiveSession

local COLORS = Widgets.COLORS
local Label = Widgets.Label
local Button = Widgets.Button
local Panel = Widgets.Panel

local MODES = { "TimeTrial", "Drag", "TopSpeed" }
local MODE_NAMES = { TimeTrial = "Circuit time trial", Drag = "Drag pass (1/4 mile)", TopSpeed = "Top speed run (8 km)" }
local TRANSMISSIONS = { "Automatic", "Sequential", "Manual" }
-- Rider aids: steering assist (the bike follows the track, A/D pick the line) and braking assist
local AIDS = {
    { Name = "Steering + braking assist", Steering = true, Braking = true },
    { Name = "Braking assist only", Steering = false, Braking = true },
    { Name = "Off (full control)", Steering = false, Braking = false },
}
local CONTROLS_INTERVAL = 1 / 30 -- s between controls packets
local PEDAL_RATE = 6 -- Pedal travel per s for keyboard keys
local STEER_RATE = 2.5 -- Lean asked for per s while A or D is held (share of full lean)
local STEER_RETURN_RATE = 5 -- ...and how fast it comes back when let go
local CORRECTION_RATE = 0.25 -- Share of the prediction error removed per server snapshot
local SNAP_DISTANCE = 8 -- m of error past which the prediction jumps to the server
local HISTORY_TIME = 2 -- s of predicted states kept for comparing with snapshots
local OTHER_SMOOTHING = 10 -- 1/s, how fast other vehicles ease to their extrapolated position
local CAMERA_BACK = 7 -- m behind the vehicle
local CAMERA_UP = 2.4 -- m above the ground
local CAMERA_LOOK_AHEAD = 6 -- m
local CAMERA_SMOOTHING = 8 -- 1/s
local CAMERA_LEAN_SHARE = 0.3 -- Share of the bike's lean the chase camera rolls with
local PLACEHOLDER_STEP = 8 -- m per stand-in road piece when a track model is not in the place
local REMOTE_TIMEOUT = 10 -- s
local AMBIENT_PRESSURE = 101325 -- Pa, matches EngineSimulator.Environment
local IDLE_MANIFOLD_FRACTION = 0.2 -- Manifold pressure / ambient heard as no load (as on the bench)
local OTHER_RUNNING_RPM = 300 -- Others' engines are heard as running above this
local OTHER_RPM_SMOOTHING = 12 -- 1/s, others' rpm eased between snapshots so the pitch does not step

local LiveRaceController = {}

-- The choices, for other menus that start a ride (see StartWith)
LiveRaceController.MODES = MODES
LiveRaceController.MODE_NAMES = MODE_NAMES :: { [string]: string }
LiveRaceController.TRANSMISSIONS = TRANSMISSIONS
LiveRaceController.AIDS = AIDS

-- Choices
local modeIndex = 1
local trackIndex = 1
local laps = 3
local transmissionIndex = 2
local aidsIndex = 1
local presetIndex = 0 -- 0 = the bench build
local benchAssembly: EngineTypes.EngineAssembly = AssemblyConfig.Presets.Bike
local benchVehicle: VehiclePartTypes.VehicleAssembly = VehicleAssemblyConfig.Presets.Supersport
local benchTune: EngineTypes.EcuTune? = nil
local engineSlot = 0 -- 0 = the vehicle row's engine; else a saved engine from the profile (M)
local savedEngines: { any } = {}

-- Remotes
local startRemote: RemoteFunction? = nil
local profileRemote: RemoteFunction? = nil
local stopRemote: RemoteFunction? = nil
local recordsRemote: RemoteFunction? = nil
local controlsRemote: UnreliableRemoteEvent? = nil

-- My session
type History = { Clock: number, X: number, Y: number, Heading: number, Lean: number, Speed: number, Crashed: boolean }
local session: LiveSession? = nil
local placement: TrackPlacement.Placement? = nil
local myVehicle: VehicleModelBuilder.BuiltVehicle? = nil
local latency = 0 -- s, one way, from the start call
local history: { History } = {}
local controls = LiveSession.NewControls()
local sequence = 0
local controlsTimer = 0
local keys: { [string]: boolean } = {}
local gamepadThrottle, gamepadBrake, gamepadSteer = 0, 0, 0
local serverLaps: { LiveSession.LapRecord } = {}
local serverBest: number? = nil
local resultText = ""
local resultKind: "Good" | "Bad" | "Info" = "Info"
local board: string? = nil
local engineOdometer: number? = nil -- m on the saved engine when this session started
local cameraFrame: CFrame? = nil
local myVoice: EngineAudio.Voice? = nil -- My engine, straight to the speakers
local myGear: number? = nil
local hiddenGuis: { ScreenGui } = {}

-- Everyone else
type Other = {
    Roster: any,
    Track: TrackTypes.Track?,
    Placement: TrackPlacement.Placement?,
    Vehicle: VehicleModelBuilder.BuiltVehicle?,
    Snapshot: LiveSession.PackedPose?,
    Arrival: number,
    Shown: number, -- m, distance drawn
    Pose: LiveSession.PackedPose?, -- What is drawn, eased toward the extrapolated snapshot
    Voice: EngineAudio.Voice?, -- Their engine, heard from their bike
    Rpm: number, -- Heard, eased toward the snapshot's
}
local others: { [string]: Other } = {}

-- UI
local gui: ScreenGui? = nil
local panel: Frame? = nil
local hud: Frame? = nil
local optionLabels: { [string]: TextLabel } = {}
local boardLabel: TextLabel? = nil
local statusLabel: TextLabel? = nil
local worldFolder: Folder? = nil

--CHOICES--

local function Settings(): LiveSession.LiveSettings
    return {
        Mode = MODES[modeIndex] :: LiveSession.LiveMode,
        TrackId = TrackConfig.CIRCUIT_ORDER[trackIndex],
        Laps = laps,
        Transmission = TRANSMISSIONS[transmissionIndex] :: LiveSession.TransmissionMode,
        SteeringAssist = AIDS[aidsIndex].Steering,
        BrakingAssist = AIDS[aidsIndex].Braking,
    }
end

local function GetVehicleRowEntrant(): Entrant
    if presetIndex == 0 then
        local assembly = if benchTune then EngineAssembly.WithTune(benchAssembly, benchTune) else benchAssembly
        return DragRace.NewEntrant(assembly.Name, assembly, benchVehicle)
    end
    local key = AssemblyConfig.PRESET_ORDER[presetIndex]
    local vehicle = (VehicleAssemblyConfig.Presets :: any)[VehicleAssemblyConfig.ForEnginePreset(key)]
    return DragRace.NewEntrant(key, (AssemblyConfig.Presets :: any)[key], vehicle)
end

-- A saved engine goes in the vehicle row's vehicle; the server swaps in the saved parts and wear
local function GetEntrant(): Entrant
    local entrant = GetVehicleRowEntrant()
    local saved = savedEngines[engineSlot]
    if not saved then return entrant end
    local withSaved = DragRace.NewEntrant(saved.Name, saved.Assembly, entrant.Vehicle)
    withSaved.Condition = saved.Record and saved.Record.Condition or nil
    return withSaved
end

local function FormatMiles(meters: number): string
    local miles = meters / Units.METERS_PER_MILE
    return if miles < 100 then string.format("%.1f mi", miles) else string.format("%d mi", math.floor(miles + 0.5))
end

local function FormatTime(seconds: number?): string
    if not seconds then return "--:--.---" end
    local minutes = math.floor(seconds / 60)
    return string.format("%d:%06.3f", minutes, seconds - minutes * 60)
end

local function FormatSpeed(metersPerSecond: number): string
    local mph = metersPerSecond * 3600 / Units.METERS_PER_MILE
    return string.format("%d mph  (%d km/h)", math.floor(mph + 0.5), math.floor(metersPerSecond * 3.6 + 0.5))
end

local function RefreshOptions()
    local settings = Settings()
    local entrant = GetEntrant()
    optionLabels.Mode.Text = MODE_NAMES[settings.Mode]
    optionLabels.Track.Text = if settings.Mode == "TimeTrial" then (TrackConfig.Tracks[settings.TrackId] :: any).Name else "-"
    optionLabels.Laps.Text = if settings.Mode == "TimeTrial" then tostring(laps) else "-"
    optionLabels.Gearbox.Text = settings.Transmission
    optionLabels.Aids.Text = AIDS[aidsIndex].Name
    local rowEntrant = GetVehicleRowEntrant()
    optionLabels.Vehicle.Text = if presetIndex == 0 then `Bench: {rowEntrant.Name} / {rowEntrant.Vehicle.Name}` else `{rowEntrant.Name} / {rowEntrant.Vehicle.Name}`
    local saved = savedEngines[engineSlot]
    optionLabels.Engine.Text = if saved and saved.Record then `{entrant.Name} ({FormatMiles(saved.Record.Odometer)})` else "Vehicle's own (no miles kept)"
end

-- The saved engines, for the Engine row
local function RefreshSavedEngines()
    local remote = profileRemote
    if not remote then return end
    local ok, response = pcall(function() return remote:InvokeServer({ Action = "Get" }) end)
    if not ok or type(response) ~= "table" or not response.Ok or type(response.Profile) ~= "table" then return end
    savedEngines = response.Profile.Engines or {}
    if engineSlot > #savedEngines then engineSlot = 0 end
    if gui then RefreshOptions() end
end

local function SetStatus(text: string, color: Color3?)
    if not statusLabel then return end
    statusLabel.Text = text
    statusLabel.TextColor3 = color or COLORS.Muted
end

--WORLD--

local function WorldFolder(): Folder
    if worldFolder and worldFolder.Parent then return worldFolder end
    local folder = Instance.new("Folder")
    folder.Name = "LiveRacing"
    folder.Parent = workspace
    worldFolder = folder
    return folder
end

-- A plain road along the centreline when the track model has not been put in the place yet
local function EnsureTrack(track: TrackTypes.Track, where: TrackPlacement.Placement)
    local tracks = workspace:FindFirstChild(TrackPlacement.FOLDER)
    if tracks and tracks:FindFirstChild(where.ModelName) then return end
    local folder = WorldFolder()
    local name = `Placeholder_{where.ModelName}`
    if folder:FindFirstChild(name) then return end

    local road = Instance.new("Model")
    road.Name = name
    local scale = TrackPlacement.STUDS_PER_METER
    local length = track.Length
    local distance = 0
    while distance < length do
        local step = math.min(PLACEHOLDER_STEP, length - distance)
        local x, y, heading = Track.GetPosition(track, distance + step / 2)
        local part = Instance.new("Part")
        part.Anchored = true
        part.CanCollide = false
        part.Material = Enum.Material.Asphalt
        part.Color = Color3.fromRGB(60, 62, 66)
        part.Size = Vector3.new(where.RoadWidth * scale, 0.2, (step + 0.6) * scale)
        part.CFrame = TrackPlacement.ToFrame(where, x, y, heading) * CFrame.new(0, -0.1, 0)
        part.Parent = road
        distance += step
    end
    road.Parent = folder
end

local function FrameAt(where: TrackPlacement.Placement, x: number, y: number, heading: number): CFrame
    return TrackPlacement.ToFrame(where, x, y, heading)
end

--OTHER DRIVERS--

local function RemoveOther(userId: string)
    local other = others[userId]
    if not other then return end
    if other.Vehicle then other.Vehicle.Model:Destroy() end
    others[userId] = nil
end

local function OnRoster(roster: any)
    if type(roster) ~= "table" then return end
    local me = tostring(Players.LocalPlayer.UserId)
    for userId in others do
        if roster[userId] == nil then RemoveOther(userId) end
    end
    for userId, entry in roster do
        if userId == me or type(entry) ~= "table" then continue end
        local existing = others[userId]
        if existing and existing.Roster.Started == entry.Started then continue end
        RemoveOther(userId)
        local settings = { Mode = entry.Mode, TrackId = entry.TrackId, Laps = 1, Transmission = "Automatic" }
        local track = LiveSession.GetTrack(settings :: any)
        local where = TrackPlacement.ForMode(entry.Mode, entry.TrackId)
        local vehicle = VehicleModelBuilder.Build(entry.Parts, nil, tostring(entry.Name))
        vehicle.Model.Parent = WorldFolder()
        -- Destroyed with the model
        local voice = EngineAudio.New(vehicle.Model, vehicle.Root)
        local sound = entry.Sound
        EngineAudio.SetProfile(voice, if type(sound) == "table"
            then EngineSoundConfig.ForEngine("Motorcycle", tostring(sound.Layout), tonumber(sound.CylinderCount) or 4, tonumber(sound.Litres), sound.Crossplane == true)
            else EngineSoundConfig.Motorcycle)
        others[userId] = { Roster = entry, Track = track, Placement = where, Vehicle = vehicle, Snapshot = nil, Arrival = 0, Shown = 0, Pose = nil, Voice = voice, Rpm = 0 }
        if track and where then EnsureTrack(track, where) end
    end
end

--PREDICTION--

-- What the prediction had at a session clock, interpolated from the history
local function Predicted(clock: number): History?
    for index = #history, 2, -1 do
        local after, before = history[index], history[index - 1]
        if before.Clock <= clock and clock <= after.Clock then
            local t = (clock - before.Clock) / math.max(after.Clock - before.Clock, 1e-6)
            local turn = (after.Heading - before.Heading + math.pi) % (2 * math.pi) - math.pi
            return {
                Clock = clock,
                X = before.X + t * (after.X - before.X),
                Y = before.Y + t * (after.Y - before.Y),
                Heading = before.Heading + t * turn,
                Lean = before.Lean + t * (after.Lean - before.Lean),
                Speed = before.Speed + t * (after.Speed - before.Speed),
                Crashed = if t < 0.5 then before.Crashed else after.Crashed,
            }
        end
    end
    return nil
end

-- The server applies our controls a round trip after we did, so its snapshot at clock S matches
-- what we predicted at S minus the round trip. The difference between the two is real error: part
-- of it is moved onto the bike now, all of it when it is large or the bike is down on one side only.
local function Reconcile(pose: LiveSession.PackedPose)
    local current = session
    if not current or current.Phase ~= "Running" or pose.Phase ~= "Running" then return end
    local predicted = Predicted(pose.Time - 2 * latency)
    if not predicted then return end

    local share = CORRECTION_RATE
    if pose.Crashed ~= predicted.Crashed then
        LiveSession.SetCrashed(current, pose.Crashed)
        share = 1
    end
    local dx, dy = pose.X - predicted.X, pose.Y - predicted.Y
    if dx * dx + dy * dy > SNAP_DISTANCE * SNAP_DISTANCE then share = 1 end
    local dHeading = (pose.Heading - predicted.Heading + math.pi) % (2 * math.pi) - math.pi
    LiveSession.Nudge(current, dx * share, dy * share, dHeading * share, (pose.Lean - predicted.Lean) * share, (pose.Speed - predicted.Speed) * share)
    if share == 1 then table.clear(history) end
end

local function OnSnapshots(snapshots: any)
    if type(snapshots) ~= "table" then return end
    local now = os.clock()
    for userId, packed in snapshots do
        local pose = LiveSession.UnpackSnapshot(packed)
        if not pose then continue end
        if userId == tostring(Players.LocalPlayer.UserId) then
            Reconcile(pose)
            continue
        end
        local other = others[userId]
        if other then
            other.Snapshot = pose
            other.Arrival = now
        end
    end
end

--CONTROLS--

local function KeyDown(name: string): boolean
    return keys[name] == true
end

local function UpdateControls(dt: number)
    local function Pedal(current: number, down: boolean, analog: number): number
        if analog > 0.05 then return analog end
        local target = if down then 1 else 0
        if current < target then return math.min(current + PEDAL_RATE * dt, target) end
        return math.max(current - PEDAL_RATE * dt, target)
    end
    controls.Throttle = Pedal(controls.Throttle, KeyDown("Throttle"), gamepadThrottle)
    controls.Brake = Pedal(controls.Brake, KeyDown("Brake"), gamepadBrake)
    controls.Clutch = Pedal(controls.Clutch, KeyDown("Clutch"), 0)
    -- Keys lean the bike progressively: a tap is a little lean, holding the key goes to full lean
    local wanted = (if KeyDown("Right") then 1 else 0) - (if KeyDown("Left") then 1 else 0)
    if math.abs(gamepadSteer) > 0.15 then
        controls.Steer = gamepadSteer
    elseif wanted ~= 0 then
        controls.Steer = math.clamp(controls.Steer + wanted * STEER_RATE * dt, -1, 1)
        if controls.Steer * wanted < 0 then controls.Steer = 0 end -- the other key: straight through upright
    else
        controls.Steer = math.sign(controls.Steer) * math.max(math.abs(controls.Steer) - STEER_RETURN_RATE * dt, 0)
    end
end

local function SendControls()
    local remote = controlsRemote
    if not remote then return end
    sequence += 1
    remote:FireServer({
        Sequence = sequence,
        Throttle = controls.Throttle,
        Brake = controls.Brake,
        Clutch = controls.Clutch,
        ShiftUps = controls.ShiftUps,
        ShiftDowns = controls.ShiftDowns,
        Steer = controls.Steer,
    })
end

local DRIVE_KEYS = {
    [Enum.KeyCode.W] = "Throttle", [Enum.KeyCode.Up] = "Throttle",
    [Enum.KeyCode.S] = "Brake", [Enum.KeyCode.Down] = "Brake",
    [Enum.KeyCode.LeftShift] = "Clutch", [Enum.KeyCode.RightShift] = "Clutch", [Enum.KeyCode.ButtonX] = "Clutch",
    [Enum.KeyCode.A] = "Left", [Enum.KeyCode.Left] = "Left",
    [Enum.KeyCode.D] = "Right", [Enum.KeyCode.Right] = "Right",
}

local Stop: () -> ()

local function OnDriveKey(_actionName: string, inputState: Enum.UserInputState, inputObject: InputObject): Enum.ContextActionResult
    local code = inputObject.KeyCode
    if code == Enum.KeyCode.ButtonR2 then
        gamepadThrottle = inputObject.Position.Z
    elseif code == Enum.KeyCode.ButtonL2 then
        gamepadBrake = inputObject.Position.Z
    elseif code == Enum.KeyCode.Thumbstick1 then
        gamepadSteer = inputObject.Position.X
    elseif inputState == Enum.UserInputState.Begin then
        if code == Enum.KeyCode.E or code == Enum.KeyCode.ButtonR1 then
            controls.ShiftUps += 1
        elseif code == Enum.KeyCode.Q or code == Enum.KeyCode.ButtonL1 then
            controls.ShiftDowns += 1
        elseif code == Enum.KeyCode.X then
            Stop()
        elseif DRIVE_KEYS[code] then
            keys[DRIVE_KEYS[code]] = true
        end
    elseif inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
        if DRIVE_KEYS[code] then keys[DRIVE_KEYS[code]] = false end
    end
    return Enum.ContextActionResult.Sink
end

local function BindDriving(bound: boolean)
    if not bound then
        ContextActionService:UnbindAction("LiveDriving")
        table.clear(keys)
        gamepadThrottle, gamepadBrake, gamepadSteer = 0, 0, 0
        return
    end
    -- Above the engine bench, which also listens to W/S/E/Q/Shift
    ContextActionService:BindActionAtPriority("LiveDriving", OnDriveKey, false, Enum.ContextActionPriority.High.Value + 5,
        Enum.KeyCode.W, Enum.KeyCode.S, Enum.KeyCode.A, Enum.KeyCode.D, Enum.KeyCode.Up, Enum.KeyCode.Down, Enum.KeyCode.Left, Enum.KeyCode.Right,
        Enum.KeyCode.E, Enum.KeyCode.Q, Enum.KeyCode.X, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift,
        Enum.KeyCode.ButtonR2, Enum.KeyCode.ButtonL2, Enum.KeyCode.ButtonR1, Enum.KeyCode.ButtonL1, Enum.KeyCode.ButtonX, Enum.KeyCode.Thumbstick1)
end

--HUD--

local function RefreshBoard()
    local remote = recordsRemote
    local key = board
    if not remote or not key or not boardLabel then return end
    task.spawn(function()
        local ok, rows = pcall(function()
            return remote:InvokeServer(key)
        end)
        if not ok or type(rows) ~= "table" or not boardLabel then return end
        local topSpeed = string.find(key, "TopSpeed", 1, true) ~= nil
        local lines = { "Records" }
        for rank, row in rows do
            local value = if topSpeed then FormatSpeed(row.Value) else FormatTime(row.Value)
            table.insert(lines, `{rank}. {row.Name}  {value}`)
        end
        if #rows == 0 then table.insert(lines, "No times yet.") end
        boardLabel.Text = table.concat(lines, "\n")
    end)
end

-- Other drivers on the same course, as a share of their lap or run
local function OthersProgress(settings: LiveSession.LiveSettings): { number }
    local list = {}
    for _, other in others do
        local track = other.Track
        if not track or other.Roster.Mode ~= settings.Mode then continue end
        if settings.Mode == "TimeTrial" and other.Roster.TrackId ~= settings.TrackId then continue end
        local share = if track.Kind == "Circuit" then (other.Shown % track.Length) / track.Length else other.Shown / track.Length
        table.insert(list, share)
    end
    return list
end

local function RefreshHud(dt: number)
    local current = session
    if not hud then return end
    hud.Visible = current ~= nil
    if not current then return end

    local snapshot = LiveSession.GetSnapshot(current)
    local settings = current.Settings
    local running = current.Phase ~= "Countdown"
    local title = MODE_NAMES[settings.Mode]
    local timeText, lines, progress
    if settings.Mode == "TimeTrial" then
        title ..= ` · {(TrackConfig.Tracks[settings.TrackId] :: any).Name}`
        timeText = FormatTime(snapshot.LapTime)
        lines = { `Lap {snapshot.Lap}/{settings.Laps}`, `Best {FormatTime(serverBest)}` }
        local last = serverLaps[#serverLaps]
        if last then table.insert(lines, `Last {FormatTime(last.Time)}{if last.Valid then "" else " (invalid)"}`) end
        progress = (snapshot.Distance % current.Length) / current.Length
    elseif settings.Mode == "Drag" then
        timeText = FormatTime(if running then current.Bike.Time - current.StartTime else 0)
        lines = { `{string.format("%.0f", snapshot.Distance)} / {string.format("%.0f", current.Length)} m` }
        progress = snapshot.Distance / current.Length
    else
        timeText = FormatSpeed(current.TopSpeed)
        lines = { `{string.format("%.2f", snapshot.Distance / 1000)} / {string.format("%.2f", current.Length / 1000)} km` }
        progress = snapshot.Distance / current.Length
    end
    table.insert(lines, `Lean {math.floor(math.abs(math.deg(snapshot.Lean)) + 0.5)}°`)
    if engineOdometer then table.insert(lines, `Engine {FormatMiles(engineOdometer + math.max(current.State.Distance, 0))}`) end

    local banner: string? = if resultText ~= "" then resultText else nil
    local bannerKind = resultKind
    if snapshot.Crashed then
        banner = "Crashed! Back on the bike in a moment"
        bannerKind = "Bad"
    elseif running and settings.Mode == "TimeTrial" and not snapshot.LapValid then
        banner = "Off track: this lap won't count"
        bannerKind = "Bad"
    end

    local engineState = current.State.Engine
    local limits = current.Engine.Limits
    RaceHud.Update({
        Title = title,
        Phase = current.Phase,
        Countdown = current.Countdown,
        SinceGreen = math.max(snapshot.Time - LiveSession.COUNTDOWN, 0),
        TimeText = timeText,
        Lines = lines,
        Progress = progress,
        Others = OthersProgress(settings),
        Banner = banner,
        BannerKind = bannerKind,
        Speed = snapshot.Speed,
        Rpm = snapshot.Rpm,
        Gear = snapshot.Gear,
        RevLimitRpm = limits.RevLimitRpm,
        GaugeMaxRpm = math.ceil(limits.MechanicalMaxRpm / 1000) * 1000,
        ShiftHint = VehicleSimulator.GetAutomaticShiftDirection(current.Vehicle, current.Engine, current.State, snapshot.Throttle),
        ManualShifting = settings.Transmission ~= "Automatic",
        Throttle = snapshot.Throttle,
        Brake = snapshot.Brake,
        Engine = {
            CoolantTemperature = engineState.CoolantTemperature,
            OilTemperature = engineState.OilTemperature,
            BoostPressure = engineState.BoostPressure,
            Lambda = engineState.Lambda,
            KnockRetard = engineState.KnockRetard,
            HasTurbo = current.Engine.ForcedInduction ~= nil,
        },
    }, dt)
end

local function OnEvent(event: any)
    if type(event) ~= "table" then return end
    if event.Kind == "Lap" and event.Lap then
        table.insert(serverLaps, event.Lap)
        if event.Lap.Valid and (serverBest == nil or event.Lap.Time < serverBest) then serverBest = event.Lap.Time end
        resultText = `Lap {FormatTime(event.Lap.Time)}{if event.PersonalBest then "  New best!" else ""}`
        resultKind = if event.PersonalBest then "Good" else "Info"
        if event.PersonalBest then RefreshBoard() end
    elseif event.Kind == "Finish" and event.Result then
        local result = event.Result
        if result.Mode == "Drag" then
            resultText = `{string.format("%.3f", result.FinishTime or 0)} s @ {FormatSpeed(result.TrapSpeed or 0)}`
        elseif result.Mode == "TopSpeed" then
            resultText = `Top speed {FormatSpeed(result.TopSpeed or 0)}`
        else
            resultText = `Finished. Best {FormatTime(result.BestLap)}`
        end
        if event.PersonalBest then resultText ..= "  New best!" end
        if type(result.EngineOdometer) == "number" then resultText ..= `  Engine {FormatMiles(result.EngineOdometer)}` end
        resultKind = "Good"
        RefreshBoard()
        task.spawn(RefreshSavedEngines)
    elseif event.Kind == "Fail" then
        resultText = tostring(event.Reason or "Session ended.")
        resultKind = "Bad"
        task.spawn(RefreshSavedEngines)
    end
end

--SESSION--

-- The bench and the other panels cover the screen; they are put away while driving and come back after
local function HideOtherGuis(hide: boolean)
    if not hide then
        for _, other in hiddenGuis do
            other.Enabled = true
        end
        table.clear(hiddenGuis)
        return
    end
    local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not playerGui then return end
    for _, other in playerGui:GetChildren() do
        if other:IsA("ScreenGui") and other ~= gui and other.Enabled then
            other.Enabled = false
            table.insert(hiddenGuis, other)
        end
    end
end

local function ClearSession()
    if myVehicle then myVehicle.Model:Destroy() end
    myVehicle = nil
    if myVoice then EngineAudio.Destroy(myVoice) end
    myVoice = nil
    myGear = nil
    session = nil
    placement = nil
    table.clear(history)
    BindDriving(false)
    HideOtherGuis(false)
    local camera = workspace.CurrentCamera
    if camera then camera.CameraType = Enum.CameraType.Custom end
    cameraFrame = nil
end

Stop = function()
    local remote = stopRemote
    ClearSession()
    SetStatus("Left the track.")
    if remote then task.spawn(function() pcall(function() remote:InvokeServer() end) end) end
end

-- Yields for the server's answer. True once riding, else false and why not.
local function Start(): (boolean, string?)
    local remote = startRemote
    if not remote then return false, "The live riding server is not ready yet." end
    local settings = Settings()
    local entrant = GetEntrant()
    SetStatus("Starting...")

    local slot = if savedEngines[engineSlot] then engineSlot else nil
    local sent = os.clock()
    local ok, response = pcall(function()
        return remote:InvokeServer(LiveRequest.FromSettings(entrant, settings, slot))
    end)
    if not ok or type(response) ~= "table" or not response.Ok then
        local reason = if ok and type(response) == "table" then tostring(response.Error) else "The server did not answer."
        SetStatus(reason, COLORS.Off)
        return false, reason
    end
    latency = math.min((os.clock() - sent) / 2, 0.5)

    -- Predict with what the server accepted, saved engine parts and wear included
    if type(response.Assembly) == "table" then entrant.Assembly = response.Assembly end
    entrant.Condition = if type(response.Condition) == "table" then response.Condition else nil
    local predicted, problem = LiveSession.New(entrant, response.Settings)
    if not predicted then
        SetStatus(problem or "Could not start.", COLORS.Off)
        return false, problem or "Could not start."
    end
    ClearSession()
    session = predicted
    placement = TrackPlacement.ForMode(response.Settings.Mode, response.Settings.TrackId)
    board = response.Board
    engineOdometer = if type(response.EngineOdometer) == "number" then response.EngineOdometer else nil
    serverLaps = {}
    serverBest = nil
    resultText = ""
    resultKind = "Info"
    controls = LiveSession.NewControls()
    sequence = 0
    if placement then EnsureTrack(predicted.Track, placement) end

    local vehicle = VehicleModelBuilder.Build(entrant.Vehicle.Parts :: any, nil, "MyVehicle")
    vehicle.Model.Parent = WorldFolder()
    myVehicle = vehicle
    local engine = predicted.Engine
    local voice = EngineAudio.New(game:GetService("SoundService"))
    EngineAudio.SetProfile(voice, EngineSoundConfig.ForEngine("Motorcycle", engine.Layout, engine.CylinderCount, EngineGeometry.GetDisplacement(engine) * 1000, engine.Crank.Arrangement == "Crossplane"))
    myVoice = voice
    BindDriving(true)
    HideOtherGuis(true)
    if panel then panel.Visible = false end
    SetStatus("Riding. X to leave.", COLORS.On)
    RefreshBoard()
    return true, nil
end

local function UpdateCamera(frame: CFrame, lean: number, dt: number)
    local camera = workspace.CurrentCamera
    if not camera then return end
    camera.CameraType = Enum.CameraType.Scriptable
    local scale = TrackPlacement.STUDS_PER_METER
    local eye = (frame * CFrame.new(0, CAMERA_UP * scale, CAMERA_BACK * scale)).Position
    local target = (frame * CFrame.new(0, 0.8 * scale, -CAMERA_LOOK_AHEAD * scale)).Position
    local wanted = CFrame.lookAt(eye, target) * CFrame.Angles(0, 0, lean * CAMERA_LEAN_SHARE)
    local alpha = 1 - math.exp(-CAMERA_SMOOTHING * dt)
    cameraFrame = if cameraFrame then cameraFrame:Lerp(wanted, alpha) else wanted
    camera.CFrame = cameraFrame :: CFrame
end

local function OnRenderStep(dt: number)
    local current = session
    if current then
        UpdateControls(dt)
        LiveSession.SetControls(current, table.clone(controls))
        LiveSession.Advance(current, dt)
        LiveSession.TakeEvents(current) -- Times come from the server; the prediction's are not shown

        local snapshot = LiveSession.GetSnapshot(current)
        table.insert(history, {
            Clock = current.Clock, X = snapshot.X, Y = snapshot.Y, Heading = snapshot.Heading,
            Lean = snapshot.Lean, Speed = snapshot.Speed, Crashed = snapshot.Crashed,
        })
        while #history > 0 and history[1].Clock < current.Clock - HISTORY_TIME do
            table.remove(history, 1)
        end

        controlsTimer += dt
        if controlsTimer >= CONTROLS_INTERVAL then
            controlsTimer = 0
            SendControls()
        end

        local where = placement
        local vehicle = myVehicle
        if where and vehicle then
            local frame = FrameAt(where, snapshot.X, snapshot.Y, snapshot.Heading)
            BikePose.Place(vehicle, frame, snapshot, dt)
            UpdateCamera(frame, snapshot.Lean, dt)
        end

        local voice = myVoice
        if voice then
            local engineState = current.State.Engine
            if myGear and snapshot.Gear ~= myGear then EngineAudio.PlayShift(voice) end
            myGear = snapshot.Gear
            EngineAudio.Update(voice, {
                Rpm = engineState.Rpm,
                -- The limiter cuts fuel faster than the ear hears; treat it as running
                IsRunning = engineState.IsRunning or engineState.RevLimiterActive or engineState.OverrunCutActive,
                LoadFraction = (engineState.ManifoldPressure / AMBIENT_PRESSURE - IDLE_MANIFOLD_FRACTION) / (1 - IDLE_MANIFOLD_FRACTION),
                MaxRpm = current.Engine.Limits.RevLimitRpm,
                Throttle = snapshot.Throttle,
            }, dt)
        end
    end

    -- Everyone else: extrapolated along their heading from the last snapshot, and eased toward it
    local now = os.clock()
    local alpha = 1 - math.exp(-OTHER_SMOOTHING * dt)
    for _, other in others do
        local snapshot = other.Snapshot
        local vehicle = other.Vehicle
        local where = other.Placement
        if not snapshot or not vehicle or not where then continue end
        local ahead = if snapshot.Phase == "Running" and not snapshot.Crashed then snapshot.Speed * (now - other.Arrival) else 0
        local target = table.clone(snapshot)
        target.X += math.cos(snapshot.Heading) * ahead
        target.Y += math.sin(snapshot.Heading) * ahead
        target.Distance += ahead
        local shown = other.Pose
        if not shown then
            shown = table.clone(target)
            other.Pose = shown
        end
        local drawn = shown :: LiveSession.PackedPose
        for _, key in { "X", "Y", "Lean", "HangOff", "Pitch", "Wheelie", "FrontTravel", "RearTravel", "Distance" } do
            (drawn :: any)[key] += ((target :: any)[key] - (drawn :: any)[key]) * alpha
        end
        drawn.Heading += ((target.Heading - drawn.Heading + math.pi) % (2 * math.pi) - math.pi) * alpha
        drawn.FrontSpin = target.FrontSpin
        drawn.RearSpin = target.RearSpin
        BikePose.Place(vehicle, FrameAt(where, drawn.X, drawn.Y, drawn.Heading), drawn, dt)
        other.Shown = drawn.Distance

        local voice = other.Voice
        if voice then
            -- Only rpm and throttle travel in snapshots; the throttle stands in for manifold load
            other.Rpm += (snapshot.Rpm - other.Rpm) * (1 - math.exp(-OTHER_RPM_SMOOTHING * dt))
            local sound = other.Roster.Sound
            EngineAudio.Update(voice, {
                Rpm = other.Rpm,
                IsRunning = other.Rpm > OTHER_RUNNING_RPM,
                LoadFraction = snapshot.Throttle,
                MaxRpm = if type(sound) == "table" and type(sound.RevLimitRpm) == "number" then sound.RevLimitRpm else 14000,
                Throttle = snapshot.Throttle,
            }, dt)
        end
    end

    RefreshHud(dt)
end

--GUI--

local function OptionRow(parent: Instance, order: number, caption: string, key: string, onStep: (number) -> ())
    local row = Instance.new("Frame")
    row.BackgroundTransparency = 1
    row.Size = UDim2.new(1, 0, 0, 28)
    row.LayoutOrder = order
    row.Parent = parent
    local title = Label(row, caption, 14, COLORS.Muted)
    title.Size = UDim2.new(0, 90, 1, 0)
    local value = Label(row, "", 14, COLORS.Text)
    value.Position = UDim2.new(0, 95, 0, 0)
    value.Size = UDim2.new(1, -165, 1, 0)
    value.TextTruncate = Enum.TextTruncate.AtEnd
    optionLabels[key] = value
    for index, direction in { -1, 1 } do
        local button = Button(row, if direction < 0 then "<" else ">", COLORS.Track)
        button.Size = UDim2.new(0, 28, 0, 28)
        button.Position = UDim2.new(1, if index == 1 then -60 else -28, 0, 0)
        button.Activated:Connect(function()
            onStep(direction)
            RefreshOptions()
        end)
    end
end

local function Cycle(index: number, count: number, direction: number, from: number?): number
    local low = from or 1
    return (index - low + direction) % (count - low + 1) + low
end

-- Touch buttons on the HUD drive the same keys and shift counters as the keyboard
local function OnHudInput(action: RaceHud.HudInput, down: boolean)
    if not session then return end
    if action == "Throttle" or action == "Brake" then
        keys[action] = down
    elseif action == "ShiftUp" and down then
        controls.ShiftUps += 1
    elseif action == "ShiftDown" and down then
        controls.ShiftDowns += 1
    elseif action == "Leave" and down then
        Stop()
    end
end

local function BuildGui(playerGui: PlayerGui)
    local screen = Instance.new("ScreenGui")
    screen.Name = "LiveRacing"
    screen.ResetOnSpawn = false
    screen.Parent = playerGui
    gui = screen

    local frame = Panel(screen, "Panel", UDim2.new(0, 20, 0.5, -262), UDim2.fromOffset(420, 524))
    frame.Visible = false
    panel = frame
    local title = Label(frame, "LIVE DRIVING", 20, COLORS.Accent, Enum.Font.GothamBlack)
    title.LayoutOrder = 1
    OptionRow(frame, 2, "Mode", "Mode", function(direction) modeIndex = Cycle(modeIndex, #MODES, direction) end)
    OptionRow(frame, 3, "Track", "Track", function(direction) trackIndex = Cycle(trackIndex, #TrackConfig.CIRCUIT_ORDER, direction) end)
    OptionRow(frame, 4, "Laps", "Laps", function(direction) laps = math.clamp(laps + direction, 1, LiveSession.MAX_LAPS) end)
    OptionRow(frame, 5, "Gearbox", "Gearbox", function(direction) transmissionIndex = Cycle(transmissionIndex, #TRANSMISSIONS, direction) end)
    OptionRow(frame, 6, "Rider aids", "Aids", function(direction) aidsIndex = Cycle(aidsIndex, #AIDS, direction) end)
    OptionRow(frame, 7, "Vehicle", "Vehicle", function(direction) presetIndex = Cycle(presetIndex, #AssemblyConfig.PRESET_ORDER, direction, 0) end)
    OptionRow(frame, 8, "Engine", "Engine", function(direction) engineSlot = Cycle(engineSlot, #savedEngines, direction, 0) end)

    local start = Button(frame, "Ride", COLORS.On)
    start.LayoutOrder = 9
    start.Activated:Connect(function() task.spawn(Start) end)
    local status = Label(frame, "Server times only. W/S throttle and brake, A/D steer (with steering assist: pick your line), Shift clutch, E/Q gears, X leave.", 13, COLORS.Muted)
    status.LayoutOrder = 10
    status.TextWrapped = true
    status.Size = UDim2.new(1, 0, 0, 36)
    statusLabel = status
    local records = Label(frame, "", 13, COLORS.Text)
    records.LayoutOrder = 11
    records.TextYAlignment = Enum.TextYAlignment.Top
    records.Size = UDim2.new(1, 0, 0, 180)
    boardLabel = records

    local overlay = Instance.new("Frame")
    overlay.Name = "Hud"
    overlay.BackgroundTransparency = 1
    overlay.Size = UDim2.fromScale(1, 1)
    overlay.Visible = false
    overlay.Parent = screen
    hud = overlay

    RaceHud.Mount(overlay)
    RaceHud.SetInputHandler(OnHudInput)

    RefreshOptions()
end

--PUBLIC--

-- The engine bench passes the build being worked on, like it does for the drag strip
function LiveRaceController.SetBench(assembly: EngineTypes.EngineAssembly?, vehicle: VehiclePartTypes.VehicleAssembly, tune: EngineTypes.EcuTune?)
    benchAssembly = assembly or AssemblyConfig.Presets.Bike
    benchVehicle = vehicle
    benchTune = tune
    if gui then RefreshOptions() end
end

function LiveRaceController.IsDriving(): boolean
    return session ~= nil
end

function LiveRaceController.GetSettings(): LiveSession.LiveSettings
    return Settings()
end

-- Starts a ride on the bench bike and its tune with these settings; the J panel takes them over.
-- Yields for the server's answer: true once riding, else false and why not.
function LiveRaceController.StartWith(settings: LiveSession.LiveSettings): (boolean, string?)
    if session then return false, "You are already riding." end
    modeIndex = table.find(MODES, settings.Mode) or modeIndex
    trackIndex = table.find(TrackConfig.CIRCUIT_ORDER, settings.TrackId) or trackIndex
    laps = math.clamp(settings.Laps, 1, LiveSession.MAX_LAPS)
    transmissionIndex = table.find(TRANSMISSIONS, settings.Transmission) or transmissionIndex
    for index, aids in AIDS do
        if aids.Steering == settings.SteeringAssist and aids.Braking == settings.BrakingAssist then aidsIndex = index end
    end
    presetIndex = 0
    engineSlot = 0
    if gui then RefreshOptions() end
    return Start()
end

function LiveRaceController.Toggle()
    if not panel then return end
    panel.Visible = not panel.Visible
    if panel.Visible then task.spawn(RefreshSavedEngines) end
end

local function OnPanelKey(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
    if inputState ~= Enum.UserInputState.Begin then return Enum.ContextActionResult.Pass end
    if UserInputService:GetFocusedTextBox() then return Enum.ContextActionResult.Pass end
    LiveRaceController.Toggle()
    return Enum.ContextActionResult.Sink
end

local init = false
function LiveRaceController.Init()
    if init then return end
    init = true

    BuildGui(Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui)
    local remotes = ReplicatedStorage:WaitForChild("LiveRemotes", REMOTE_TIMEOUT)
    if not remotes then
        warn("LiveRaceController: the server's live driving remotes did not appear.")
        return
    end
    startRemote = remotes:WaitForChild("LiveStart") :: RemoteFunction
    task.spawn(function()
        local profileRemotes = ReplicatedStorage:WaitForChild("Remotes", REMOTE_TIMEOUT)
        local found = if profileRemotes then profileRemotes:WaitForChild("Profile", REMOTE_TIMEOUT) else nil
        if found and found:IsA("RemoteFunction") then profileRemote = found end
    end)
    stopRemote = remotes:WaitForChild("LiveStop") :: RemoteFunction
    recordsRemote = remotes:WaitForChild("LiveRecords") :: RemoteFunction
    controlsRemote = remotes:WaitForChild("LiveControls") :: UnreliableRemoteEvent
    ;(remotes:WaitForChild("LiveSnapshots") :: UnreliableRemoteEvent).OnClientEvent:Connect(OnSnapshots)
    ;(remotes:WaitForChild("LiveRoster") :: RemoteEvent).OnClientEvent:Connect(OnRoster)
    ;(remotes:WaitForChild("LiveEvents") :: RemoteEvent).OnClientEvent:Connect(OnEvent)

    ContextActionService:BindActionAtPriority("LivePanel", OnPanelKey, false, Enum.ContextActionPriority.High.Value + 2, Enum.KeyCode.J)
    RunService.RenderStepped:Connect(OnRenderStep)
end

return LiveRaceController

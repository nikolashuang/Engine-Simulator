--!strict

-- Server side of live driving. A player starts a session (build, mode, track, laps, gearbox), then
-- streams controls. The server steps every session at the fixed step on Heartbeat, so lap times,
-- drag passes and top speeds are measured here and never taken from a client. Everyone receives
-- compact snapshots of everyone driving, which the clients turn into moving 3D vehicles.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LiveSession = require(Shared.Simulation.Race.LiveSession)
local LiveRequest = require(Shared.Simulation.Race.LiveRequest)
local VehicleBuild = require(Shared.Simulation.Vehicle.VehicleBuild)
local LapRecordService = require(script.Parent.LapRecordService)

type LiveSession = LiveSession.LiveSession

local LiveRaceService = {}

LiveRaceService.REMOTES_FOLDER = "LiveRemotes" -- Own folder: main.server makes "Remotes" and the two scripts start in any order
LiveRaceService.START_REMOTE = "LiveStart" -- RemoteFunction: start request -> response
LiveRaceService.STOP_REMOTE = "LiveStop" -- RemoteFunction: ends your session
LiveRaceService.RECORDS_REMOTE = "LiveRecords" -- RemoteFunction: board -> top rows
LiveRaceService.CONTROLS_REMOTE = "LiveControls" -- UnreliableRemoteEvent: client -> server controls
LiveRaceService.SNAPSHOTS_REMOTE = "LiveSnapshots" -- UnreliableRemoteEvent: server -> all, everyone's state
LiveRaceService.ROSTER_REMOTE = "LiveRoster" -- RemoteEvent: server -> all, who is driving what
LiveRaceService.EVENTS_REMOTE = "LiveEvents" -- RemoteEvent: server -> driver, laps and results

LiveRaceService.SNAPSHOT_INTERVAL = 1 / 15 -- s between snapshot broadcasts
LiveRaceService.START_COOLDOWN = 2 -- s between starts per player
LiveRaceService.FINISHED_LINGER = 6 -- s a finished vehicle stays on track before it is removed

type Driver = {
    Session: LiveSession,
    Kind: string, -- "Car" | "Motorcycle"
    Board: string,
    LastSequence: number,
    FinishedAt: number?,
    Roster: any,
}

local drivers: { [Player]: Driver } = {}
local lastStart: { [Player]: number } = {}
local remotes: { [string]: Instance } = {}
local snapshotTimer = 0

local function Remote(className: string, name: string): any
    local folder = ReplicatedStorage:FindFirstChild(LiveRaceService.REMOTES_FOLDER)
    if not folder then
        folder = Instance.new("Folder")
        folder.Name = LiveRaceService.REMOTES_FOLDER
        folder.Parent = ReplicatedStorage
    end
    local remote = Instance.new(className)
    remote.Name = name
    remote.Parent = folder
    remotes[name] = remote
    return remote
end

local function RosterTable(): { [string]: any }
    local roster = {}
    for player, driver in drivers do
        roster[tostring(player.UserId)] = driver.Roster
    end
    return roster
end

local function BroadcastRoster()
    (remotes[LiveRaceService.ROSTER_REMOTE] :: RemoteEvent):FireAllClients(RosterTable())
end

local function Remove(player: Player)
    if not drivers[player] then return end
    drivers[player] = nil
    BroadcastRoster()
end

-- Rounded to what the view needs, so the broadcast stays small
local function Compact(snapshot: LiveSession.LiveSnapshot): { number }
    return {
        math.floor(snapshot.Time * 1000 + 0.5) / 1000,
        math.floor(snapshot.Distance * 100 + 0.5) / 100,
        math.floor(snapshot.Speed * 100 + 0.5) / 100,
        math.floor(snapshot.Rpm + 0.5),
        snapshot.Gear,
        math.floor(snapshot.Lane * 1000 + 0.5) / 1000,
        if snapshot.Phase == "Countdown" then 0 elseif snapshot.Phase == "Running" then 1 else 2,
        snapshot.Throttle,
        snapshot.Brake,
    }
end

local function Result(driver: Driver): any
    local session = driver.Session
    return {
        Mode = session.Settings.Mode,
        TrackId = session.Settings.TrackId,
        Finished = session.FinishTime ~= nil,
        Failure = session.Failure,
        FinishTime = session.FinishTime,
        LapTimes = session.LapTimes,
        BestLap = session.BestLap,
        TopSpeed = session.TopSpeed,
        TrapSpeed = session.TrapSpeed,
        SixtyFoot = session.SixtyFoot,
    }
end

local function HandleEvents(player: Player, driver: Driver)
    local events = LiveSession.TakeEvents(driver.Session)
    if #events == 0 then return end

    local eventRemote = remotes[LiveRaceService.EVENTS_REMOTE] :: RemoteEvent
    for _, event in events do
        local record = false
        local session = driver.Session
        if event.Kind == "Lap" and event.Lap and event.Lap.Valid then
            record = LapRecordService.Submit(player, driver.Board, event.Lap.Time)
        elseif event.Kind == "Finish" then
            if session.Settings.Mode == "Drag" and session.FinishTime then
                record = LapRecordService.Submit(player, driver.Board, session.FinishTime :: number)
            elseif session.Settings.Mode == "TopSpeed" then
                record = LapRecordService.Submit(player, driver.Board, session.TopSpeed)
            end
        end
        local payload: any = { Kind = event.Kind, Time = event.Time, Lap = event.Lap, Reason = event.Reason, PersonalBest = record }
        if event.Kind == "Finish" or event.Kind == "Fail" then
            payload.Result = Result(driver)
            driver.FinishedAt = os.clock()
        end
        eventRemote:FireClient(player, payload)
    end
end

function LiveRaceService.Start(player: Player, raw: any): any
    local now = os.clock()
    if lastStart[player] and now - lastStart[player] < LiveRaceService.START_COOLDOWN then
        return { Ok = false, Error = "Wait a moment before starting again." }
    end
    local request, problem = LiveRequest.SanitizeStart(raw)
    if not request then return { Ok = false, Error = problem } end
    lastStart[player] = now

    local ok, session, startProblem = pcall(LiveSession.New, request.Entrant, request.Settings)
    if not ok then
        warn(`LiveRaceService: start for {player.Name} failed: {session}`)
        return { Ok = false, Error = "The session failed to start on the server." }
    end
    if not session then return { Ok = false, Error = startProblem } end

    local vehicle = request.Entrant.Vehicle
    local chassis = VehicleBuild.GetPart(vehicle.Parts.Chassis)
    local kind = if chassis then (chassis :: any).Kind else "Car"
    local settings = request.Settings
    local trackKey = if settings.Mode == "TimeTrial" then settings.TrackId else settings.Mode
    drivers[player] = {
        Session = session,
        Kind = kind,
        Board = LapRecordService.GetBoard(trackKey, settings.Mode, kind),
        LastSequence = -1,
        FinishedAt = nil,
        Roster = {
            Name = player.DisplayName,
            Mode = settings.Mode,
            TrackId = settings.TrackId,
            Parts = table.clone(vehicle.Parts),
            Kind = kind,
            Started = now, -- A new start replaces the vehicle the others see
        },
    }
    BroadcastRoster()
    return { Ok = true, Settings = settings, Countdown = LiveSession.COUNTDOWN, Board = drivers[player].Board }
end

function LiveRaceService.Stop(player: Player): any
    local driver = drivers[player]
    if not driver then return { Ok = true } end
    local result = Result(driver)
    Remove(player)
    return { Ok = true, Result = result }
end

local function OnControls(player: Player, raw: any)
    local driver = drivers[player]
    if not driver or type(raw) ~= "table" then return end
    local sequence = raw.Sequence
    if type(sequence) ~= "number" or sequence ~= sequence then return end
    -- Unreliable packets can arrive out of order: only newer ones count
    if sequence <= driver.LastSequence then return end
    local controls = LiveRequest.SanitizeControls(raw)
    if not controls then return end
    driver.LastSequence = sequence
    LiveSession.SetControls(driver.Session, controls)
end

local function OnHeartbeat(dt: number)
    local now = os.clock()
    for player, driver in drivers do
        local ok, problem = pcall(LiveSession.Advance, driver.Session, dt)
        if not ok then
            warn(`LiveRaceService: session for {player.Name} failed: {problem}`)
            Remove(player)
            continue
        end
        HandleEvents(player, driver)
        if driver.FinishedAt and now - driver.FinishedAt > LiveRaceService.FINISHED_LINGER then
            Remove(player)
        end
    end

    snapshotTimer += dt
    if snapshotTimer < LiveRaceService.SNAPSHOT_INTERVAL then return end
    snapshotTimer = 0
    if next(drivers) == nil then return end

    local snapshots = {}
    for player, driver in drivers do
        snapshots[tostring(player.UserId)] = Compact(LiveSession.GetSnapshot(driver.Session))
    end
    (remotes[LiveRaceService.SNAPSHOTS_REMOTE] :: UnreliableRemoteEvent):FireAllClients(snapshots)
end

function LiveRaceService.Init()
    Remote("RemoteFunction", LiveRaceService.START_REMOTE).OnServerInvoke = LiveRaceService.Start
    Remote("RemoteFunction", LiveRaceService.STOP_REMOTE).OnServerInvoke = LiveRaceService.Stop
    Remote("RemoteFunction", LiveRaceService.RECORDS_REMOTE).OnServerInvoke = function(_player: Player, board: any)
        if type(board) ~= "string" or #board > 96 then return {} end
        return LapRecordService.GetTop(board)
    end
    Remote("UnreliableRemoteEvent", LiveRaceService.CONTROLS_REMOTE).OnServerEvent:Connect(OnControls)
    Remote("UnreliableRemoteEvent", LiveRaceService.SNAPSHOTS_REMOTE)
    Remote("RemoteEvent", LiveRaceService.ROSTER_REMOTE)
    Remote("RemoteEvent", LiveRaceService.EVENTS_REMOTE)

    RunService.Heartbeat:Connect(OnHeartbeat)
    Players.PlayerRemoving:Connect(function(player: Player)
        lastStart[player] = nil
        Remove(player)
    end)
end

return LiveRaceService

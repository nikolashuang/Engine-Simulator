--!strict

-- Server side of the motorsport events (Phase 13): circuit races, endurance, roll races and top
-- speed runs. Clients send the lanes; the server checks them, runs the event at the fixed step
-- (yielding between chunks so long events do not stall the server) and returns the result.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MotorsportRequest = require(Shared.Simulation.Race.MotorsportRequest)
local CircuitRace = require(Shared.Simulation.Race.CircuitRace)
local RollRace = require(Shared.Simulation.Race.RollRace)
local TopSpeed = require(Shared.Simulation.Race.TopSpeed)

local MotorsportService = {}

MotorsportService.REMOTES_FOLDER = "Remotes"
MotorsportService.RUN_REMOTE = "RunMotorsport"

local sessions: { [Player]: MotorsportRequest.Session } = {}
local running: { [Player]: boolean } = {}

local function Run(event: MotorsportRequest.MotorsportEvent): (any, string?)
    if event.Event == "Circuit" or event.Event == "Endurance" then
        return CircuitRace.Run(event.Entrants, { TrackId = event.TrackId :: string, Laps = event.Laps :: number, MaxLapTime = CircuitRace.DEFAULT_MAX_LAP_TIME }, task.wait)
    elseif event.Event == "Roll" then
        return RollRace.Run(event.Entrants, { RollSpeed = event.RollSpeed :: number, Distance = event.Distance :: number, MaxTime = RollRace.DEFAULT_SETTINGS.MaxTime }), nil
    end
    return TopSpeed.Run(event.Entrants[1]), nil
end

function MotorsportService.Request(player: Player, raw: any): any
    if running[player] then return { Ok = false, Error = "Your last event is still running." } end
    local event, problem = MotorsportRequest.Sanitize(raw)
    if not event then return { Ok = false, Error = problem } end

    local session = sessions[player]
    if not session then
        session = MotorsportRequest.NewSession()
        sessions[player] = session
    end
    if not MotorsportRequest.TryStart(session, os.clock()) then return { Ok = false, Error = "The track is being reset. Try again in a moment." } end

    running[player] = true
    local ok, result, runProblem = pcall(Run, event)
    running[player] = nil
    if not ok then
        warn(`MotorsportService: {event.Event} for {player.Name} failed: {result}`)
        return { Ok = false, Error = "The event failed on the server." }
    end
    if not result then return { Ok = false, Error = runProblem } end
    return { Ok = true, Event = event.Event, Result = result }
end

function MotorsportService.Init()
    local remotes = ReplicatedStorage:FindFirstChild(MotorsportService.REMOTES_FOLDER)
    if not remotes then
        remotes = Instance.new("Folder")
        remotes.Name = MotorsportService.REMOTES_FOLDER
        remotes.Parent = ReplicatedStorage
    end

    local remote = Instance.new("RemoteFunction")
    remote.Name = MotorsportService.RUN_REMOTE
    remote.OnServerInvoke = MotorsportService.Request
    remote.Parent = remotes

    Players.PlayerRemoving:Connect(function(player: Player)
        sessions[player] = nil
        running[player] = nil
    end)
end

return MotorsportService

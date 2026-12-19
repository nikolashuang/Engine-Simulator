--!strict

--[[
    Player-versus-player drag racing and spectating (Phase 12). A challenge names a player; when
    they accept, the server races both players' saved race setups from ProfileService (nothing
    the clients send goes into the race), records the result on both profiles and tells every
    client so anyone can watch the replay.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RaceLobby = require(Shared.Simulation.Race.RaceLobby)
local DragRace = require(Shared.Simulation.Race.DragRace)
local CircuitRace = require(Shared.Simulation.Race.CircuitRace)
local TeamStandings = require(Shared.Simulation.Race.TeamStandings)
local TrackConfig = require(Shared.Race.TrackConfig)
local PlayerProfile = require(Shared.Simulation.Profile.PlayerProfile)
local EngineMileage = require(Shared.Simulation.Engine.EngineMileage)
local ProfileService = require(script.Parent.ProfileService)

local RaceService = {}

RaceService.REMOTES_FOLDER = "Remotes"
RaceService.LOBBY_REMOTE = "RaceLobby"
RaceService.EVENT_REMOTE = "RaceLobbyEvent"

local lobby = RaceLobby.New()
local standings = TeamStandings.New()
local events: RemoteEvent? = nil
local racing = false

local function Notify(target: Player?, message: any)
    local remote = events
    if not remote then return end
    if target then
        remote:FireClient(target, message)
    else
        remote:FireAllClients(message)
    end
end

local function GetLobbyView(player: Player): any
    local now = os.clock()
    local incoming = {}
    for _, challenge in RaceLobby.GetIncoming(lobby, player.UserId, now) do
        local from = Players:GetPlayerByUserId(challenge.From)
        if from then table.insert(incoming, { UserId = challenge.From, Name = from.DisplayName, Event = challenge.Event }) end
    end
    local players = {}
    for _, other in Players:GetPlayers() do
        if other == player then continue end
        local profile = ProfileService.Get(other)
        local ready = profile ~= nil and (PlayerProfile.GetEntrant(profile, other.DisplayName)) ~= nil
        table.insert(players, { UserId = other.UserId, Name = other.DisplayName, Ready = ready, Team = TeamStandings.GetTeam(standings, other.UserId) })
    end
    return {
        Ok = true,
        Incoming = incoming,
        Players = players,
        Recent = RaceLobby.GetRecentListings(lobby),
        Teams = TeamStandings.GetTable(standings),
        MyTeam = TeamStandings.GetTeam(standings, player.UserId),
    }
end

-- Valid challenge events: a drag race or a lap race on any circuit
local function IsEvent(event: any): boolean
    if event == "Drag" then return true end
    local track = if type(event) == "string" then TrackConfig.Get(event) else nil
    return track ~= nil and track.Kind == "Circuit"
end

local function RunEvent(event: string, first: any, second: any): (any, { number }?)
    if event == "Drag" then
        local result = DragRace.Run({ first, second })
        local order = {}
        if result.Winner then
            table.insert(order, result.Winner)
            if result.Lanes[3 - result.Winner].Finished then table.insert(order, 3 - result.Winner) end
        end
        return result, order
    end
    local definition = TrackConfig.Get(event) :: any
    local result = CircuitRace.Run({ first, second }, { TrackId = event, Laps = definition.DefaultLaps, MaxLapTime = CircuitRace.DEFAULT_MAX_LAP_TIME }, task.wait)
    if not result then return nil, nil end
    local order = {}
    for _, index in result.Order do
        if result.Lanes[index].Finished then table.insert(order, index) end
    end
    return result, order
end

local function RunChallenge(challenger: Player, accepter: Player, event: string): any
    local challengerProfile = ProfileService.Get(challenger)
    local accepterProfile = ProfileService.Get(accepter)
    if not challengerProfile or not accepterProfile then return { Ok = false, Error = "A profile is still loading." } end

    local first, firstProblem = PlayerProfile.GetEntrant(challengerProfile, challenger.DisplayName)
    if not first then return { Ok = false, Error = firstProblem } end
    local second, secondProblem = PlayerProfile.GetEntrant(accepterProfile, accepter.DisplayName)
    if not second then return { Ok = false, Error = secondProblem } end

    if racing then return { Ok = false, Error = "Another race is running; try again in a moment." } end
    -- Taken before the race: the miles go to these engines even if a slot is changed meanwhile
    local records = { PlayerProfile.GetActiveRecord(challengerProfile), PlayerProfile.GetActiveRecord(accepterProfile) }
    racing = true
    local ok, result, order = pcall(RunEvent, event, first, second)
    racing = false
    if not ok or not result then
        warn(`RaceService: race failed: {result}`)
        return { Ok = false, Error = "The race failed on the server." }
    end

    -- The record keeps drag ETs only; circuit races still count races and wins
    local function Et(index: number): number?
        local lane = result.Lanes[index]
        return if event == "Drag" and lane.Finished then lane.Slip.QuarterMile else nil
    end
    PlayerProfile.RecordRace(challengerProfile, result.Winner == 1, Et(1))
    PlayerProfile.RecordRace(accepterProfile, result.Winner == 2, Et(2))
    for index = 1, 2 do
        local record = records[index]
        local use = result.Lanes[index].EngineUse
        if record and use then EngineMileage.AddUse(record, use) end
    end
    ProfileService.MarkDirty(challenger)
    ProfileService.MarkDirty(accepter)

    local userIds = { challenger.UserId, accepter.UserId }
    local finishers, others = {}, {}
    for _, index in order or {} do
        table.insert(finishers, userIds[index])
    end
    for _, userId in userIds do
        if not table.find(finishers, userId) then table.insert(others, userId) end
    end
    TeamStandings.AddRace(standings, finishers, others)

    local summary = RaceLobby.AddRace(lobby, userIds, { challenger.DisplayName, accepter.DisplayName }, result, os.clock(), event)
    Notify(nil, { Type = "RaceFinished", Race = RaceLobby.GetListing(summary) })
    return { Ok = true, RaceId = summary.Id, Event = event }
end

function RaceService.Request(player: Player, raw: any): any
    if type(raw) ~= "table" or type(raw.Action) ~= "string" then return { Ok = false, Error = "Request needs an Action." } end
    local action = raw.Action
    local now = os.clock()

    if action == "GetLobby" then return GetLobbyView(player) end
    if action == "GetRace" then
        local summary = RaceLobby.GetRace(lobby, raw.Id)
        if not summary then return { Ok = false, Error = "That race is no longer kept." } end
        return { Ok = true, Event = summary.Event, Result = summary.Result }
    end
    if action == "JoinTeam" then
        local team = raw.Team
        if team ~= nil and type(team) ~= "string" then return { Ok = false, Error = "Team must be a name." } end
        local ok, problem = TeamStandings.Join(standings, player.UserId, team)
        if not ok then return { Ok = false, Error = problem } end
        return { Ok = true }
    end

    if type(raw.UserId) ~= "number" then return { Ok = false, Error = "Request needs a UserId." } end
    local other = Players:GetPlayerByUserId(raw.UserId)
    if not other then return { Ok = false, Error = "That player is not here." } end

    if action == "Challenge" then
        local event = raw.Event or "Drag"
        if not IsEvent(event) then return { Ok = false, Error = "Unknown event." } end
        local ok, problem = RaceLobby.Challenge(lobby, player.UserId, other.UserId, now, event)
        if not ok then return { Ok = false, Error = problem } end
        Notify(other, { Type = "Challenge", UserId = player.UserId, Name = player.DisplayName, Event = event })
        return { Ok = true }
    elseif action == "Decline" then
        RaceLobby.Decline(lobby, player.UserId, other.UserId)
        Notify(other, { Type = "Declined", UserId = player.UserId, Name = player.DisplayName })
        return { Ok = true }
    elseif action == "Accept" then
        local challenge, problem = RaceLobby.Accept(lobby, player.UserId, other.UserId, now)
        if not challenge then return { Ok = false, Error = problem } end
        local response = RunChallenge(other, player, challenge.Event)
        if not response.Ok then Notify(other, { Type = "Failed", Error = response.Error }) end
        return response
    end
    return { Ok = false, Error = `Unknown action {action}.` }
end

function RaceService.Init()
    local remotes = ReplicatedStorage:FindFirstChild(RaceService.REMOTES_FOLDER)
    if not remotes then
        remotes = Instance.new("Folder")
        remotes.Name = RaceService.REMOTES_FOLDER
        remotes.Parent = ReplicatedStorage
    end

    local remote = Instance.new("RemoteFunction")
    remote.Name = RaceService.LOBBY_REMOTE
    remote.OnServerInvoke = RaceService.Request
    remote.Parent = remotes

    local event = Instance.new("RemoteEvent")
    event.Name = RaceService.EVENT_REMOTE
    event.Parent = remotes
    events = event

    Players.PlayerRemoving:Connect(function(player: Player)
        RaceLobby.RemovePlayer(lobby, player.UserId)
        TeamStandings.RemovePlayer(standings, player.UserId)
    end)
end

return RaceService

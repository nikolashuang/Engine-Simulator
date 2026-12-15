--!strict

-- Server side of the dyno room. Clients send parts and settings; the server builds the engine,
-- runs the sweep and returns the result, so a client can never report its own numbers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DynoSession = require(ReplicatedStorage.Shared.Simulation.Dyno.DynoSession)

local DynoService = {}

DynoService.REMOTES_FOLDER = "Remotes"
DynoService.RUN_REMOTE = "RunDyno"

local sessions: { [Player]: DynoSession.Session } = {}

local function GetSession(player: Player): DynoSession.Session
    local session = sessions[player]
    if session then return session end

    local newSession = DynoSession.New()
    sessions[player] = newSession
    return newSession
end

function DynoService.Run(player: Player, raw: any): DynoSession.RunResponse
    local ok, response = pcall(DynoSession.Run, GetSession(player), raw, os.clock())
    if not ok then
        warn(`DynoService: run for {player.Name} failed: {response}`)
        return { Ok = false, Error = "The dyno run failed on the server." }
    end
    return response
end

function DynoService.Init()
    local remotes = ReplicatedStorage:FindFirstChild(DynoService.REMOTES_FOLDER)
    if not remotes then
        remotes = Instance.new("Folder")
        remotes.Name = DynoService.REMOTES_FOLDER
        remotes.Parent = ReplicatedStorage
    end

    local runRemote = Instance.new("RemoteFunction")
    runRemote.Name = DynoService.RUN_REMOTE
    runRemote.OnServerInvoke = DynoService.Run
    runRemote.Parent = remotes

    Players.PlayerRemoving:Connect(function(player: Player)
        sessions[player] = nil
    end)
end

return DynoService

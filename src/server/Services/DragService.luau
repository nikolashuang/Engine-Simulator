--!strict

-- Server side of the drag strip. Clients send two lane setups; the server builds both vehicles,
-- runs the race at the fixed step and returns timing and telemetry for playback.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DragSession = require(ReplicatedStorage.Shared.Simulation.Race.DragSession)

local DragService = {}

DragService.REMOTES_FOLDER = "Remotes"
DragService.RUN_REMOTE = "RunDragRace"

local sessions: { [Player]: DragSession.Session } = {}

local function GetSession(player: Player): DragSession.Session
    local session = sessions[player]
    if session then return session end

    local newSession = DragSession.New()
    sessions[player] = newSession
    return newSession
end

function DragService.Run(player: Player, raw: any): DragSession.RaceResponse
    local ok, response = pcall(DragSession.Run, GetSession(player), raw, os.clock())
    if not ok then
        warn(`DragService: race for {player.Name} failed: {response}`)
        return { Ok = false, Error = "The race failed on the server." }
    end
    return response
end

function DragService.Init()
    local remotes = ReplicatedStorage:FindFirstChild(DragService.REMOTES_FOLDER)
    if not remotes then
        remotes = Instance.new("Folder")
        remotes.Name = DragService.REMOTES_FOLDER
        remotes.Parent = ReplicatedStorage
    end

    local runRemote = Instance.new("RemoteFunction")
    runRemote.Name = DragService.RUN_REMOTE
    runRemote.OnServerInvoke = DragService.Run
    runRemote.Parent = remotes

    Players.PlayerRemoving:Connect(function(player: Player)
        sessions[player] = nil
    end)
end

return DragService

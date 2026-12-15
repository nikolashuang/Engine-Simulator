--!strict

--[[
    Loads, holds and saves each player's profile (Phase 12). The profile logic is the pure
    PlayerProfile/ProfileRequest; this service only talks to DataStore and the remote.

    Session lock: the stored record carries the JobId of the server using it. Another server only
    takes over a lock older than LOCK_TIMEOUT or after LOCK_RETRIES failed attempts, so two
    servers do not overwrite each other when a player hops between them.

    If DataStore is unavailable (Studio without API access) the profile lives in memory only and
    the client is told it will not be kept.
]]

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ProfileTypes = require(Shared.Simulation.Profile.ProfileTypes)
local PlayerProfile = require(Shared.Simulation.Profile.PlayerProfile)
local ProfileRequest = require(Shared.Simulation.Profile.ProfileRequest)

type Profile = ProfileTypes.Profile

type Entry = {
    Profile: Profile,
    Session: ProfileRequest.Session,
    Persistent: boolean, -- false = memory only
    ReadOnly: boolean, -- Data from a newer version: never written back
    Dirty: boolean,
    Note: string,
}

local ProfileService = {}

ProfileService.STORE_NAME = "EngineSimulatorProfiles"
ProfileService.REMOTES_FOLDER = "Remotes"
ProfileService.PROFILE_REMOTE = "Profile"
ProfileService.AUTOSAVE_INTERVAL = 60 -- s
ProfileService.LOCK_TIMEOUT = 30 * 60 -- s, a lock older than this belongs to a dead server
ProfileService.LOCK_RETRIES = 3
ProfileService.RETRY_WAIT = 4 -- s

local SERVER_ID = if game.JobId ~= "" then game.JobId else `studio-{HttpService:GenerateGUID(false)}`

local STUDIO_NOTE = "Not saved: Studio has no DataStore access (Game Settings > Security > Enable Studio Access to API Services)."

local store: DataStore? = nil
local entries: { [Player]: Entry } = {}
local loading: { [Player]: boolean } = {}

local function Key(userId: number): string
    return `Player_{userId}`
end

local function GetStore(): DataStore?
    if store then return store end
    local ok, result = pcall(function()
        return DataStoreService:GetDataStore(ProfileService.STORE_NAME)
    end)
    if ok then store = result end
    return store
end

--LOAD AND SAVE--

-- Returns the stored profile table (or nil for a new player), whether the lock was taken, and an error
local function TryLock(dataStore: DataStore, userId: number, force: boolean): (any, boolean, string?)
    local raw: any = nil
    local locked = false
    local ok, problem = pcall(function()
        dataStore:UpdateAsync(Key(userId), function(record: any)
            record = if type(record) == "table" then record else {}
            local lock = record.Lock
            local now = os.time()
            local heldElsewhere = type(lock) == "table" and lock.ServerId ~= SERVER_ID and type(lock.Time) == "number" and now - lock.Time < ProfileService.LOCK_TIMEOUT
            raw = record.Profile
            if heldElsewhere and not force then return nil end
            locked = true
            record.Lock = { ServerId = SERVER_ID, Time = now }
            return record
        end)
    end)
    if not ok then return nil, false, tostring(problem) end
    return raw, locked, nil
end

local function Load(player: Player): Entry
    local dataStore = GetStore()
    if not dataStore then
        local profile = PlayerProfile.New()
        return { Profile = profile, Session = ProfileRequest.NewSession(), Persistent = false, ReadOnly = false, Dirty = false, Note = if RunService:IsStudio() then STUDIO_NOTE else "Not saved: DataStore is unavailable here." }
    end

    for attempt = 1, ProfileService.LOCK_RETRIES + 1 do
        local raw, locked, problem = TryLock(dataStore, player.UserId, attempt > ProfileService.LOCK_RETRIES)
        if problem then
            warn(`ProfileService: loading {player.Name} failed: {problem}`)
            -- Studio without API access fails every time; do not keep the player waiting
            if attempt > ProfileService.LOCK_RETRIES or RunService:IsStudio() then break end
        elseif locked then
            local profile, problems = PlayerProfile.Load(raw)
            for _, message in problems do
                warn(`ProfileService: {player.Name}: {message}`)
            end
            if not profile then
                return { Profile = PlayerProfile.New(), Session = ProfileRequest.NewSession(), Persistent = false, ReadOnly = true, Dirty = false, Note = "Not saved: your data is from a newer version of the game." }
            end
            return { Profile = profile, Session = ProfileRequest.NewSession(), Persistent = true, ReadOnly = false, Dirty = #problems > 0, Note = "Saved to Roblox." }
        end
        task.wait(ProfileService.RETRY_WAIT * attempt)
        if not player.Parent then break end
    end

    local note = if RunService:IsStudio()
        then STUDIO_NOTE
        else "Not saved: your saved data could not be loaded. Rejoin to try again."
    return { Profile = PlayerProfile.New(), Session = ProfileRequest.NewSession(), Persistent = false, ReadOnly = false, Dirty = false, Note = note }
end

-- release = drop the lock (player leaving)
local function Save(player: Player, entry: Entry, release: boolean)
    if not entry.Persistent or entry.ReadOnly then return end
    local dataStore = GetStore()
    if not dataStore then return end

    local data = PlayerProfile.Serialize(entry.Profile)
    local ok, problem = pcall(function()
        dataStore:UpdateAsync(Key(player.UserId), function(record: any)
            record = if type(record) == "table" then record else {}
            local lock = record.Lock
            if type(lock) == "table" and lock.ServerId ~= SERVER_ID then return nil end -- Another server took over
            record.Profile = data
            record.Lock = if release then nil else { ServerId = SERVER_ID, Time = os.time() }
            return record
        end)
    end)
    if ok then
        entry.Dirty = false
    else
        warn(`ProfileService: saving {player.Name} failed: {problem}`)
    end
end

--API--

-- Waits for the player's profile to load; nil if they left first
function ProfileService.Get(player: Player): Profile?
    while not entries[player] and player.Parent do
        if not loading[player] then return nil end
        task.wait(0.1)
    end
    local entry = entries[player]
    return if entry then entry.Profile else nil
end

function ProfileService.MarkDirty(player: Player)
    local entry = entries[player]
    if entry then entry.Dirty = true end
end

function ProfileService.GetPublicGarage(userId: number): ProfileTypes.PublicGarage?
    local target = Players:GetPlayerByUserId(userId)
    if not target then return nil end
    local entry = entries[target]
    return if entry then PlayerProfile.GetPublicGarage(entry.Profile) else nil
end

function ProfileService.Request(player: Player, raw: any): ProfileTypes.ProfileResponse
    ProfileService.Get(player)
    local entry = entries[player]
    if not entry then return { Ok = false, Error = "Your profile is still loading." } end

    if type(raw) == "table" and raw.Action == "GetGarage" then
        if type(raw.UserId) ~= "number" then return { Ok = false, Error = "GetGarage needs a UserId." } end
        local garage = ProfileService.GetPublicGarage(raw.UserId)
        if not garage then return { Ok = false, Error = "That player is not here." } end
        return { Ok = true, Garage = garage }
    end

    local ok, result = pcall(ProfileRequest.Handle, entry.Session, entry.Profile, raw, os.clock())
    if not ok then
        warn(`ProfileService: request from {player.Name} failed: {result}`)
        return { Ok = false, Error = "The request failed on the server." }
    end
    if result.Changed then entry.Dirty = true end
    local response = result.Response
    response.Persistence = entry.Note
    return response
end

local function OnPlayerAdded(player: Player)
    if entries[player] or loading[player] then return end
    loading[player] = true
    local entry = Load(player)
    loading[player] = nil
    if not player.Parent then
        Save(player, entry, true)
        return
    end
    entries[player] = entry
end

local function OnPlayerRemoving(player: Player)
    local entry = entries[player]
    entries[player] = nil
    if entry then Save(player, entry, true) end
end

function ProfileService.Init()
    local remotes = ReplicatedStorage:FindFirstChild(ProfileService.REMOTES_FOLDER)
    if not remotes then
        remotes = Instance.new("Folder")
        remotes.Name = ProfileService.REMOTES_FOLDER
        remotes.Parent = ReplicatedStorage
    end

    local remote = Instance.new("RemoteFunction")
    remote.Name = ProfileService.PROFILE_REMOTE
    remote.OnServerInvoke = ProfileService.Request
    remote.Parent = remotes

    Players.PlayerAdded:Connect(OnPlayerAdded)
    Players.PlayerRemoving:Connect(OnPlayerRemoving)
    for _, player in Players:GetPlayers() do
        task.spawn(OnPlayerAdded, player)
    end

    task.spawn(function()
        while true do
            task.wait(ProfileService.AUTOSAVE_INTERVAL)
            for player, entry in entries do
                if entry.Dirty then task.spawn(Save, player, entry, false) end
            end
        end
    end)

    game:BindToClose(function()
        local pending = 0
        for player, entry in entries do
            pending += 1
            task.spawn(function()
                Save(player, entry, true)
                pending -= 1
            end)
        end
        local started = os.clock()
        while pending > 0 and os.clock() - started < 25 do
            task.wait(0.1)
        end
    end)
end

return ProfileService

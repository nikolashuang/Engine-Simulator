--!strict

-- Best times from live driving, per track, mode and vehicle kind. Only the server writes them, and
-- only from times its own LiveSession measured. Kept in an OrderedDataStore when one is available
-- (published games), otherwise in memory for the server's lifetime (Studio, outages).

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local LapRecordService = {}

LapRecordService.STORE_NAME = "LiveRecords_v2" -- v2: the motorcycle dynamics (2026-12-19); v1 times were the 1D model
LapRecordService.BOARD_SIZE = 10
LapRecordService.CACHE_TIME = 30 -- s a leaderboard read is reused

export type RecordRow = {
    UserId: number,
    Name: string,
    Value: number, -- s for times, m/s for top speed
}

-- Times are stored in ms, lowest first; top speeds in cm/s, highest first
local function IsHigherBetter(board: string): boolean
    return string.find(board, "TopSpeed", 1, true) ~= nil
end

local function Encode(board: string, value: number): number
    return if IsHigherBetter(board) then math.floor(value * 100 + 0.5) else math.floor(value * 1000 + 0.5)
end

local function Decode(board: string, stored: number): number
    return if IsHigherBetter(board) then stored / 100 else stored / 1000
end

local memory: { [string]: { [number]: number } } = {}
local cache: { [string]: { Time: number, Rows: { RecordRow } } } = {}
local names: { [number]: string } = {}
local stores: { [string]: OrderedDataStore } = {}
local storeBroken = false

-- Board key: track (or mode) and vehicle kind, e.g. "CLUB_CIRCUIT_TimeTrial_Motorcycle"
function LapRecordService.GetBoard(trackId: string, mode: string, kind: string): string
    return `{trackId}_{mode}_{kind}`
end

local function GetStore(board: string): OrderedDataStore?
    if storeBroken then return nil end
    local existing = stores[board]
    if existing then return existing end
    local ok, result = pcall(function()
        return DataStoreService:GetOrderedDataStore(LapRecordService.STORE_NAME, board)
    end)
    if not ok then
        storeBroken = true
        return nil
    end
    stores[board] = result
    return result
end

local function NameOf(userId: number): string
    local known = names[userId]
    if known then return known end
    local player = Players:GetPlayerByUserId(userId)
    if player then
        names[userId] = player.DisplayName
        return player.DisplayName
    end
    local ok, name = pcall(function()
        return Players:GetNameFromUserIdAsync(userId)
    end)
    local result = if ok and type(name) == "string" then name else `Player {userId}`
    names[userId] = result
    return result
end

local function IsBetter(board: string, new: number, old: number?): boolean
    if old == nil then return true end
    return if IsHigherBetter(board) then new > old else new < old
end

-- Saves the value if it beats the player's own best. Returns true when it did.
function LapRecordService.Submit(player: Player, board: string, value: number): boolean
    if value ~= value or value <= 0 or value == math.huge then return false end
    local encoded = Encode(board, value)
    names[player.UserId] = player.DisplayName

    local boardMemory = memory[board]
    if not boardMemory then
        boardMemory = {}
        memory[board] = boardMemory
    end
    local improved = IsBetter(board, encoded, boardMemory[player.UserId])
    if improved then boardMemory[player.UserId] = encoded end

    local store = GetStore(board)
    if store then
        task.spawn(function()
            local ok, problem = pcall(function()
                store:UpdateAsync(tostring(player.UserId), function(old: any)
                    if type(old) == "number" and not IsBetter(board, encoded, old) then return nil end
                    return encoded
                end)
            end)
            if not ok then warn(`LapRecordService: could not save {board}: {problem}`) end
        end)
    end
    if improved then cache[board] = nil end
    return improved
end

local function MemoryRows(board: string): { RecordRow }
    local rows: { RecordRow } = {}
    for userId, stored in memory[board] or {} do
        table.insert(rows, { UserId = userId, Name = NameOf(userId), Value = Decode(board, stored) })
    end
    local higher = IsHigherBetter(board)
    table.sort(rows, function(a, b)
        return if higher then a.Value > b.Value else a.Value < b.Value
    end)
    while #rows > LapRecordService.BOARD_SIZE do
        table.remove(rows)
    end
    return rows
end

-- Top of the board, best first. Yields when it has to read the DataStore.
function LapRecordService.GetTop(board: string): { RecordRow }
    local cached = cache[board]
    if cached and os.clock() - cached.Time < LapRecordService.CACHE_TIME then return cached.Rows end

    local rows: { RecordRow }? = nil
    local store = GetStore(board)
    if store then
        local ok, result = pcall(function()
            local pages = store:GetSortedAsync(not IsHigherBetter(board), LapRecordService.BOARD_SIZE)
            local list: { RecordRow } = {}
            for _, entry in pages:GetCurrentPage() do
                local userId = tonumber(entry.key)
                if userId then
                    table.insert(list, { UserId = userId, Name = NameOf(userId), Value = Decode(board, entry.value) })
                end
            end
            return list
        end)
        if ok then rows = result end
    end
    local final = rows or MemoryRows(board)
    cache[board] = { Time = os.clock(), Rows = final }
    return final
end

return LapRecordService

--!strict

-- Checks a motorsport event request from a client: {Event, TrackId?, Laps?, RollSpeed?, Distance?,
-- Lanes}. Lanes are checked like drag race lanes. Anything else is dropped. Pure; also holds the
-- per-player rate limit.

local RaceTypes = require("./RaceTypes")
local DragRequest = require("./DragRequest")
local CircuitRace = require("./CircuitRace")
local RollRace = require("./RollRace")
local TrackConfig = require("../../Race/TrackConfig")

export type EventKind = "Circuit" | "Endurance" | "Roll" | "TopSpeed"

export type MotorsportEvent = {
    Event: EventKind,
    TrackId: string?,
    Laps: number?,
    RollSpeed: number?,
    Distance: number?,
    Entrants: { RaceTypes.Entrant },
}

export type Session = {
    LastRunTime: number,
}

local MotorsportRequest = {}

MotorsportRequest.EVENTS = table.freeze({ "Circuit", "Endurance", "Roll", "TopSpeed" })
MotorsportRequest.MAX_LANES = 2
MotorsportRequest.ENDURANCE_LAPS = { MIN = 6, MAX = CircuitRace.MAX_LAPS }
MotorsportRequest.SPRINT_LAPS = { MIN = 1, MAX = 5 }
MotorsportRequest.MIN_INTERVAL = 5 -- s between events per player

local function IsWhole(value: any, low: number, high: number): boolean
    return type(value) == "number" and value == value and value % 1 == 0 and value >= low and value <= high
end

local function IsFinite(value: any, low: number, high: number): boolean
    return type(value) == "number" and value == value and value >= low and value <= high
end

function MotorsportRequest.Sanitize(raw: any): (MotorsportEvent?, string?)
    if type(raw) ~= "table" then return nil, "Request must be a table." end
    local event = raw.Event
    if not table.find(MotorsportRequest.EVENTS, event) then return nil, "Unknown event." end
    if type(raw.Lanes) ~= "table" then return nil, "Request needs Lanes." end

    local count = if event == "TopSpeed" then 1 else MotorsportRequest.MAX_LANES
    local entrants: { RaceTypes.Entrant } = {}
    for lane = 1, count do
        local entrant, problem = DragRequest.SanitizeEntrant(raw.Lanes[lane])
        if not entrant then return nil, `Lane {lane}: {problem}` end
        table.insert(entrants, entrant)
    end

    local clean: MotorsportEvent = { Event = event, Entrants = entrants }
    if event == "Circuit" or event == "Endurance" then
        local track = TrackConfig.Get(raw.TrackId)
        if type(raw.TrackId) ~= "string" or not track or track.Kind ~= "Circuit" then return nil, "Unknown circuit." end
        local range = if event == "Endurance" then MotorsportRequest.ENDURANCE_LAPS else MotorsportRequest.SPRINT_LAPS
        if not IsWhole(raw.Laps, range.MIN, range.MAX) then return nil, `Laps must be {range.MIN} to {range.MAX}.` end
        clean.TrackId = raw.TrackId
        clean.Laps = raw.Laps
    elseif event == "Roll" then
        local speed = raw.RollSpeed or RollRace.DEFAULT_SETTINGS.RollSpeed
        local distance = raw.Distance or RollRace.DEFAULT_SETTINGS.Distance
        if not IsFinite(speed, RollRace.SPEED_RANGE.MIN, RollRace.SPEED_RANGE.MAX) then return nil, "RollSpeed is out of range." end
        if not IsFinite(distance, RollRace.DISTANCE_RANGE.MIN, RollRace.DISTANCE_RANGE.MAX) then return nil, "Distance is out of range." end
        clean.RollSpeed = speed
        clean.Distance = distance
    end
    return clean, nil
end

function MotorsportRequest.NewSession(): Session
    return { LastRunTime = -math.huge }
end

-- Rate limit; true if the player may run an event now (and records it)
function MotorsportRequest.TryStart(session: Session, now: number): boolean
    if now - session.LastRunTime < MotorsportRequest.MIN_INTERVAL then return false end
    session.LastRunTime = now
    return true
end

return MotorsportRequest

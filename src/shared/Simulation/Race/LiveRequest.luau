--!strict

-- Checks what a client sends for live driving: the start request (build, mode, track, laps,
-- gearbox, rider aids; aids are on unless sent as false) and the controls packets that follow. Anything else is dropped or clamped.

local DragRequest = require("./DragRequest")
local LiveSession = require("./LiveSession")
local RaceTypes = require("./RaceTypes")

type Entrant = RaceTypes.Entrant

export type StartRequest = {
    Entrant: Entrant,
    Settings: LiveSession.LiveSettings,
    EngineSlot: number?, -- Drive a saved engine: the server swaps in its parts and wear and adds the miles
}

local LiveRequest = {}

LiveRequest.MODES = { "TimeTrial", "Drag", "TopSpeed" } :: { LiveSession.LiveMode }
LiveRequest.TRANSMISSIONS = { "Automatic", "Sequential", "Manual" } :: { LiveSession.TransmissionMode }
LiveRequest.MAX_ENGINE_SLOT = 64 -- Above any profile's slot count; the profile checks the real count
LiveRequest.MAX_COUNTER = 2 ^ 31 -- Shift counters past this are refused (they only ever count up)

local function IsFinite(value: any): boolean
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function OneOf(value: any, list: { string }): boolean
    return type(value) == "string" and table.find(list, value) ~= nil
end

local function Unit(value: any, low: number): number
    if not IsFinite(value) then return 0 end
    return math.clamp(value, low, 1)
end

local function Counter(value: any): number?
    if not IsFinite(value) or value < 0 or value > LiveRequest.MAX_COUNTER then return nil end
    return math.floor(value)
end

function LiveRequest.SanitizeStart(raw: any): (StartRequest?, string?)
    if type(raw) ~= "table" then return nil, "Request must be a table." end

    local entrant, problem = DragRequest.SanitizeEntrant(raw.Entrant)
    if not entrant then return nil, problem end
    if not OneOf(raw.Mode, LiveRequest.MODES) then return nil, "Unknown mode." end
    if not OneOf(raw.Transmission, LiveRequest.TRANSMISSIONS) then return nil, "Unknown gearbox mode." end

    local trackId = if type(raw.TrackId) == "string" then string.sub(raw.TrackId, 1, 64) else ""
    local laps = 1
    if raw.Mode == "TimeTrial" then
        if not IsFinite(raw.Laps) then return nil, "Laps must be a number." end
        laps = math.clamp(math.floor(raw.Laps), 1, LiveSession.MAX_LAPS)
    end

    local settings: LiveSession.LiveSettings = {
        Mode = raw.Mode,
        TrackId = trackId,
        Laps = laps,
        Transmission = raw.Transmission,
        SteeringAssist = raw.SteeringAssist ~= false,
        BrakingAssist = raw.BrakingAssist ~= false,
    }
    if not LiveSession.GetTrack(settings) then return nil, "That track is not a circuit." end

    local engineSlot = raw.EngineSlot
    if engineSlot ~= nil and (not IsFinite(engineSlot) or engineSlot % 1 ~= 0 or engineSlot < 1 or engineSlot > LiveRequest.MAX_ENGINE_SLOT) then
        return nil, "That engine slot does not exist."
    end

    return { Entrant = entrant, Settings = settings, EngineSlot = engineSlot }, nil
end

-- Controls are clamped rather than refused, except shift counters, which must be whole and count up
function LiveRequest.SanitizeControls(raw: any): LiveSession.LiveControls?
    if type(raw) ~= "table" then return nil end

    local ups = Counter(raw.ShiftUps)
    local downs = Counter(raw.ShiftDowns)
    if not ups or not downs then return nil end

    return {
        Throttle = Unit(raw.Throttle, 0),
        Brake = Unit(raw.Brake, 0),
        Clutch = Unit(raw.Clutch, 0),
        ShiftUps = ups,
        ShiftDowns = downs,
        Steer = Unit(raw.Steer, -1),
    }
end

-- Client side: the start request for an entrant (inverse of SanitizeStart)
function LiveRequest.FromSettings(entrant: Entrant, settings: LiveSession.LiveSettings, engineSlot: number?): any
    return {
        Entrant = DragRequest.FromEntrant(entrant),
        Mode = settings.Mode,
        TrackId = settings.TrackId,
        Laps = settings.Laps,
        Transmission = settings.Transmission,
        SteeringAssist = settings.SteeringAssist ~= false,
        BrakingAssist = settings.BrakingAssist ~= false,
        EngineSlot = engineSlot,
    }
end

return LiveRequest

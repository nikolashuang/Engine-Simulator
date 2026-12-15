--!strict

-- Checks a dyno request that arrived from a client. Only shapes and ranges are checked here;
-- whether the parts fit together is EngineAssembly's job. Anything else in the request is dropped.

local DynoTypes = require("./DynoTypes")
local EngineTypes = require("../Engine/EngineTypes")

type DynoRequest = DynoTypes.DynoRequest

local DynoRequest = {}

DynoRequest.SLOTS = { "Block", "Crankshaft", "Pistons", "ConnectingRods", "CylinderHead", "Camshaft", "Intake", "Exhaust", "Flywheel" }
DynoRequest.MAX_ID_LENGTH = 64
DynoRequest.MAX_NAME_LENGTH = 40
DynoRequest.DEFAULT_NAME = "Custom build"
DynoRequest.IDLE_RPM_RANGE = { MIN = 400, MAX = 3000 }
DynoRequest.REV_LIMIT_RANGE = { MIN = 1500, MAX = 25000 }

local function IsFiniteNumber(value: any): boolean
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Returns a clean request, or nil and the reason
function DynoRequest.Sanitize(raw: any): (DynoRequest?, string?)
    if type(raw) ~= "table" then return nil, "Request must be a table." end
    if type(raw.Parts) ~= "table" then return nil, "Request needs Parts." end
    if type(raw.Settings) ~= "table" then return nil, "Request needs Settings." end

    local parts = {}
    for _, slot in DynoRequest.SLOTS do
        local id = raw.Parts[slot]
        if type(id) ~= "string" or #id == 0 or #id > DynoRequest.MAX_ID_LENGTH then
            return nil, `Parts.{slot} must be a part id.`
        end
        parts[slot] = id
    end

    local idleRpm = raw.Settings.IdleRpm
    local revLimitRpm = raw.Settings.RevLimitRpm
    if not IsFiniteNumber(idleRpm) or idleRpm < DynoRequest.IDLE_RPM_RANGE.MIN or idleRpm > DynoRequest.IDLE_RPM_RANGE.MAX then
        return nil, `Settings.IdleRpm must be between {DynoRequest.IDLE_RPM_RANGE.MIN} and {DynoRequest.IDLE_RPM_RANGE.MAX}.`
    end
    if not IsFiniteNumber(revLimitRpm) or revLimitRpm < DynoRequest.REV_LIMIT_RANGE.MIN or revLimitRpm > DynoRequest.REV_LIMIT_RANGE.MAX then
        return nil, `Settings.RevLimitRpm must be between {DynoRequest.REV_LIMIT_RANGE.MIN} and {DynoRequest.REV_LIMIT_RANGE.MAX}.`
    end
    if revLimitRpm <= idleRpm then return nil, "Settings.RevLimitRpm must be above IdleRpm." end

    local name = DynoRequest.DEFAULT_NAME
    if type(raw.Name) == "string" and #raw.Name > 0 then
        name = string.sub(raw.Name, 1, DynoRequest.MAX_NAME_LENGTH)
    end

    return {
        Name = name,
        Parts = (parts :: any) :: EngineTypes.AssemblyParts,
        Settings = { IdleRpm = idleRpm, RevLimitRpm = revLimitRpm },
    }, nil
end

function DynoRequest.ToAssembly(request: DynoRequest): EngineTypes.EngineAssembly
    return {
        Name = request.Name,
        Parts = table.clone(request.Parts),
        Settings = table.clone(request.Settings),
    }
end

return DynoRequest

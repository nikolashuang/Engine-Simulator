--!strict

-- Checks a dyno request that arrived from a client. Only shapes and ranges are checked here;
-- whether the parts fit together is EngineAssembly's job. Anything else in the request is dropped.

local DynoTypes = require("./DynoTypes")
local EngineTypes = require("../Engine/EngineTypes")
local EngineEcu = require("../Engine/EngineEcu")
local EngineAssembly = require("../Engine/EngineAssembly")

type DynoRequest = DynoTypes.DynoRequest

local DynoRequest = {}

DynoRequest.SLOTS = { "Block", "Crankshaft", "Pistons", "ConnectingRods", "CylinderHead", "Camshaft", "Intake", "Exhaust", "Flywheel" }
DynoRequest.OPTIONAL_SLOTS = { "Turbo" }
DynoRequest.MAX_ID_LENGTH = 64
DynoRequest.MAX_NAME_LENGTH = 40
DynoRequest.DEFAULT_NAME = "Custom build"
DynoRequest.IDLE_RPM_RANGE = { MIN = 400, MAX = 3000 }
DynoRequest.REV_LIMIT_RANGE = { MIN = 1500, MAX = 25000 }

local function IsFiniteNumber(value: any): boolean
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Missing tune = the stock tune. Fuel grade ids are checked against the catalogue by EngineAssembly.
local function SanitizeTune(raw: any): (EngineTypes.EcuTune?, string?)
    if raw == nil then return table.clone(EngineEcu.DEFAULT_TUNE), nil end
    if type(raw) ~= "table" then return nil, "Tune must be a table." end

    if type(raw.FuelGrade) ~= "string" or #raw.FuelGrade == 0 or #raw.FuelGrade > DynoRequest.MAX_ID_LENGTH then
        return nil, "Tune.FuelGrade must be a fuel id."
    end
    local maxOffset = EngineAssembly.MAX_SPARK_OFFSET
    if not IsFiniteNumber(raw.SparkOffset) or math.abs(raw.SparkOffset) > maxOffset then
        return nil, `Tune.SparkOffset must be within +/-{maxOffset} deg.`
    end
    if not IsFiniteNumber(raw.WotLambda) or raw.WotLambda < EngineAssembly.WOT_LAMBDA_MIN or raw.WotLambda > EngineAssembly.WOT_LAMBDA_MAX then
        return nil, `Tune.WotLambda must be between {EngineAssembly.WOT_LAMBDA_MIN} and {EngineAssembly.WOT_LAMBDA_MAX}.`
    end
    if type(raw.KnockControl) ~= "boolean" then return nil, "Tune.KnockControl must be true or false." end
    if type(raw.OverrunFuelCut) ~= "boolean" then return nil, "Tune.OverrunFuelCut must be true or false." end
    local boostTarget = raw.BoostTarget
    if boostTarget == nil then boostTarget = EngineEcu.DEFAULT_TUNE.BoostTarget end
    if not IsFiniteNumber(boostTarget) or boostTarget < 0 or boostTarget > EngineEcu.MAX_BOOST_TARGET then
        return nil, `Tune.BoostTarget must be between 0 and {EngineEcu.MAX_BOOST_TARGET} Pa.`
    end

    return {
        FuelGrade = raw.FuelGrade,
        SparkOffset = raw.SparkOffset,
        WotLambda = raw.WotLambda,
        KnockControl = raw.KnockControl,
        OverrunFuelCut = raw.OverrunFuelCut,
        BoostTarget = boostTarget,
    }, nil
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
    for _, slot in DynoRequest.OPTIONAL_SLOTS do
        local id = raw.Parts[slot]
        if id == nil then continue end
        if type(id) ~= "string" or #id == 0 or #id > DynoRequest.MAX_ID_LENGTH then
            return nil, `Parts.{slot} must be a part id or left out.`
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

    local tune, tuneProblem = SanitizeTune(raw.Tune)
    if not tune then return nil, tuneProblem end

    local name = DynoRequest.DEFAULT_NAME
    if type(raw.Name) == "string" and #raw.Name > 0 then
        name = string.sub(raw.Name, 1, DynoRequest.MAX_NAME_LENGTH)
    end

    return {
        Name = name,
        Parts = (parts :: any) :: EngineTypes.AssemblyParts,
        Settings = { IdleRpm = idleRpm, RevLimitRpm = revLimitRpm },
        Tune = tune,
    }, nil
end

function DynoRequest.ToAssembly(request: DynoRequest): EngineTypes.EngineAssembly
    return {
        Name = request.Name,
        Parts = table.clone(request.Parts),
        Settings = table.clone(request.Settings),
        Tune = table.clone(request.Tune),
    }
end

return DynoRequest

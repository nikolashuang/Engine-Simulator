--!strict

-- Checks a drag race request from a client: two lanes, each a build (checked like a dyno request),
-- a vehicle, gearing ids and launch/shift points. Anything else is dropped.

local RaceTypes = require("./RaceTypes")
local DynoRequest = require("../Dyno/DynoRequest")
local VehiclePartTypes = require("../Vehicle/VehiclePartTypes")

type Entrant = RaceTypes.Entrant

local DragRequest = {}

DragRequest.LANES = 2
DragRequest.RPM_RANGE = { MIN = 1000, MAX = 25000 }

local function IsFiniteNumber(value: any): boolean
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function IsId(value: any): boolean
    return type(value) == "string" and #value > 0 and #value <= DynoRequest.MAX_ID_LENGTH
end

-- Shapes only; whether the parts exist and fit is VehicleBuild's job
function DragRequest.SanitizeVehicle(raw: any): (VehiclePartTypes.VehicleAssembly?, string?)
    if type(raw) ~= "table" or type(raw.Parts) ~= "table" then return nil, "Vehicle needs Parts." end

    local parts = {}
    for _, category in { "Chassis", "Tyres", "Suspension", "Aero" } do
        local id = raw.Parts[category]
        if not IsId(id) then return nil, `Vehicle.Parts.{category} must be a part id.` end
        parts[category] = id
    end
    if not IsId(raw.GearsetId) then return nil, "Vehicle.GearsetId must be an id." end
    if not IsId(raw.FinalDriveId) then return nil, "Vehicle.FinalDriveId must be an id." end

    local name = "Vehicle"
    if type(raw.Name) == "string" and #raw.Name > 0 then
        name = string.sub(raw.Name, 1, DynoRequest.MAX_NAME_LENGTH)
    end

    return {
        Name = name,
        Parts = (parts :: any) :: VehiclePartTypes.VehicleParts,
        GearsetId = raw.GearsetId,
        FinalDriveId = raw.FinalDriveId,
    }, nil
end

function DragRequest.SanitizeEntrant(raw: any): (Entrant?, string?)
    if type(raw) ~= "table" then return nil, "Each lane must be a table." end

    local build, problem = DynoRequest.Sanitize(raw.Build)
    if not build then return nil, `Build: {problem}` end

    local vehicle, vehicleProblem = DragRequest.SanitizeVehicle(raw.Vehicle)
    if not vehicle then return nil, vehicleProblem end

    for _, field in { "LaunchRpm", "ShiftRpm" } do
        local value = raw[field]
        if not IsFiniteNumber(value) or value < DragRequest.RPM_RANGE.MIN or value > DragRequest.RPM_RANGE.MAX then
            return nil, `{field} must be between {DragRequest.RPM_RANGE.MIN} and {DragRequest.RPM_RANGE.MAX}.`
        end
    end

    return {
        Name = build.Name,
        Assembly = DynoRequest.ToAssembly(build),
        Vehicle = vehicle,
        LaunchRpm = raw.LaunchRpm,
        ShiftRpm = raw.ShiftRpm,
    }, nil
end

-- Returns the entrants, or nil and the reason
function DragRequest.Sanitize(raw: any): ({ Entrant }?, string?)
    if type(raw) ~= "table" or type(raw.Lanes) ~= "table" then return nil, "Request needs Lanes." end

    local entrants: { Entrant } = {}
    for lane = 1, DragRequest.LANES do
        local entrant, problem = DragRequest.SanitizeEntrant(raw.Lanes[lane])
        if not entrant then return nil, `Lane {lane}: {problem}` end
        table.insert(entrants, entrant)
    end
    return entrants, nil
end

-- Client side: the request for an entrant (inverse of SanitizeEntrant)
function DragRequest.FromEntrant(entrant: Entrant): any
    local assembly = entrant.Assembly
    return {
        Build = { Name = entrant.Name, Parts = assembly.Parts, Settings = assembly.Settings, Tune = assembly.Tune },
        Vehicle = {
            Name = entrant.Vehicle.Name,
            Parts = table.clone(entrant.Vehicle.Parts),
            GearsetId = entrant.Vehicle.GearsetId,
            FinalDriveId = entrant.Vehicle.FinalDriveId,
        },
        LaunchRpm = entrant.LaunchRpm,
        ShiftRpm = entrant.ShiftRpm,
    }
end

return DragRequest

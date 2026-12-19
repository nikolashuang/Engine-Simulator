--!strict

--[[
    A player's saved data: owned parts, saved engines (with their mileage and condition) and
    vehicles, the setup they race other players with, and their race record. Pure so it runs under Lune; ProfileService owns one per
    player and does the DataStore work.

    Everything loaded from storage goes through Load, which checks it the same way a client
    request is checked: anything malformed is dropped and reported, never trusted.
]]

local ProfileTypes = require("./ProfileTypes")
local Inventory = require("./Inventory")
local EngineMileage = require("../Engine/EngineMileage")
local EngineTypes = require("../Engine/EngineTypes")
local DynoRequest = require("../Dyno/DynoRequest")
local DragRequest = require("../Race/DragRequest")
local DragRace = require("../Race/DragRace")
local RaceTypes = require("../Race/RaceTypes")

type Profile = ProfileTypes.Profile
type SavedEngine = ProfileTypes.SavedEngine
type SavedVehicle = ProfileTypes.SavedVehicle

local PlayerProfile = {}

PlayerProfile.VERSION = 1
PlayerProfile.MAX_ENGINES = 8
PlayerProfile.MAX_VEHICLES = 8

local function IsFiniteNumber(value: any): boolean
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function DeepCopy<T>(value: T): T
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, item in value :: any do
        copy[key] = DeepCopy(item)
    end
    return (copy :: any) :: T
end

function PlayerProfile.New(sandbox: boolean?): Profile
    return {
        Version = PlayerProfile.VERSION,
        Inventory = Inventory.Starter(sandbox),
        Engines = {},
        Vehicles = {},
        Active = {},
        Record = { Races = 0, Wins = 0 },
    }
end

--CHECKING--

-- keepRecord: take the stored mileage record (loading saved data). A client's record is never kept.
-- First part id that is not in either catalogue (saved car builds from before the game went motorcycle only)
local function FindUnknownPart(parts: { [string]: any }): string?
    for _, id in parts do
        if type(id) == "string" and not Inventory.IsKnownPart(id) then return id end
    end
    return nil
end

function PlayerProfile.SanitizeEngine(raw: any, keepRecord: boolean?): (SavedEngine?, string?)
    if type(raw) ~= "table" then return nil, "Engine must be a table." end
    local assembly = raw.Assembly
    if type(assembly) ~= "table" then return nil, "Engine needs Assembly." end
    local request, problem = DynoRequest.Sanitize({ Name = raw.Name, Parts = assembly.Parts, Settings = assembly.Settings, Tune = assembly.Tune })
    if not request then return nil, problem end
    local unknown = FindUnknownPart(request.Parts)
    if unknown then return nil, `{unknown} is not in the game (car parts were removed).` end
    local record = if keepRecord then EngineMileage.Sanitize(raw.Record) else EngineMileage.New()
    return { Name = request.Name, Assembly = DynoRequest.ToAssembly(request), Record = record }, nil
end

function PlayerProfile.SanitizeVehicle(raw: any): (SavedVehicle?, string?)
    if type(raw) ~= "table" then return nil, "Vehicle must be a table." end
    local vehicle, problem = DragRequest.SanitizeVehicle(raw.Vehicle)
    if not vehicle then return nil, problem end
    local unknown = FindUnknownPart(vehicle.Parts)
    if unknown then return nil, `{unknown} is not in the game (cars were removed).` end
    local name = DynoRequest.DEFAULT_NAME
    if type(raw.Name) == "string" and #raw.Name > 0 then
        name = string.sub(raw.Name, 1, DynoRequest.MAX_NAME_LENGTH)
    end
    vehicle.Name = name
    return { Name = name, Vehicle = vehicle }, nil
end

local function SanitizeRpm(value: any): number?
    if not IsFiniteNumber(value) then return nil end
    if value < DragRequest.RPM_RANGE.MIN or value > DragRequest.RPM_RANGE.MAX then return nil end
    return math.floor(value)
end

local function SanitizeSlot(value: any, count: number): number?
    if not IsFiniteNumber(value) or value % 1 ~= 0 then return nil end
    if value < 1 or value > count then return nil end
    return value
end

-- Checks data read from storage. nil = a new player. Returns the profile and what was dropped;
-- returns nil only for data written by a newer version, which must not be overwritten.
function PlayerProfile.Load(raw: any, sandbox: boolean?): (Profile?, { string })
    local problems: { string } = {}
    if raw == nil then return PlayerProfile.New(sandbox), problems end
    if type(raw) ~= "table" then
        table.insert(problems, "Saved data was not a table; started a new profile.")
        return PlayerProfile.New(sandbox), problems
    end
    if IsFiniteNumber(raw.Version) and raw.Version > PlayerProfile.VERSION then
        table.insert(problems, `Saved data is version {raw.Version}, newer than this server ({PlayerProfile.VERSION}).`)
        return nil, problems
    end

    local profile = PlayerProfile.New(sandbox)
    if raw.Inventory ~= nil then
        local inventory, dropped = Inventory.Sanitize(raw.Inventory)
        if dropped > 0 then table.insert(problems, `Dropped {dropped} unknown inventory entries.`) end
        -- Sandbox players keep the full catalogue even if older data owned less
        for id in inventory do
            profile.Inventory[id] = true
        end
    end

    if type(raw.Engines) == "table" then
        for index, entry in raw.Engines do
            if #profile.Engines >= PlayerProfile.MAX_ENGINES then break end
            local engine, problem = PlayerProfile.SanitizeEngine(entry, true)
            if engine then
                table.insert(profile.Engines, engine)
            else
                table.insert(problems, `Engine {index}: {problem}`)
            end
        end
    end
    if type(raw.Vehicles) == "table" then
        for index, entry in raw.Vehicles do
            if #profile.Vehicles >= PlayerProfile.MAX_VEHICLES then break end
            local vehicle, problem = PlayerProfile.SanitizeVehicle(entry)
            if vehicle then
                table.insert(profile.Vehicles, vehicle)
            else
                table.insert(problems, `Vehicle {index}: {problem}`)
            end
        end
    end

    local active = if type(raw.Active) == "table" then raw.Active else {}
    profile.Active = {
        Engine = SanitizeSlot(active.Engine, #profile.Engines),
        Vehicle = SanitizeSlot(active.Vehicle, #profile.Vehicles),
        LaunchRpm = SanitizeRpm(active.LaunchRpm),
        ShiftRpm = SanitizeRpm(active.ShiftRpm),
    }

    local record = if type(raw.Record) == "table" then raw.Record else {}
    profile.Record = {
        Races = if IsFiniteNumber(record.Races) and record.Races >= 0 then math.floor(record.Races) else 0,
        Wins = if IsFiniteNumber(record.Wins) and record.Wins >= 0 then math.floor(record.Wins) else 0,
        BestQuarterMile = if IsFiniteNumber(record.BestQuarterMile) and record.BestQuarterMile > 0 then record.BestQuarterMile else nil,
    }
    profile.Record.Wins = math.min(profile.Record.Wins, profile.Record.Races)

    return profile, problems
end

-- A copy safe to hand to DataStore or a client
function PlayerProfile.Serialize(profile: Profile): Profile
    return DeepCopy(profile)
end

function PlayerProfile.GetPublicGarage(profile: Profile): ProfileTypes.PublicGarage
    return {
        Engines = DeepCopy(profile.Engines),
        Vehicles = DeepCopy(profile.Vehicles),
        Active = DeepCopy(profile.Active),
        Record = DeepCopy(profile.Record),
    }
end

--CHANGES--

local function MissingMessage(missing: { string }): string
    return `You do not own: {table.concat(missing, ", ")}.`
end

local function SaveInto<T>(list: { T }, maxCount: number, slot: any, entry: T): (boolean, string?)
    if slot == nil then
        if #list >= maxCount then return false, `All {maxCount} slots are full; overwrite or delete one.` end
        table.insert(list, entry)
        return true, nil
    end
    local index = SanitizeSlot(slot, #list)
    if not index then return false, "That slot does not exist." end
    list[index] = entry
    return true, nil
end

-- Removing an entry shifts later ones down; the active choice follows its entry
local function FixActive(active: number?, removed: number): number?
    if active == nil or active == removed then return nil end
    return if active > removed then active - 1 else active
end

-- slot nil = a new slot (a new engine, zero miles). Saving over a slot changes the same engine:
-- it keeps its mileage, and only parts whose id changed are new. A different block is a new engine.
function PlayerProfile.SaveEngine(profile: Profile, slot: any, raw: any): (boolean, string?)
    local engine, problem = PlayerProfile.SanitizeEngine(raw)
    if not engine then return false, problem end
    local missing = Inventory.Missing(profile.Inventory, engine.Assembly, nil)
    if #missing > 0 then return false, MissingMessage(missing) end

    local index = if slot ~= nil then SanitizeSlot(slot, #profile.Engines) else nil
    local old = if index then profile.Engines[index] else nil
    if old and old.Assembly.Parts.Block == engine.Assembly.Parts.Block then
        EngineMileage.FitParts(old.Record, old.Assembly.Parts, engine.Assembly.Parts)
        engine.Record = old.Record
    end
    return SaveInto(profile.Engines, PlayerProfile.MAX_ENGINES, slot, engine)
end

-- Sandbox: rebuilds are free until the economy is decided
function PlayerProfile.RebuildEngine(profile: Profile, slot: any, kind: any): (boolean, string?)
    local index = SanitizeSlot(slot, #profile.Engines)
    if not index then return false, "That slot does not exist." end
    if kind ~= "TopEnd" and kind ~= "Full" then return false, "Choose a top-end or full rebuild." end
    return EngineMileage.Rebuild(profile.Engines[index].Record, kind)
end

-- The record a race on the active engine adds its miles to, or nil
function PlayerProfile.GetActiveRecord(profile: Profile): EngineTypes.EngineRecord?
    local engine = if profile.Active.Engine then profile.Engines[profile.Active.Engine] else nil
    return if engine then engine.Record else nil
end

function PlayerProfile.SaveVehicle(profile: Profile, slot: any, raw: any): (boolean, string?)
    local vehicle, problem = PlayerProfile.SanitizeVehicle(raw)
    if not vehicle then return false, problem end
    local missing = Inventory.Missing(profile.Inventory, nil, vehicle.Vehicle)
    if #missing > 0 then return false, MissingMessage(missing) end
    return SaveInto(profile.Vehicles, PlayerProfile.MAX_VEHICLES, slot, vehicle)
end

function PlayerProfile.DeleteEngine(profile: Profile, slot: any): (boolean, string?)
    local index = SanitizeSlot(slot, #profile.Engines)
    if not index then return false, "That slot does not exist." end
    table.remove(profile.Engines, index)
    profile.Active.Engine = FixActive(profile.Active.Engine, index)
    return true, nil
end

function PlayerProfile.DeleteVehicle(profile: Profile, slot: any): (boolean, string?)
    local index = SanitizeSlot(slot, #profile.Vehicles)
    if not index then return false, "That slot does not exist." end
    table.remove(profile.Vehicles, index)
    profile.Active.Vehicle = FixActive(profile.Active.Vehicle, index)
    return true, nil
end

-- raw = {Engine?, Vehicle?, LaunchRpm?, ShiftRpm?}; fields left out keep their value
function PlayerProfile.SetActive(profile: Profile, raw: any): (boolean, string?)
    if type(raw) ~= "table" then return false, "Setup must be a table." end
    local active = table.clone(profile.Active)
    if raw.Engine ~= nil then
        local index = SanitizeSlot(raw.Engine, #profile.Engines)
        if not index then return false, "That engine slot does not exist." end
        active.Engine = index
    end
    if raw.Vehicle ~= nil then
        local index = SanitizeSlot(raw.Vehicle, #profile.Vehicles)
        if not index then return false, "That vehicle slot does not exist." end
        active.Vehicle = index
    end
    for _, field in { "LaunchRpm", "ShiftRpm" } do
        local value = raw[field]
        if value == nil then continue end
        local rpm = SanitizeRpm(value)
        if not rpm then return false, `{field} must be between {DragRequest.RPM_RANGE.MIN} and {DragRequest.RPM_RANGE.MAX}.` end
        (active :: any)[field] = rpm
    end
    profile.Active = active
    return true, nil
end

-- The entrant this player races other players with, built only from saved data
function PlayerProfile.GetEntrant(profile: Profile, displayName: string): (RaceTypes.Entrant?, string?)
    local engineSlot = profile.Active.Engine
    local vehicleSlot = profile.Active.Vehicle
    if not engineSlot or not profile.Engines[engineSlot] then return nil, `{displayName} has not chosen a saved engine to race.` end
    if not vehicleSlot or not profile.Vehicles[vehicleSlot] then return nil, `{displayName} has not chosen a saved vehicle to race.` end

    local engine = profile.Engines[engineSlot]
    local vehicle = profile.Vehicles[vehicleSlot]
    local missing = Inventory.Missing(profile.Inventory, engine.Assembly, vehicle.Vehicle)
    if #missing > 0 then return nil, MissingMessage(missing) end
    if engine.Record.Failure then return nil, `{displayName}'s {engine.Name} is broken; rebuild it first.` end

    local entrant = DragRace.NewEntrant(`{displayName}: {engine.Name}`, DeepCopy(engine.Assembly), DeepCopy(vehicle.Vehicle))
    entrant.Condition = table.clone(engine.Record.Condition)
    entrant.LaunchRpm = profile.Active.LaunchRpm or entrant.LaunchRpm
    entrant.ShiftRpm = profile.Active.ShiftRpm or entrant.ShiftRpm
    return entrant, nil
end

-- Puts saved engine slot's parts and wear into an entrant (live driving). Returns the entrant and
-- the record the run's miles go to.
function PlayerProfile.UseSavedEngine(profile: Profile, slot: any, entrant: RaceTypes.Entrant): (RaceTypes.Entrant?, EngineTypes.EngineRecord?, string?)
    local index = SanitizeSlot(slot, #profile.Engines)
    if not index then return nil, nil, "That engine slot does not exist." end
    local engine = profile.Engines[index]
    local missing = Inventory.Missing(profile.Inventory, engine.Assembly, nil)
    if #missing > 0 then return nil, nil, MissingMessage(missing) end
    if engine.Record.Failure then return nil, nil, `{engine.Name} is broken; rebuild it first.` end

    local copy = table.clone(entrant)
    copy.Name = engine.Name
    copy.Assembly = DeepCopy(engine.Assembly)
    copy.Condition = table.clone(engine.Record.Condition)
    return copy, engine.Record, nil
end

-- quarterMile = the ET of a finished drag race (nil for other events and non-finishes)
function PlayerProfile.RecordRace(profile: Profile, won: boolean, quarterMile: number?)
    local record = profile.Record
    record.Races += 1
    if won then record.Wins += 1 end
    if quarterMile and (record.BestQuarterMile == nil or quarterMile < (record.BestQuarterMile :: number)) then
        record.BestQuarterMile = quarterMile
    end
end

-- For the client: a fresh copy, so nothing outside can change the server's profile
function PlayerProfile.Copy(profile: Profile): Profile
    return DeepCopy(profile)
end

return PlayerProfile

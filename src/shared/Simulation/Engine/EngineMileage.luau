--!strict

--[[----------------------------------------------------------------------------------------

ENGINE MILEAGE AND REBUILDS

The life of one built engine, kept with the saved engine: the odometer (distance driven with it),
crank turns, running time, the condition of each wearing part and how often it was rebuilt.
Before a run the record's condition goes into the engine state; afterwards GetUse reads what the
run did and AddUse folds it into the record. Power loss comes from the condition alone, through
EngineWear, so a high-mileage engine is slower on the dyno, the strip and the circuit alike.

Rebuilds put new parts of the same kind in:
    TopEnd -> Pistons (rings), CylinderHead (valves, seats, gasket), Camshaft (valvetrain)
    Full   -> all of those plus ConnectingRods and Crankshaft (bearings)
A seized engine (thrown rod, spun bearing) needs a full rebuild.

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")
local EngineWear = require("./EngineWear")

type EngineRecord = EngineTypes.EngineRecord
type EngineUse = EngineTypes.EngineUse
type EngineState = EngineTypes.EngineState
type EngineCondition = EngineTypes.EngineCondition
type RebuildKind = EngineTypes.RebuildKind
type WearPart = EngineTypes.WearPart

export type Status = "New" | "Good" | "Worn" | "RebuildDue" | "Failed"

local EngineMileage = {}

EngineMileage.REBUILD_PARTS = table.freeze({
    TopEnd = table.freeze({ "Pistons", "CylinderHead", "Camshaft" }),
    Full = table.freeze({ "Pistons", "CylinderHead", "Camshaft", "ConnectingRods", "Crankshaft" }),
}) :: { [string]: { WearPart } }

EngineMileage.REBUILD_NAMES = table.freeze({ TopEnd = "Top-end rebuild", Full = "Full rebuild" }) :: { [string]: string }
EngineMileage.STATUS_NAMES = table.freeze({
    New = "New",
    Good = "Good",
    Worn = "Worn",
    RebuildDue = "Rebuild due",
    Failed = "Failed",
}) :: { [string]: string }

EngineMileage.NEW_CONDITION = 0.98 -- Worst part at or above this still counts as new
EngineMileage.WORN_CONDITION = 0.9 -- Worst part below this is worn
EngineMileage.MAX_DISTANCE = 1e9 -- m: far beyond any engine's life, caps stored data
EngineMileage.MAX_REVOLUTIONS = 1e12
EngineMileage.MAX_RUN_TIME = 1e9 -- s

local function IsFiniteNumber(value: any): boolean
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function Clamp(value: any, high: number): number
    if not IsFiniteNumber(value) then return 0 end
    return math.clamp(value, 0, high)
end

function EngineMileage.New(): EngineRecord
    return {
        Odometer = 0,
        Revolutions = 0,
        RunTime = 0,
        Condition = EngineWear.NewCondition(),
        Failure = nil,
        Rebuilds = 0,
        RebuiltAt = 0,
    }
end

function EngineMileage.Copy(record: EngineRecord): EngineRecord
    local copy = table.clone(record)
    copy.Condition = table.clone(record.Condition)
    return copy
end

-- Checks stored or client data. Anything missing or malformed reads as new; never trusted as is.
function EngineMileage.Sanitize(raw: any): EngineRecord
    local record = EngineMileage.New()
    if type(raw) ~= "table" then return record end

    record.Odometer = Clamp(raw.Odometer, EngineMileage.MAX_DISTANCE)
    record.Revolutions = Clamp(raw.Revolutions, EngineMileage.MAX_REVOLUTIONS)
    record.RunTime = Clamp(raw.RunTime, EngineMileage.MAX_RUN_TIME)
    record.Rebuilds = math.floor(Clamp(raw.Rebuilds, 1e6))
    record.RebuiltAt = math.min(Clamp(raw.RebuiltAt, EngineMileage.MAX_DISTANCE), record.Odometer)

    local condition = if type(raw.Condition) == "table" then raw.Condition else {}
    for _, part in EngineWear.PARTS do
        local value = condition[part]
        ;(record.Condition :: any)[part] = if IsFiniteNumber(value) then math.clamp(value, 0, 1) else 1
    end

    -- A failure must name a wearing part, and that part has nothing left
    if type(raw.Failure) == "string" and table.find(EngineWear.PARTS, raw.Failure :: any) then
        record.Failure = raw.Failure :: any
        ;(record.Condition :: any)[raw.Failure] = 0
    end
    return record
end

--RUNNING--

-- Puts the engine's worn parts (and any failure) into a fresh engine state before a run
function EngineMileage.ApplyTo(record: EngineRecord, state: EngineState)
    state.Condition = table.clone(record.Condition)
    state.Failure = record.Failure
end

-- What a run did to the engine: distance is how far the vehicle went (0 on a stand)
function EngineMileage.GetUse(state: EngineState, distance: number): EngineUse
    return {
        Distance = math.max(distance, 0),
        Revolutions = state.Revolutions,
        RunTime = state.RunTime,
        Condition = table.clone(state.Condition),
        Failure = state.Failure,
    }
end

-- The part of a run since an earlier reading of it (for adding a long run's miles as it goes)
function EngineMileage.Since(use: EngineUse, earlier: EngineUse?): EngineUse
    if not earlier then return use end
    return {
        Distance = math.max(use.Distance - earlier.Distance, 0),
        Revolutions = math.max(use.Revolutions - earlier.Revolutions, 0),
        RunTime = math.max(use.RunTime - earlier.RunTime, 0),
        Condition = use.Condition,
        Failure = use.Failure,
    }
end

-- Folds a run into the record. Condition only ever goes down here: a run cannot repair parts.
function EngineMileage.AddUse(record: EngineRecord, use: EngineUse)
    record.Odometer = math.min(record.Odometer + Clamp(use.Distance, EngineMileage.MAX_DISTANCE), EngineMileage.MAX_DISTANCE)
    record.Revolutions = math.min(record.Revolutions + Clamp(use.Revolutions, EngineMileage.MAX_REVOLUTIONS), EngineMileage.MAX_REVOLUTIONS)
    record.RunTime = math.min(record.RunTime + Clamp(use.RunTime, EngineMileage.MAX_RUN_TIME), EngineMileage.MAX_RUN_TIME)
    for _, part in EngineWear.PARTS do
        local after = (use.Condition :: any)[part]
        if IsFiniteNumber(after) then
            (record.Condition :: any)[part] = math.clamp(math.min(after, (record.Condition :: any)[part]), 0, 1)
        end
    end
    if use.Failure and not record.Failure then
        record.Failure = use.Failure
    end
end

--REBUILDS--

-- Parts whose catalogue id changed between two builds of the same engine are new parts
function EngineMileage.FitParts(record: EngineRecord, before: EngineTypes.AssemblyParts, after: EngineTypes.AssemblyParts)
    for _, part in EngineWear.PARTS do
        if (before :: any)[part] ~= (after :: any)[part] then
            (record.Condition :: any)[part] = 1
            if record.Failure == part then record.Failure = nil end
        end
    end
end

function EngineMileage.CanRebuild(record: EngineRecord, kind: RebuildKind): (boolean, string?)
    local parts = EngineMileage.REBUILD_PARTS[kind]
    if not parts then return false, "Unknown rebuild." end
    if record.Failure and not table.find(parts, record.Failure) then
        return false, `{EngineWear.FAILURE_NAMES[record.Failure]} needs a full rebuild.`
    end
    return true, nil
end

function EngineMileage.Rebuild(record: EngineRecord, kind: RebuildKind): (boolean, string?)
    local ok, problem = EngineMileage.CanRebuild(record, kind)
    if not ok then return false, problem end
    for _, part in EngineMileage.REBUILD_PARTS[kind] do
        (record.Condition :: any)[part] = 1
    end
    record.Failure = nil
    record.Rebuilds += 1
    record.RebuiltAt = record.Odometer
    return true, nil
end

--READOUTS--

function EngineMileage.GetStatus(record: EngineRecord): Status
    if record.Failure then return "Failed" end
    local _, worst = EngineWear.GetWorstPart(record.Condition)
    if worst < EngineWear.REBUILD_DUE then return "RebuildDue" end
    if worst < EngineMileage.WORN_CONDITION then return "Worn" end
    if worst < EngineMileage.NEW_CONDITION then return "Good" end
    return "New"
end

-- m driven since the last rebuild (or since new)
function EngineMileage.GetDistanceSinceRebuild(record: EngineRecord): number
    return math.max(record.Odometer - record.RebuiltAt, 0)
end

-- Share of new-engine indicated work the worn parts keep (1 = new). Friction from bearings comes on top.
function EngineMileage.GetCompression(record: EngineRecord): number
    return EngineWear.GetIndicatedWorkFactor(record.Condition)
end

return EngineMileage

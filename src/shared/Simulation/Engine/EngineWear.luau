--!strict

--[[----------------------------------------------------------------------------------------

PART CONDITION AND FAILURE

Each wearing part has a condition from 1 (new) to 0 (failed). Abuse removes condition at a rate
set by how far past a limit the engine is; nothing fails at random. Normal running inside the
limits does not wear parts in the time scale of a session (service wear waits for persistence).

    knock         -> Pistons                    rate ~ intensity^1.5
    over-rev      -> Camshaft (valve float), ConnectingRods
    high rpm      -> ConnectingRods, Crankshaft (above the recommended max)
    piston speed  -> Pistons, ConnectingRods
    hot coolant   -> CylinderHead (gasket)
    hot oil       -> Crankshaft (bearings)

Worn parts cost power (ring seal, valve seating, gasket) or add friction (bearings). A failed
piston, head or valvetrain stops combustion; a failed rod or crank seizes the engine.

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")

type EngineConfiguration = EngineTypes.EngineConfiguration
type EngineCondition = EngineTypes.EngineCondition
type WearPart = EngineTypes.WearPart

local EngineWear = {}

EngineWear.PARTS = { "Pistons", "ConnectingRods", "Crankshaft", "CylinderHead", "Camshaft" } :: { WearPart }
EngineWear.SEIZING_PARTS = { ConnectingRods = true, Crankshaft = true } :: { [string]: boolean }
EngineWear.SEIZED_TORQUE = 2000 -- N*m holding a seized crank (estimate: far above any drivetrain torque)

EngineWear.FAILURE_NAMES = {
    Pistons = "Holed piston",
    ConnectingRods = "Thrown rod",
    Crankshaft = "Spun bearing",
    CylinderHead = "Blown head gasket",
    Camshaft = "Dropped valve",
} :: { [string]: string }

EngineWear.FAILURE_MESSAGES = {
    Pistons = "Holed piston: detonation burned through a crown.",
    ConnectingRods = "Thrown rod: the engine has seized.",
    Crankshaft = "Spun bearing: the crank has seized.",
    CylinderHead = "Blown head gasket: the engine overheated.",
    Camshaft = "Dropped valve: valve float let a valve hit a piston.",
} :: { [string]: string }

function EngineWear.NewCondition(): EngineCondition
    return {
        Pistons = 1,
        ConnectingRods = 1,
        Crankshaft = 1,
        CylinderHead = 1,
        Camshaft = 1,
    }
end

-- Worn rings, valves and gasket lose indicated work (estimate: up to 20%, 10% and 10%)
function EngineWear.GetIndicatedWorkFactor(condition: EngineCondition): number
    return (0.8 + 0.2 * condition.Pistons) * (0.9 + 0.1 * condition.CylinderHead) * (0.9 + 0.1 * condition.Camshaft)
end

-- Worn bearings add friction (estimate: double at failure)
function EngineWear.GetFrictionFactor(condition: EngineCondition): number
    return 1 + (1 - condition.Crankshaft)
end

function EngineWear.GetWorstPart(condition: EngineCondition): (WearPart, number)
    local worst: WearPart = "Pistons"
    for _, part in EngineWear.PARTS do
        if (condition :: any)[part] < (condition :: any)[worst] then worst = part end
    end
    return worst, (condition :: any)[worst]
end

function EngineWear.IsSeized(failure: WearPart?): boolean
    return failure ~= nil and EngineWear.SEIZING_PARTS[failure] == true
end

local function Excess(value: number, limit: number): number
    if limit <= 0 then return 0 end
    local over = value / limit - 1
    return if over > 0 then over * over else 0
end

-- Condition lost per second for each part at this operating point
function EngineWear.GetRates(config: EngineConfiguration, rpm: number, pistonSpeed: number, knockIntensity: number, coolant: number, oil: number): { [string]: number }
    local wear = config.Wear
    local limits = config.Limits

    local knock = wear.KnockRate * math.max(knockIntensity, 0) ^ 1.5
    local overRev = wear.OverRevRate * Excess(rpm, limits.MechanicalMaxRpm)
    local highRpm = wear.HighRpmRate * Excess(rpm, limits.RecommendedMaxRpm)
    local pistonSpeedWear = wear.PistonSpeedRate * Excess(pistonSpeed, limits.MaxMeanPistonSpeed)
    local overheat = wear.OverheatRate * math.max(coolant - wear.OverheatTemperature, 0)
    local hotOil = wear.OilRate * math.max(oil - wear.OilLimitTemperature, 0)

    return {
        Pistons = knock + pistonSpeedWear,
        ConnectingRods = overRev + highRpm + pistonSpeedWear,
        Crankshaft = highRpm + hotOil,
        CylinderHead = overheat,
        Camshaft = overRev,
    }
end

-- Applies wear for dt and returns the first part that failed in this step, if any
function EngineWear.Step(condition: EngineCondition, rates: { [string]: number }, dt: number): WearPart?
    local failed: WearPart? = nil
    for _, part in EngineWear.PARTS do
        local before = (condition :: any)[part]
        local after = math.max(before - rates[part] * dt, 0)
        ;(condition :: any)[part] = after
        if after <= 0 and before > 0 and not failed then failed = part end
    end
    return failed
end

return EngineWear

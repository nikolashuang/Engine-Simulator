--!strict

--[[----------------------------------------------------------------------------------------

ENGINE COMPUTER

Generates fuel (lambda) and spark maps from the engine and the player's tune, and reads them
at run time. The base spark map is what a careful calibrator would write for the chosen fuel:
MBT, or the knock limit minus a safety margin where knock comes first. The tune's spark offset
moves the whole map; past the knock limit the knock control (if on) pulls it back, otherwise
the engine knocks.

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")
local EngineKnock = require("./EngineKnock")
local Interpolation = require("../../Utilities/Interpolation")

type EngineConfiguration = EngineTypes.EngineConfiguration
type EcuConfiguration = EngineTypes.EcuConfiguration
type EcuTune = EngineTypes.EcuTune
type Map2D = EngineTypes.Map2D

local EngineEcu = {}

EngineEcu.DEFAULT_TUNE = {
    FuelGrade = "PREMIUM_91",
    SparkOffset = 0,
    WotLambda = 0.88, -- Typical full-load enrichment (estimate)
    KnockControl = true,
    OverrunFuelCut = true,
    BoostTarget = 50000, -- Pa gauge (0.5 bar); ignored without a turbo
} :: EcuTune

EngineEcu.MAX_BOOST_TARGET = 200000 -- Pa gauge
EngineEcu.BOOSTED_CHARGE_RISE = 25 -- K of charge temperature the calibrator expects per unit of load above 1, intercooled (estimate)

EngineEcu.LOAD_AXIS = { 0.2, 0.4, 0.6, 0.7, 0.8, 0.9, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0 }
EngineEcu.RPM_STEP = 500
EngineEcu.KNOCK_MARGIN = 2 -- deg the base map stays below the knock limit (estimate)
EngineEcu.CRUISE_LAMBDA = 1.0
EngineEcu.ENRICHMENT_START_LOAD = 0.7 -- Below this the map is stoichiometric (catalyst, economy)
EngineEcu.BOOST_ENRICHMENT = 0.06 -- lambda removed per unit of load above 1 (cooling under boost) (estimate)
EngineEcu.MIN_LAMBDA = 0.72
EngineEcu.OVERRUN_CUT_ABOVE_IDLE = 800 -- rpm above idle where overrun fuel cut may act
EngineEcu.REFERENCE_INTAKE_TEMPERATURE = 298.15 -- K the base map is calibrated at

function EngineEcu.GetLoad(manifoldPressure: number, ambientPressure: number): number
    return manifoldPressure / ambientPressure
end

function EngineEcu.EvaluateMap(map: Map2D, rpm: number, load: number): number
    return Interpolation.EvaluateTable(map.RpmAxis, map.LoadAxis, map.Values, rpm, load)
end

function EngineEcu.GetBaseLambda(tune: EcuTune, load: number): number
    if load <= EngineEcu.ENRICHMENT_START_LOAD then return EngineEcu.CRUISE_LAMBDA end
    if load <= 1 then
        local t = (load - EngineEcu.ENRICHMENT_START_LOAD) / (1 - EngineEcu.ENRICHMENT_START_LOAD)
        return Interpolation.Lerp(EngineEcu.CRUISE_LAMBDA, tune.WotLambda, t)
    end
    return math.max(tune.WotLambda - EngineEcu.BOOST_ENRICHMENT * (load - 1), EngineEcu.MIN_LAMBDA)
end

-- Builds the ECU for an engine whose Fuel is already the tune's fuel. maxRpm sets the map's reach.
function EngineEcu.Generate(config: EngineConfiguration, tune: EcuTune, maxRpm: number): EcuConfiguration
    local rpmAxis = {}
    local rpm = 0
    while rpm < maxRpm + EngineEcu.RPM_STEP do
        table.insert(rpmAxis, rpm)
        rpm += EngineEcu.RPM_STEP
    end

    local lambdaValues = {}
    local sparkValues = {}
    for loadIndex, load in EngineEcu.LOAD_AXIS do
        local lambda = EngineEcu.GetBaseLambda(tune, load)
        lambdaValues[loadIndex] = {}
        sparkValues[loadIndex] = {}
        for rpmIndex, cellRpm in rpmAxis do
            local mbt = EngineKnock.GetMbtAdvance(config, cellRpm, load)
            local chargeTemperature = EngineEcu.REFERENCE_INTAKE_TEMPERATURE + EngineEcu.BOOSTED_CHARGE_RISE * math.max(load - 1, 0)
            local knockLimit = EngineKnock.GetKnockLimitAdvance(config, cellRpm, load, lambda, chargeTemperature)
            lambdaValues[loadIndex][rpmIndex] = lambda
            sparkValues[loadIndex][rpmIndex] = math.min(mbt, knockLimit - EngineEcu.KNOCK_MARGIN) + tune.SparkOffset
        end
    end

    return {
        LambdaMap = { RpmAxis = rpmAxis, LoadAxis = table.clone(EngineEcu.LOAD_AXIS), Values = lambdaValues },
        SparkMap = { RpmAxis = rpmAxis, LoadAxis = table.clone(EngineEcu.LOAD_AXIS), Values = sparkValues },
        KnockControl = tune.KnockControl,
        OverrunFuelCut = tune.OverrunFuelCut,
        OverrunCutRpm = config.Limits.IdleRpm + EngineEcu.OVERRUN_CUT_ABOVE_IDLE,
        BoostTarget = math.clamp(tune.BoostTarget or (EngineEcu.DEFAULT_TUNE.BoostTarget :: number), 0, EngineEcu.MAX_BOOST_TARGET),
    }
end

-- What the ECU commands at this speed and load: lambda, spark advance (deg BTDC)
function EngineEcu.GetCommand(config: EngineConfiguration, rpm: number, load: number): (number, number)
    local ecu = config.Ecu
    return EngineEcu.EvaluateMap(ecu.LambdaMap, rpm, load), EngineEcu.EvaluateMap(ecu.SparkMap, rpm, load)
end

return EngineEcu

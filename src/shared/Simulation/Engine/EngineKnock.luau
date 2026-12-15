--!strict

--[[----------------------------------------------------------------------------------------

SPARK TIMING AND KNOCK

MBT (minimum advance for best torque) grows with engine speed, because the burn takes a
roughly fixed time and so more crank angle, and with lower load, because a thin charge burns
slower. Firing away from MBT costs torque roughly with the square of the error.

Knock: the unburned end gas autoignites when it is held hot and compressed for too long. The
knock-limited advance falls with compression ratio, boost, intake temperature and bore size and
rises with octane, engine speed, enrichment and lower load. Linear in each driver around a
reference point; every coefficient is an (estimate), see docs/ENGINE_MODEL.md.

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")

type EngineConfiguration = EngineTypes.EngineConfiguration

local REFERENCE_RPM = 3000
local REFERENCE_COMPRESSION_RATIO = 10
local REFERENCE_OCTANE = 91
local REFERENCE_TEMPERATURE = 298.15 -- K
local REFERENCE_BORE = 0.086 -- m
local MIN_SPARK_FACTOR = 0.5

local EngineKnock = {}

function EngineKnock.GetMbtAdvance(config: EngineConfiguration, rpm: number, load: number): number
    local spark = config.Combustion.Spark
    local advance = spark.MbtBase + spark.MbtPerKrpm * rpm / 1000 + spark.MbtLowLoad * math.max(1 - load, 0)

    return math.min(advance, spark.MbtMax)
end

function EngineKnock.GetKnockLimitAdvance(config: EngineConfiguration, rpm: number, load: number, lambda: number, intakeTemperature: number): number
    local knock = config.Combustion.Knock

    return knock.ReferenceAdvance
        + knock.PerOctane * (config.Fuel.Octane - REFERENCE_OCTANE)
        - knock.PerCompressionRatio * (config.CompressionRatio - REFERENCE_COMPRESSION_RATIO)
        + knock.PerKrpm * (rpm - REFERENCE_RPM) / 1000
        + knock.PerLowLoad * math.max(1 - load, 0)
        - knock.PerBoost * math.max(load - 1, 0)
        + knock.PerRichLambda * (1 - lambda)
        - knock.PerTenKelvin * (intakeTemperature - REFERENCE_TEMPERATURE) / 10
        + knock.PerMillimetreBore * (REFERENCE_BORE - config.Bore) * 1000
end

-- Share of the MBT indicated work delivered when firing at `advance`
function EngineKnock.GetSparkFactor(config: EngineConfiguration, advance: number, mbtAdvance: number): number
    local error = advance - mbtAdvance

    return math.max(1 - config.Combustion.Spark.LossPerDegreeSquared * error * error, MIN_SPARK_FACTOR)
end

return EngineKnock

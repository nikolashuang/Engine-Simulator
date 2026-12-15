--!strict

--[[----------------------------------------------------------------------------------------

STEADY-STATE ENGINE PERFORMANCE

Indicated-work model with friction and pumping subtracted explicitly, all as mean effective
pressures (MEP). Torque comes from BMEP, power comes from torque, so they can never disagree
and zero RPM never divides by zero. Full derivation: docs/ENGINE_MODEL.md

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")
local EngineGeometry = require("./EngineGeometry")
local EngineKnock = require("./EngineKnock")
local Interpolation = require("../../Utilities/Interpolation")

type EngineConfiguration = EngineTypes.EngineConfiguration
type OperatingPoint = EngineTypes.OperatingPoint
type PerformanceResult = EngineTypes.PerformanceResult

local SPECIFIC_GAS_CONSTANT_AIR = 287.05 -- J/(kg*K), dry air
local REVOLUTIONS_PER_CYCLE = 2 -- Four-stroke

local EnginePerformance = {}

local function IsFinite(value: number): boolean
    return value == value and value > -math.huge and value < math.huge
end

function EnginePerformance.ValidateOperatingPoint(point: OperatingPoint): (boolean, string?)
    if not IsFinite(point.Rpm) or point.Rpm < 0 then return false, "Rpm must be finite and not negative" end
    if not IsFinite(point.ManifoldPressure) or point.ManifoldPressure <= 0 then return false, "ManifoldPressure must be a positive absolute pressure" end
    if not IsFinite(point.AmbientPressure) or point.AmbientPressure <= 0 then return false, "AmbientPressure must be a positive absolute pressure" end
    if not IsFinite(point.IntakeTemperature) or point.IntakeTemperature <= 0 then return false, "IntakeTemperature must be above 0 K" end
    if not IsFinite(point.Lambda) or point.Lambda <= 0 then return false, "Lambda must be positive" end

    return true, nil
end

--[[
    Ideal residual gas fraction for a four-stroke without valve overlap:
    x_r = (1 / CR) * (p_exhaust / p_manifold)^(1 / gamma)
    At part throttle the manifold is far below exhaust pressure, so more burned gas stays in
    the cylinder, displacing fresh charge. The VE curve is measured at wide open throttle and
    already includes the WOT residual, so only the extra displacement below WOT is applied.
]]
local MAX_RESIDUAL_FRACTION = 0.9

function EnginePerformance.GetResidualFraction(compressionRatio: number, exhaustPressure: number, manifoldPressure: number, gamma: number): number
    local fraction = (1 / compressionRatio) * (exhaustPressure / manifoldPressure) ^ (1 / gamma)

    return math.min(fraction, MAX_RESIDUAL_FRACTION)
end

--[[
    Exhaust pressure seen by the cylinder. The backpressure curve is measured at wide open
    throttle; restriction loss scales with velocity squared, and exhaust mass flow scales
    roughly with manifold pressure, so part-load backpressure falls with (p_man / p_amb)^2.
]]
function EnginePerformance.GetExhaustPressure(config: EngineConfiguration, rpm: number, ambientPressure: number, manifoldPressure: number): number
    local backpressureCurve = config.ExhaustBackpressure
    if not backpressureCurve then return ambientPressure end

    local loadRatio = manifoldPressure / ambientPressure
    local backpressure = Interpolation.EvaluateCurve(backpressureCurve, rpm) * loadRatio * loadRatio

    return ambientPressure + math.max(backpressure, 0)
end

-- The WOT reference residual always uses ambient exhaust pressure, so a restrictive exhaust
-- lowers the trapped charge even at wide open throttle.
function EnginePerformance.GetPartLoadChargeFactor(config: EngineConfiguration, ambientPressure: number, manifoldPressure: number, exhaustPressure: number?): number
    local gamma = config.Combustion.Gamma
    local residual = EnginePerformance.GetResidualFraction(config.CompressionRatio, exhaustPressure or ambientPressure, manifoldPressure, gamma)
    local wotResidual = EnginePerformance.GetResidualFraction(config.CompressionRatio, ambientPressure, ambientPressure, gamma)

    return math.min((1 - residual) / (1 - wotResidual), 1)
end

-- rho = p / (R * T)
function EnginePerformance.GetAirDensity(pressure: number, temperature: number): number
    return pressure / (SPECIFIC_GAS_CONSTANT_AIR * temperature)
end

-- Ideal air-standard Otto efficiency: 1 - CR^(1 - gamma)
function EnginePerformance.GetOttoEfficiency(compressionRatio: number, gamma: number): number
    return 1 - compressionRatio ^ (1 - gamma)
end

-- FMEP = a + b * Up + c * Up^2 (Pa)
function EnginePerformance.GetFrictionMep(config: EngineConfiguration, meanPistonSpeed: number): number
    local friction = config.Friction

    return friction.Constant + friction.Linear * meanPistonSpeed + friction.Quadratic * meanPistonSpeed * meanPistonSpeed
end

-- T = MEP * Vd / (4 * pi) for a four-stroke; works for any MEP (brake, indicated, friction)
function EnginePerformance.GetTorqueFromMep(mep: number, displacement: number): number
    return mep * displacement / (2 * math.pi * REVOLUTIONS_PER_CYCLE)
end

function EnginePerformance.Evaluate(config: EngineConfiguration, point: OperatingPoint): PerformanceResult
    local ok, reason = EnginePerformance.ValidateOperatingPoint(point)
    if not ok then
        error(`Invalid operating point: {reason}`, 2)
    end

    local rpm = point.Rpm
    local displacement = EngineGeometry.GetDisplacement(config)
    local angularVelocity = rpm * 2 * math.pi / 60
    local meanPistonSpeed = EngineGeometry.GetMeanPistonSpeed(config.Stroke, rpm)

    --AIRFLOW--
    local volumetricEfficiency = Interpolation.EvaluateCurve(config.VolumetricEfficiency, rpm)
    local airDensity = EnginePerformance.GetAirDensity(point.ManifoldPressure, point.IntakeTemperature)
    local exhaustPressure = point.ExhaustPressure or EnginePerformance.GetExhaustPressure(config, rpm, point.AmbientPressure, point.ManifoldPressure)
    local chargeFactor = EnginePerformance.GetPartLoadChargeFactor(config, point.AmbientPressure, point.ManifoldPressure, exhaustPressure)
    local airMassPerCycle = volumetricEfficiency * chargeFactor * airDensity * displacement -- kg, whole engine
    local cyclesPerSecond = rpm / 60 / REVOLUTIONS_PER_CYCLE
    local airMassFlow = airMassPerCycle * cyclesPerSecond

    --FUEL--
    local fuel = config.Fuel
    local fuelCut = rpm > config.Limits.RevLimitRpm or point.CombustionEnabled == false
    local actualAfr = point.Lambda * fuel.StoichiometricAfr
    local fuelMassFlow = if fuelCut then 0 else airMassFlow / actualAfr

    --COMBUSTION--
    -- Work is based on the fuel the trapped air can burn (stoichiometric share), so extra rich fuel
    -- costs consumption, not power. The lambda curve captures the small gain slightly rich and the loss lean.
    local combustion = config.Combustion
    local ottoEfficiency = EnginePerformance.GetOttoEfficiency(config.CompressionRatio, combustion.Gamma)
    local lambdaFactor = Interpolation.EvaluateCurve(combustion.LambdaWorkFactor, point.Lambda)

    -- Spark: nil asks for MBT with knock ignored (the ideal reference). A commanded advance past the
    -- knock limit is pulled back to it by knock control, or fired anyway (knock) without it.
    local load = point.ManifoldPressure / point.AmbientPressure
    local mbtAdvance = EngineKnock.GetMbtAdvance(config, rpm, load)
    local knockLimitAdvance = EngineKnock.GetKnockLimitAdvance(config, rpm, load, point.Lambda, point.IntakeTemperature)
    local sparkAdvance = point.SparkAdvance or mbtAdvance
    local knockRetard = 0
    if point.SparkAdvance and point.KnockControl and sparkAdvance > knockLimitAdvance then
        knockRetard = sparkAdvance - knockLimitAdvance
        sparkAdvance = knockLimitAdvance
    end
    local knockIntensity = if point.SparkAdvance and not fuelCut then math.max(sparkAdvance - knockLimitAdvance, 0) else 0
    local sparkFactor = EngineKnock.GetSparkFactor(config, sparkAdvance, mbtAdvance)

    local indicatedEfficiency = ottoEfficiency * combustion.CycleEfficiencyFactor * lambdaFactor * sparkFactor * (point.IndicatedWorkFactor or 1)

    local indicatedWorkPerCycle = 0
    if not fuelCut then
        local burnableFuelPerCycle = airMassPerCycle / fuel.StoichiometricAfr
        indicatedWorkPerCycle = burnableFuelPerCycle * fuel.LowerHeatingValue * indicatedEfficiency
    end
    local indicatedMep = indicatedWorkPerCycle / displacement

    --LOSSES--
    local frictionMep = EnginePerformance.GetFrictionMep(config, meanPistonSpeed) * (point.FrictionFactor or 1)
    local pumpingMep = exhaustPressure - point.ManifoldPressure

    --OUTPUT--
    local brakeMep = indicatedMep - frictionMep - pumpingMep
    local torque = EnginePerformance.GetTorqueFromMep(brakeMep, displacement)
    local power = torque * angularVelocity

    local fuelPower = fuelMassFlow * fuel.LowerHeatingValue
    local brakeThermalEfficiency = if fuelPower > 0 then power / fuelPower else 0

    return {
        Rpm = rpm,
        ManifoldPressure = point.ManifoldPressure,
        AngularVelocity = angularVelocity,
        MeanPistonSpeed = meanPistonSpeed,

        VolumetricEfficiency = volumetricEfficiency,
        AirDensity = airDensity,
        AirMassFlow = airMassFlow,
        FuelMassFlow = fuelMassFlow,
        FuelCut = fuelCut,

        IndicatedEfficiency = if fuelCut then 0 else indicatedEfficiency,
        IndicatedMep = indicatedMep,
        FrictionMep = frictionMep,
        PumpingMep = pumpingMep,
        ExhaustPressure = exhaustPressure,
        BrakeMep = brakeMep,

        Torque = torque,
        Power = power,
        BrakeThermalEfficiency = brakeThermalEfficiency,

        Lambda = point.Lambda,
        MbtAdvance = mbtAdvance,
        KnockLimitAdvance = knockLimitAdvance,
        SparkAdvance = sparkAdvance,
        KnockRetard = knockRetard,
        KnockIntensity = knockIntensity,
    }
end

return EnginePerformance

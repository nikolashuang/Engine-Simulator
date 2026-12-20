--!strict

--[[----------------------------------------------------------------------------------------

TURBOCHARGER

Reduced-order turbo on one shaft (speed w, inertia J):

    compressor: work per kg  = sigma * U^2,  U = w * r (tip speed)
                pressure ratio PR = (1 + eta_c * sigma * U^2 / (cp * T1))^(gamma / (gamma - 1))
                outlet temp  T2 = T1 * (1 + (PR^((gamma - 1) / gamma) - 1) / eta_c)
                eta_c falls off quadratically either side of PeakFlow (corrected flow), floor MinEfficiency
    intercooler: T_charge = T2 - eps * (T2 - T_amb),  pressure loss k * mdot^2
    turbine:    exhaust flow passes a nozzle (TurbineArea) and the wastegate in parallel;
                p3 solves mdot_exh = (A_t + w_g * A_wg) * p3 * Psi(p4 / p3) / sqrt(R * T3)
                power = eta_t * mdot_turbine * cp_e * T3 * (1 - (p4 / p3)^((gamma_e - 1) / gamma_e))
    shaft:      d(J w^2 / 2)/dt = P_turbine - P_compressor - b * w^2

A small turbine nozzle spools early but chokes the engine with backpressure at high flow; a
large compressor is efficient at high flow but needs exhaust energy the engine only has at high
rpm. The wastegate holds boost at the ECU target once the turbine has more power than needed.

A supercharger (DriveRatio set) uses the same compressor, geared to the crank: w = ratio * w_crank,
so boost rises with engine speed and has no lag. There is no turbine or wastegate; the crank pays
the compressor and bearing power as a drag torque (P / w_crank). All part values are (estimate); see docs/ENGINE_MODEL.md.

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")
local EngineIntake = require("./EngineIntake")

type TurboModel = EngineTypes.TurboModel

local GAMMA_AIR = 1.4
local CP_AIR = 1005 -- J/(kg*K)
local CP_EXHAUST = 1150 -- J/(kg*K), hot burned gas (estimate)
local GAMMA_EXHAUST = 1.33
local REFERENCE_PRESSURE = 101325 -- Pa, for corrected flow
local REFERENCE_TEMPERATURE = 298.15 -- K
local AIR_EXPONENT = (GAMMA_AIR - 1) / GAMMA_AIR
local EXHAUST_EXPONENT = (GAMMA_EXHAUST - 1) / GAMMA_EXHAUST
local BISECTION_ITERATIONS = 40
local MAX_TURBINE_PRESSURE_RATIO = 6

local EngineTurbo = {}

EngineTurbo.IDLE_SHAFT_SPEED = 1000 -- rad/s the rotor coasts at, so it never divides by zero

-- mdot * sqrt(T / T_ref) / (p / p_ref)
function EngineTurbo.GetCorrectedFlow(massFlow: number, pressure: number, temperature: number): number
    return massFlow * math.sqrt(temperature / REFERENCE_TEMPERATURE) / (pressure / REFERENCE_PRESSURE)
end

function EngineTurbo.GetCompressorEfficiency(turbo: TurboModel, correctedFlow: number): number
    local span = turbo.ChokeFlow - turbo.PeakFlow
    local offset = (correctedFlow - turbo.PeakFlow) / span
    local efficiency = turbo.PeakEfficiency - (turbo.PeakEfficiency - turbo.MinEfficiency) * offset * offset

    return math.clamp(efficiency, turbo.MinEfficiency, turbo.PeakEfficiency)
end

function EngineTurbo.GetPressureRatio(turbo: TurboModel, shaftSpeed: number, efficiency: number, inletTemperature: number): number
    local tipSpeed = shaftSpeed * turbo.CompressorRadius
    local idealRise = efficiency * turbo.WorkFactor * tipSpeed * tipSpeed / (CP_AIR * inletTemperature)

    return (1 + idealRise) ^ (1 / AIR_EXPONENT)
end

-- Inverse of GetPressureRatio
function EngineTurbo.GetShaftSpeedForPressureRatio(turbo: TurboModel, pressureRatio: number, efficiency: number, inletTemperature: number): number
    local idealRise = math.max(pressureRatio, 1) ^ AIR_EXPONENT - 1
    local tipSpeedSquared = idealRise * CP_AIR * inletTemperature / (efficiency * turbo.WorkFactor)

    return math.sqrt(tipSpeedSquared) / turbo.CompressorRadius
end

function EngineTurbo.GetCompressorPower(turbo: TurboModel, massFlow: number, shaftSpeed: number): number
    local tipSpeed = shaftSpeed * turbo.CompressorRadius

    return math.max(massFlow, 0) * turbo.WorkFactor * tipSpeed * tipSpeed
end

function EngineTurbo.GetCompressorOutletTemperature(inletTemperature: number, pressureRatio: number, efficiency: number): number
    return inletTemperature * (1 + (math.max(pressureRatio, 1) ^ AIR_EXPONENT - 1) / efficiency)
end

function EngineTurbo.GetChargeTemperature(turbo: TurboModel, compressorOutletTemperature: number, ambientTemperature: number): number
    return compressorOutletTemperature - turbo.IntercoolerEffectiveness * (compressorOutletTemperature - ambientTemperature)
end

function EngineTurbo.GetIntercoolerLoss(turbo: TurboModel, massFlow: number): number
    return turbo.IntercoolerPressureLoss * massFlow * massFlow
end

-- Exhaust gas temperature at the turbine from the fuel energy left in it, capped
function EngineTurbo.GetExhaustTemperature(turbo: TurboModel, fuelPower: number, exhaustFlow: number, chargeTemperature: number): number
    if exhaustFlow <= 0 then return chargeTemperature end

    local rise = turbo.ExhaustEnergyFraction * fuelPower / (exhaustFlow * CP_EXHAUST)
    return math.min(chargeTemperature + rise, turbo.MaxExhaustTemperature)
end

-- Pressure before the turbine that passes exhaustFlow through the turbine and wastegate.
-- Returns p3 and the share of the flow that goes through the turbine.
function EngineTurbo.SolveTurbineInlet(turbo: TurboModel, exhaustFlow: number, exhaustTemperature: number, outletPressure: number, wastegateOpening: number): (number, number)
    local wastegateArea = math.clamp(wastegateOpening, 0, 1) * turbo.WastegateArea
    local totalArea = turbo.TurbineArea + wastegateArea
    local turbineShare = turbo.TurbineArea / totalArea
    if exhaustFlow <= 0 then return outletPressure, turbineShare end

    local low = outletPressure
    local high = outletPressure * MAX_TURBINE_PRESSURE_RATIO
    if EngineIntake.GetOrificeMassFlow(totalArea, high, exhaustTemperature, outletPressure) < exhaustFlow then
        return high, turbineShare
    end
    for _ = 1, BISECTION_ITERATIONS do
        local middle = (low + high) / 2
        if EngineIntake.GetOrificeMassFlow(totalArea, middle, exhaustTemperature, outletPressure) < exhaustFlow then
            low = middle
        else
            high = middle
        end
    end
    return (low + high) / 2, turbineShare
end

function EngineTurbo.GetTurbinePower(turbo: TurboModel, turbineFlow: number, exhaustTemperature: number, inletPressure: number, outletPressure: number): number
    if inletPressure <= outletPressure then return 0 end

    local expansion = 1 - (outletPressure / inletPressure) ^ EXHAUST_EXPONENT
    return turbo.TurbineEfficiency * turbineFlow * CP_EXHAUST * exhaustTemperature * expansion
end

function EngineTurbo.GetBearingLoss(turbo: TurboModel, shaftSpeed: number): number
    return turbo.BearingDrag * shaftSpeed * shaftSpeed
end

-- Impeller speed of a crank-driven supercharger
function EngineTurbo.GetDrivenShaftSpeed(turbo: TurboModel, crankSpeed: number): number
    local ratio = turbo.DriveRatio or 0
    return math.clamp(ratio * crankSpeed, EngineTurbo.IDLE_SHAFT_SPEED, turbo.MaxShaftSpeed)
end

-- Torque the crank spends turning a supercharger that moves massFlow
function EngineTurbo.GetDriveTorque(turbo: TurboModel, massFlow: number, crankSpeed: number): number
    if not turbo.DriveRatio or crankSpeed <= 0 then return 0 end

    local shaftSpeed = EngineTurbo.GetDrivenShaftSpeed(turbo, crankSpeed)
    local power = EngineTurbo.GetCompressorPower(turbo, massFlow, shaftSpeed) + EngineTurbo.GetBearingLoss(turbo, shaftSpeed)
    return power / crankSpeed
end

-- Advances the rotor by its energy, which stays stable at any speed
function EngineTurbo.StepShaft(turbo: TurboModel, shaftSpeed: number, netPower: number, dt: number): number
    local energy = 0.5 * turbo.RotorInertia * shaftSpeed * shaftSpeed + netPower * dt
    local minEnergy = 0.5 * turbo.RotorInertia * EngineTurbo.IDLE_SHAFT_SPEED * EngineTurbo.IDLE_SHAFT_SPEED
    local speed = math.sqrt(2 * math.max(energy, minEnergy) / turbo.RotorInertia)

    return math.min(speed, turbo.MaxShaftSpeed)
end

return EngineTurbo

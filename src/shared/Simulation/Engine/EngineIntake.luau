--!strict

--[[----------------------------------------------------------------------------------------

INTAKE: THROTTLE FLOW AND MANIFOLD FILLING

Mean-value manifold model. Air enters through the throttle plate (and idle bypass) as
compressible orifice flow, and leaves into the cylinders at the rate the engine pumps it.
The manifold pressure is whatever balances the two:

    dp/dt = (R * T / V) * (mdot_throttle - mdot_engine)

This is why throttle position sets manifold pressure, and manifold pressure (not the pedal)
sets torque. Full derivation: docs/ENGINE_MODEL.md

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")

type IntakeModel = EngineTypes.IntakeModel

local SPECIFIC_GAS_CONSTANT_AIR = 287.05 -- J/(kg*K)
local GAMMA_AIR = 1.4
local MIN_MANIFOLD_PRESSURE = 1000 -- Pa, numerical floor; a real manifold never gets near this

-- Pressure ratio below which the throttle flow is choked (sonic)
local CRITICAL_PRESSURE_RATIO = (2 / (GAMMA_AIR + 1)) ^ (GAMMA_AIR / (GAMMA_AIR - 1))
local CHOKED_FLOW_FUNCTION = math.sqrt(GAMMA_AIR) * (2 / (GAMMA_AIR + 1)) ^ ((GAMMA_AIR + 1) / (2 * (GAMMA_AIR - 1)))

local EngineIntake = {}

EngineIntake.MIN_MANIFOLD_PRESSURE = MIN_MANIFOLD_PRESSURE

-- Open area of a circular throttle plate in a round bore.
-- A = (pi/4) D^2 * (1 - cos(phi) / cos(phi0)), phi from phi0 (closed) to 90 deg (wide open)
function EngineIntake.GetThrottleArea(intake: IntakeModel, throttle: number): number
    local position = math.clamp(throttle, 0, 1)
    local closedAngle = intake.ThrottleClosedAngle
    local plateAngle = closedAngle + position * (math.pi / 2 - closedAngle)
    local boreArea = math.pi / 4 * intake.ThrottleDiameter * intake.ThrottleDiameter

    return boreArea * (1 - math.cos(plateAngle) / math.cos(closedAngle))
end

-- Compressible flow function Psi(pr) for an isentropic nozzle, pr = downstream / upstream pressure
function EngineIntake.GetFlowFunction(pressureRatio: number): number
    if pressureRatio >= 1 then return 0 end
    if pressureRatio <= CRITICAL_PRESSURE_RATIO then return CHOKED_FLOW_FUNCTION end

    local term = pressureRatio ^ (2 / GAMMA_AIR) - pressureRatio ^ ((GAMMA_AIR + 1) / GAMMA_AIR)

    return math.sqrt(2 * GAMMA_AIR / (GAMMA_AIR - 1) * math.max(term, 0))
end

-- mdot = Cd * A * p0 / sqrt(R * T0) * Psi(p / p0), kg/s. Reverse flow is not modelled (NA engine).
function EngineIntake.GetOrificeMassFlow(effectiveArea: number, upstreamPressure: number, upstreamTemperature: number, downstreamPressure: number): number
    if effectiveArea <= 0 then return 0 end

    local pressureRatio = downstreamPressure / upstreamPressure
    local flowFunction = EngineIntake.GetFlowFunction(pressureRatio)

    return effectiveArea * upstreamPressure / math.sqrt(SPECIFIC_GAS_CONSTANT_AIR * upstreamTemperature) * flowFunction
end

function EngineIntake.GetEffectiveInletArea(intake: IntakeModel, throttle: number, idleBypassFraction: number): number
    local plateArea = EngineIntake.GetThrottleArea(intake, throttle)
    local bypassArea = math.clamp(idleBypassFraction, 0, 1) * intake.IdleBypassMaxArea

    return intake.ThrottleDischargeCoefficient * (plateArea + bypassArea + intake.ThrottleLeakArea)
end

--[[
    Advances manifold pressure by dt with backward (implicit) Euler:
        p' = p + dt * k * (mdot_in(p') - c * p'),  k = R*T/V,  c = VE * Vd * N/120 / (R*T)
    Throttle inflow falls as p' rises and engine outflow rises with p', so the residual is
    strictly increasing and has exactly one root in [floor, ambient]. Bisection finds it.
    Implicit because the manifold time constant (~10-300 ms) can be close to dt at high RPM.
]]
local BISECTION_ITERATIONS = 32

function EngineIntake.StepManifoldPressure(intake: IntakeModel, manifoldPressure: number, inletArea: number, ambientPressure: number, intakeTemperature: number, pumpingCoefficient: number, dt: number): number
    local fillRate = SPECIFIC_GAS_CONSTANT_AIR * intakeTemperature / intake.ManifoldVolume

    local function Residual(nextPressure: number): number
        local inflow = EngineIntake.GetOrificeMassFlow(inletArea, ambientPressure, intakeTemperature, nextPressure)

        return nextPressure - manifoldPressure - dt * fillRate * (inflow - pumpingCoefficient * nextPressure)
    end

    local low = MIN_MANIFOLD_PRESSURE
    local high = ambientPressure
    if Residual(low) >= 0 then return low end
    if Residual(high) <= 0 then return high end

    for _ = 1, BISECTION_ITERATIONS do
        local middle = (low + high) / 2
        if Residual(middle) > 0 then
            high = middle
        else
            low = middle
        end
    end

    return (low + high) / 2
end

return EngineIntake

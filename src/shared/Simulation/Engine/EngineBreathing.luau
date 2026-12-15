--!strict

--[[----------------------------------------------------------------------------------------

ENGINE BREATHING

Derives the wide open throttle volumetric efficiency curve and the exhaust backpressure curve
from the parts, instead of typing them in. Three effects multiply:

    VE(N) = VE_cam(N) * f_valve(Z(N)) * r_intake(N)

VE_cam    cam timing sets where the engine breathes best and how wide the band is
f_valve   intake valve flow choking at high piston speed (Taylor's inlet Mach index)
r_intake  pressure lost in the filter and duct before the throttle

Exhaust backpressure is a loss coefficient on pipe velocity: dp = zeta * rho * v^2 / 2.
Full derivation and the meaning of each (calibration) value: docs/ENGINE_MODEL.md

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")
local EngineGeometry = require("./EngineGeometry")

type Curve = EngineTypes.Curve

export type BreathingInput = {
    Bore: number, -- m
    Stroke: number, -- m
    CylinderCount: number,

    CamDuration: number, -- crank degrees at 0.050 in
    CamLobeSeparation: number, -- crank degrees
    ValveLift: number, -- m

    IntakeValvesPerCylinder: number,
    IntakeValveDiameter: number, -- m
    ValveFlowCoefficient: number,

    IntakeDuctDiameter: number, -- m
    IntakeRunnerLength: number, -- m
    IntakeLossCoefficient: number,

    ExhaustPipeDiameter: number, -- m
    ExhaustLossCoefficient: number,

    -- Wave tuning beyond the baseline (tuned runners in a pressurised airbox, tuned 4-2-1 primaries):
    -- extra share of peak VE at the tuned speed; nil = untuned
    IntakeTuningGain: number?,
    ExhaustTuningGain: number?,
}

export type BreathingResult = {
    VolumetricEfficiency: Curve,
    ExhaustBackpressure: Curve,
    PeakRpm: number, -- Where the cam alone breathes best
}

local SPECIFIC_GAS_CONSTANT_AIR = 287.05

local EngineBreathing = {}

EngineBreathing.Defaults = table.freeze({
    START_RPM = 500,
    END_RPM = 9000,
    STEP_RPM = 500,

    AMBIENT_PRESSURE = 101325, -- Pa, curves are generated at standard conditions
    AMBIENT_TEMPERATURE = 298.15, -- K
    EXHAUST_TEMPERATURE = 1000, -- K (estimate) mean gas temperature in the exhaust pipe at WOT
    WOT_FUEL_RATIO = 1 / (0.88 * 14.7), -- kg fuel per kg air at the WOT mixture

    -- Cam model (calibration)
    BASE_VE = 0.55, -- Floor far from the cam's tuned speed
    PEAK_VE = 0.93, -- Best trapping with adequate lift
    REFERENCE_DURATION = 220, -- deg
    REFERENCE_PEAK_RPM = 4800, -- Peak breathing speed of the reference duration
    DURATION_PER_E_FOLD = 70, -- deg of duration that moves the peak by a factor of e
    REFERENCE_RUNNER_LENGTH = 0.40, -- m, runner length the reference peak RPM belongs to
    RUNNER_EXPONENT = 0.5, -- Wave theory gives tuned RPM ~ 1 / length; half of that effect is credited to runners, the rest to the cam
    BASE_BAND_WIDTH = 1.2, -- Width of the band in ln(RPM)
    BAND_WIDTH_PER_OVERLAP = 0.008, -- Narrowing per degree of overlap
    MIN_BAND_WIDTH = 0.6,
    FULL_LIFT_RATIO = 0.25, -- Lift / valve diameter where the curtain area stops limiting flow
    LIFT_EXPONENT = 0.3,

    -- Valve choking (calibration)
    SPEED_OF_SOUND = 346, -- m/s at intake temperature
    CHOKE_ONSET_INDEX = 0.5, -- Mach index where VE starts to fall
    CHOKE_WIDTH = 0.3,
})

local Defaults = EngineBreathing.Defaults

--CAM--

-- Valve overlap in crank degrees for a symmetric cam: duration - 2 * lobe separation
function EngineBreathing.GetOverlap(duration: number, lobeSeparation: number): number
    return duration - 2 * lobeSeparation
end

--[[
    Speed where the intake breathes best. Longer cam duration moves it up. Shorter intake runners
    move it up too: the pressure wave that rams charge into the cylinder returns sooner, so it
    lines up with intake valve closing at a higher RPM (tuned RPM ~ 1 / runner length).
]]
function EngineBreathing.GetCamPeakRpm(duration: number, runnerLength: number?): number
    local camPeak = Defaults.REFERENCE_PEAK_RPM * math.exp((duration - Defaults.REFERENCE_DURATION) / Defaults.DURATION_PER_E_FOLD)
    local length = runnerLength or Defaults.REFERENCE_RUNNER_LENGTH

    return camPeak * (Defaults.REFERENCE_RUNNER_LENGTH / length) ^ Defaults.RUNNER_EXPONENT
end

-- More overlap helps at the tuned speed and hurts away from it, so the band narrows
function EngineBreathing.GetBandWidth(duration: number, lobeSeparation: number): number
    local overlap = math.max(EngineBreathing.GetOverlap(duration, lobeSeparation), 0)

    return math.max(Defaults.BASE_BAND_WIDTH - Defaults.BAND_WIDTH_PER_OVERLAP * overlap, Defaults.MIN_BAND_WIDTH)
end

-- Below about a quarter of the valve diameter, the curtain area (pi * d * L) limits flow
function EngineBreathing.GetLiftFactor(valveLift: number, valveDiameter: number): number
    local ratio = valveLift / valveDiameter

    return math.min(1, ratio / Defaults.FULL_LIFT_RATIO) ^ Defaults.LIFT_EXPONENT
end

-- Log-normal band: VE_cam = base + (peak - base) * exp(-0.5 * (ln(N / Npeak) / width)^2)
-- Wave tuning raises the peak; it only helps inside the band, where the pressure waves line up
function EngineBreathing.GetCamVe(input: BreathingInput, rpm: number): number
    if rpm <= 0 then return Defaults.BASE_VE end

    local peakRpm = EngineBreathing.GetCamPeakRpm(input.CamDuration, input.IntakeRunnerLength)
    local width = EngineBreathing.GetBandWidth(input.CamDuration, input.CamLobeSeparation)
    local tuning = 1 + (input.IntakeTuningGain or 0) + (input.ExhaustTuningGain or 0)
    local peakVe = Defaults.PEAK_VE * EngineBreathing.GetLiftFactor(input.ValveLift, input.IntakeValveDiameter) * tuning
    local distance = math.log(rpm / peakRpm) / width

    return Defaults.BASE_VE + (peakVe - Defaults.BASE_VE) * math.exp(-0.5 * distance * distance)
end

--VALVE FLOW--

--[[
    Taylor's inlet Mach index: Z = (B / d)^2 * Up / (Ci * a)
    Several valves act as one valve of the same total area: d_eff = d * sqrt(n).
    VE falls off sharply once Z passes about 0.5 to 0.6.
]]
function EngineBreathing.GetInletMachIndex(input: BreathingInput, rpm: number): number
    local effectiveDiameter = input.IntakeValveDiameter * math.sqrt(input.IntakeValvesPerCylinder)
    local areaRatio = (input.Bore / effectiveDiameter) ^ 2
    local pistonSpeed = EngineGeometry.GetMeanPistonSpeed(input.Stroke, rpm)

    return areaRatio * pistonSpeed / (input.ValveFlowCoefficient * Defaults.SPEED_OF_SOUND)
end

function EngineBreathing.GetValveFlowFactor(machIndex: number): number
    local excess = math.max(0, machIndex - Defaults.CHOKE_ONSET_INDEX) / Defaults.CHOKE_WIDTH

    return 1 / (1 + excess * excess)
end

--RESTRICTIONS--

-- Mass flow through the engine at a given VE, referenced to ambient density (kg/s)
local function GetAirMassFlow(input: BreathingInput, volumetricEfficiency: number, rpm: number): number
    local density = Defaults.AMBIENT_PRESSURE / (SPECIFIC_GAS_CONSTANT_AIR * Defaults.AMBIENT_TEMPERATURE)
    local displacement = EngineGeometry.GetCylinderSweptVolume(input.Bore, input.Stroke) * input.CylinderCount

    return volumetricEfficiency * density * displacement * rpm / 120
end

local function GetDuctArea(diameter: number): number
    return math.pi / 4 * diameter * diameter
end

--[[
    Intake duct loss dp = zeta * mdot^2 / (2 * rho * A^2). Flow and density both scale with the
    pressure ratio r after the loss (isothermal), so dp = r * c with c evaluated at ambient, giving
    the closed form r = 1 / (1 + c / p_amb).
]]
function EngineBreathing.GetIntakePressureRatio(input: BreathingInput, volumetricEfficiency: number, rpm: number): number
    local massFlow = GetAirMassFlow(input, volumetricEfficiency, rpm)
    local density = Defaults.AMBIENT_PRESSURE / (SPECIFIC_GAS_CONSTANT_AIR * Defaults.AMBIENT_TEMPERATURE)
    local area = GetDuctArea(input.IntakeDuctDiameter)
    local lossAtAmbient = input.IntakeLossCoefficient * massFlow * massFlow / (2 * density * area * area)

    return 1 / (1 + lossAtAmbient / Defaults.AMBIENT_PRESSURE)
end

-- Exhaust dp = zeta * mdot^2 / (2 * rho_exh * A^2), with burned fuel added to the air flow
function EngineBreathing.GetExhaustBackpressure(input: BreathingInput, volumetricEfficiency: number, rpm: number): number
    local massFlow = GetAirMassFlow(input, volumetricEfficiency, rpm) * (1 + Defaults.WOT_FUEL_RATIO)
    local density = Defaults.AMBIENT_PRESSURE / (SPECIFIC_GAS_CONSTANT_AIR * Defaults.EXHAUST_TEMPERATURE)
    local area = GetDuctArea(input.ExhaustPipeDiameter)

    return input.ExhaustLossCoefficient * massFlow * massFlow / (2 * density * area * area)
end

--CURVES--

function EngineBreathing.GetVolumetricEfficiency(input: BreathingInput, rpm: number): number
    local camVe = EngineBreathing.GetCamVe(input, rpm)
    local valveFactor = EngineBreathing.GetValveFlowFactor(EngineBreathing.GetInletMachIndex(input, rpm))
    local unrestricted = camVe * valveFactor

    return unrestricted * EngineBreathing.GetIntakePressureRatio(input, unrestricted, rpm)
end

-- Curves run to END_RPM, or further when the engine can rev past it
function EngineBreathing.Derive(input: BreathingInput, minimumEndRpm: number?): BreathingResult
    local volumetricEfficiency: Curve = {}
    local backpressure: Curve = {}
    local endRpm = math.max(Defaults.END_RPM, math.ceil((minimumEndRpm or 0) / Defaults.STEP_RPM) * Defaults.STEP_RPM)

    for rpm = Defaults.START_RPM, endRpm, Defaults.STEP_RPM do
        local ve = EngineBreathing.GetVolumetricEfficiency(input, rpm)
        table.insert(volumetricEfficiency, { X = rpm, Y = ve })
        table.insert(backpressure, { X = rpm, Y = EngineBreathing.GetExhaustBackpressure(input, ve, rpm) })
    end

    return {
        VolumetricEfficiency = volumetricEfficiency,
        ExhaustBackpressure = backpressure,
        PeakRpm = EngineBreathing.GetCamPeakRpm(input.CamDuration, input.IntakeRunnerLength),
    }
end

return EngineBreathing

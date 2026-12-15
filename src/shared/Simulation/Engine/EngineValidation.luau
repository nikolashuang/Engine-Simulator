--!strict

-- Checks an EngineConfiguration before it is simulated.
-- Error   = the engine cannot be built or simulated as described.
-- Warning = it can run, but is outside the range the model or the hardware is comfortable with.

local EngineTypes = require("./EngineTypes")
local EngineCrank = require("./EngineCrank")
local EngineGeometry = require("./EngineGeometry")
local Interpolation = require("../../Utilities/Interpolation")

type EngineConfiguration = EngineTypes.EngineConfiguration
type ValidationIssue = EngineTypes.ValidationIssue
type ValidationResult = EngineTypes.ValidationResult
type ValidationSeverity = EngineTypes.ValidationSeverity

local MIN_CYLINDERS = 1
local MAX_CYLINDERS = 6 -- Inline layouts supported by the prototype

local MIN_PRACTICAL_COMPRESSION = 6
local MAX_NA_GASOLINE_COMPRESSION = 13.5 -- Above this, pump gasoline knock risk is high

local MIN_ROD_TO_STROKE = 1.4 -- Below this, piston side loads get severe

local MAX_NA_VOLUMETRIC_EFFICIENCY = 1.15 -- Strong tuned-intake engines reach roughly this
local MAX_VOLUMETRIC_EFFICIENCY = 1.3

local EngineValidation = {}

local function IsFinitePositive(value: number): boolean
    return value == value and value > 0 and value < math.huge
end

local function AddIssue(issues: { ValidationIssue }, severity: ValidationSeverity, code: string, field: string, message: string, suggestion: string?)
    table.insert(issues, {
        Code = code,
        Severity = severity,
        Field = field,
        Message = message,
        Suggestion = suggestion,
    })
end

local function ValidateGeometry(config: EngineConfiguration, issues: { ValidationIssue }): boolean
    local ok = true

    if config.Layout ~= "Inline" and config.Layout ~= "V" then
        AddIssue(issues, "Error", "UNSUPPORTED_LAYOUT", "Layout", `Layout "{config.Layout}" is not supported yet.`, "Use \"Inline\" or \"V\".")
        ok = false
    elseif config.Layout == "Inline" and config.BankAngle ~= 0 then
        AddIssue(issues, "Error", "INVALID_BANK_ANGLE", "BankAngle", "An inline engine has no bank angle.", "Set BankAngle to 0.")
        ok = false
    elseif config.Layout == "V" and not (config.BankAngle > 0 and config.BankAngle < 180) then
        AddIssue(issues, "Error", "INVALID_BANK_ANGLE", "BankAngle", "A V engine's bank angle must be between 0 and 180 degrees.")
        ok = false
    end

    if config.StrokesPerCycle ~= 4 then
        AddIssue(issues, "Error", "UNSUPPORTED_CYCLE", "StrokesPerCycle", "Only four-stroke engines are supported.", "Set StrokesPerCycle to 4.")
        ok = false
    end

    local count = config.CylinderCount
    if count ~= math.floor(count) or count < MIN_CYLINDERS or count > MAX_CYLINDERS then
        AddIssue(issues, "Error", "INVALID_CYLINDER_COUNT", "CylinderCount", `Cylinder count must be a whole number from {MIN_CYLINDERS} to {MAX_CYLINDERS}.`)
        ok = false
    end

    if #config.Cylinders ~= count then
        AddIssue(issues, "Error", "CYLINDER_PLACEMENT_MISMATCH", "Cylinders", `{#config.Cylinders} cylinders are placed for a {count}-cylinder engine.`)
        ok = false
    elseif not EngineCrank.SolveFiringAngles(config.Cylinders, config.Crank.FiringOrder) then
        AddIssue(issues, "Error", "FIRING_ORDER_IMPOSSIBLE", "Crank.FiringOrder", "No cam phasing fires the cylinders in this order within one cycle.", "List every cylinder once, starting with 1, in an order the crank allows.")
        ok = false
    end

    if not IsFinitePositive(config.Bore) then
        AddIssue(issues, "Error", "INVALID_BORE", "Bore", "Bore must be a positive length in meters.")
        ok = false
    end

    if not IsFinitePositive(config.Stroke) then
        AddIssue(issues, "Error", "INVALID_STROKE", "Stroke", "Stroke must be a positive length in meters.")
        ok = false
    end

    if not IsFinitePositive(config.ConRodLength) then
        AddIssue(issues, "Error", "INVALID_ROD_LENGTH", "ConRodLength", "Connecting rod length must be a positive length in meters.")
        ok = false
    end

    if not (config.CompressionRatio > 1 and config.CompressionRatio < math.huge) then
        AddIssue(issues, "Error", "INVALID_COMPRESSION_RATIO", "CompressionRatio", "Compression ratio must be greater than 1.")
        ok = false
    end

    if not ok then return false end

    -- Only meaningful once the basic numbers are sane
    if config.ConRodLength <= EngineGeometry.GetCrankRadius(config.Stroke) then
        AddIssue(issues, "Error", "ROD_SHORTER_THAN_CRANK_RADIUS", "ConRodLength", "Connecting rod is not longer than the crank radius, so the crank cannot rotate.", "Use a rod at least 1.5x the stroke.")
        return false
    end

    if EngineGeometry.GetRodToStrokeRatio(config) < MIN_ROD_TO_STROKE then
        AddIssue(issues, "Warning", "LOW_ROD_RATIO", "ConRodLength", `Rod-to-stroke ratio is below {MIN_ROD_TO_STROKE}; piston side loading and friction will be high.`, "Use a longer rod or a shorter stroke.")
    end

    if config.CompressionRatio < MIN_PRACTICAL_COMPRESSION then
        AddIssue(issues, "Warning", "LOW_COMPRESSION_RATIO", "CompressionRatio", `Compression ratio below {MIN_PRACTICAL_COMPRESSION}:1 gives poor efficiency for a naturally aspirated engine.`)
    elseif config.CompressionRatio > MAX_NA_GASOLINE_COMPRESSION then
        AddIssue(issues, "Warning", "HIGH_COMPRESSION_RATIO", "CompressionRatio", `Compression ratio above {MAX_NA_GASOLINE_COMPRESSION}:1 is likely to knock on pump gasoline.`, "Knock is not modelled yet; treat power figures as optimistic.")
    end

    return true
end

local function ValidateCurves(config: EngineConfiguration, issues: { ValidationIssue })
    if not Interpolation.IsCurveValid(config.VolumetricEfficiency) then
        AddIssue(issues, "Error", "INVALID_VE_CURVE", "VolumetricEfficiency", "Volumetric efficiency curve needs at least 2 points with strictly increasing RPM.")
    else
        local maxVe = 0
        for _, point in config.VolumetricEfficiency do
            if point.Y <= 0 or point.Y > MAX_VOLUMETRIC_EFFICIENCY then
                AddIssue(issues, "Error", "VE_OUT_OF_RANGE", "VolumetricEfficiency", `VE of {point.Y} at {point.X} RPM is outside 0 to {MAX_VOLUMETRIC_EFFICIENCY}.`)
            end
            maxVe = math.max(maxVe, point.Y)
        end

        if maxVe > MAX_NA_VOLUMETRIC_EFFICIENCY then
            AddIssue(issues, "Warning", "HIGH_VE", "VolumetricEfficiency", `Peak VE of {maxVe} is unusually high for a naturally aspirated engine.`)
        end

        local first = config.VolumetricEfficiency[1]
        local last = config.VolumetricEfficiency[#config.VolumetricEfficiency]
        if first.X > config.Limits.IdleRpm or last.X < config.Limits.RevLimitRpm then
            AddIssue(issues, "Warning", "VE_CURVE_DOES_NOT_COVER_RANGE", "VolumetricEfficiency", "VE curve does not cover idle to rev limit; its end values will be held flat outside its range.", "Add points at or beyond idle and the rev limit.")
        end
    end

    local backpressure = config.ExhaustBackpressure
    if backpressure then
        if not Interpolation.IsCurveValid(backpressure) then
            AddIssue(issues, "Error", "INVALID_BACKPRESSURE_CURVE", "ExhaustBackpressure", "Exhaust backpressure curve needs at least 2 points with strictly increasing RPM.")
        else
            for _, point in backpressure do
                if point.Y < 0 then
                    AddIssue(issues, "Error", "NEGATIVE_BACKPRESSURE", "ExhaustBackpressure", `Backpressure of {point.Y} Pa at {point.X} RPM is below ambient; an exhaust cannot pull a vacuum in this model.`)
                    break
                end
            end
        end
    end

    if not Interpolation.IsCurveValid(config.Combustion.LambdaWorkFactor) then
        AddIssue(issues, "Error", "INVALID_LAMBDA_CURVE", "Combustion.LambdaWorkFactor", "Lambda work factor curve needs at least 2 points with strictly increasing lambda.")
    end
end

local function ValidateModels(config: EngineConfiguration, issues: { ValidationIssue })
    local fuel = config.Fuel
    if not IsFinitePositive(fuel.StoichiometricAfr) then
        AddIssue(issues, "Error", "INVALID_FUEL_AFR", "Fuel.StoichiometricAfr", "Stoichiometric air-fuel ratio must be positive.")
    end
    if not IsFinitePositive(fuel.LowerHeatingValue) then
        AddIssue(issues, "Error", "INVALID_FUEL_LHV", "Fuel.LowerHeatingValue", "Fuel lower heating value must be positive (J/kg).")
    end

    local combustion = config.Combustion
    if not (combustion.Gamma > 1 and combustion.Gamma < 1.67) then
        AddIssue(issues, "Error", "INVALID_GAMMA", "Combustion.Gamma", "Gamma must be between 1 and 1.67.")
    end
    if not (combustion.CycleEfficiencyFactor > 0 and combustion.CycleEfficiencyFactor <= 1) then
        AddIssue(issues, "Error", "INVALID_CYCLE_FACTOR", "Combustion.CycleEfficiencyFactor", "Cycle efficiency factor must be in (0, 1].")
    end

    local friction = config.Friction
    if friction.Constant < 0 or friction.Linear < 0 or friction.Quadratic < 0 then
        AddIssue(issues, "Error", "NEGATIVE_FRICTION", "Friction", "Friction coefficients cannot be negative; friction never adds work.")
    end
end

local function ValidateLimits(config: EngineConfiguration, issues: { ValidationIssue })
    local limits = config.Limits

    if not (limits.IdleRpm > 0 and limits.IdleRpm < limits.RevLimitRpm) then
        AddIssue(issues, "Error", "INVALID_IDLE_RPM", "Limits.IdleRpm", "Idle RPM must be positive and below the rev limit.")
    end

    if limits.RecommendedMaxRpm > limits.MechanicalMaxRpm then
        AddIssue(issues, "Error", "RECOMMENDED_ABOVE_MECHANICAL", "Limits.RecommendedMaxRpm", "Recommended max RPM cannot exceed the mechanical max RPM.")
    end

    if limits.RevLimitRpm > limits.MechanicalMaxRpm then
        AddIssue(issues, "Warning", "REV_LIMIT_ABOVE_MECHANICAL", "Limits.RevLimitRpm", "Rev limit is above the mechanical max RPM; the engine is allowed to rev into damage.", "Lower the rev limit.")
    elseif limits.RevLimitRpm > limits.RecommendedMaxRpm then
        AddIssue(issues, "Info", "REV_LIMIT_ABOVE_RECOMMENDED", "Limits.RevLimitRpm", "Rev limit is above the recommended continuous RPM; fine for short bursts.")
    end

    if not IsFinitePositive(limits.MaxMeanPistonSpeed) then
        AddIssue(issues, "Error", "INVALID_PISTON_SPEED_LIMIT", "Limits.MaxMeanPistonSpeed", "Max mean piston speed must be positive (m/s).")
    elseif IsFinitePositive(config.Stroke) then
        local speedAtLimit = EngineGeometry.GetMeanPistonSpeed(config.Stroke, limits.RevLimitRpm)
        if speedAtLimit > limits.MaxMeanPistonSpeed then
            AddIssue(issues, "Warning", "PISTON_SPEED_AT_REV_LIMIT", "Limits.RevLimitRpm", string.format("Mean piston speed at the rev limit is %.1f m/s, above the %.1f m/s limit.", speedAtLimit, limits.MaxMeanPistonSpeed), "Shorten the stroke or lower the rev limit.")
        end
    end
end

local function ValidateDynamics(config: EngineConfiguration, issues: { ValidationIssue })
    local inertia = config.Inertia
    if inertia.Crankshaft < 0 or inertia.Flywheel < 0 or inertia.Accessories < 0 or inertia.ReciprocatingMass < 0 then
        AddIssue(issues, "Error", "NEGATIVE_INERTIA", "Inertia", "Inertia and reciprocating mass cannot be negative.")
    elseif inertia.Crankshaft + inertia.Flywheel + inertia.Accessories <= 0 then
        AddIssue(issues, "Error", "ZERO_INERTIA", "Inertia", "Rotating inertia must be above zero or the crank would accelerate infinitely fast.")
    end

    local intake = config.Intake
    if not IsFinitePositive(intake.ThrottleDiameter) or not IsFinitePositive(intake.ManifoldVolume) then
        AddIssue(issues, "Error", "INVALID_INTAKE", "Intake", "Throttle diameter and manifold volume must be positive.")
    end
    if not (intake.ThrottleClosedAngle >= 0 and intake.ThrottleClosedAngle < math.rad(30)) then
        AddIssue(issues, "Error", "INVALID_THROTTLE_ANGLE", "Intake.ThrottleClosedAngle", "Closed throttle plate angle must be between 0 and 30 degrees.")
    end
    if not (intake.ThrottleDischargeCoefficient > 0 and intake.ThrottleDischargeCoefficient <= 1) then
        AddIssue(issues, "Error", "INVALID_DISCHARGE_COEFFICIENT", "Intake.ThrottleDischargeCoefficient", "Discharge coefficient must be in (0, 1].")
    end
    if intake.ThrottleLeakArea < 0 or intake.IdleBypassMaxArea < 0 then
        AddIssue(issues, "Error", "NEGATIVE_INTAKE_AREA", "Intake", "Leak and bypass areas cannot be negative.")
    end

    local starter = config.Starter
    if starter.StallTorque < 0 or not IsFinitePositive(starter.NoLoadRpm) then
        AddIssue(issues, "Error", "INVALID_STARTER", "Starter", "Starter torque cannot be negative and no-load RPM must be positive.")
    end

    local control = config.Control
    if control.IdleProportionalGain < 0 or control.IdleIntegralGain < 0 then
        AddIssue(issues, "Error", "NEGATIVE_IDLE_GAIN", "Control", "Idle controller gains cannot be negative.")
    end
    if not (control.IdleBaseBypass >= 0 and control.IdleBaseBypass <= 1) then
        AddIssue(issues, "Error", "INVALID_IDLE_BYPASS", "Control.IdleBaseBypass", "Base idle bypass must be between 0 and 1.")
    end
    if not (control.MinFiringRpm > 0 and control.MinFiringRpm < config.Limits.IdleRpm) then
        AddIssue(issues, "Error", "INVALID_MIN_FIRING_RPM", "Control.MinFiringRpm", "Minimum firing RPM must be positive and below idle.")
    end
    if not (control.RevLimitHysteresisRpm >= 0 and control.RevLimitHysteresisRpm < config.Limits.RevLimitRpm) then
        AddIssue(issues, "Error", "INVALID_LIMITER_HYSTERESIS", "Control.RevLimitHysteresisRpm", "Rev limiter hysteresis must be between 0 and the rev limit.")
    end
    if starter.NoLoadRpm < control.MinFiringRpm then
        AddIssue(issues, "Warning", "STARTER_TOO_SLOW", "Starter.NoLoadRpm", "The starter cannot spin the engine up to its minimum firing RPM, so it will never start.")
    end
end

function EngineValidation.Validate(config: EngineConfiguration): ValidationResult
    local issues: { ValidationIssue } = {}

    ValidateGeometry(config, issues)
    ValidateCurves(config, issues)
    ValidateModels(config, issues)
    ValidateLimits(config, issues)
    ValidateDynamics(config, issues)

    local isValid = true
    for _, issue in issues do
        if issue.Severity == "Error" then
            isValid = false
            break
        end
    end

    return {
        IsValid = isValid,
        Issues = issues,
    }
end

function EngineValidation.HasIssue(result: ValidationResult, code: string): boolean
    for _, issue in result.Issues do
        if issue.Code == code then return true end
    end

    return false
end

return EngineValidation

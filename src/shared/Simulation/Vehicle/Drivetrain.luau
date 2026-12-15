--!strict

--[[----------------------------------------------------------------------------------------

DRIVETRAIN

Gearing checks, gear charts and the clutch's thermal lump. Pure functions on configuration
data; VehicleSimulator owns the state.

    overall ratio   G = gear ratio x final drive
    road speed      v = w_engine / G * r_wheel
    clutch heat     C * dT/dt = T_clutch * (w_engine - w_input) - h * (T - T_ambient)

]]------------------------------------------------------------------------------------------

local VehicleTypes = require("./VehicleTypes")

type VehicleConfiguration = VehicleTypes.VehicleConfiguration
type DrivetrainConfiguration = VehicleTypes.DrivetrainConfiguration
type DrivetrainIssue = VehicleTypes.DrivetrainIssue
type GearChartRow = VehicleTypes.GearChartRow

local RADIANS_PER_SECOND_PER_RPM = 2 * math.pi / 60

local Drivetrain = {}

Drivetrain.AMBIENT_TEMPERATURE = 298.15 -- K, matches the engine's fixed 25 C ambient
Drivetrain.MIN_GEARS = 1
Drivetrain.MAX_GEARS = 7
Drivetrain.MIN_GEAR_RATIO = 0.4
Drivetrain.MAX_GEAR_RATIO = 6.0
Drivetrain.MIN_FINAL_DRIVE = 1.5
Drivetrain.MAX_FINAL_DRIVE = 8.0
Drivetrain.MIN_GEAR_STEP = 1.03 -- Each gear must be at least 3% taller than the one below it
Drivetrain.WIDE_GEAR_STEP = 1.8 -- Wider than this drops the engine far out of its power band

--VALIDATION--

local function AddIssue(issues: { DrivetrainIssue }, severity: "Error" | "Warning", code: string, field: string, message: string)
    table.insert(issues, { Code = code, Severity = severity, Field = field, Message = message })
end

-- Physical checks on a gearset and final drive. Errors mean the gearbox cannot be built.
function Drivetrain.Validate(drivetrain: DrivetrainConfiguration): { DrivetrainIssue }
    local issues: { DrivetrainIssue } = {}
    local ratios = drivetrain.GearRatios

    if #ratios < Drivetrain.MIN_GEARS or #ratios > Drivetrain.MAX_GEARS then
        AddIssue(issues, "Error", "GEAR_COUNT", "GearRatios", `A gearbox needs {Drivetrain.MIN_GEARS} to {Drivetrain.MAX_GEARS} forward gears.`)
    end

    for gear, ratio in ratios do
        if not (ratio >= Drivetrain.MIN_GEAR_RATIO and ratio <= Drivetrain.MAX_GEAR_RATIO) then
            AddIssue(issues, "Error", "GEAR_RATIO_RANGE", "GearRatios", `Gear {gear} ratio {ratio} is outside {Drivetrain.MIN_GEAR_RATIO} to {Drivetrain.MAX_GEAR_RATIO}.`)
        end

        local lower = ratios[gear - 1]
        if lower and ratio > 0 then
            local step = lower / ratio
            if step < Drivetrain.MIN_GEAR_STEP then
                AddIssue(issues, "Error", "GEAR_ORDER", "GearRatios", `Gear {gear} must be at least {math.floor((Drivetrain.MIN_GEAR_STEP - 1) * 100 + 0.5)}% taller than gear {gear - 1}.`)
            elseif step > Drivetrain.WIDE_GEAR_STEP then
                AddIssue(issues, "Warning", "WIDE_GEAR_STEP", "GearRatios", `The step from gear {gear - 1} to {gear} drops engine speed by {math.floor((1 - 1 / step) * 100 + 0.5)}%.`)
            end
        end
    end

    local finalDrive = drivetrain.FinalDriveRatio
    if not (finalDrive >= Drivetrain.MIN_FINAL_DRIVE and finalDrive <= Drivetrain.MAX_FINAL_DRIVE) then
        AddIssue(issues, "Error", "FINAL_DRIVE_RANGE", "FinalDriveRatio", `Final drive {finalDrive} is outside {Drivetrain.MIN_FINAL_DRIVE} to {Drivetrain.MAX_FINAL_DRIVE}.`)
    end

    return issues
end

function Drivetrain.HasErrors(issues: { DrivetrainIssue }): boolean
    for _, issue in issues do
        if issue.Severity == "Error" then return true end
    end
    return false
end

-- Copy of a vehicle with new gearing; the original is not changed. nil keeps the current value.
function Drivetrain.WithGearing(vehicle: VehicleConfiguration, gearRatios: { number }?, finalDrive: number?): VehicleConfiguration
    local copy = table.clone(vehicle)
    local drivetrain = table.clone(vehicle.Drivetrain)
    drivetrain.GearRatios = table.clone(gearRatios or vehicle.Drivetrain.GearRatios)
    drivetrain.FinalDriveRatio = finalDrive or vehicle.Drivetrain.FinalDriveRatio
    copy.Drivetrain = drivetrain
    return copy
end

--GEAR CHART--

-- Road speed in each gear at an engine RPM, and where the next gear picks up after a shift at that RPM
function Drivetrain.GetGearChart(vehicle: VehicleConfiguration, rpm: number): { GearChartRow }
    local drivetrain = vehicle.Drivetrain
    local ratios = drivetrain.GearRatios
    local rows: { GearChartRow } = {}

    for gear, ratio in ratios do
        local overall = ratio * drivetrain.FinalDriveRatio
        local nextRatio = ratios[gear + 1]
        table.insert(rows, {
            Gear = gear,
            Ratio = ratio,
            OverallRatio = overall,
            SpeedAtRpm = rpm * RADIANS_PER_SECOND_PER_RPM / overall * vehicle.WheelRadius,
            RpmAfterUpshift = if nextRatio then rpm * nextRatio / ratio else nil,
        })
    end

    return rows
end

--CLUTCH HEAT--

-- Share of ClutchMaxTorque the facing still gives at a temperature
function Drivetrain.GetClutchFadeFactor(drivetrain: DrivetrainConfiguration, temperature: number): number
    local start = drivetrain.ClutchFadeStartTemperature
    if temperature <= start then return 1 end

    local fraction = math.clamp((temperature - start) / (drivetrain.ClutchFadeFullTemperature - start), 0, 1)
    return 1 - fraction * (1 - drivetrain.ClutchFadeMinFactor)
end

-- Implicit step of the clutch lump: unconditionally stable for any dt
function Drivetrain.StepClutchTemperature(drivetrain: DrivetrainConfiguration, temperature: number, slipPower: number, dt: number): number
    local capacity = drivetrain.ClutchHeatCapacity
    local cooling = drivetrain.ClutchCooling
    return (capacity * temperature + dt * (slipPower + cooling * Drivetrain.AMBIENT_TEMPERATURE)) / (capacity + dt * cooling)
end

return Drivetrain

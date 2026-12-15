--!strict

--[[----------------------------------------------------------------------------------------

VEHICLE BUILD

Builds a VehicleConfiguration from a VehicleAssembly (chassis, tyres, suspension, aero, gearing)
and the engine that goes in it, and grades the result like EngineAssembly does.

    mass          m = chassis + engine (parts + ancillaries) + tyres + suspension + aero + driver
    rear share    f_rear = sum(m_i * f_i) / m        (f_i = where each mass sits between the axles)
    wheels        I = chassis wheels + tyres
    aero          C_dA and lift areas = chassis + aero parts

]]------------------------------------------------------------------------------------------

local VehiclePartTypes = require("./VehiclePartTypes")
local VehicleTypes = require("./VehicleTypes")
local Drivetrain = require("./Drivetrain")
local EngineTypes = require("../Engine/EngineTypes")
local ComponentRegistry = require("../../Components/ComponentRegistry")
local VehiclePartConfig = require("../../Vehicle/VehiclePartConfig")
local GearingConfig = require("../../Vehicle/GearingConfig")
local AssemblyConfig = require("../../Engine/AssemblyConfig")

type VehicleAssembly = VehiclePartTypes.VehicleAssembly
type VehicleBuildResult = VehiclePartTypes.VehicleBuildResult
type VehicleIssue = VehiclePartTypes.VehicleIssue
type ChassisDefinition = VehiclePartTypes.ChassisDefinition
type TyreDefinition = VehiclePartTypes.TyreDefinition
type SuspensionDefinition = VehiclePartTypes.SuspensionDefinition
type AeroDefinition = VehiclePartTypes.AeroDefinition
type Outcome = EngineTypes.AssemblyOutcome

local OUTCOME_RANK: { [Outcome]: number } = {
    Compatible = 0,
    PoorPerformance = 1,
    Unreliable = 2,
    CannotAssemble = 3,
}

local VehicleBuild = {}

VehicleBuild.CATEGORIES = { "Chassis", "Tyres", "Suspension", "Aero" }

-- Id -> definition, built once from the catalogue (read-only)
local PARTS: { [string]: VehiclePartTypes.VehiclePartDefinition } = {}
for _, definition in VehiclePartConfig do
    assert(PARTS[definition.Id] == nil, `Duplicate vehicle part id {definition.Id}`)
    PARTS[definition.Id] = definition
end
table.freeze(PARTS)

function VehicleBuild.GetPart(id: string): VehiclePartTypes.VehiclePartDefinition?
    return PARTS[id]
end

-- Parts of a category that fit a vehicle kind, in catalogue order
function VehicleBuild.GetOptions(category: string, kind: VehicleTypes.VehicleKind?): { VehiclePartTypes.VehiclePartDefinition }
    local options = {}
    for _, definition in VehiclePartConfig do
        if definition.Category == category and (kind == nil or (definition :: any).Kind == kind) then
            table.insert(options, definition)
        end
    end
    return options
end

--ENGINE MASS--

-- Engine parts that have a mass (kg); cams, intake and exhaust are counted in the chassis' ancillary mass
function VehicleBuild.GetEngineMass(assembly: EngineTypes.EngineAssembly, registry: ComponentRegistry.Registry?): number?
    local parts = registry or ComponentRegistry.Default
    local block = ComponentRegistry.GetBlock(parts, assembly.Parts.Block)
    local crank = ComponentRegistry.GetCrankshaft(parts, assembly.Parts.Crankshaft)
    local pistons = ComponentRegistry.GetPistons(parts, assembly.Parts.Pistons)
    local rods = ComponentRegistry.GetConnectingRods(parts, assembly.Parts.ConnectingRods)
    local head = ComponentRegistry.GetCylinderHead(parts, assembly.Parts.CylinderHead)
    local flywheel = ComponentRegistry.GetFlywheel(parts, assembly.Parts.Flywheel)
    if not (block and crank and pistons and rods and head and flywheel) then return nil end

    local mass = block.Mass + crank.Mass + head.Mass + flywheel.Mass + block.CylinderCount * (pistons.Mass + rods.Mass)
    local turboId = assembly.Parts.Turbo
    if turboId then
        local turbo = ComponentRegistry.GetTurbo(parts, turboId)
        if not turbo then return nil end
        mass += turbo.Mass
    end
    return mass
end

--BUILD--

local function FindOption(list: { any }, id: string): any?
    for _, option in list do
        if option.Id == id then return option end
    end
    return nil
end

-- engine nil = the hand-written reference engine, weighed as the stock parts it matches
function VehicleBuild.Build(assembly: VehicleAssembly, engine: EngineTypes.EngineAssembly?, registry: ComponentRegistry.Registry?): VehicleBuildResult
    local issues: { VehicleIssue } = {}
    local function Add(outcome: Outcome, code: string, message: string)
        table.insert(issues, { Code = code, Outcome = outcome, Message = message })
    end

    local function Get(category: string): any?
        local id = (assembly.Parts :: any)[category]
        local definition = if type(id) == "string" then PARTS[id] else nil
        if not definition then
            Add("CannotAssemble", "UNKNOWN_PART", `No {category} part "{tostring(id)}".`)
            return nil
        end
        if definition.Category ~= category then
            Add("CannotAssemble", "WRONG_CATEGORY", `{definition.Name} is not a {category} part.`)
            return nil
        end
        return definition
    end

    local chassis: ChassisDefinition? = Get("Chassis")
    local tyres: TyreDefinition? = Get("Tyres")
    local suspension: SuspensionDefinition? = Get("Suspension")
    local aero: AeroDefinition? = Get("Aero")

    local function Fits(part: any)
        if chassis and part and part.Kind ~= chassis.Kind then
            Add("CannotAssemble", "PART_DOES_NOT_FIT_CHASSIS", `{part.Name} is for a {string.lower(part.Kind)}, not the {chassis.Name}.`)
        end
    end
    Fits(tyres)
    Fits(suspension)
    Fits(aero)

    -- Engine: mounts and weight
    local engineAssembly = engine or AssemblyConfig.Presets.Stock
    local engineMass: number? = nil
    if chassis then
        local parts = registry or ComponentRegistry.Default
        local head = ComponentRegistry.GetCylinderHead(parts, engineAssembly.Parts.CylinderHead)
        local partsMass = VehicleBuild.GetEngineMass(engineAssembly, parts)
        if not head or not partsMass then
            Add("CannotAssemble", "ENGINE_INCOMPLETE", "The engine is missing parts, so it cannot be fitted.")
        else
            engineMass = partsMass + chassis.AncillaryMass
            if not table.find(chassis.EngineMounts, head.Interface) then
                Add("CannotAssemble", "ENGINE_DOES_NOT_FIT", `The {chassis.Name} has no mounts for a {head.Interface} engine.`)
            elseif (engineMass :: number) > chassis.MaxEngineMass then
                Add("CannotAssemble", "ENGINE_TOO_HEAVY", string.format("The engine weighs %.0f kg; the %s takes at most %.0f kg.", engineMass :: number, chassis.Name, chassis.MaxEngineMass))
            end
        end
    end

    -- Gearing
    local gearRatios: { number }? = nil
    local finalDrive: number? = nil
    if chassis then
        local options = GearingConfig.ForKind(chassis.Kind)
        local gearset = FindOption(options.Gearsets, assembly.GearsetId)
        local finalOption = FindOption(options.FinalDrives, assembly.FinalDriveId)
        if not gearset then Add("CannotAssemble", "UNKNOWN_GEARSET", `Gearset "{assembly.GearsetId}" does not fit the {chassis.Name}.`) end
        if not finalOption then Add("CannotAssemble", "UNKNOWN_FINAL_DRIVE", `Final drive "{assembly.FinalDriveId}" does not fit the {chassis.Name}.`) end
        if gearset and finalOption then
            gearRatios = gearset.GearRatios
            finalDrive = finalOption.Ratio
        end
    end

    local outcome: Outcome = "Compatible"
    local function Worst(): Outcome
        for _, issue in issues do
            if OUTCOME_RANK[issue.Outcome] > OUTCOME_RANK[outcome] then outcome = issue.Outcome end
        end
        return outcome
    end

    if Worst() == "CannotAssemble" or not (chassis and tyres and suspension and aero and engineMass and gearRatios and finalDrive) then
        return { Outcome = "CannotAssemble", Issues = issues, Derived = nil, Vehicle = nil }
    end

    -- Mass and where it sits
    local masses = {
        { chassis.Mass, chassis.MassRearFraction },
        { engineMass, chassis.EngineRearFraction },
        { chassis.DriverMass, chassis.DriverRearFraction },
        { tyres.Mass, 0.5 },
        { suspension.Mass, 0.5 },
        { aero.Mass, if aero.LiftRearChange < aero.LiftFrontChange then 0.9 else 0.5 },
    }
    local totalMass, rearMoment = 0, 0
    for _, entry in masses do
        totalMass += entry[1]
        rearMoment += entry[1] * entry[2]
    end
    local rearFraction = rearMoment / totalMass
    local cgHeight = chassis.CgHeight + suspension.CgHeightChange
    local dragArea = chassis.DragArea + aero.DragAreaChange
    local liftRear = chassis.LiftAreaRear + aero.LiftRearChange

    local clutch = chassis.Clutch
    local drivetrain: VehicleTypes.DrivetrainConfiguration = {
        GearRatios = table.clone(gearRatios),
        FinalDriveRatio = finalDrive,
        Efficiency = chassis.DrivetrainEfficiency,
        ClutchMaxTorque = clutch.MaxTorque,
        ClutchEngageStartRpm = clutch.EngageStartRpm,
        ClutchEngageFullRpm = clutch.EngageFullRpm,
        ClutchReleaseRpm = clutch.ReleaseRpm,
        ShiftTime = clutch.ShiftTime,
        RevMatchDownshifts = clutch.RevMatchDownshifts,
        RevMatchMaxTime = clutch.RevMatchMaxTime,
        ClutchHeatCapacity = clutch.HeatCapacity,
        ClutchCooling = clutch.Cooling,
        ClutchFadeStartTemperature = clutch.FadeStartTemperature,
        ClutchFadeFullTemperature = clutch.FadeFullTemperature,
        ClutchFadeMinFactor = clutch.FadeMinFactor,
    }
    for _, issue in Drivetrain.Validate(drivetrain) do
        Add(if issue.Severity == "Error" then "CannotAssemble" else "PoorPerformance", issue.Code, issue.Message)
    end

    -- Downforce on an axle that is not driven costs drag without adding drive grip
    if chassis.DrivenAxle == "Front" and aero.LiftRearChange < -0.1 then
        Add("PoorPerformance", "DOWNFORCE_ON_UNDRIVEN_AXLE", `The {aero.Name} pushes down the rear, but this chassis drives the front wheels.`)
    end
    if chassis.Kind == "Car" and tyres.Id == "TYRE_CAR_DRAG" and chassis.DrivenAxle == "Front" and suspension.CgHeightChange > 0 then
        Add("Compatible", "DRAG_SETUP_ON_FRONT_DRIVE", "Raising a front-drive car moves more weight off the driven wheels under acceleration.")
    end

    if Worst() == "CannotAssemble" then
        return { Outcome = "CannotAssemble", Issues = issues, Derived = nil, Vehicle = nil }
    end

    local vehicle: VehicleTypes.VehicleConfiguration = {
        Name = assembly.Name,
        Kind = chassis.Kind,
        Mass = totalMass,
        WheelRadius = chassis.WheelRadius,
        WheelInertia = chassis.WheelInertia + tyres.Inertia,
        DragArea = dragArea,
        RollingResistance = tyres.RollingResistance,
        Wheelbase = chassis.Wheelbase,
        CgHeight = cgHeight,
        StaticRearFraction = rearFraction,
        DrivenAxle = chassis.DrivenAxle,
        TireFriction = tyres.Friction,
        TireSlipPeak = tyres.SlipPeak,
        TireSlidingFactor = tyres.SlidingFactor,
        LiftAreaFront = chassis.LiftAreaFront + aero.LiftFrontChange,
        LiftAreaRear = liftRear,
        Brakes = table.clone(chassis.Brakes),
        RadiatorConductance = chassis.RadiatorConductance,
        Drivetrain = drivetrain,
    }

    return {
        Outcome = outcome,
        Issues = issues,
        Derived = {
            EngineMass = engineMass,
            TotalMass = totalMass,
            RearFraction = rearFraction,
            CgHeight = cgHeight,
            DragArea = dragArea,
        },
        Vehicle = vehicle,
    }
end

-- Copy with one part changed; the original is not modified
function VehicleBuild.ReplacePart(assembly: VehicleAssembly, category: string, id: string): VehicleAssembly
    local copy = table.clone(assembly)
    copy.Parts = table.clone(assembly.Parts)
    ;(copy.Parts :: any)[category] = id
    return copy
end

function VehicleBuild.WithGearing(assembly: VehicleAssembly, gearsetId: string?, finalDriveId: string?): VehicleAssembly
    local copy = table.clone(assembly)
    copy.Parts = table.clone(assembly.Parts)
    copy.GearsetId = gearsetId or assembly.GearsetId
    copy.FinalDriveId = finalDriveId or assembly.FinalDriveId
    return copy
end

function VehicleBuild.HasIssue(result: VehicleBuildResult, code: string): boolean
    for _, issue in result.Issues do
        if issue.Code == code then return true end
    end
    return false
end

return VehicleBuild

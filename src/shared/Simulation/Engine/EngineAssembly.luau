--!strict

--[[----------------------------------------------------------------------------------------

ENGINE ASSEMBLY

Turns a set of parts into an EngineConfiguration. Nothing about the engine is typed in:
bore comes from the pistons, stroke from the crank, compression ratio from the chamber,
gasket, deck height and piston crown, breathing from the head, cam, intake and exhaust,
limits from the weakest rotating part. Results are graded:

    CannotAssemble   parts physically do not go together; no config is produced
    Unreliable       it runs, but something will break or is being run past its rating
    PoorPerformance  it runs, but the combination wastes potential
    Compatible       no issues

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")
local EngineGeometry = require("./EngineGeometry")
local EngineValidation = require("./EngineValidation")
local EngineBreathing = require("./EngineBreathing")
local EngineEcu = require("./EngineEcu")
local EngineCrank = require("./EngineCrank")
local ComponentTypes = require("../../Components/ComponentTypes")
local ComponentRegistry = require("../../Components/ComponentRegistry")
local AssemblyConfig = require("../../Engine/AssemblyConfig")
local FuelConfig = require("../../Engine/FuelConfig")

type EngineConfiguration = EngineTypes.EngineConfiguration
type EngineAssembly = EngineTypes.EngineAssembly
type AssemblyOutcome = EngineTypes.AssemblyOutcome
type AssemblyIssue = EngineTypes.AssemblyIssue
type AssemblyDerived = EngineTypes.AssemblyDerived
type AssemblyResult = EngineTypes.AssemblyResult
type Registry = ComponentRegistry.Registry
type EcuTune = EngineTypes.EcuTune
type FuelDefinition = EngineTypes.FuelDefinition

local DIAMETER_TOLERANCE = 1e-6 -- m, fits are exact-size in this model
local MIN_PISTON_TO_HEAD = 0.0007 -- m (estimate) below this, rod stretch at high RPM can touch the head
local HEAD_FLOW_LIMIT_INDEX = 0.65 -- (estimate) Mach index past which the head clearly chokes
local ROTATING_ROD_FRACTION = 2 / 3 -- Big-end share of rod mass, treated as rotating
local RECIPROCATING_ROD_FRACTION = 1 / 3

local OUTCOME_RANK: { [AssemblyOutcome]: number } = {
    Compatible = 0,
    PoorPerformance = 1,
    Unreliable = 2,
    CannotAssemble = 3,
}

-- EngineValidation warnings that cost performance rather than reliability
local PERFORMANCE_WARNINGS: { [string]: boolean } = {
    LOW_COMPRESSION_RATIO = true,
    VE_CURVE_DOES_NOT_COVER_RANGE = true,
}

-- Covered by the assembly's own issue, which can name the part responsible
local REPLACED_VALIDATION_CODES: { [string]: boolean } = {
    REV_LIMIT_ABOVE_MECHANICAL = true,
}

local EngineAssembly = {}

EngineAssembly.MAX_SPARK_OFFSET = 10 -- deg either way from the base map
EngineAssembly.WOT_LAMBDA_MIN = 0.75
EngineAssembly.WOT_LAMBDA_MAX = 1.05

local function AddIssue(issues: { AssemblyIssue }, outcome: AssemblyOutcome, code: string, field: string, message: string, suggestion: string?)
    table.insert(issues, {
        Code = code,
        Outcome = outcome,
        Field = field,
        Message = message,
        Suggestion = suggestion,
    })
end

function EngineAssembly.GetWorstOutcome(issues: { AssemblyIssue }): AssemblyOutcome
    local worst: AssemblyOutcome = "Compatible"
    for _, issue in issues do
        if OUTCOME_RANK[issue.Outcome] > OUTCOME_RANK[worst] then
            worst = issue.Outcome
        end
    end

    return worst
end

function EngineAssembly.HasIssue(result: AssemblyResult, code: string): boolean
    for _, issue in result.Issues do
        if issue.Code == code then return true end
    end

    return false
end

local function Millimetres(metres: number): string
    return string.format("%.1f mm", metres * 1000)
end

--PARTS--

type ResolvedParts = {
    Block: ComponentTypes.BlockDefinition,
    Crankshaft: ComponentTypes.CrankshaftDefinition,
    Pistons: ComponentTypes.PistonDefinition,
    ConnectingRods: ComponentTypes.ConnectingRodDefinition,
    CylinderHead: ComponentTypes.CylinderHeadDefinition,
    Camshaft: ComponentTypes.CamshaftDefinition,
    Intake: ComponentTypes.IntakeDefinition,
    Exhaust: ComponentTypes.ExhaustDefinition,
    Flywheel: ComponentTypes.FlywheelDefinition,
    Turbo: ComponentTypes.TurboDefinition?,
}

local function ResolveParts(registry: Registry, assembly: EngineAssembly, issues: { AssemblyIssue }): ResolvedParts?
    local resolved: { [string]: any } = {}
    local complete = true

    for _, category in ComponentRegistry.CATEGORIES do
        local id = (assembly.Parts :: any)[category]
        local definition = if type(id) == "string" then ComponentRegistry.Get(registry, id) else nil
        local field = `Parts.{category}`

        if id == nil and ComponentRegistry.OPTIONAL_CATEGORIES[category] then
            continue
        elseif id == nil then
            AddIssue(issues, "CannotAssemble", "MISSING_PART", field, `No {category} is fitted.`)
            complete = false
        elseif not definition or (definition :: any).Category ~= category then
            AddIssue(issues, "CannotAssemble", "UNKNOWN_PART", field, `"{tostring(id)}" is not a {category} part.`)
            complete = false
        else
            resolved[category] = definition
        end
    end

    if not complete then return nil end

    return (resolved :: any) :: ResolvedParts
end

--FIT--

local function SameSize(a: number, b: number): boolean
    return math.abs(a - b) <= DIAMETER_TOLERANCE
end

-- Physical interference and interface checks. Returns false if the engine cannot be put together.
local function CheckFit(parts: ResolvedParts, issues: { AssemblyIssue }): boolean
    local block, crank, pistons, rods, head, cam = parts.Block, parts.Crankshaft, parts.Pistons, parts.ConnectingRods, parts.CylinderHead, parts.Camshaft
    local startCount = #issues

    if head.Interface ~= block.HeadInterface then
        AddIssue(issues, "CannotAssemble", "HEAD_DOES_NOT_FIT_BLOCK", "Parts.CylinderHead", `{head.Name} does not bolt to {block.Name}.`, "Choose a head made for this block.")
    end

    local turbo = parts.Turbo
    if turbo and turbo.Interface ~= head.Interface then
        AddIssue(issues, "CannotAssemble", "TURBO_DOES_NOT_FIT_HEAD", "Parts.Turbo", `{turbo.Name} does not bolt to {head.Name}.`, "Choose a turbo kit made for this head.")
    end

    if pistons.Bore < block.BoreMin - DIAMETER_TOLERANCE or pistons.Bore > block.BoreMax + DIAMETER_TOLERANCE then
        AddIssue(issues, "CannotAssemble", "BORE_OUTSIDE_BLOCK_RANGE", "Parts.Pistons", `{Millimetres(pistons.Bore)} pistons need a bore this block cannot be machined to ({Millimetres(block.BoreMin)} to {Millimetres(block.BoreMax)}).`, "Choose pistons within the block's bore range.")
    end

    if pistons.Bore < head.MinBore - DIAMETER_TOLERANCE then
        AddIssue(issues, "CannotAssemble", "VALVES_HIT_CYLINDER_WALL", "Parts.CylinderHead", `{head.Name} needs at least a {Millimetres(head.MinBore)} bore for its valves to open.`, "Use a larger bore or a head with smaller valves.")
    end

    if crank.Stroke > block.MaxStroke + DIAMETER_TOLERANCE then
        AddIssue(issues, "CannotAssemble", "STROKE_TOO_LONG_FOR_BLOCK", "Parts.Crankshaft", `{Millimetres(crank.Stroke)} stroke hits this block; it clears up to {Millimetres(block.MaxStroke)}.`, "Use a shorter stroke crank or a block with more clearance.")
    end

    if not SameSize(rods.BigEndDiameter, crank.RodJournalDiameter) then
        AddIssue(issues, "CannotAssemble", "ROD_DOES_NOT_FIT_CRANK", "Parts.ConnectingRods", `Rod big end is {Millimetres(rods.BigEndDiameter)} but the crank journal is {Millimetres(crank.RodJournalDiameter)}.`)
    end

    if not SameSize(rods.SmallEndDiameter, pistons.PinDiameter) then
        AddIssue(issues, "CannotAssemble", "ROD_DOES_NOT_FIT_PISTON", "Parts.ConnectingRods", `Rod small end is {Millimetres(rods.SmallEndDiameter)} but the piston pin is {Millimetres(pistons.PinDiameter)}.`)
    end

    if cam.ValveLift > pistons.MaxValveLift + DIAMETER_TOLERANCE then
        AddIssue(issues, "CannotAssemble", "VALVE_HITS_PISTON", "Parts.Camshaft", `{Millimetres(cam.ValveLift)} valve lift is more than the {Millimetres(pistons.MaxValveLift)} the piston valve reliefs allow.`, "Use pistons with deeper valve reliefs or a milder cam.")
    end

    local cylinderCount = block.CylinderCount
    if #crank.PinAngles ~= cylinderCount then
        AddIssue(issues, "CannotAssemble", "CRANK_DOES_NOT_FIT_BLOCK", "Parts.Crankshaft", `{crank.Name} has {#crank.PinAngles} throws for a {cylinderCount}-cylinder block.`, "Choose a crank made for this block.")
    elseif #block.CylinderBanks ~= cylinderCount or #block.CylinderOffsets ~= cylinderCount then
        AddIssue(issues, "CannotAssemble", "BLOCK_LAYOUT_INCOMPLETE", "Parts.Block", `{block.Name} does not place all {cylinderCount} cylinders.`)
    elseif not EngineCrank.SolveFiringAngles(EngineAssembly.GetCylinders(parts), crank.FiringOrder) then
        AddIssue(issues, "CannotAssemble", "FIRING_ORDER_IMPOSSIBLE", "Parts.Crankshaft", `No cam phasing fires {block.Name} in the order {table.concat(crank.FiringOrder, "-")} with {crank.Name}.`, "Choose a crank made for this block.")
    end

    if rods.Length <= crank.Stroke / 2 then
        AddIssue(issues, "CannotAssemble", "ROD_SHORTER_THAN_CRANK_RADIUS", "Parts.ConnectingRods", "Rod is not longer than the crank radius, so the crank cannot turn.")
    end

    return #issues == startCount
end

--DERIVATION--

-- Each cylinder's axis and offset from the block, pin angle from the crank
function EngineAssembly.GetCylinders(parts: ResolvedParts): { EngineTypes.CylinderPlacement }
    local block = parts.Block
    return EngineCrank.Place(block.BankAngle, block.CylinderBanks, block.CylinderOffsets, parts.Crankshaft.PinAngles)
end

-- Deck clearance = deck height - (crank radius + rod length + compression height); positive = below the deck
function EngineAssembly.GetDeckClearance(parts: ResolvedParts): number
    local crankRadius = EngineGeometry.GetCrankRadius(parts.Crankshaft.Stroke)

    return parts.Block.DeckHeight - (crankRadius + parts.ConnectingRods.Length + parts.Pistons.CompressionHeight)
end

-- Vc = chamber + gasket + deck + crown, per cylinder. Gasket and deck use the bore area.
function EngineAssembly.GetClearanceVolume(parts: ResolvedParts): number
    local pistonArea = EngineGeometry.GetPistonArea(parts.Pistons.Bore)
    local head = parts.CylinderHead

    return head.ChamberVolume
        + pistonArea * head.GasketThickness
        + pistonArea * EngineAssembly.GetDeckClearance(parts)
        + parts.Pistons.CrownVolume
end

function EngineAssembly.GetReciprocatingMass(parts: ResolvedParts): number
    return parts.Pistons.Mass + parts.ConnectingRods.Mass * RECIPROCATING_ROD_FRACTION
end

--[[
    Peak rod tension at TDC on the exhaust stroke: F = m_rec * r * w^2 * (1 + r / L).
    Solved for the speed where F reaches the rod's rated load.
]]
function EngineAssembly.GetRodLoadLimitRpm(parts: ResolvedParts): number
    local crankRadius = EngineGeometry.GetCrankRadius(parts.Crankshaft.Stroke)
    local rods = parts.ConnectingRods
    local factor = EngineAssembly.GetReciprocatingMass(parts) * crankRadius * (1 + crankRadius / rods.Length)
    local angularVelocity = math.sqrt(rods.MaxTensileLoad / factor)

    return angularVelocity * 60 / (2 * math.pi)
end

local function GetMechanicalLimit(parts: ResolvedParts): (number, string)
    local candidates = {
        { Rpm = parts.Crankshaft.MaxRpm, Name = parts.Crankshaft.Name },
        { Rpm = parts.Flywheel.MaxRpm, Name = parts.Flywheel.Name },
        { Rpm = parts.Camshaft.MaxValveRpm, Name = `{parts.Camshaft.Name} (valve float)` },
        { Rpm = EngineAssembly.GetRodLoadLimitRpm(parts), Name = `{parts.ConnectingRods.Name} (rod load)` },
    }

    local lowest = candidates[1]
    for _, candidate in candidates do
        if candidate.Rpm < lowest.Rpm then
            lowest = candidate
        end
    end

    return lowest.Rpm, lowest.Name
end

local function GetBreathingInput(parts: ResolvedParts): EngineBreathing.BreathingInput
    local head, cam = parts.CylinderHead, parts.Camshaft

    return {
        Bore = parts.Pistons.Bore,
        Stroke = parts.Crankshaft.Stroke,
        CylinderCount = parts.Block.CylinderCount,

        CamDuration = cam.Duration,
        CamLobeSeparation = cam.LobeSeparation,
        ValveLift = cam.ValveLift,

        IntakeValvesPerCylinder = head.IntakeValvesPerCylinder,
        IntakeValveDiameter = head.IntakeValveDiameter,
        ValveFlowCoefficient = head.FlowCoefficient,

        IntakeDuctDiameter = parts.Intake.DuctDiameter,
        IntakeRunnerLength = parts.Intake.RunnerLength,
        IntakeLossCoefficient = parts.Intake.LossCoefficient,

        ExhaustPipeDiameter = parts.Exhaust.PipeDiameter,
        ExhaustLossCoefficient = parts.Exhaust.LossCoefficient,

        IntakeTuningGain = parts.Intake.TuningGain,
        ExhaustTuningGain = parts.Exhaust.TuningGain,
    }
end

local function Derive(parts: ResolvedParts, assembly: EngineAssembly, breathingInput: EngineBreathing.BreathingInput): AssemblyDerived
    local bore, stroke = parts.Pistons.Bore, parts.Crankshaft.Stroke
    local sweptVolume = EngineGeometry.GetCylinderSweptVolume(bore, stroke)
    local deckClearance = EngineAssembly.GetDeckClearance(parts)
    local clearanceVolume = EngineAssembly.GetClearanceVolume(parts)
    local mechanicalMax, limitedBy = GetMechanicalLimit(parts)
    local cylinders = EngineAssembly.GetCylinders(parts)
    local firingAngles = EngineCrank.SolveFiringAngles(cylinders, parts.Crankshaft.FiringOrder) or {}

    return {
        Bore = bore,
        Stroke = stroke,
        Displacement = sweptVolume * parts.Block.CylinderCount,
        DeckClearance = deckClearance,
        PistonToHeadClearance = deckClearance + parts.CylinderHead.GasketThickness,
        ClearanceVolume = clearanceVolume,
        CompressionRatio = if clearanceVolume > 0 then EngineGeometry.GetCompressionRatio(sweptVolume, clearanceVolume) else math.huge,
        RodToStrokeRatio = parts.ConnectingRods.Length / stroke,
        RodLoadLimitRpm = EngineAssembly.GetRodLoadLimitRpm(parts),
        MechanicalMaxRpm = mechanicalMax,
        MechanicalLimitedBy = limitedBy,
        CamPeakRpm = EngineBreathing.GetCamPeakRpm(parts.Camshaft.Duration, parts.Intake.RunnerLength),
        InletMachIndexAtRevLimit = EngineBreathing.GetInletMachIndex(breathingInput, assembly.Settings.RevLimitRpm),
        FiringIntervals = EngineCrank.GetFiringIntervals(firingAngles),
        Balance = EngineCrank.GetBalance(cylinders, stroke / 2, parts.ConnectingRods.Length),
    }
end

local function CheckDerived(parts: ResolvedParts, assembly: EngineAssembly, derived: AssemblyDerived, issues: { AssemblyIssue }): boolean
    local pistonToHead = derived.PistonToHeadClearance

    if pistonToHead <= 0 then
        AddIssue(issues, "CannotAssemble", "PISTON_HITS_HEAD", "Parts.Pistons", `Pistons rise {Millimetres(-pistonToHead)} into the head at top dead centre.`, "Use pistons with a shorter compression height, shorter rods or a shorter stroke.")
        return false
    end

    if derived.ClearanceVolume <= 0 then
        AddIssue(issues, "CannotAssemble", "NO_COMBUSTION_CHAMBER", "Parts.Pistons", "Piston dome fills the whole chamber.", "Use a flatter piston or a larger chamber.")
        return false
    end

    if pistonToHead < MIN_PISTON_TO_HEAD then
        AddIssue(issues, "Unreliable", "TIGHT_PISTON_TO_HEAD", "Parts.Pistons", `Only {Millimetres(pistonToHead)} between piston and head; rod stretch at high RPM can make them touch.`, `Keep at least {Millimetres(MIN_PISTON_TO_HEAD)}.`)
    end

    local revLimit = assembly.Settings.RevLimitRpm
    if revLimit > derived.MechanicalMaxRpm then
        AddIssue(issues, "Unreliable", "REV_LIMIT_ABOVE_PART_RATING", "Settings.RevLimitRpm", string.format("Rev limit is above the %.0f RPM that %s can survive.", derived.MechanicalMaxRpm, derived.MechanicalLimitedBy), "Lower the rev limit or upgrade that part.")
    end

    if derived.CamPeakRpm > revLimit then
        AddIssue(issues, "PoorPerformance", "CAM_PEAK_ABOVE_REV_LIMIT", "Parts.Camshaft", string.format("%s breathes best around %.0f RPM, above the %.0f RPM rev limit; the engine never reaches its power band.", parts.Camshaft.Name, derived.CamPeakRpm, revLimit), "Use a milder cam or raise the rev limit if the parts allow it.")
    end

    if derived.InletMachIndexAtRevLimit > HEAD_FLOW_LIMIT_INDEX then
        AddIssue(issues, "PoorPerformance", "HEAD_FLOW_LIMITED", "Parts.CylinderHead", string.format("Intake valves are choking near the rev limit (Mach index %.2f); the top end is held back by %s.", derived.InletMachIndexAtRevLimit, parts.CylinderHead.Name), "Use a head with more valve area or a lower rev limit.")
    end

    return true
end

--CONFIG--

local function BuildTurbo(turbo: ComponentTypes.TurboDefinition): EngineTypes.TurboModel
    local base = AssemblyConfig.BaseModels.Turbo
    return {
        Name = turbo.Name,
        CompressorRadius = turbo.CompressorRadius,
        WorkFactor = base.WorkFactor,
        PeakEfficiency = turbo.PeakEfficiency,
        PeakFlow = turbo.PeakFlow,
        ChokeFlow = turbo.ChokeFlow,
        MinEfficiency = base.MinEfficiency,
        MaxShaftSpeed = turbo.MaxShaftSpeed,
        TurbineEfficiency = turbo.TurbineEfficiency,
        TurbineArea = turbo.TurbineArea,
        WastegateArea = turbo.WastegateArea,
        RotorInertia = turbo.RotorInertia,
        BearingDrag = turbo.BearingDrag,
        SpringBoost = turbo.SpringBoost,
        IntercoolerEffectiveness = turbo.IntercoolerEffectiveness,
        IntercoolerPressureLoss = turbo.IntercoolerPressureLoss,
        DriveRatio = turbo.DriveRatio,
        ExhaustEnergyFraction = base.ExhaustEnergyFraction,
        MaxExhaustTemperature = base.MaxExhaustTemperature,
        WastegateGain = base.WastegateGain,
        WastegateIntegralGain = base.WastegateIntegralGain,
    }
end

local function BuildConfig(parts: ResolvedParts, assembly: EngineAssembly, derived: AssemblyDerived, breathingInput: EngineBreathing.BreathingInput, tune: EcuTune, fuel: FuelDefinition): EngineConfiguration
    local base = AssemblyConfig.BaseModels
    local crank, pistons, rods = parts.Crankshaft, parts.Pistons, parts.ConnectingRods
    local crankRadius = EngineGeometry.GetCrankRadius(crank.Stroke)
    local cylinderCount = parts.Block.CylinderCount
    local mechanicalMax = math.floor(derived.MechanicalMaxRpm)
    local breathing = EngineBreathing.Derive(breathingInput, math.max(mechanicalMax, assembly.Settings.RevLimitRpm) + 500)

    local config = {
        Name = assembly.Name,
        Layout = parts.Block.Layout,
        CylinderCount = cylinderCount,
        StrokesPerCycle = 4,
        BankAngle = parts.Block.BankAngle,
        Cylinders = EngineAssembly.GetCylinders(parts),
        Crank = {
            Arrangement = crank.Arrangement,
            FiringOrder = table.clone(crank.FiringOrder),
        },

        Bore = pistons.Bore,
        Stroke = crank.Stroke,
        ConRodLength = rods.Length,
        CompressionRatio = derived.CompressionRatio,

        VolumetricEfficiency = breathing.VolumetricEfficiency,
        ExhaustBackpressure = breathing.ExhaustBackpressure,
        Fuel = fuel,

        Combustion = {
            Gamma = base.Gamma,
            CycleEfficiencyFactor = base.CycleEfficiencyFactor * parts.CylinderHead.ChamberEfficiency,
            LambdaWorkFactor = base.LambdaWorkFactor,
            Spark = base.Spark,
            Knock = base.Knock,
        },

        Friction = {
            Constant = base.Friction.Constant * parts.Camshaft.FrictionFactor,
            Linear = base.Friction.Linear * pistons.FrictionFactor,
            Quadratic = base.Friction.Quadratic * pistons.FrictionFactor,
        },

        Limits = {
            IdleRpm = assembly.Settings.IdleRpm,
            RevLimitRpm = assembly.Settings.RevLimitRpm,
            RecommendedMaxRpm = math.floor(mechanicalMax * base.RECOMMENDED_FRACTION_OF_MECHANICAL),
            MechanicalMaxRpm = mechanicalMax,
            MaxMeanPistonSpeed = pistons.MaxMeanPistonSpeed,
        },

        Inertia = {
            -- Big ends travel on the crank pin, so they add to the crank as point masses
            Crankshaft = crank.Inertia + cylinderCount * rods.Mass * ROTATING_ROD_FRACTION * crankRadius * crankRadius,
            Flywheel = parts.Flywheel.Inertia,
            Accessories = parts.Block.AccessoryInertia,
            ReciprocatingMass = EngineAssembly.GetReciprocatingMass(parts),
        },

        Intake = {
            ThrottleDiameter = parts.Intake.ThrottleDiameter,
            ThrottleClosedAngle = base.ThrottleClosedAngle,
            ThrottleDischargeCoefficient = base.ThrottleDischargeCoefficient,
            ThrottleLeakArea = parts.Intake.ThrottleLeakArea or base.ThrottleLeakArea,
            IdleBypassMaxArea = parts.Intake.IdleBypassMaxArea,
            ManifoldVolume = parts.Intake.ManifoldVolume,
        },

        Starter = table.clone(base.Starter),
        Control = table.clone(base.Control),
        Thermal = table.clone(base.Thermal),
        Wear = table.clone(base.Wear),
        ForcedInduction = if parts.Turbo then BuildTurbo(parts.Turbo) else nil,
    } :: any

    config.Ecu = EngineEcu.Generate(config, tune, math.max(mechanicalMax, assembly.Settings.RevLimitRpm) + 1000)
    return config :: EngineConfiguration
end

-- Tune values the ECU can actually be programmed with; outside these the build is refused
local function CheckTune(tune: EcuTune, issues: { AssemblyIssue }): FuelDefinition?
    local fuel = FuelConfig.Get(tune.FuelGrade)
    if not fuel then
        AddIssue(issues, "CannotAssemble", "UNKNOWN_FUEL", "Tune.FuelGrade", `"{tostring(tune.FuelGrade)}" is not a fuel grade.`)
    end
    if math.abs(tune.SparkOffset) > EngineAssembly.MAX_SPARK_OFFSET then
        AddIssue(issues, "CannotAssemble", "SPARK_OFFSET_OUT_OF_RANGE", "Tune.SparkOffset", `Spark offset must be within +/-{EngineAssembly.MAX_SPARK_OFFSET} deg.`)
    end
    if tune.WotLambda < EngineAssembly.WOT_LAMBDA_MIN or tune.WotLambda > EngineAssembly.WOT_LAMBDA_MAX then
        AddIssue(issues, "CannotAssemble", "WOT_LAMBDA_OUT_OF_RANGE", "Tune.WotLambda", `Full-load lambda must be between {EngineAssembly.WOT_LAMBDA_MIN} and {EngineAssembly.WOT_LAMBDA_MAX}.`)
    end
    if tune.WotLambda > 0.95 then
        AddIssue(issues, "Unreliable", "LEAN_FULL_LOAD", "Tune.WotLambda", `Lambda {string.format("%.2f", tune.WotLambda)} at full load runs hot and close to knock.`, "Rich of about 0.90 cools the charge and the exhaust valves.")
    end
    if not tune.KnockControl and tune.SparkOffset > 0 then
        AddIssue(issues, "Unreliable", "ADVANCE_WITHOUT_KNOCK_CONTROL", "Tune.SparkOffset", "Added spark advance with knock control off can knock with nothing to stop it.", "Turn knock control on or remove the spark offset.")
    end
    return fuel
end

local function MergeValidation(config: EngineConfiguration, issues: { AssemblyIssue })
    local validation = EngineValidation.Validate(config)

    for _, issue in validation.Issues do
        if REPLACED_VALIDATION_CODES[issue.Code] then continue end

        local outcome: AssemblyOutcome
        if issue.Severity == "Error" then
            outcome = "CannotAssemble"
        elseif issue.Severity == "Info" then
            outcome = "Compatible"
        elseif PERFORMANCE_WARNINGS[issue.Code] then
            outcome = "PoorPerformance"
        else
            outcome = "Unreliable"
        end

        AddIssue(issues, outcome, issue.Code, issue.Field, issue.Message, issue.Suggestion)
    end
end

--PUBLIC--

function EngineAssembly.Build(assembly: EngineAssembly, registry: Registry?): AssemblyResult
    local issues: { AssemblyIssue } = {}
    local parts = ResolveParts(registry or ComponentRegistry.Default, assembly, issues)

    if not parts or not CheckFit(parts, issues) then
        return {
            Outcome = "CannotAssemble",
            Issues = issues,
            Derived = nil,
            Config = nil,
        }
    end

    local breathingInput = GetBreathingInput(parts)
    local derived = Derive(parts, assembly, breathingInput)

    if not CheckDerived(parts, assembly, derived, issues) then
        return {
            Outcome = "CannotAssemble",
            Issues = issues,
            Derived = derived,
            Config = nil,
        }
    end

    local tune = assembly.Tune or EngineEcu.DEFAULT_TUNE
    local fuel = CheckTune(tune, issues)
    if not fuel then
        return {
            Outcome = "CannotAssemble",
            Issues = issues,
            Derived = derived,
            Config = nil,
        }
    end

    local config = BuildConfig(parts, assembly, derived, breathingInput, tune, fuel)
    MergeValidation(config, issues)

    local outcome = EngineAssembly.GetWorstOutcome(issues)

    return {
        Outcome = outcome,
        Issues = issues,
        Derived = derived,
        Config = if outcome == "CannotAssemble" then nil else config,
    }
end

-- Returns a new assembly with one part swapped; the original is left untouched
-- definitionId nil removes an optional part (a turbo)
function EngineAssembly.ReplacePart(assembly: EngineAssembly, category: ComponentTypes.ComponentCategory, definitionId: string?): EngineAssembly
    local parts = table.clone(assembly.Parts);
    (parts :: any)[category] = definitionId

    return {
        Name = assembly.Name,
        Parts = parts,
        Settings = table.clone(assembly.Settings),
        Tune = if assembly.Tune then table.clone(assembly.Tune) else nil,
    }
end

function EngineAssembly.WithSettings(assembly: EngineAssembly, idleRpm: number, revLimitRpm: number): EngineAssembly
    return {
        Name = assembly.Name,
        Parts = table.clone(assembly.Parts),
        Settings = { IdleRpm = idleRpm, RevLimitRpm = revLimitRpm },
        Tune = if assembly.Tune then table.clone(assembly.Tune) else nil,
    }
end

function EngineAssembly.WithTune(assembly: EngineAssembly, tune: EcuTune): EngineAssembly
    return {
        Name = assembly.Name,
        Parts = table.clone(assembly.Parts),
        Settings = table.clone(assembly.Settings),
        Tune = table.clone(tune),
    }
end

return EngineAssembly

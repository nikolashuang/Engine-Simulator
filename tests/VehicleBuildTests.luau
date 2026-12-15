--!strict

local TestRunner = require("./TestRunner")
local VehicleBuild = require("../src/shared/Simulation/Vehicle/VehicleBuild")
local VehicleSimulator = require("../src/shared/Simulation/Vehicle/VehicleSimulator")
local VehiclePartTypes = require("../src/shared/Simulation/Vehicle/VehiclePartTypes")
local VehiclePartConfig = require("../src/shared/Vehicle/VehiclePartConfig")
local VehicleAssemblyConfig = require("../src/shared/Vehicle/VehicleAssemblyConfig")
local ComponentRegistry = require("../src/shared/Components/ComponentRegistry")
local ComponentConfig = require("../src/shared/Components/ComponentConfig")
local AssemblyConfig = require("../src/shared/Engine/AssemblyConfig")
local DragRace = require("../src/shared/Simulation/Race/DragRace")

local ExpectNear = TestRunner.ExpectNear
local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual

local hatchback = VehicleAssemblyConfig.Presets.Hatchback
local coupe = VehicleAssemblyConfig.Presets.Coupe
local supersport = VehicleAssemblyConfig.Presets.Supersport
local stock = AssemblyConfig.Presets.Stock

local function Vehicle(result: VehiclePartTypes.VehicleBuildResult)
    assert(result.Vehicle, "vehicle did not build")
    return result.Vehicle
end

return function(test: TestRunner.TestContext)
    test.Case("catalogue: unique ids and every vehicle kind has every category", function()
        local seen = {}
        for _, part in VehiclePartConfig do
            ExpectTrue(not seen[part.Id], `duplicate {part.Id}`)
            seen[part.Id] = true
            ExpectTrue(table.find(VehicleBuild.CATEGORIES, part.Category) ~= nil, `{part.Id} category`)
        end
        for _, kind in { "Car", "Motorcycle" } do
            for _, category in VehicleBuild.CATEGORIES do
                ExpectTrue(#VehicleBuild.GetOptions(category, kind :: any) > 0, `{kind} has no {category}`)
            end
        end
    end)

    test.Case("every vehicle preset builds with a matching engine preset", function()
        for _, vehicleKey in VehicleAssemblyConfig.PRESET_ORDER do
            for _, engineKey in AssemblyConfig.PRESET_ORDER do
                -- Car engines go in any car; a bike engine only in its own frame
                local target = VehicleAssemblyConfig.ForEnginePreset(engineKey)
                local isBikeFrame = vehicleKey == "Supersport" or vehicleKey == "Superbike"
                if VehicleAssemblyConfig.IsBikeEngine(engineKey) then
                    if vehicleKey ~= target then continue end
                elseif isBikeFrame then
                    continue
                end
                local result = VehicleBuild.Build((VehicleAssemblyConfig.Presets :: any)[vehicleKey], (AssemblyConfig.Presets :: any)[engineKey])
                ExpectEqual(result.Outcome, "Compatible", `{vehicleKey} + {engineKey}`)
            end
        end
    end)

    test.Case("mass and weight distribution by hand", function()
        local result = VehicleBuild.Build(hatchback, stock)
        local vehicle = Vehicle(result)
        local chassis = VehicleBuild.GetPart("CHASSIS_HATCH_FWD") :: VehiclePartTypes.ChassisDefinition
        local tyres = VehicleBuild.GetPart("TYRE_CAR_STREET") :: VehiclePartTypes.TyreDefinition
        local suspension = VehicleBuild.GetPart("SUSP_CAR_STOCK") :: VehiclePartTypes.SuspensionDefinition
        local engineMass = (VehicleBuild.GetEngineMass(stock) :: number) + chassis.AncillaryMass
        -- Iron block 38 + cast crank 14 + 16-valve head 16 + flywheel 9 + 4 x (piston + rod)
        ExpectTrue(engineMass > 100 and engineMass < 150, `{engineMass} kg`)
        local total = chassis.Mass + engineMass + chassis.DriverMass + tyres.Mass + suspension.Mass
        ExpectNear(vehicle.Mass, total, 1e-9)
        local rear = (chassis.Mass * chassis.MassRearFraction + engineMass * chassis.EngineRearFraction + chassis.DriverMass * chassis.DriverRearFraction + (tyres.Mass + suspension.Mass) * 0.5) / total
        ExpectNear(vehicle.StaticRearFraction, rear, 1e-9)
        ExpectNear(vehicle.WheelInertia, chassis.WheelInertia + tyres.Inertia, 1e-9)
        ExpectNear(vehicle.TireFriction, tyres.Friction)
    end)

    test.Case("a turbo adds its mass to the engine", function()
        local na = Vehicle(VehicleBuild.Build(hatchback, stock))
        local turbo = Vehicle(VehicleBuild.Build(hatchback, AssemblyConfig.Presets.Turbo))
        ExpectTrue(turbo.Mass > na.Mass)
        ExpectTrue(turbo.StaticRearFraction < na.StaticRearFraction, "more weight over the front")
    end)

    test.Case("parts must suit the chassis and the engine must fit its mounts", function()
        local wrongTyres = VehicleBuild.Build(VehicleBuild.ReplacePart(hatchback, "Tyres", "TYRE_BIKE_SLICK"), stock)
        ExpectEqual(wrongTyres.Outcome, "CannotAssemble")
        ExpectTrue(VehicleBuild.HasIssue(wrongTyres, "PART_DOES_NOT_FIT_CHASSIS"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(hatchback, AssemblyConfig.Presets.Bike), "ENGINE_DOES_NOT_FIT"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(supersport, stock), "ENGINE_DOES_NOT_FIT"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(VehicleBuild.ReplacePart(hatchback, "Aero", "NOPE"), stock), "UNKNOWN_PART"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(VehicleBuild.ReplacePart(hatchback, "Aero", "TYRE_CAR_SPORT"), stock), "WRONG_CATEGORY"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(VehicleBuild.WithGearing(hatchback, "BIKE_STOCK_6"), stock), "UNKNOWN_GEARSET"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(VehicleBuild.WithGearing(supersport, nil, "FD_4_10"), AssemblyConfig.Presets.Bike), "UNKNOWN_FINAL_DRIVE"))
    end)

    test.Case("an engine heavier than the chassis takes cannot be fitted", function()
        local heavy = {}
        for _, definition in ComponentConfig do
            local copy = table.clone(definition) :: any
            if copy.Id == "BLK_I4_IRON_86" then copy.Mass = 200 end
            table.insert(heavy, copy)
        end
        local result = VehicleBuild.Build(hatchback, stock, ComponentRegistry.Build(heavy))
        ExpectTrue(VehicleBuild.HasIssue(result, "ENGINE_TOO_HEAVY"))
        ExpectEqual(result.Vehicle, nil)
    end)

    test.Case("replacing a part leaves the original untouched", function()
        local lowered = VehicleBuild.ReplacePart(hatchback, "Suspension", "SUSP_CAR_LOWERED")
        ExpectEqual(hatchback.Parts.Suspension, "SUSP_CAR_STOCK")
        ExpectEqual(lowered.Parts.Suspension, "SUSP_CAR_LOWERED")
        local regeared = VehicleBuild.WithGearing(hatchback, nil, "FD_4_44")
        ExpectEqual(hatchback.FinalDriveId, "FD_4_10")
        ExpectEqual(regeared.GearsetId, "CAR_STOCK_6")
    end)

    test.Case("lower suspension keeps more weight on the front-drive wheels under acceleration", function()
        local standard = Vehicle(VehicleBuild.Build(hatchback, stock))
        local lowered = Vehicle(VehicleBuild.Build(VehicleBuild.ReplacePart(hatchback, "Suspension", "SUSP_CAR_LOWERED"), stock))
        ExpectNear(lowered.CgHeight, standard.CgHeight - 0.03, 1e-9)
        ExpectTrue(VehicleSimulator.GetDrivenAxleLoad(lowered, 4) / lowered.Mass > VehicleSimulator.GetDrivenAxleLoad(standard, 4) / standard.Mass)
    end)

    test.Case("a rear wing adds rear downforce and drag, and is flagged on a front-drive car", function()
        local plain = Vehicle(VehicleBuild.Build(VehicleBuild.ReplacePart(coupe, "Aero", "AERO_CAR_NONE"), stock))
        local winged = Vehicle(VehicleBuild.Build(VehicleBuild.ReplacePart(coupe, "Aero", "AERO_CAR_WING"), stock))
        ExpectTrue(winged.DragArea > plain.DragArea)
        ExpectTrue(winged.LiftAreaRear < plain.LiftAreaRear)
        local _, rearPlain = VehicleSimulator.GetAxleLoads(plain, 0, 50)
        local _, rearWinged = VehicleSimulator.GetAxleLoads(winged, 0, 50)
        ExpectTrue(rearWinged > rearPlain)
        local frontDrive = VehicleBuild.Build(VehicleBuild.ReplacePart(hatchback, "Aero", "AERO_CAR_WING"), stock)
        ExpectEqual(frontDrive.Outcome, "PoorPerformance")
        ExpectTrue(VehicleBuild.HasIssue(frontDrive, "DOWNFORCE_ON_UNDRIVEN_AXLE"))
    end)

    test.Case("rear drive and drag radials put the turbo engine's power down better", function()
        local turbo = AssemblyConfig.Presets.Turbo
        local function Lane(vehicle: VehiclePartTypes.VehicleAssembly)
            local entrant = DragRace.NewEntrant("Turbo", turbo, vehicle)
            entrant.LaunchRpm = 3500
            return DragRace.RunLane(entrant)
        end
        local frontDrive = Lane(hatchback)
        local rearDrive = Lane(VehicleBuild.ReplacePart(coupe, "Tyres", "TYRE_CAR_STREET"))
        local radials = Lane(VehicleBuild.ReplacePart(coupe, "Tyres", "TYRE_CAR_DRAG"))
        ExpectTrue(rearDrive.WheelspinTime < frontDrive.WheelspinTime, `RWD {rearDrive.WheelspinTime} s vs FWD {frontDrive.WheelspinTime} s`)
        ExpectTrue((radials.Slip.SixtyFoot :: number) < (rearDrive.Slip.SixtyFoot :: number))
    end)
end

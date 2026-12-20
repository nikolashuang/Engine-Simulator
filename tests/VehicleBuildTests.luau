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

local supersport = VehicleAssemblyConfig.Presets.Supersport
local superbike = VehicleAssemblyConfig.Presets.Superbike
local bike = AssemblyConfig.Presets.Bike

local function Vehicle(result: VehiclePartTypes.VehicleBuildResult)
    assert(result.Vehicle, "vehicle did not build")
    return result.Vehicle
end

return function(test: TestRunner.TestContext)
    test.Case("catalogue: unique ids, motorcycles have every category and there are no car parts", function()
        local seen = {}
        for _, part in VehiclePartConfig do
            ExpectTrue(not seen[part.Id], `duplicate {part.Id}`)
            seen[part.Id] = true
            ExpectTrue(table.find(VehicleBuild.CATEGORIES, part.Category) ~= nil, `{part.Id} category`)
            ExpectEqual((part :: any).Kind, "Motorcycle", `{part.Id} is for a {(part :: any).Kind}`)
        end
        for _, category in VehicleBuild.CATEGORIES do
            ExpectTrue(#VehicleBuild.GetOptions(category, "Motorcycle") > 0, `no motorcycle {category}`)
        end
    end)

    test.Case("every bike preset builds with the engines made for its frame", function()
        for _, vehicleKey in VehicleAssemblyConfig.PRESET_ORDER do
            for _, engineKey in AssemblyConfig.PRESET_ORDER do
                if VehicleAssemblyConfig.ForEnginePreset(engineKey) ~= vehicleKey then continue end
                local result = VehicleBuild.Build((VehicleAssemblyConfig.Presets :: any)[vehicleKey], (AssemblyConfig.Presets :: any)[engineKey])
                ExpectEqual(result.Outcome, "Compatible", `{vehicleKey} + {engineKey}`)
            end
        end
    end)

    test.Case("mass and weight distribution by hand", function()
        local result = VehicleBuild.Build(supersport, bike)
        local vehicle = Vehicle(result)
        local chassis = VehicleBuild.GetPart("CHASSIS_SUPERSPORT") :: VehiclePartTypes.ChassisDefinition
        local tyres = VehicleBuild.GetPart("TYRE_BIKE_SPORT") :: VehiclePartTypes.TyreDefinition
        local suspension = VehicleBuild.GetPart("SUSP_BIKE_STOCK") :: VehiclePartTypes.SuspensionDefinition
        local engineMass = (VehicleBuild.GetEngineMass(bike) :: number) + chassis.AncillaryMass
        ExpectTrue(engineMass > 30 and engineMass < 90, `{engineMass} kg`)
        local total = chassis.Mass + engineMass + chassis.DriverMass + tyres.Mass + suspension.Mass
        ExpectNear(vehicle.Mass, total, 1e-9)
        local rear = (chassis.Mass * chassis.MassRearFraction + engineMass * chassis.EngineRearFraction + chassis.DriverMass * chassis.DriverRearFraction + (tyres.Mass + suspension.Mass) * 0.5) / total
        ExpectNear(vehicle.StaticRearFraction, rear, 1e-9)
        ExpectNear(vehicle.WheelInertia, chassis.WheelInertia + tyres.Inertia, 1e-9)
        ExpectNear(vehicle.TireFriction, tyres.Friction)
    end)

    test.Case("a liter engine weighs more than the 600", function()
        ExpectTrue((VehicleBuild.GetEngineMass(AssemblyConfig.Presets.LiterCP4) :: number) > (VehicleBuild.GetEngineMass(bike) :: number))
        ExpectTrue(Vehicle(VehicleBuild.Build(superbike, AssemblyConfig.Presets.LiterCP4)).Mass > Vehicle(VehicleBuild.Build(supersport, bike)).Mass)
    end)

    test.Case("parts must be real and in their category, and the engine must fit its mounts", function()
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(supersport, AssemblyConfig.Presets.LiterCP4), "ENGINE_DOES_NOT_FIT"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(superbike, bike), "ENGINE_DOES_NOT_FIT"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(VehicleBuild.ReplacePart(supersport, "Aero", "NOPE"), bike), "UNKNOWN_PART"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(VehicleBuild.ReplacePart(supersport, "Aero", "TYRE_BIKE_SLICK"), bike), "WRONG_CATEGORY"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(VehicleBuild.ReplacePart(supersport, "Tyres", "TYRE_CAR_STREET"), bike), "UNKNOWN_PART"), "car tyres are gone")
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(VehicleBuild.WithGearing(supersport, "CAR_STOCK_6"), bike), "UNKNOWN_GEARSET"))
        ExpectTrue(VehicleBuild.HasIssue(VehicleBuild.Build(VehicleBuild.WithGearing(supersport, nil, "FD_4_10"), bike), "UNKNOWN_FINAL_DRIVE"))
    end)

    test.Case("an engine heavier than the chassis takes cannot be fitted", function()
        local heavy = {}
        for _, definition in ComponentConfig do
            local copy = table.clone(definition) :: any
            if copy.Id == bike.Parts.Block then copy.Mass = 200 end
            table.insert(heavy, copy)
        end
        local result = VehicleBuild.Build(supersport, bike, ComponentRegistry.Build(heavy))
        ExpectTrue(VehicleBuild.HasIssue(result, "ENGINE_TOO_HEAVY"))
        ExpectEqual(result.Vehicle, nil)
    end)

    test.Case("replacing a part leaves the original untouched", function()
        local lowered = VehicleBuild.ReplacePart(supersport, "Suspension", "SUSP_BIKE_LOWERED")
        ExpectEqual(supersport.Parts.Suspension, "SUSP_BIKE_STOCK")
        ExpectEqual(lowered.Parts.Suspension, "SUSP_BIKE_LOWERED")
        local regeared = VehicleBuild.WithGearing(supersport, nil, "SPROCKETS_15_46")
        ExpectEqual(supersport.FinalDriveId, "BIKE_STOCK_FD")
        ExpectEqual(regeared.GearsetId, "BIKE_STOCK_6")
    end)

    test.Case("a lowering link lowers the CG, so less weight moves off the front under power", function()
        local standard = Vehicle(VehicleBuild.Build(supersport, bike))
        local lowered = Vehicle(VehicleBuild.Build(VehicleBuild.ReplacePart(supersport, "Suspension", "SUSP_BIKE_LOWERED"), bike))
        ExpectNear(lowered.CgHeight, standard.CgHeight - 0.025, 1e-9)
        ExpectTrue(VehicleSimulator.GetDrivenAxleLoad(lowered, 4) / lowered.Mass < VehicleSimulator.GetDrivenAxleLoad(standard, 4) / standard.Mass)
    end)

    test.Case("winglets add front downforce and a little drag", function()
        local plain = Vehicle(VehicleBuild.Build(supersport, bike))
        local winged = Vehicle(VehicleBuild.Build(VehicleBuild.ReplacePart(supersport, "Aero", "AERO_BIKE_WINGLETS"), bike))
        ExpectTrue(winged.DragArea > plain.DragArea)
        ExpectTrue(winged.LiftAreaFront < plain.LiftAreaFront)
        local frontPlain = VehicleSimulator.GetAxleLoads(plain, 0, 50)
        local frontWinged = VehicleSimulator.GetAxleLoads(winged, 0, 50)
        ExpectTrue(frontWinged > frontPlain)
    end)

    test.Case("slicks put the liter bike's power down with less wheelspin than sport-touring tyres", function()
        local function Lane(vehicle: VehiclePartTypes.VehicleAssembly)
            return DragRace.RunLane(DragRace.NewEntrant("LiterCP4", AssemblyConfig.Presets.LiterCP4, vehicle))
        end
        local touring = Lane(VehicleBuild.ReplacePart(superbike, "Tyres", "TYRE_BIKE_STREET"))
        local slicks = Lane(VehicleBuild.ReplacePart(superbike, "Tyres", "TYRE_BIKE_SLICK"))
        ExpectTrue(slicks.WheelspinTime < touring.WheelspinTime, `slicks {slicks.WheelspinTime} s vs touring {touring.WheelspinTime} s`)
        ExpectTrue((slicks.Slip.QuarterMile :: number) < (touring.Slip.QuarterMile :: number))
    end)

    test.Case("the Sport 300 is geared so 1st tops out near 22 mph at the limiter", function()
        local engine = AssemblyConfig.Presets.Sport300
        local frame = (VehicleAssemblyConfig.Presets :: any)[VehicleAssemblyConfig.ForEnginePreset("Sport300")]
        local vehicle = Vehicle(VehicleBuild.Build(frame, engine))
        local wheelSpeed = (engine.Settings :: any).RevLimitRpm * math.pi / 30 / (vehicle.Drivetrain.GearRatios[1] * vehicle.Drivetrain.FinalDriveRatio)
        ExpectNear(wheelSpeed * vehicle.WheelRadius * 2.23694, 22, 0.5) -- mph
    end)
end

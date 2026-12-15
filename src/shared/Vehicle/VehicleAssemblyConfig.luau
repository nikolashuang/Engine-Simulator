--!strict

-- Preset vehicles built from VehiclePartConfig parts. Fictional; the engine is chosen separately.

local VehiclePartTypes = require("../Simulation/Vehicle/VehiclePartTypes")

type VehicleAssembly = VehiclePartTypes.VehicleAssembly

local VehicleAssemblyConfig = {}

VehicleAssemblyConfig.Presets = table.freeze({
    Hatchback = table.freeze({
        Name = "Hatchback",
        Parts = table.freeze({ Chassis = "CHASSIS_HATCH_FWD", Tyres = "TYRE_CAR_STREET", Suspension = "SUSP_CAR_STOCK", Aero = "AERO_CAR_NONE" }),
        GearsetId = "CAR_STOCK_6",
        FinalDriveId = "FD_4_10",
    }) :: VehicleAssembly,
    Coupe = table.freeze({
        Name = "Coupe",
        Parts = table.freeze({ Chassis = "CHASSIS_COUPE_RWD", Tyres = "TYRE_CAR_SPORT", Suspension = "SUSP_CAR_STOCK", Aero = "AERO_CAR_LIP" }),
        GearsetId = "CAR_STOCK_6",
        FinalDriveId = "FD_3_94",
    }) :: VehicleAssembly,
    Supersport = table.freeze({
        Name = "Supersport",
        Parts = table.freeze({ Chassis = "CHASSIS_SUPERSPORT", Tyres = "TYRE_BIKE_SPORT", Suspension = "SUSP_BIKE_STOCK", Aero = "AERO_BIKE_NONE" }),
        GearsetId = "BIKE_STOCK_6",
        FinalDriveId = "BIKE_STOCK_FD",
    }) :: VehicleAssembly,
    Superbike = table.freeze({
        Name = "Hyper Sport",
        Parts = table.freeze({ Chassis = "CHASSIS_SUPERBIKE", Tyres = "TYRE_BIKE_SPORT", Suspension = "SUSP_BIKE_STOCK", Aero = "AERO_BIKE_NONE" }),
        GearsetId = "BIKE_STOCK_6",
        FinalDriveId = "SPROCKETS_17_43", -- Taller than the 600's: the liter engines make torque lower down
    }) :: VehicleAssembly,
})

VehicleAssemblyConfig.PRESET_ORDER = { "Hatchback", "Coupe", "Supersport", "Superbike" }

-- Bike engines fit only their own frame
local BIKE_FOR_ENGINE: { [string]: string } = {
    Bike = "Supersport",
    LiterI4 = "Superbike",
    LiterCP4 = "Superbike",
    LiterV4 = "Superbike",
}

-- The preset that suits an engine preset
function VehicleAssemblyConfig.ForEnginePreset(enginePreset: string): string
    return BIKE_FOR_ENGINE[enginePreset] or "Hatchback"
end

function VehicleAssemblyConfig.IsBikeEngine(enginePreset: string): boolean
    return BIKE_FOR_ENGINE[enginePreset] ~= nil
end

return VehicleAssemblyConfig

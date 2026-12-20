--!strict

-- Preset motorcycles built from VehiclePartConfig parts. Fictional; the engine is chosen separately.
-- The game is motorcycles only (Nikolas, 2026-12-19).

local VehiclePartTypes = require("../Simulation/Vehicle/VehiclePartTypes")

type VehicleAssembly = VehiclePartTypes.VehicleAssembly

local VehicleAssemblyConfig = {}

VehicleAssemblyConfig.Presets = table.freeze({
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
    Sport300 = table.freeze({
        Name = "Sport 300",
        Parts = table.freeze({ Chassis = "CHASSIS_SUPERSPORT", Tyres = "TYRE_BIKE_SPORT", Suspension = "SUSP_BIKE_STOCK", Aero = "AERO_BIKE_NONE" }),
        GearsetId = "BIKE_SPORT300_6",
        FinalDriveId = "SPROCKETS_14_54",
    }) :: VehicleAssembly,
})

VehicleAssemblyConfig.PRESET_ORDER = { "Sport300", "Supersport", "Superbike" }

-- Bike engines fit only their own frame
local BIKE_FOR_ENGINE: { [string]: string } = {
    Sport300 = "Sport300",
    Sport400 = "Supersport",
    Sport500 = "Supersport",
    Sport650 = "Supersport",
    ParallelTwin = "Supersport",
    Bike = "Supersport",
    Supersport636 = "Supersport",
    Supersport750 = "Supersport",
    Triple660 = "Supersport",
    Triple = "Supersport",
    CP3 = "Supersport",
    VTwin = "Supersport",
    LiterCP4 = "Superbike",
    LiterI4 = "Superbike",
    LiterV4 = "Superbike",
    LiterV4S = "Superbike",
    Supercharged = "Superbike",
}

-- The preset that suits an engine preset
function VehicleAssemblyConfig.ForEnginePreset(enginePreset: string): string
    return BIKE_FOR_ENGINE[enginePreset] or "Supersport"
end

function VehicleAssemblyConfig.IsBikeEngine(enginePreset: string): boolean
    return BIKE_FOR_ENGINE[enginePreset] ~= nil
end

return VehicleAssemblyConfig

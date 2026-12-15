--!strict

--[[
    Gearing choices per test vehicle. Every ratio is a representative (estimate) for the vehicle
    class, not a real gearbox's specification. Ids are permanent once saved builds use them.
]]

local VehicleTypes = require("../Simulation/Vehicle/VehicleTypes")

type GearsetOption = VehicleTypes.GearsetOption
type FinalDriveOption = VehicleTypes.FinalDriveOption

export type GearingOptions = {
    Gearsets: { GearsetOption },
    FinalDrives: { FinalDriveOption },
}

local BIKE_PRIMARY_RATIO = 1.95 -- Crank to clutch gear reduction

local function Sprockets(front: number, rear: number): FinalDriveOption
    return { Id = `SPROCKETS_{front}_{rear}`, Name = `Sprockets {front}/{rear}`, Ratio = BIKE_PRIMARY_RATIO * rear / front }
end

local GearingConfig = {}

GearingConfig.Hatchback = {
    Gearsets = {
        { Id = "CAR_STOCK_6", Name = "Stock 6-speed", GearRatios = { 3.40, 2.05, 1.40, 1.07, 0.87, 0.73 } },
        { Id = "CAR_CLOSE_6", Name = "Close-ratio 6-speed", GearRatios = { 3.15, 2.25, 1.72, 1.38, 1.14, 0.96 } },
        { Id = "CAR_LONG_5", Name = "Long 5-speed", GearRatios = { 3.55, 1.96, 1.30, 0.97, 0.76 } },
    },
    FinalDrives = {
        { Id = "FD_3_55", Name = "3.55", Ratio = 3.55 },
        { Id = "FD_3_94", Name = "3.94", Ratio = 3.94 },
        { Id = "FD_4_10", Name = "4.10 (stock)", Ratio = 4.10 },
        { Id = "FD_4_44", Name = "4.44", Ratio = 4.44 },
        { Id = "FD_4_77", Name = "4.77", Ratio = 4.77 },
    },
} :: GearingOptions

GearingConfig.Supersport = {
    Gearsets = {
        { Id = "BIKE_STOCK_6", Name = "Stock 6-speed", GearRatios = { 2.60, 1.95, 1.62, 1.40, 1.25, 1.13 } },
        { Id = "BIKE_CLOSE_6", Name = "Race close-ratio 6-speed", GearRatios = { 2.20, 1.80, 1.55, 1.37, 1.24, 1.14 } },
    },
    FinalDrives = {
        Sprockets(17, 43),
        Sprockets(16, 43),
        { Id = "BIKE_STOCK_FD", Name = "Stock (16/44.8 equiv.)", Ratio = BIKE_PRIMARY_RATIO * 2.80 },
        Sprockets(15, 44),
        Sprockets(15, 46),
    },
} :: GearingOptions

-- Gearing choices for a vehicle kind (cars share the hatchback's, motorcycles the supersport's)
function GearingConfig.ForKind(kind: string): GearingOptions
    return if kind == "Motorcycle" then GearingConfig.Supersport else GearingConfig.Hatchback
end

-- Index of the option whose ratios match the vehicle's current gearing, or 1
function GearingConfig.FindGearset(options: GearingOptions, gearRatios: { number }): number
    for index, option in options.Gearsets do
        if #option.GearRatios == #gearRatios then
            local same = true
            for gear, ratio in option.GearRatios do
                if math.abs(ratio - gearRatios[gear]) > 1e-9 then same = false end
            end
            if same then return index end
        end
    end
    return 1
end

function GearingConfig.FindFinalDrive(options: GearingOptions, ratio: number): number
    for index, option in options.FinalDrives do
        if math.abs(option.Ratio - ratio) < 1e-9 then return index end
    end
    return 1
end

return GearingConfig

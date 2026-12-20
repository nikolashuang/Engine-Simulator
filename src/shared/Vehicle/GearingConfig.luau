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

GearingConfig.Supersport = {
    Gearsets = {
        { Id = "BIKE_STOCK_6", Name = "Stock 6-speed", GearRatios = { 2.60, 1.95, 1.62, 1.40, 1.25, 1.13 } },
        { Id = "BIKE_CLOSE_6", Name = "Race close-ratio 6-speed", GearRatios = { 2.20, 1.80, 1.55, 1.37, 1.24, 1.14 } },
        -- 1st tops out near 22 mph at a 12,500 rpm limiter (Nikolas, 2026-12-19)
        { Id = "BIKE_SPORT300_6", Name = "Sport 300 6-speed", GearRatios = { 5.485, 3.29, 2.32, 1.78, 1.40, 1.155 } },
    },
    FinalDrives = {
        Sprockets(17, 43),
        Sprockets(16, 43),
        { Id = "BIKE_STOCK_FD", Name = "Stock (16/44.8 equiv.)", Ratio = BIKE_PRIMARY_RATIO * 2.80 },
        Sprockets(15, 44),
        Sprockets(15, 46),
        Sprockets(14, 54), -- Sport 300 stock
    },
} :: GearingOptions

-- Gearing choices for a vehicle kind (every motorcycle shares the supersport's; the game has no cars)
function GearingConfig.ForKind(_kind: string): GearingOptions
    return GearingConfig.Supersport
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

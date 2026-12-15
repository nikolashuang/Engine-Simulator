--!strict

-- Fuel properties. Values are typical literature figures, not a specific pump fuel; see docs/ENGINE_MODEL.md.
-- Grades differ only in knock resistance here; energy content and density barely change between pump grades.
-- Ids are permanent (saved tunes refer to them).

local EngineTypes = require("../Simulation/Engine/EngineTypes")

type FuelDefinition = EngineTypes.FuelDefinition

local FuelConfig = {}

local STOICHIOMETRIC_AFR = 14.7 -- Typical for ethanol-free gasoline
local LOWER_HEATING_VALUE = 43.4e6 -- J/kg, typical range 42.5 to 44 MJ/kg (estimate)
local DENSITY = 745 -- kg/m^3 at 15 C, typical range 720 to 775 (estimate)

local function Grade(id: string, name: string, octane: number): FuelDefinition
    return {
        Id = id,
        Name = name,
        Octane = octane,
        StoichiometricAfr = STOICHIOMETRIC_AFR,
        LowerHeatingValue = LOWER_HEATING_VALUE,
        Density = DENSITY,
    }
end

FuelConfig.Regular87 = Grade("REGULAR_87", "Regular 87", 87)
FuelConfig.Midgrade89 = Grade("MIDGRADE_89", "Midgrade 89", 89)
FuelConfig.Premium91 = Grade("PREMIUM_91", "Premium 91", 91)
FuelConfig.Premium93 = Grade("PREMIUM_93", "Premium 93", 93)
FuelConfig.Race100 = Grade("RACE_100", "Race 100", 100)

FuelConfig.Gasoline = FuelConfig.Premium91 -- Reference fuel for the typed-in engine and the stock tune

FuelConfig.GRADE_ORDER = { "REGULAR_87", "MIDGRADE_89", "PREMIUM_91", "PREMIUM_93", "RACE_100" }

local byId: { [string]: FuelDefinition } = {}
for _, fuel in { FuelConfig.Regular87, FuelConfig.Midgrade89, FuelConfig.Premium91, FuelConfig.Premium93, FuelConfig.Race100 } do
    byId[fuel.Id] = fuel
end

function FuelConfig.Get(id: string): FuelDefinition?
    return byId[id]
end

return FuelConfig

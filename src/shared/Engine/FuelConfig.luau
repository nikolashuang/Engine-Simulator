--!strict

-- Fuel properties. Values are typical literature figures, not a specific pump fuel; see docs/ENGINE_MODEL.md.

local EngineTypes = require("../Simulation/Engine/EngineTypes")

type FuelDefinition = EngineTypes.FuelDefinition

local FuelConfig = {}

FuelConfig.Gasoline = {
    Name = "Gasoline",
    StoichiometricAfr = 14.7, -- Typical for ethanol-free gasoline
    LowerHeatingValue = 43.4e6, -- J/kg, typical range 42.5 to 44 MJ/kg (estimate)
    Density = 745, -- kg/m^3 at 15 C, typical range 720 to 775 (estimate)
} :: FuelDefinition

return FuelConfig

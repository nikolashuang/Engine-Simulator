--!strict

--[[----------------------------------------------------------------------------------------

ENGINE TEMPERATURES

Two lumps, each with one temperature:
    block + coolant:  C_e * dT_c/dt = f_c * P_fuel + G_oc * (T_oil - T_c) - (G_rad + G_block) * (T_c - T_amb)
    oil:              C_o * dT_o/dt = f_o * P_friction - G_oc * (T_oil - T_c)
    (the block also takes (1 - f_o) * P_friction)

P_fuel is the chemical power of the fuel that burns; f_c of it goes through the cylinder walls into
the coolant (the rest leaves as work and exhaust heat). Part of the friction heats the oil, which
passes it to the coolant; ring and skirt friction heats the bores directly. The radiator's conductance grows with air speed (vehicle motion or the fan) and is
gated by the thermostat. Capacities and conductances scale with displacement; the vehicle may fit
its own radiator. Hot coolant heats the intake charge, which feeds the knock model; cold oil adds
friction. All coefficients are (estimate), see docs/ENGINE_MODEL.md.

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")
local EngineGeometry = require("./EngineGeometry")

type EngineConfiguration = EngineTypes.EngineConfiguration
type EngineState = EngineTypes.EngineState
type ThermalModel = EngineTypes.ThermalModel

local LITRES_PER_CUBIC_METRE = 1000

local EngineThermal = {}

local function GetLitres(config: EngineConfiguration): number
    return EngineGeometry.GetDisplacement(config) * LITRES_PER_CUBIC_METRE
end

-- Chemical power of the fuel that can burn (fuel beyond stoichiometric leaves unburned)
function EngineThermal.GetFuelPower(config: EngineConfiguration, fuelMassFlow: number, lambda: number): number
    return fuelMassFlow * config.Fuel.LowerHeatingValue * math.min(lambda, 1)
end

-- W into the cooling system (coolant directly + friction through the oil) at a steady operating point
function EngineThermal.GetHeatLoad(config: EngineConfiguration, fuelPower: number, frictionPower: number): number
    return config.Thermal.CoolantHeatFraction * fuelPower + math.max(frictionPower, 0)
end

function EngineThermal.GetDefaultRadiator(config: EngineConfiguration): number
    return config.Thermal.RadiatorPerLitre * GetLitres(config)
end

function EngineThermal.GetThermostatOpening(thermal: ThermalModel, coolantTemperature: number): number
    local span = thermal.ThermostatFullTemperature - thermal.ThermostatOpenTemperature
    return math.clamp((coolantTemperature - thermal.ThermostatOpenTemperature) / span, 0, 1)
end

-- W/K from coolant to air through the radiator
function EngineThermal.GetRadiatorConductance(thermal: ThermalModel, radiator: number, airSpeed: number, thermostatOpening: number): number
    local airFactor = (math.max(airSpeed, 0) / thermal.RadiatorReferenceAirSpeed) ^ thermal.RadiatorAirSpeedExponent
    local flow = thermal.ThermostatLeak + (1 - thermal.ThermostatLeak) * thermostatOpening

    return radiator * airFactor * flow
end

function EngineThermal.GetIntakeTemperature(thermal: ThermalModel, ambient: number, coolantTemperature: number): number
    return ambient + thermal.ChargeHeating * (coolantTemperature - ambient)
end

-- Friction multiplier from oil viscosity: ColdFrictionIncrease extra at ambient, none when warm
function EngineThermal.GetFrictionFactor(thermal: ThermalModel, ambient: number, oilTemperature: number): number
    local span = math.max(thermal.WarmOilTemperature - ambient, 1)
    local cold = math.clamp((thermal.WarmOilTemperature - oilTemperature) / span, 0, 1)

    return 1 + thermal.ColdFrictionIncrease * cold
end

-- Sets the temperature fields of a new state
function EngineThermal.Reset(config: EngineConfiguration, state: EngineState, temperature: number, ambient: number)
    local thermal = config.Thermal
    state.CoolantTemperature = temperature
    state.OilTemperature = temperature
    state.IntakeTemperature = EngineThermal.GetIntakeTemperature(thermal, ambient, temperature)
    state.ThermostatOpening = EngineThermal.GetThermostatOpening(thermal, temperature)
    state.FanOn = false
    state.HeatToCoolant = 0
    state.HeatRejected = 0
end

-- radiator: W/K at the reference air speed (nil = the engine's default per-litre radiator)
function EngineThermal.Step(config: EngineConfiguration, state: EngineState, fuelPower: number, frictionPower: number, airSpeed: number, radiator: number?, ambient: number, dt: number)
    local thermal = config.Thermal
    local litres = GetLitres(config)
    local coolant = state.CoolantTemperature
    local oil = state.OilTemperature

    if coolant >= thermal.FanOnTemperature then
        state.FanOn = true
    elseif coolant <= thermal.FanOffTemperature then
        state.FanOn = false
    end

    local opening = EngineThermal.GetThermostatOpening(thermal, coolant)
    local effectiveAirSpeed = math.max(airSpeed, if state.FanOn then thermal.FanAirSpeed else thermal.NaturalAirSpeed)
    local radiatorConductance = EngineThermal.GetRadiatorConductance(thermal, radiator or EngineThermal.GetDefaultRadiator(config), effectiveAirSpeed, opening)
    local blockConductance = thermal.BlockConvectionPerLitre * litres

    local friction = math.max(frictionPower, 0)
    local frictionToOil = thermal.FrictionToOilFraction * friction
    local heatIn = thermal.CoolantHeatFraction * fuelPower + (friction - frictionToOil)
    local oilToCoolant = thermal.OilToCoolantPerLitre * litres * (oil - coolant)
    local rejected = (radiatorConductance + blockConductance) * (coolant - ambient)

    state.CoolantTemperature = coolant + (heatIn + oilToCoolant - rejected) / (thermal.HeatCapacityPerLitre * litres) * dt
    state.OilTemperature = oil + (frictionToOil - oilToCoolant) / (thermal.OilHeatCapacityPerLitre * litres) * dt
    state.IntakeTemperature = EngineThermal.GetIntakeTemperature(thermal, ambient, state.CoolantTemperature)
    state.ThermostatOpening = opening
    state.HeatToCoolant = heatIn + frictionToOil
    state.HeatRejected = rejected
end

return EngineThermal

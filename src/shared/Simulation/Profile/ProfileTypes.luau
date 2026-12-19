--!strict

-- Saved player data (Phase 12). Everything here is plain data that DataStore can hold: string keys,
-- arrays and numbers. Builds are stored as part ids only; what a part is comes from the catalogue.

local EngineTypes = require("../Engine/EngineTypes")
local VehiclePartTypes = require("../Vehicle/VehiclePartTypes")

export type SavedEngine = {
    Name: string,
    Assembly: EngineTypes.EngineAssembly, -- Parts, settings and tune
    Record: EngineTypes.EngineRecord, -- Mileage, condition and rebuilds; only the server changes it
}

export type SavedVehicle = {
    Name: string,
    Vehicle: VehiclePartTypes.VehicleAssembly, -- Chassis, tyres, suspension, aero and gearing
}

-- What the player races with against other players
export type RaceSetup = {
    Engine: number?, -- Index into Engines
    Vehicle: number?, -- Index into Vehicles
    LaunchRpm: number?, -- nil = DragRace default for the engine
    ShiftRpm: number?,
}

export type RaceRecord = {
    Races: number,
    Wins: number,
    BestQuarterMile: number?, -- s, best ET in a player race
}

export type Profile = {
    Version: number,
    Inventory: { [string]: boolean }, -- Owned part ids (engine and vehicle parts)
    Engines: { SavedEngine },
    Vehicles: { SavedVehicle },
    Active: RaceSetup,
    Record: RaceRecord,
}

-- What other players may see of a profile
export type PublicGarage = {
    Engines: { SavedEngine },
    Vehicles: { SavedVehicle },
    Active: RaceSetup,
    Record: RaceRecord,
}

export type ProfileResponse = {
    Ok: boolean,
    Error: string?,
    Profile: Profile?,
    Garage: PublicGarage?,
    Persistence: string?, -- How the profile is stored, for the client to show
}

return {}

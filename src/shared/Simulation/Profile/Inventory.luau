--!strict

--[[
    Which parts a player owns. Owning a part means it can go in any number of saved builds; parts
    are designs, not individual pieces (no wear carried between sessions).

    There is no currency yet. SANDBOX starts every player with the whole catalogue so nothing is
    locked while the economy is undecided; with SANDBOX off a new player gets only the parts of
    the starter presets and the rest must be granted by the server.
]]

local ComponentConfig = require("../../Components/ComponentConfig")
local VehiclePartConfig = require("../../Vehicle/VehiclePartConfig")
local AssemblyConfig = require("../../Engine/AssemblyConfig")
local VehicleAssemblyConfig = require("../../Vehicle/VehicleAssemblyConfig")
local EngineTypes = require("../Engine/EngineTypes")
local VehiclePartTypes = require("../Vehicle/VehiclePartTypes")

export type Inventory = { [string]: boolean }

local Inventory = {}

Inventory.SANDBOX = true -- (game design) every part unlocked until the economy is designed
Inventory.STARTER_ENGINES = { "Stock", "Bike" }
Inventory.STARTER_VEHICLES = { "Hatchback", "Supersport" }

-- Every part id in both catalogues (read-only)
local KNOWN: { [string]: boolean } = {}
for _, definition in ComponentConfig do
    KNOWN[definition.Id] = true
end
for _, definition in VehiclePartConfig do
    KNOWN[definition.Id] = true
end
table.freeze(KNOWN)

function Inventory.IsKnownPart(id: string): boolean
    return KNOWN[id] == true
end

local function AddEngine(inventory: Inventory, assembly: EngineTypes.EngineAssembly)
    for _, id in assembly.Parts :: any do
        inventory[id] = true
    end
end

local function AddVehicle(inventory: Inventory, vehicle: VehiclePartTypes.VehicleAssembly)
    for _, id in vehicle.Parts :: any do
        inventory[id] = true
    end
end

function Inventory.Starter(sandbox: boolean?): Inventory
    local inventory: Inventory = {}
    if sandbox == nil then sandbox = Inventory.SANDBOX end
    if sandbox then
        for id in KNOWN do
            inventory[id] = true
        end
        return inventory
    end
    for _, key in Inventory.STARTER_ENGINES do
        AddEngine(inventory, (AssemblyConfig.Presets :: any)[key])
    end
    for _, key in Inventory.STARTER_VEHICLES do
        AddVehicle(inventory, (VehicleAssemblyConfig.Presets :: any)[key])
    end
    return inventory
end

function Inventory.Owns(inventory: Inventory, id: string): boolean
    return inventory[id] == true
end

-- Returns false for an id that is not in either catalogue
function Inventory.Grant(inventory: Inventory, id: string): boolean
    if not KNOWN[id] then return false end
    inventory[id] = true
    return true
end

-- Part ids of a build the player does not own, sorted
function Inventory.Missing(inventory: Inventory, engine: EngineTypes.EngineAssembly?, vehicle: VehiclePartTypes.VehicleAssembly?): { string }
    local missing: { string } = {}
    local seen: { [string]: boolean } = {}
    local function Check(parts: any)
        for _, id in parts do
            if inventory[id] or seen[id] then continue end
            seen[id] = true
            table.insert(missing, id)
        end
    end
    if engine then Check(engine.Parts) end
    if vehicle then Check(vehicle.Parts) end
    table.sort(missing)
    return missing
end

-- Drops anything that is not a known part id
function Inventory.Sanitize(raw: any): (Inventory, number)
    local inventory: Inventory = {}
    local dropped = 0
    if type(raw) ~= "table" then return inventory, 0 end
    for id, owned in raw do
        if type(id) == "string" and owned == true and KNOWN[id] then
            inventory[id] = true
        else
            dropped += 1
        end
    end
    return inventory, dropped
end

return Inventory

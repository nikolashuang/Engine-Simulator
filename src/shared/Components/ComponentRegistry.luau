--!strict

--[[
    Read-only index over the parts catalogue. Built once at require time; every definition is
    frozen so nothing at runtime can change what a part is. Typed getters return nil for an
    unknown id or an id from a different category.
]]

local ComponentTypes = require("./ComponentTypes")
local ComponentConfig = require("./ComponentConfig")

type ComponentCategory = ComponentTypes.ComponentCategory
type ComponentDefinition = ComponentTypes.ComponentDefinition

export type Registry = {
    ById: { [string]: ComponentDefinition },
    ByCategory: { [string]: { ComponentDefinition } },
}

local CATEGORIES: { ComponentCategory } = {
    "Block",
    "Crankshaft",
    "Pistons",
    "ConnectingRods",
    "CylinderHead",
    "Camshaft",
    "Intake",
    "Exhaust",
    "Flywheel",
    "Turbo",
}

local ComponentRegistry = {}

ComponentRegistry.CATEGORIES = table.freeze(CATEGORIES)
ComponentRegistry.OPTIONAL_CATEGORIES = table.freeze({ Turbo = true } :: { [string]: boolean })

-- Builds a registry from any list, so tests can register edge-case parts without touching the catalogue
function ComponentRegistry.Build(definitions: { ComponentDefinition }): Registry
    local byId: { [string]: ComponentDefinition } = {}
    local byCategory: { [string]: { ComponentDefinition } } = {}

    for _, category in CATEGORIES do
        byCategory[category] = {}
    end

    for _, definition in definitions do
        local entry = definition :: any
        if type(entry.Id) ~= "string" or entry.Id == "" then
            error("Component definition is missing an Id", 2)
        end
        if byId[entry.Id] then
            error(`Duplicate component id "{entry.Id}"`, 2)
        end
        local list = byCategory[entry.Category]
        if not list then
            error(`Component "{entry.Id}" has unknown category "{tostring(entry.Category)}"`, 2)
        end

        local frozen = table.freeze(table.clone(entry)) :: ComponentDefinition
        byId[entry.Id] = frozen
        table.insert(list, frozen)
    end

    for _, category in CATEGORIES do
        table.freeze(byCategory[category])
    end

    return table.freeze({
        ById = table.freeze(byId),
        ByCategory = table.freeze(byCategory),
    })
end

ComponentRegistry.Default = ComponentRegistry.Build(ComponentConfig)

function ComponentRegistry.Get(registry: Registry, id: string): ComponentDefinition?
    return registry.ById[id]
end

function ComponentRegistry.GetCategory(registry: Registry, category: ComponentCategory): { ComponentDefinition }
    return registry.ByCategory[category] or {}
end

local function GetTyped(registry: Registry, id: string, category: ComponentCategory): any
    local definition = registry.ById[id] :: any
    if not definition or definition.Category ~= category then return nil end

    return definition
end

function ComponentRegistry.GetBlock(registry: Registry, id: string): ComponentTypes.BlockDefinition?
    return GetTyped(registry, id, "Block")
end

function ComponentRegistry.GetCrankshaft(registry: Registry, id: string): ComponentTypes.CrankshaftDefinition?
    return GetTyped(registry, id, "Crankshaft")
end

function ComponentRegistry.GetPistons(registry: Registry, id: string): ComponentTypes.PistonDefinition?
    return GetTyped(registry, id, "Pistons")
end

function ComponentRegistry.GetConnectingRods(registry: Registry, id: string): ComponentTypes.ConnectingRodDefinition?
    return GetTyped(registry, id, "ConnectingRods")
end

function ComponentRegistry.GetCylinderHead(registry: Registry, id: string): ComponentTypes.CylinderHeadDefinition?
    return GetTyped(registry, id, "CylinderHead")
end

function ComponentRegistry.GetCamshaft(registry: Registry, id: string): ComponentTypes.CamshaftDefinition?
    return GetTyped(registry, id, "Camshaft")
end

function ComponentRegistry.GetIntake(registry: Registry, id: string): ComponentTypes.IntakeDefinition?
    return GetTyped(registry, id, "Intake")
end

function ComponentRegistry.GetExhaust(registry: Registry, id: string): ComponentTypes.ExhaustDefinition?
    return GetTyped(registry, id, "Exhaust")
end

function ComponentRegistry.GetFlywheel(registry: Registry, id: string): ComponentTypes.FlywheelDefinition?
    return GetTyped(registry, id, "Flywheel")
end

function ComponentRegistry.GetTurbo(registry: Registry, id: string): ComponentTypes.TurboDefinition?
    return GetTyped(registry, id, "Turbo")
end

return ComponentRegistry

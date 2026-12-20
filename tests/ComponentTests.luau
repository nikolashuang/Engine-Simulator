--!strict

local TestRunner = require("./TestRunner")
local ComponentTypes = require("../src/shared/Components/ComponentTypes")
local ComponentConfig = require("../src/shared/Components/ComponentConfig")
local ComponentRegistry = require("../src/shared/Components/ComponentRegistry")

local ExpectTrue = TestRunner.ExpectTrue
local ExpectEqual = TestRunner.ExpectEqual
local ExpectError = TestRunner.ExpectError

local registry = ComponentRegistry.Default

return function(test: TestRunner.TestContext)
    test.Case("every catalogue part is registered once", function()
        local count = 0
        for _ in registry.ById do
            count += 1
        end
        ExpectEqual(count, #ComponentConfig, "registered parts")
    end)

    test.Case("every required category has at least one part", function()
        for _, category in ComponentRegistry.CATEGORIES do
            if ComponentRegistry.OPTIONAL_CATEGORIES[category] then continue end -- No motorcycle has a turbo yet
            ExpectTrue(#ComponentRegistry.GetCategory(registry, category) > 0, `no {category} parts`)
        end
    end)

    test.Case("ids follow the CATEGORY_DETAIL pattern", function()
        for id in registry.ById do
            ExpectTrue(string.match(id, "^[A-Z0-9]+_[A-Z0-9_]+$") ~= nil, `bad id {id}`)
        end
    end)

    test.Case("every numeric field is finite and positive except crown volume and an inline bank angle", function()
        -- A crank-driven supercharger has no turbine, wastegate or intercooler, so those may be 0
        local SUPERCHARGER_UNUSED = { TurbineEfficiency = true, TurbineArea = true, WastegateArea = true, SpringBoost = true, IntercoolerEffectiveness = true, IntercoolerPressureLoss = true }
        for id, definition in registry.ById do
            for field, value in definition :: any do
                if type(value) ~= "number" then continue end
                ExpectTrue(value == value and math.abs(value) < math.huge, `{id}.{field} is not finite`)
                if (definition :: any).DriveRatio and SUPERCHARGER_UNUSED[field] then
                    ExpectTrue(value >= 0, `{id}.{field} must not be negative`)
                elseif field == "BankAngle" then
                    ExpectTrue(value >= 0 and value < 180, `{id}.BankAngle out of range`)
                elseif field ~= "CrownVolume" then
                    ExpectTrue(value > 0, `{id}.{field} must be positive`)
                end
            end
        end
    end)

    test.Case("definitions and indexes are frozen", function()
        local block = ComponentRegistry.Get(registry, "BLK_I4_600_SS") :: any
        ExpectTrue(block ~= nil)
        ExpectError(function()
            block.DeckHeight = 1
        end, "definition was writable")
        ExpectError(function()
            (registry.ById :: any).NEW_PART = block
        end, "index was writable")
        ExpectTrue(table.isfrozen(ComponentRegistry.GetCategory(registry, "Block")))
    end)

    test.Case("typed getters reject parts from another category", function()
        ExpectTrue(ComponentRegistry.GetBlock(registry, "BLK_I4_600_SS") ~= nil)
        ExpectTrue(ComponentRegistry.GetBlock(registry, "CRK_438_SS") == nil)
        ExpectTrue(ComponentRegistry.GetCamshaft(registry, "MISSING") == nil)
    end)

    test.Case("duplicate ids are rejected", function()
        local first = ComponentConfig[1]
        ExpectError(function()
            ComponentRegistry.Build({ first, first })
        end)
    end)

    test.Case("unknown categories are rejected", function()
        local broken = table.clone(ComponentConfig[1]) :: any
        broken.Id = "BAD_CATEGORY"
        broken.Category = "Supercharger"
        ExpectError(function()
            ComponentRegistry.Build({ broken :: ComponentTypes.ComponentDefinition })
        end)
    end)
end

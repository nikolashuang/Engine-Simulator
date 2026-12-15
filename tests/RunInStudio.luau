--!strict

--[[
    Studio runner. With `rojo serve` connected, the tests and a copy of src/shared are mounted
    under ServerStorage.TestEnvironment. Paste into the command bar (or run via MCP):

        require(game:GetService("ServerStorage").TestEnvironment.tests.RunInStudio)()

    Output goes to the Output window. Returns the summary table.
]]

local TestRunner = require("./TestRunner")
local TestSuites = require("./TestSuites")

return function(): TestRunner.Summary
    return TestRunner.RunAll(TestSuites)
end

--!strict

-- Lune runner: lune run tests/run
-- Studio runner: see tests/RunInStudio.luau

local process = require("@lune/process")

local TestRunner = require("./TestRunner")
local TestSuites = require("./TestSuites")

local summary = TestRunner.RunAll(TestSuites)
process.exit(if summary.Failed == 0 then 0 else 1)

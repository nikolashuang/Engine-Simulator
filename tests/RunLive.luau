--!strict

-- Lune runner for the live driving suite alone: lune run tests/RunLive
-- (Add { Name = "Live", Suite = require("./LiveTests") } to TestSuites to run it with everything.)

local process = require("@lune/process")

local TestRunner = require("./TestRunner")

local summary = TestRunner.RunAll({ { Name = "Live", Suite = require("./LiveTests") } })
process.exit(if summary.Failed == 0 then 0 else 1)

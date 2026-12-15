--!strict

-- Minimal dependency-free test harness. Works in Lune; nothing here touches Roblox APIs.

export type TestContext = {
    Case: (name: string, body: () -> ()) -> (),
}

export type SuiteEntry = {
    Name: string,
    Suite: (TestContext) -> (),
}

export type Summary = {
    Passed: number,
    Failed: number,
    Failures: { string },
}

local TestRunner = {}

local results: Summary = {
    Passed = 0,
    Failed = 0,
    Failures = {},
}

local currentSuite = ""

local function Fail(message: string)
    error(message, 3)
end

function TestRunner.ExpectTrue(value: boolean, message: string?)
    if not value then Fail(message or "expected true") end
end

function TestRunner.ExpectEqual(actual: any, expected: any, message: string?)
    if actual ~= expected then
        Fail(`{message or "values differ"}: expected {tostring(expected)}, got {tostring(actual)}`)
    end
end

-- Relative tolerance by default, absolute when expected is 0
function TestRunner.ExpectNear(actual: number, expected: number, tolerance: number?, message: string?)
    local allowed = tolerance or 1e-9
    local difference = math.abs(actual - expected)
    local scale = if expected == 0 then 1 else math.abs(expected)

    if not (difference <= allowed * scale) then
        Fail(`{message or "not near"}: expected {expected}, got {actual} (tolerance {allowed})`)
    end
end

function TestRunner.ExpectFinite(value: number, message: string?)
    if value ~= value or value == math.huge or value == -math.huge then
        Fail(`{message or "value is not finite"}: {tostring(value)}`)
    end
end

function TestRunner.ExpectError(body: () -> (), message: string?)
    local ok = pcall(body)
    if ok then Fail(message or "expected an error") end
end

local function Case(name: string, body: () -> ())
    local ok, err = pcall(body)
    if ok then
        results.Passed += 1
        print(`  PASS  {name}`)
    else
        results.Failed += 1
        local line = `{currentSuite} > {name}: {tostring(err)}`
        table.insert(results.Failures, line)
        print(`  FAIL  {name}\n        {tostring(err)}`)
    end
end

function TestRunner.RunSuite(name: string, suite: (TestContext) -> ())
    currentSuite = name
    print(`\n{name}`)
    suite({ Case = Case })
end

-- Runs every suite from a clean slate. Used by both the Lune and the Studio runners.
function TestRunner.RunAll(suites: { SuiteEntry }): Summary
    results = {
        Passed = 0,
        Failed = 0,
        Failures = {},
    }

    for _, entry in suites do
        TestRunner.RunSuite(entry.Name, entry.Suite)
    end

    TestRunner.Summarize()

    return results
end

function TestRunner.Summarize(): boolean
    print(`\n{results.Passed} passed, {results.Failed} failed`)
    for _, failure in results.Failures do
        print(`  - {failure}`)
    end

    return results.Failed == 0
end

return TestRunner

--!strict

-- One player's dyno room: checks a request, builds the engine, runs the sweep and keeps the
-- last few runs. Pure so it runs under Lune; DynoService owns one per player and passes the time in.

local DynoTypes = require("./DynoTypes")
local DynoRequest = require("./DynoRequest")
local DynoReport = require("./DynoReport")
local EngineAssembly = require("../Engine/EngineAssembly")
local EngineDyno = require("../Engine/EngineDyno")

type DynoRun = DynoTypes.DynoRun

export type Session = {
    Runs: { DynoRun }, -- Oldest first
    NextId: number,
    LastRunTime: number, -- s, -inf before the first run
}

export type RunResponse = {
    Ok: boolean,
    Run: DynoRun?,
    Error: string?,
}

local DynoSession = {}

DynoSession.HISTORY_SIZE = 8
DynoSession.MIN_INTERVAL = 1 -- s between runs per player, so the server cannot be flooded

function DynoSession.New(): Session
    return {
        Runs = {},
        NextId = 1,
        LastRunTime = -math.huge,
    }
end

function DynoSession.Run(session: Session, raw: any, now: number): RunResponse
    if now - session.LastRunTime < DynoSession.MIN_INTERVAL then
        return { Ok = false, Error = "The dyno is still cooling down. Try again in a second." }
    end

    local request, problem = DynoRequest.Sanitize(raw)
    if not request then return { Ok = false, Error = problem } end
    session.LastRunTime = now

    local assembly = DynoRequest.ToAssembly(request)
    local result = EngineAssembly.Build(assembly)
    local dyno = if result.Config then EngineDyno.RunSweep(result.Config) else nil

    local run = DynoReport.Create(session.NextId, assembly, result, dyno)
    session.NextId += 1
    table.insert(session.Runs, run)
    while #session.Runs > DynoSession.HISTORY_SIZE do
        table.remove(session.Runs, 1)
    end

    return { Ok = true, Run = run }
end

function DynoSession.GetRun(session: Session, id: number): DynoRun?
    for _, run in session.Runs do
        if run.Id == id then return run end
    end
    return nil
end

return DynoSession

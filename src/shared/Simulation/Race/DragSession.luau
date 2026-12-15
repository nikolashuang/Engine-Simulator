--!strict

-- One player's drag strip: checks a request and runs the race. Pure so it runs under Lune;
-- DragService owns one per player and passes the time in.

local RaceTypes = require("./RaceTypes")
local DragRequest = require("./DragRequest")
local DragRace = require("./DragRace")

export type Session = {
    LastRunTime: number, -- s, -inf before the first race
    Races: number,
}

export type RaceResponse = {
    Ok: boolean,
    Result: RaceTypes.RaceResult?,
    Error: string?,
}

local DragSession = {}

DragSession.MIN_INTERVAL = 2 -- s between races per player

function DragSession.New(): Session
    return { LastRunTime = -math.huge, Races = 0 }
end

function DragSession.Run(session: Session, raw: any, now: number): RaceResponse
    if now - session.LastRunTime < DragSession.MIN_INTERVAL then
        return { Ok = false, Error = "The strip is being reset. Try again in a moment." }
    end

    local entrants, problem = DragRequest.Sanitize(raw)
    if not entrants then return { Ok = false, Error = problem } end
    session.LastRunTime = now
    session.Races += 1

    return { Ok = true, Result = DragRace.Run(entrants) }
end

return DragSession

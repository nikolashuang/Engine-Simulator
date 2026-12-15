--!strict

--[[
    Player-versus-player drag racing (Phase 12). Players challenge each other; when a challenge
    is accepted the server races both players' saved setups (never anything the clients send)
    and keeps the last races so anyone can spectate them. Pure so it runs under Lune; players
    are identified by UserId and the server passes the time in.
]]

export type Challenge = {
    From: number, -- UserId
    To: number,
    Created: number, -- s
    Event: string, -- "Drag" or a circuit TrackId
}

export type RaceSummary = {
    Id: number,
    Event: string,
    Time: number, -- s, server clock when it ran
    Players: { number }, -- UserIds, lane order
    Names: { string },
    Winner: number?, -- Lane index
    Margin: number?,
    Result: any, -- RaceTypes.RaceResult for drag, CircuitRace.CircuitResult for a circuit
}

-- What the lobby list shows; no telemetry
export type RaceListing = {
    Id: number,
    Event: string,
    Names: { string },
    Winner: number?,
    Margin: number?,
    FinishTimes: { number? },
}

export type Lobby = {
    Challenges: { Challenge },
    Recent: { RaceSummary }, -- Newest first
    NextId: number,
    LastChallenge: { [number]: number }, -- UserId -> time of their last challenge
}

local RaceLobby = {}

RaceLobby.CHALLENGE_TIMEOUT = 30 -- s an unanswered challenge stays open
RaceLobby.MIN_CHALLENGE_INTERVAL = 3 -- s between challenges from one player
RaceLobby.MAX_OUTGOING = 3 -- open challenges per player
RaceLobby.MAX_RECENT = 10 -- races kept for spectating

function RaceLobby.New(): Lobby
    return { Challenges = {}, Recent = {}, NextId = 1, LastChallenge = {} }
end

function RaceLobby.Expire(lobby: Lobby, now: number)
    for index = #lobby.Challenges, 1, -1 do
        if now - lobby.Challenges[index].Created > RaceLobby.CHALLENGE_TIMEOUT then
            table.remove(lobby.Challenges, index)
        end
    end
end

local function Find(lobby: Lobby, from: number, to: number): number?
    for index, challenge in lobby.Challenges do
        if challenge.From == from and challenge.To == to then return index end
    end
    return nil
end

function RaceLobby.Challenge(lobby: Lobby, from: number, to: number, now: number, event: string?): (boolean, string?)
    RaceLobby.Expire(lobby, now)
    if from == to then return false, "You cannot race yourself." end
    local last = lobby.LastChallenge[from]
    if last and now - last < RaceLobby.MIN_CHALLENGE_INTERVAL then return false, "Wait a moment before challenging again." end
    if Find(lobby, from, to) then return false, "You already challenged that player." end
    if Find(lobby, to, from) then return false, "That player already challenged you; accept it instead." end

    local outgoing = 0
    for _, challenge in lobby.Challenges do
        if challenge.From == from then outgoing += 1 end
    end
    if outgoing >= RaceLobby.MAX_OUTGOING then return false, `You can have {RaceLobby.MAX_OUTGOING} open challenges at most.` end

    lobby.LastChallenge[from] = now
    table.insert(lobby.Challenges, { From = from, To = to, Created = now, Event = event or "Drag" })
    return true, nil
end

-- Removes the challenge and returns it; the caller runs the race
function RaceLobby.Accept(lobby: Lobby, to: number, from: number, now: number): (Challenge?, string?)
    RaceLobby.Expire(lobby, now)
    local index = Find(lobby, from, to)
    if not index then return nil, "That challenge has expired." end
    return table.remove(lobby.Challenges, index), nil
end

function RaceLobby.Decline(lobby: Lobby, to: number, from: number): boolean
    local index = Find(lobby, from, to)
    if not index then return false end
    table.remove(lobby.Challenges, index)
    return true
end

function RaceLobby.GetIncoming(lobby: Lobby, userId: number, now: number): { Challenge }
    RaceLobby.Expire(lobby, now)
    local incoming = {}
    for _, challenge in lobby.Challenges do
        if challenge.To == userId then table.insert(incoming, table.clone(challenge)) end
    end
    return incoming
end

-- A player leaving withdraws every challenge to or from them
function RaceLobby.RemovePlayer(lobby: Lobby, userId: number)
    for index = #lobby.Challenges, 1, -1 do
        local challenge = lobby.Challenges[index]
        if challenge.From == userId or challenge.To == userId then
            table.remove(lobby.Challenges, index)
        end
    end
    lobby.LastChallenge[userId] = nil
end

function RaceLobby.AddRace(lobby: Lobby, players: { number }, names: { string }, result: any, now: number, event: string?): RaceSummary
    local summary: RaceSummary = {
        Id = lobby.NextId,
        Event = event or "Drag",
        Time = now,
        Players = table.clone(players),
        Names = table.clone(names),
        Winner = result.Winner,
        Margin = result.Margin,
        Result = result,
    }
    lobby.NextId += 1
    table.insert(lobby.Recent, 1, summary)
    while #lobby.Recent > RaceLobby.MAX_RECENT do
        table.remove(lobby.Recent)
    end
    return summary
end

function RaceLobby.GetRace(lobby: Lobby, id: any): RaceSummary?
    for _, summary in lobby.Recent do
        if summary.Id == id then return summary end
    end
    return nil
end

function RaceLobby.GetListing(summary: RaceSummary): RaceListing
    local finishTimes: { number? } = {}
    for index, lane in summary.Result.Lanes do
        finishTimes[index] = if lane.Slip then lane.Slip.QuarterMile else lane.FinishTime
    end
    return { Id = summary.Id, Event = summary.Event, Names = table.clone(summary.Names), Winner = summary.Winner, Margin = summary.Margin, FinishTimes = finishTimes }
end

function RaceLobby.GetRecentListings(lobby: Lobby): { RaceListing }
    local listings = {}
    for _, summary in lobby.Recent do
        table.insert(listings, RaceLobby.GetListing(summary))
    end
    return listings
end

return RaceLobby

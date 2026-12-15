--!strict

--[[
    Team competition (Phase 13). Players join a team for the server session; every player race
    awards points by finishing position to each finisher's team. Pure; RaceService owns one.
    The points table is a game-design choice, not physics.
]]

export type TeamRow = {
    Team: string,
    Points: number,
    Races: number, -- Race entries by team members
    Wins: number,
    Members: number,
}

export type Standings = {
    Teams: { [string]: TeamRow },
    Membership: { [number]: string }, -- UserId -> team
}

local TeamStandings = {}

TeamStandings.TEAMS = table.freeze({ "Red", "Blue", "Green", "Gold" })
TeamStandings.POINTS = table.freeze({ 10, 6, 4, 3, 2, 1 }) -- (game design) by finishing position

function TeamStandings.New(): Standings
    local teams: { [string]: TeamRow } = {}
    for _, name in TeamStandings.TEAMS do
        teams[name] = { Team = name, Points = 0, Races = 0, Wins = 0, Members = 0 }
    end
    return { Teams = teams, Membership = {} }
end

-- team nil leaves any team
function TeamStandings.Join(standings: Standings, userId: number, team: string?): (boolean, string?)
    if team ~= nil and not standings.Teams[team] then return false, "Unknown team." end
    local current = standings.Membership[userId]
    if current then standings.Teams[current].Members -= 1 end
    standings.Membership[userId] = team
    if team then standings.Teams[team].Members += 1 end
    return true, nil
end

function TeamStandings.GetTeam(standings: Standings, userId: number): string?
    return standings.Membership[userId]
end

-- finishers: UserIds in finishing order (non-finishers left out); others: everyone else who raced
function TeamStandings.AddRace(standings: Standings, finishers: { number }, others: { number }?)
    for position, userId in finishers do
        local team = standings.Membership[userId]
        if not team then continue end
        local row = standings.Teams[team]
        row.Points += TeamStandings.POINTS[position] or 0
        row.Races += 1
        if position == 1 then row.Wins += 1 end
    end
    for _, userId in others or {} do
        local team = standings.Membership[userId]
        if team then standings.Teams[team].Races += 1 end
    end
end

-- Most points first, then wins, then name
function TeamStandings.GetTable(standings: Standings): { TeamRow }
    local rows: { TeamRow } = {}
    for _, name in TeamStandings.TEAMS do
        table.insert(rows, table.clone(standings.Teams[name]))
    end
    table.sort(rows, function(a: TeamRow, b: TeamRow): boolean
        if a.Points ~= b.Points then return a.Points > b.Points end
        if a.Wins ~= b.Wins then return a.Wins > b.Wins end
        return a.Team < b.Team
    end)
    return rows
end

function TeamStandings.RemovePlayer(standings: Standings, userId: number)
    TeamStandings.Join(standings, userId, nil)
end

return TeamStandings

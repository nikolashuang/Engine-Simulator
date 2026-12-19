--!strict

-- Handles one profile request from a client: {Action, ...}. Pure so it runs under Lune;
-- ProfileService passes in the player's profile and saves it when Changed is true.

local ProfileTypes = require("./ProfileTypes")
local PlayerProfile = require("./PlayerProfile")

type Profile = ProfileTypes.Profile

export type Session = {
    LastRequestTime: number, -- s, -inf before the first request
}

export type Result = {
    Response: ProfileTypes.ProfileResponse,
    Changed: boolean, -- The profile changed and should be saved
}

local ProfileRequest = {}

ProfileRequest.MIN_INTERVAL = 0.25 -- s between requests per player
ProfileRequest.ACTIONS = table.freeze({ "Get", "SaveEngine", "DeleteEngine", "RebuildEngine", "SaveVehicle", "DeleteVehicle", "SetActive" })

function ProfileRequest.NewSession(): Session
    return { LastRequestTime = -math.huge }
end

local function Fail(message: string?): Result
    return { Response = { Ok = false, Error = message or "The request was refused." }, Changed = false }
end

local function Done(profile: Profile, ok: boolean, problem: string?): Result
    if not ok then return Fail(problem) end
    return { Response = { Ok = true, Profile = PlayerProfile.Copy(profile) }, Changed = true }
end

function ProfileRequest.Handle(session: Session, profile: Profile, raw: any, now: number): Result
    if now - session.LastRequestTime < ProfileRequest.MIN_INTERVAL then return Fail("Too many requests; wait a moment.") end
    session.LastRequestTime = now
    if type(raw) ~= "table" or type(raw.Action) ~= "string" then return Fail("Request needs an Action.") end

    local action = raw.Action
    if action == "Get" then
        return { Response = { Ok = true, Profile = PlayerProfile.Copy(profile) }, Changed = false }
    elseif action == "SaveEngine" then
        return Done(profile, PlayerProfile.SaveEngine(profile, raw.Slot, raw.Engine))
    elseif action == "DeleteEngine" then
        return Done(profile, PlayerProfile.DeleteEngine(profile, raw.Slot))
    elseif action == "RebuildEngine" then
        return Done(profile, PlayerProfile.RebuildEngine(profile, raw.Slot, raw.Kind))
    elseif action == "SaveVehicle" then
        return Done(profile, PlayerProfile.SaveVehicle(profile, raw.Slot, raw.Vehicle))
    elseif action == "DeleteVehicle" then
        return Done(profile, PlayerProfile.DeleteVehicle(profile, raw.Slot))
    elseif action == "SetActive" then
        return Done(profile, PlayerProfile.SetActive(profile, raw.Setup))
    end
    return Fail(`Unknown action {action}.`)
end

return ProfileRequest

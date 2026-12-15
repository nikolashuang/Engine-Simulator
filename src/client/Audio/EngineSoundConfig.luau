--!strict

--[[
    Engine sound profiles for the test bench. Presentation data only: sounds never feed back
    into the simulation.

    Each profile is one looping recording played back faster or slower with engine speed:
    PlaybackSpeed = rpm / RecordedRpm. RecordedRpm is the engine speed the loop sounds like at
    normal speed. It is (calibration) by ear: if the engine sounds too high at idle, raise it;
    too low, lower it.

    Assets are free Creator Store audio:
    - Car: "Car-Engine-Loop" by Roblox Resources (80317022777602)
    - Motorcycle: "motorcycle sound inline 4" by wispofremorse (98812161953798), uploader says self-made
    Alternatives that also loaded in Studio: motorcycle 70831916950640 ("motorcycle sound 2",
    same uploader), 109184135212677 ("Motorcycle High Rev"), car 6667206753 ("Engine Sound Loop 2").

    Loudness: the two recordings are mastered very differently (RMS over the clip measured in
    Studio with AudioPlayer:GetWaveformAsync: car 0.06, motorcycle 0.26), so Volume also evens
    them out. Volume = level wanted at full load and the rev limit (calibration, by ear).

    Loop region: neither file is cut to loop cleanly, so EngineAudio crossfades between two
    players over LoopStart..LoopEnd. The motorcycle clip has a louder blip at 7.1-7.3 s
    (RMS 0.32 vs 0.26), so its region stops before it.

    Pitch drift: the motorcycle recording is not at a steady rpm. Its main tone (FFT of the
    waveform in 0.4 s windows) rises from 382 Hz at 0.2 s to 412 Hz at 6.7 s, about 8%, so
    each loop crept upward and then dropped at the seam. PitchCurve holds those measurements
    relative to 400 Hz and EngineAudio divides each player's speed by it, so the pitch only
    follows the simulated rpm.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Interpolation = require(ReplicatedStorage.Shared.Utilities.Interpolation)

export type SoundProfile = {
    Asset: string,
    RecordedRpm: number, -- (calibration) engine speed the loop represents at PlaybackSpeed 1
    MinPlaybackSpeed: number,
    MaxPlaybackSpeed: number,
    Volume: number, -- At full load and the rev limit
    IdleVolumeFraction: number, -- Share of Volume at idle with no load
    OverrunMuffleDb: number, -- Treble cut with the throttle shut (engine braking sounds duller)
    LowGainDb: number, -- Fixed bass boost for the profile's tone
    HighGainDb: number, -- Fixed treble change for the profile's tone
    LoopStart: number, -- s of clip time where the loop region starts
    LoopEnd: number, -- s of clip time where the loop region ends
    Crossfade: number, -- s of clip time the two players overlap at the seam
    PitchCurve: Interpolation.Curve?, -- Pitch of the recording vs clip time (X s, Y relative to RecordedRpm); flattened on playback
}

local EngineSoundConfig = {}

EngineSoundConfig.Car = {
    Asset = "rbxassetid://80317022777602",
    RecordedRpm = 3000, -- (calibration) raised from 2500 for a deeper note
    MinPlaybackSpeed = 0.1,
    MaxPlaybackSpeed = 4,
    Volume = 0.6, -- (calibration)
    IdleVolumeFraction = 0.35,
    OverrunMuffleDb = -9,
    LowGainDb = 4, -- (calibration) deeper tone
    HighGainDb = -2, -- (calibration)
    LoopStart = 0.1,
    LoopEnd = 9.0, -- Clip is 9.17 s
    Crossfade = 0.4,
} :: SoundProfile

EngineSoundConfig.Motorcycle = {
    Asset = "rbxassetid://98812161953798",
    RecordedRpm = 8500, -- (calibration) raised from 6000: the bike sounded too high-pitched
    MinPlaybackSpeed = 0.1,
    MaxPlaybackSpeed = 4,
    Volume = 0.2, -- (calibration) about 1.4x the car's loudness after evening out the RMS
    IdleVolumeFraction = 0.3,
    OverrunMuffleDb = -9,
    LowGainDb = 4, -- (calibration) deeper tone
    HighGainDb = -3, -- (calibration) less buzz
    LoopStart = 0.1,
    LoopEnd = 6.9, -- Clip is 7.61 s; stops before the blip at 7.1 s
    Crossfade = 0.4,
    PitchCurve = { -- Measured from the recording, relative to 400 Hz
        { X = 0.2, Y = 0.956 },
        { X = 0.7, Y = 0.969 },
        { X = 1.2, Y = 0.990 },
        { X = 1.7, Y = 1.002 },
        { X = 2.2, Y = 0.999 },
        { X = 2.7, Y = 0.993 },
        { X = 3.2, Y = 0.993 },
        { X = 3.7, Y = 1.000 },
        { X = 4.2, Y = 1.005 },
        { X = 4.7, Y = 1.012 },
        { X = 5.2, Y = 1.017 },
        { X = 5.7, Y = 1.022 },
        { X = 6.2, Y = 1.025 },
        { X = 6.7, Y = 1.030 },
    },
} :: SoundProfile

return EngineSoundConfig

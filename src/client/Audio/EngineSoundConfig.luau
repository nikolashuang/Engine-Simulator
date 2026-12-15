--!strict

--[[
    Engine sound profiles for the test bench. Presentation data only: sounds never feed back
    into the simulation.

    Each profile is one looping recording played back faster or slower with engine speed:
    PlaybackSpeed = rpm / RecordedRpm. RecordedRpm is the engine speed the loop sounds like at
    normal speed. It is (calibration) by ear: if the engine sounds too high at idle, raise it;
    too low, lower it.

    ForEngine picks a profile from the engine's layout and cylinder count, so each engine type
    has its own character (a V8 burble, a flat-4 thrum, a single's thump).

    Assets are free Creator Store audio. Recordings of named real cars and rips from other
    games were skipped.
    - Car: "Car-Engine-Loop" by Roblox Resources (80317022777602)
    - Motorcycle: "motorcycle sound inline 4" by wispofremorse (98812161953798), uploader says self-made
    - Single: "Single Cylinder Gasoline Engine Loop" by TerenceReltp (9887163390)
    - Twin: "V-Twin Engine" by Ticaillouxdu84 (134450001994587)
    - Inline3: "Inline 3" by Ticaillouxdu84 (97068832818102)
    - Inline6: "Inline 6" by Ticaillouxdu84 (117610439952618)
    - V6: "Custom V6 engine idle Sound" by vamytran78965 (94314021480464)
    - V8: "V8 Engine loop load1" by pozzi_1227 (96696023596925)
    - V10: "V10-Engine" by itsb4tt3ry (109993372870151)
    - V12: "Custom V12 engine Sound - Marin" by vamytran78965 (137129870589080)
    - Flat4: "Flat 4" by Ticaillouxdu84 (89664275931619)
    - Flat6: "Flat 6 engine idle" by BRUH250TH (123462194218967)
    Alternatives that also loaded in Studio: motorcycle 70831916950640, 109184135212677; car
    6667206753; V8 8379048848 ("7.4l Big Block Cold Idle"); flat-4 108596303999486 ("Flat 4
    Engine", higher revs); single 140589270861918 ("idle mx", drifts in pitch).

    Measurements (Studio, AudioPlayer:GetWaveformAsync at 4 kHz in 0.5 s windows):
    - RMS evens out loudness: Volume x RMS is about 0.04 for 4 cylinders or fewer, 0.045 for
      6 and 0.05 for 8 or more, so bigger engines are a little louder. (Car 0.036, Motorcycle
      0.052 were tuned by ear before.)
    - Main tone (autocorrelation) is steady across each chosen clip, so none needs a PitchCurve.
      RecordedRpm starts from that tone as firing frequency (rpm = Hz x 120 / cylinders), then
      lowered in pitch like the tuned Car loop (about 2-4x), keeping playback between about
      0.2 at idle and 3.5 at the rev limit.

    Loop region: neither file is cut to loop cleanly, so EngineAudio crossfades between two
    players over LoopStart..LoopEnd. The motorcycle clip has a louder blip at 7.1-7.3 s
    (RMS 0.32 vs 0.26), so its region stops before it.

    Pitch drift: the motorcycle recording is not at a steady rpm. Its main tone (FFT of the
    waveform in 0.4 s windows) rises from 382 Hz at 0.2 s to 412 Hz at 6.7 s, about 8%, so
    each loop crept upward and then dropped at the seam. PitchCurve holds those measurements
    relative to 400 Hz and EngineAudio divides each player's speed by it, so the pitch only
    follows the simulated rpm.

    Effects play beside the engine loop (see EngineAudio):
    - Starter: "starter motor crank sfx" by mineblock16745 (90593095023712); cranking 0-1.2 s, then silence
    - TurboWhistle: "Turbo_Whistle_Seamless_Loop" by 97_Ram (111129464864453)
    - BlowOff: "Blow Off Valve sound" by phorau (84204591480604)
    - GearShift: "Gear Shift Sound Effect" by swerrvo (1027457393)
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

export type EffectSound = {
    Name: string,
    Asset: string,
    Volume: number, -- (calibration) at full strength
    PlaybackSpeed: number, -- (calibration) base pitch
    Start: number?, -- s of clip time a one shot starts at
    LoopStart: number?, -- Looping effects: s of clip time where the loop region starts
    LoopEnd: number?,
    ReferenceRpm: number?, -- Starter: engine speed heard at PlaybackSpeed
    MinBoost: number?, -- Blow-off: Pa above ambient needed to vent
}

local EngineSoundConfig = {}

-- Engine profiles share these unless they say otherwise
local function Profile(fields: { [string]: any }): SoundProfile
    local profile: { [string]: any } = {
        MinPlaybackSpeed = 0.1,
        MaxPlaybackSpeed = 4,
        IdleVolumeFraction = 0.35,
        OverrunMuffleDb = -9,
        LowGainDb = 4, -- (calibration) deeper tone
        HighGainDb = -2, -- (calibration)
        LoopStart = 0.1,
        Crossfade = 0.4,
    }
    for key, value in fields do
        profile[key] = value
    end
    return profile :: any
end

EngineSoundConfig.Car = Profile({
    Asset = "rbxassetid://80317022777602",
    RecordedRpm = 3000, -- (calibration) raised from 2500 for a deeper note
    Volume = 0.6, -- (calibration)
    LoopEnd = 9.0, -- Clip is 9.17 s
})

EngineSoundConfig.Motorcycle = Profile({
    Asset = "rbxassetid://98812161953798",
    RecordedRpm = 8500, -- (calibration) raised from 6000: the bike sounded too high-pitched
    Volume = 0.2, -- (calibration) about 1.4x the car's loudness after evening out the RMS
    IdleVolumeFraction = 0.3,
    HighGainDb = -3, -- (calibration) less buzz
    LoopEnd = 6.9, -- Clip is 7.61 s; stops before the blip at 7.1 s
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
})

EngineSoundConfig.Single = Profile({
    Asset = "rbxassetid://9887163390",
    RecordedRpm = 5500, -- (calibration) tone 31 Hz (3700 rpm as fired)
    Volume = 0.33, -- RMS 0.12
    IdleVolumeFraction = 0.3,
    LoopEnd = 3.15, -- Clip is 3.28 s
    Crossfade = 0.3,
})

EngineSoundConfig.Twin = Profile({
    Asset = "rbxassetid://134450001994587",
    RecordedRpm = 3000, -- (calibration) tone 20.5 Hz (1230 rpm as fired)
    Volume = 0.17, -- RMS 0.24
    LoopEnd = 7.75, -- Clip is 7.89 s
})

EngineSoundConfig.Inline3 = Profile({
    Asset = "rbxassetid://97068832818102",
    RecordedRpm = 4500, -- (calibration) tone 100 Hz
    Volume = 0.2, -- RMS 0.20
    LoopEnd = 3.25, -- Clip is 3.39 s
    Crossfade = 0.3,
})

EngineSoundConfig.Inline6 = Profile({
    Asset = "rbxassetid://117610439952618",
    RecordedRpm = 3500, -- (calibration) tone 98 Hz (1960 rpm as fired)
    Volume = 0.24, -- RMS 0.19
    LoopEnd = 5.3, -- Clip is 5.45 s
})

EngineSoundConfig.V6 = Profile({
    Asset = "rbxassetid://94314021480464",
    RecordedRpm = 3500, -- (calibration) tone 77.5 Hz (1550 rpm as fired)
    Volume = 0.23, -- RMS 0.20
    LoopEnd = 7.6, -- Clip is 7.77 s
})

EngineSoundConfig.V8 = Profile({
    Asset = "rbxassetid://96696023596925",
    RecordedRpm = 3000, -- (calibration) tone 78 Hz (1170 rpm as fired)
    Volume = 0.12, -- RMS 0.41, the loudest recording
    LowGainDb = 5, -- (calibration) V8 burble
    LoopEnd = 7.85, -- Clip is 8.00 s
})

EngineSoundConfig.V10 = Profile({
    Asset = "rbxassetid://109993372870151",
    RecordedRpm = 2500, -- (calibration) tone 57.5 Hz (690 rpm as fired)
    Volume = 0.8, -- RMS 0.063, the quietest recording
    LoopEnd = 3.3, -- Clip is 3.41 s
    Crossfade = 0.3,
})

EngineSoundConfig.V12 = Profile({
    Asset = "rbxassetid://137129870589080",
    RecordedRpm = 2500, -- (calibration) tone 60 Hz (600 rpm as fired)
    Volume = 0.38, -- RMS 0.13
    LoopEnd = 8.0, -- Clip is 8.12 s
})

EngineSoundConfig.Flat4 = Profile({
    Asset = "rbxassetid://89664275931619",
    RecordedRpm = 3000, -- (calibration) tone 41.5 Hz (1245 rpm as fired)
    Volume = 0.16, -- RMS 0.25; loudness pulses 0.20-0.29, the boxer's uneven beat
    LoopEnd = 2.6, -- Clip is 2.74 s
    Crossfade = 0.3,
})

EngineSoundConfig.Flat6 = Profile({
    Asset = "rbxassetid://123462194218967",
    RecordedRpm = 3500, -- (calibration) tone 74 Hz (1480 rpm as fired)
    Volume = 0.09, -- RMS 0.51
    LoopEnd = 4.15, -- Clip is 4.30 s
})

EngineSoundConfig.Effects = {
    Starter = {
        Name = "Starter",
        Asset = "rbxassetid://90593095023712",
        Volume = 0.15, -- (calibration) RMS 0.21
        PlaybackSpeed = 1,
        LoopStart = 0.1,
        LoopEnd = 1.1, -- Cranking stops at 1.2 s
        ReferenceRpm = 250, -- (calibration) typical cranking speed
    } :: EffectSound,
    TurboWhistle = {
        Name = "TurboWhistle",
        Asset = "rbxassetid://111129464864453",
        Volume = 0.08, -- (calibration) RMS 0.30; at full shaft speed
        PlaybackSpeed = 1, -- Scaled 0.5x at rest to 1.5x at the overspeed limit
        LoopStart = 0,
        LoopEnd = 3.41, -- Cut to loop by the uploader
    } :: EffectSound,
    BlowOff = {
        Name = "BlowOff",
        Asset = "rbxassetid://84204591480604",
        Volume = 0.25, -- (calibration) peak RMS 0.16
        PlaybackSpeed = 1,
        Start = 0,
        MinBoost = 30000, -- 0.3 bar of boost
    } :: EffectSound,
    GearShift = {
        Name = "GearShift",
        Asset = "rbxassetid://1027457393",
        Volume = 0.3, -- (calibration) peak RMS 0.12
        PlaybackSpeed = 1,
        Start = 0,
    } :: EffectSound,
}

--SELECTION--

local BY_LAYOUT: { [string]: { [number]: SoundProfile } } = {
    Inline = {
        [1] = EngineSoundConfig.Single,
        [2] = EngineSoundConfig.Twin,
        [3] = EngineSoundConfig.Inline3,
        [4] = EngineSoundConfig.Car,
        [5] = EngineSoundConfig.Inline6,
        [6] = EngineSoundConfig.Inline6,
    },
    V = {
        [2] = EngineSoundConfig.Twin,
        [6] = EngineSoundConfig.V6,
        [8] = EngineSoundConfig.V8,
        [10] = EngineSoundConfig.V10,
        [12] = EngineSoundConfig.V12,
    },
    Flat = {
        [2] = EngineSoundConfig.Twin,
        [4] = EngineSoundConfig.Flat4,
        [6] = EngineSoundConfig.Flat6,
    },
}

-- Nearest cylinder count the layout has a recording for (ties go to the larger engine)
local function Nearest(profiles: { [number]: SoundProfile }, cylinderCount: number): SoundProfile?
    local best: SoundProfile? = nil
    local bestCount = 0
    for count, profile in profiles do
        local distance = math.abs(count - cylinderCount)
        local bestDistance = math.abs(bestCount - cylinderCount)
        if best == nil or distance < bestDistance or (distance == bestDistance and count > bestCount) then
            best = profile
            bestCount = count
        end
    end
    return best
end

function EngineSoundConfig.ForEngine(vehicleKind: string, layout: string, cylinderCount: number): SoundProfile
    if vehicleKind == "Motorcycle" and layout == "Inline" and cylinderCount == 4 then
        return EngineSoundConfig.Motorcycle
    end

    local profiles = BY_LAYOUT[layout] or BY_LAYOUT.Inline
    return profiles[cylinderCount] or Nearest(profiles, cylinderCount) or EngineSoundConfig.Car
end

return EngineSoundConfig

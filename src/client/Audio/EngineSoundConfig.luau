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

    Assets are free Creator Store audio. Rips from other games were skipped; the bike loops
    are uploads named after real bikes, which Nikolas asked for (2026-12-15).
    - Car: "Inline 4 Exhaust Note (3)" by Excluzoo (123973192632019), a recorded inline-4 exhaust
      with a steady tone and level; replaced "Car-Engine-Loop" (80317022777602), which sounded poor
    - Motorcycle (600 inline-4): the LiterInline4 sound, scaled to its rev limit. Earlier "zx6r
      sound idle" by hopeicanredem11 (94272339716686) still loads if wanted
    - LiterInline4: idle (88677715613122) plus a chain of 27 loops cut along Nikolas's own dyno pull
      (i4-pull2-01..27), all his own inline-4 recordings, cleaned. Earlier
      "s1000rr idle" and "s1000rr rev" by Scy_Logic (129062055878520, 82915762361351) still load
    - LiterCrossplane4: idle (116926040657333) and high revs (132399797484579) from Nikolas's
      own R1 recordings, cleaned; mid "R1 Rev" by cuteboyesan (117474155086057). Earlier idle "Yamaha R1
      Idle" by cuteboyesan (114930818804675) and high "2008 YZF R1 rev limiter" by BRUH250TH
      (96438826696669) still load if wanted
    - LiterV4: "Aprilia RSV4 SC Project GP 22 exhaust Idle" by ProGamersCh (134859099108795)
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
    Alternatives that also loaded in Studio: bike 98812161953798 (the old inline-4 loop,
    drifts 8% in pitch), 97294633148896 ("cbr600idle", steady 62 Hz); liter inline-4
    113455862959472 ("idle zx10r"), 131390517646051 ("BMW S1000RR Idle"); car 80317022777602 (the old loop), 6667206753;
    inline-4 115875419037886 ("LowRev Inline4 (4)", steady 143 Hz); V8 8379048848 ("7.4l Big
    Block Cold Idle"); flat-4 108596303999486 ("Flat 4 Engine", higher revs); single
    140589270861918 ("idle mx", drifts in pitch).

    Measurements (Studio, AudioPlayer:GetWaveformAsync at 4 kHz in 0.5 s windows):
    - RMS evens out loudness: Volume x RMS is about 0.04 for 4 cylinders or fewer, 0.045 for
      6 and 0.05 for 8 or more and for bikes, so bigger engines are a little louder.
    - Main tone (autocorrelation) is steady across each loop region, so none needs a PitchCurve.
      RecordedRpm starts from that tone as firing frequency (rpm = Hz x 120 / cylinders), then
      lowered about 2-4x for a deeper note, keeping playback between about 0.2 at idle and
      3.5 at the rev limit.

    Loop region: the files are not cut to loop cleanly, so EngineAudio crossfades between two
    players over LoopStart..LoopEnd.

    PitchCurve (optional): measured pitch drift inside a recording, relative to RecordedRpm.
    EngineAudio divides each player's speed by it, so the pitch only follows the simulated rpm.
    None of the current loops needs one.

    Effects play beside the engine loop (see EngineAudio):
    - Starter: "starter motor crank sfx" by mineblock16745 (90593095023712); cranking 0-1.2 s, then silence
    - MotorcycleStarter: "2017 ZX10r startup 2" by FL_baytop (98829599131109); 3.75 s of cranking
    - TurboWhistle: "Turbo_Whistle_Seamless_Loop" by 97_Ram (111129464864453)
    - BlowOff: "Blow Off Valve sound" by phorau (84204591480604)
    - GearShift: "Gear Shift Sound Effect" by swerrvo (1027457393)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Interpolation = require(ReplicatedStorage.Shared.Utilities.Interpolation)

-- One looping recording: what the low (idle) loop and the optional High loop share
export type LoopLayer = {
    Asset: string,
    RecordedRpm: number, -- (calibration) engine speed the loop represents at PlaybackSpeed 1
    MinPlaybackSpeed: number,
    MaxPlaybackSpeed: number,
    Volume: number, -- At full load and the rev limit
    LoopStart: number, -- s of clip time where the loop region starts
    LoopEnd: number, -- s of clip time where the loop region ends
    Crossfade: number, -- s of clip time the two players overlap at the seam
    PitchCurve: Interpolation.Curve?,
    Seamless: boolean?, -- File loops cleanly from LoopEnd back to LoopStart; played with native looping
    CenterRpm: number?, -- Chain only: rpm where this layer plays alone (default RecordedRpm)
}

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
    Starter: EffectSound?, -- Starter motor heard with this engine; nil = Effects.Starter
    Mid: LoopLayer?, -- Loop recorded at middle rpm, between the idle loop and High
    MidBlendStart: number?, -- Fraction of the rev limit where Mid starts to come in (default 0.15)
    MidBlendEnd: number?, -- ...and where it has fully taken over from the idle loop (default 0.35)
    High: LoopLayer?, -- Loop recorded at high rpm, blended in as the engine revs
    HighBlendStart: number?, -- Fraction of the rev limit where High starts to come in (default 0.35)
    HighBlendEnd: number?, -- ...and where it has fully taken over (default 0.65)
    Top: LoopLayer?, -- Loop recorded near the top of the rev range, above High
    TopBlendStart: number?, -- Fraction of the rev limit where Top starts to come in (default 0.65)
    TopBlendEnd: number?, -- ...and where it has fully taken over (default 0.85)
    PitchCurve: Interpolation.Curve?, -- Pitch of the recording vs clip time (X s, Y relative to RecordedRpm); flattened on playback
    Seamless: boolean?, -- File loops cleanly from LoopEnd back to LoopStart; played with native looping
    ReferenceMaxRpm: number?, -- Rev limit the RecordedRpm values are for; other limits scale pitch to match
    Chain: { LoopLayer }?, -- Loops along one rev sweep in rising rpm; replaces the own loop and Mid/High/Top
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
        IdleVolumeFraction = 0.65, -- (calibration) raised from 0.35: Nikolas found idle extremely quiet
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
    MotorcycleStarter = {
        Name = "Starter",
        Asset = "rbxassetid://98829599131109",
        Volume = 0.6, -- (calibration) RMS 0.05
        PlaybackSpeed = 1,
        LoopStart = 0.1,
        LoopEnd = 3.65, -- Clip is 3.75 s of cranking, no catch
        ReferenceRpm = 300, -- (calibration) typical cranking speed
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

-- A mid or high rpm loop; RecordedRpm is set so its pitch matches the loop below it where they blend
local function UpperLayer(fields: { [string]: any }): LoopLayer
    local layer: { [string]: any } = {
        MinPlaybackSpeed = 0.1,
        MaxPlaybackSpeed = 4,
        LoopStart = 0.1,
        Crossfade = 0.4,
    }
    for key, value in fields do
        layer[key] = value
    end
    return layer :: any
end

EngineSoundConfig.Car = Profile({
    Asset = "rbxassetid://123973192632019",
    RecordedRpm = 3500, -- (calibration) tone 52 Hz (1560 rpm as fired)
    Volume = 0.25, -- RMS 0.16
    LoopEnd = 5.8, -- Clip is 5.93 s
})

-- One loop of the inline-4 dyno pull: RMS 0.20 (calibration: Volume puts it level with the idle loop)
local function PullLayer(id: string, recordedRpm: number, loopEnd: number): LoopLayer
    return UpperLayer({
        Asset = "rbxassetid://" .. id,
        RecordedRpm = recordedRpm, -- (calibration) measured firing frequency x 30
        Volume = 0.36,
        LoopStart = 0,
        LoopEnd = loopEnd,
        Seamless = true,
    })
end

EngineSoundConfig.LiterInline4 = Profile({
    Starter = EngineSoundConfig.Effects.MotorcycleStarter,
    ReferenceMaxRpm = 13800, -- Pitched for this rev limit; other limits scale the whole sweep
    -- Every layer is from Nikolas's own inline-4 recordings, rebuilt offline (cleanloop.py): the
    -- pitch is flattened to one note, the piece is cut to whole engine cycles so it loops
    -- seamlessly, and sound that does not repeat with the engine (background noise) is removed.
    Asset = "rbxassetid://88677715613122", -- Idle recording 2.5-12.7 s, 68 Hz
    RecordedRpm = 2045, -- (calibration) 68.2 Hz firing = 2045 rpm (measured in Studio), same scale as the upper layers so the pitch never steps back at a handover
    MaxPlaybackSpeed = 2.5, -- Fades out under the next layer before it sounds sped up
    Volume = 0.375, -- RMS 0.22; idle output about 0.19, like the other bikes
    IdleVolumeFraction = 0.6,
    HighGainDb = -3,
    LoopStart = 0,
    LoopEnd = 9.9894,
    Seamless = true,
    -- Nikolas's own dyno pull (2026-12-19): 27 loops cut along one steady climb, 7% apart in rpm.
    -- Each is flattened to one pitch and one loudness and cut to whole engine cycles (art/export/audio/
    -- i4-pull2-NN.flac). Neighbours are so close in pitch that the tone climbs without the up-down
    -- Nikolas heard when three far-apart recordings handed over. RecordedRpm = measured firing Hz x 30.
    -- Earlier rev layers, still loadable: 118715627295744, 74482253335575, 100569096096013, and the
    -- 15%-apart chain i4-pull-01..14 (84862229444196 ... 118764658668993)
    -- Loops 16-27 are i4-pull3-NN: the same cuts with their tone evened onto a straight trend, so the
    -- brightness no longer jumps up and down between loops near the top (Nikolas, 2026-12-19)
    Chain = {
        UpperLayer({ -- The idle loop above, played alone at idle
            Asset = "rbxassetid://88677715613122",
            RecordedRpm = 2045,
            CenterRpm = 1200,
            MaxPlaybackSpeed = 2.5,
            Volume = 0.375,
            LoopStart = 0,
            LoopEnd = 9.9894,
            Seamless = true,
        }),
        PullLayer("103027983428098", 2159, 0.333333),
        PullLayer("116399679945857", 2311, 0.311519),
        PullLayer("82386503107727", 2473, 0.291156),
        PullLayer("90331394068055", 2647, 0.272109),
        PullLayer("136733347489598", 2834, 0.254308),
        PullLayer("92864916918423", 3035, 0.237664),
        PullLayer("119892003979597", 3244, 0.222109),
        PullLayer("129895903509684", 3466, 0.207574),
        PullLayer("135879248369125", 3712, 0.194014),
        PullLayer("106176692008029", 3969, 0.181315),
        PullLayer("106534299799093", 4249, 0.197687),
        PullLayer("131441555906222", 4538, 0.184762),
        PullLayer("73903273443574", 4865, 0.172676),
        PullLayer("117979828267069", 5186, 0.161383),
        PullLayer("86818183650632", 5570, 0.150816),
        PullLayer("87994058335867", 5956, 0.140952),
        PullLayer("129086374903063", 6377, 0.150544),
        PullLayer("100031604534309", 6818, 0.140703),
        PullLayer("74713000111895", 7308, 0.131497),
        PullLayer("89915676310998", 7771, 0.138254),
        PullLayer("108160112667521", 8348, 0.143560),
        PullLayer("86954840785637", 8933, 0.134172),
        PullLayer("85417172694728", 9520, 0.137937),
        PullLayer("123328004434568", 10196, 0.140635),
        PullLayer("124690034730400", 10960, 0.142381),
        PullLayer("119187051652365", 11677, 0.143311),
        PullLayer("92659258191466", 12180, 0.147052),
    },
})

-- Nikolas (2026-12-18): the Supersport 600 uses the inline-4 sound too, scaled to its rev limit
EngineSoundConfig.Motorcycle = EngineSoundConfig.LiterInline4

EngineSoundConfig.LiterCrossplane4 = Profile({
    Starter = EngineSoundConfig.Effects.MotorcycleStarter,
    Asset = "rbxassetid://116926040657333", -- Nikolas's own R1 idle recording 9.6-15.7 s, cleaned (cleanloop.py)
    RecordedRpm = 1300, -- Recorded at idle, so it plays at its own pitch at idle
    MaxPlaybackSpeed = 2.5, -- Fades out under the mid layer before it sounds sped up
    Volume = 0.32, -- RMS 0.26; idle output about 0.19, like the other bikes
    IdleVolumeFraction = 0.6,
    HighGainDb = -3,
    LoopStart = 0,
    LoopEnd = 5.9586,
    Seamless = true, -- Flattened to one note and cut to whole cycles; no comb, to keep the crossplane lope
    Mid = UpperLayer({
        Asset = "rbxassetid://117474155086057",
        RecordedRpm = 4250, -- Tone 68 Hz, the crank turning at about 4100 rpm
        Volume = 0.38, -- RMS 0.13
        LoopEnd = 7.5, -- Clip is 7.64 s, steady throughout
    }),
    MidBlendStart = 0.1,
    MidBlendEnd = 0.22,
    HighBlendStart = 0.45,
    HighBlendEnd = 0.7,
    High = UpperLayer({
        Asset = "rbxassetid://132399797484579", -- Nikolas's own R1 recording 28-30 s, cleaned (cleanloop.py)
        RecordedRpm = 14500, -- Held revs near the limiter, flattened to 119 Hz
        Volume = 0.31, -- RMS 0.23
        LoopStart = 0,
        LoopEnd = 1.8592,
        Seamless = true,
    }),
})

EngineSoundConfig.LiterV4 = Profile({
    Starter = EngineSoundConfig.Effects.MotorcycleStarter,
    Asset = "rbxassetid://134859099108795",
    RecordedRpm = 4500, -- (calibration) tone 88 Hz
    Volume = 0.23, -- RMS 0.22
    IdleVolumeFraction = 0.6,
    HighGainDb = -3,
    LoopEnd = 9.6, -- Clip is 9.72 s
})

EngineSoundConfig.Single = Profile({
    Starter = EngineSoundConfig.Effects.MotorcycleStarter,
    Asset = "rbxassetid://9887163390",
    RecordedRpm = 5500, -- (calibration) tone 31 Hz (3700 rpm as fired)
    Volume = 0.33, -- RMS 0.12
    IdleVolumeFraction = 0.6,
    LoopEnd = 3.15, -- Clip is 3.28 s
    Crossfade = 0.3,
})

EngineSoundConfig.Twin = Profile({
    Starter = EngineSoundConfig.Effects.MotorcycleStarter,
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


--SELECTION--

local LITER_BIKE_LITRES = 0.8 -- Four-cylinder bikes above this get the liter-bike sound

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
        [4] = EngineSoundConfig.LiterV4,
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

-- displacementLitres and crossplane only matter for four-cylinder bikes; leave them out otherwise
function EngineSoundConfig.ForEngine(vehicleKind: string, layout: string, cylinderCount: number, displacementLitres: number?, crossplane: boolean?): SoundProfile
    if vehicleKind == "Motorcycle" and cylinderCount == 4 then
        if layout == "V" then return EngineSoundConfig.LiterV4 end
        if crossplane then return EngineSoundConfig.LiterCrossplane4 end
        if displacementLitres and displacementLitres > LITER_BIKE_LITRES then return EngineSoundConfig.LiterInline4 end
        return EngineSoundConfig.Motorcycle
    end

    local profiles = BY_LAYOUT[layout] or BY_LAYOUT.Inline
    return profiles[cylinderCount] or Nearest(profiles, cylinderCount) or EngineSoundConfig.Car
end

return EngineSoundConfig

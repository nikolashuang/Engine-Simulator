--!strict

--[[
    Engine sound for one engine, driven by its simulated state. 2D (bench UI), built on the
    Audio API: engine loop players -> AudioEqualizer -> AudioFader -> AudioDeviceOutput, and
    effect players (starter, turbo whistle, blow-off, gear shift) wired straight to the fader.
    The fader is the master gain (OUTPUT_GAIN): players cap at Volume 3, so loudness beyond
    that comes from here.

    A profile with a Chain plays that list instead: many loops cut along one rev sweep, each
    sounding alone around the rpm it was recorded at and switching to the next with a short fade.
    Neighbours come from one recording, so playing two together would comb-filter into a swell.

    Otherwise up to four layers: the profile's own loop (low, recorded near idle) and optional Mid, High
    and Top loops. Each crossfades in with equal power as rpm rises through its BlendStart..
    BlendEnd (fractions of the rev limit), so each part of the rev range plays a recording made
    there instead of an idle sped up.

    Pitch follows RPM. Loudness follows load (manifold pressure, i.e. how much charge each
    cylinder burns) and RPM. With the throttle shut the treble is cut, so engine braking and the limiter's fuel cut
    sound different from pulling. Cranking and spinning down play quietly with no combustion.

    Seamless loop: the recordings are not cut to loop cleanly, so instead of Looping the two
    players take turns over the profile's LoopStart..LoopEnd. Before the active one reaches
    LoopEnd the other starts at LoopStart and they crossfade with equal power over Crossfade
    seconds of clip time. If the recording's own pitch drifts, PitchCurve corrects each
    player's speed so both sound at the simulated rpm. A Seamless layer's file already loops
    end to start (cut and flattened offline), so one player loops it natively.

    Effects are optional inputs: a caller that leaves StarterEngaged, Throttle and
    TurboSpeedFraction out hears the engine loop alone.
    - Starter: loops while StarterEngaged, pitched by cranking speed; bikes use their own crank.
    - Turbo whistle: loops while TurboSpeedFraction > 0; pitch and loudness rise with shaft speed.
    - Blow-off: one shot when the throttle snaps shut with boost in the intake.
    - Gear shift: one shot from PlayShift.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Interpolation = require(ReplicatedStorage.Shared.Utilities.Interpolation)
local EngineSoundConfig = require(script.Parent.EngineSoundConfig)

type SoundProfile = EngineSoundConfig.SoundProfile
type EffectSound = EngineSoundConfig.EffectSound

export type EngineSoundInput = {
    Rpm: number,
    IsRunning: boolean, -- Combustion this step
    LoadFraction: number, -- 0 (closed throttle) to 1 (wide open), from manifold pressure
    MaxRpm: number, -- Rev limit, for the loudness scale
    StarterEngaged: boolean?, -- Starter motor turning
    Throttle: number?, -- 0 to 1 pedal position, for the blow-off
    TurboSpeedFraction: number?, -- Shaft speed / overspeed limit; nil = naturally aspirated
    BoostPressure: number?, -- Pa above ambient before the throttle, for the blow-off
}

type LoopLayer = EngineSoundConfig.LoopLayer

-- Two players taking turns over one recording's loop region
type LoopState = {
    Players: { AudioPlayer },
    Active: number, -- Index of the player carrying the loop
    Layer: LoopLayer?,
}

export type Voice = {
    Folder: Folder,
    Low: LoopState,
    Mid: LoopState,
    High: LoopState,
    Top: LoopState,
    Chain: { LoopState }, -- One per profile.Chain layer; empty for profiles without a chain
    ChainIndex: number, -- The chain layer sounding now
    ChainGains: { number }, -- Each chain layer's fade, 0 to 1
    Level: number, -- Smoothed loudness before the crossfade gains
    Equalizer: AudioEqualizer,
    Profile: SoundProfile?,
    Starter: AudioPlayer,
    StarterLevel: number,
    Whistle: AudioPlayer,
    WhistleLevel: number,
    BlowOff: AudioPlayer,
    Shift: AudioPlayer,
    LastThrottle: number,
}

local MASTER_VOLUME = 1.5 -- Scales every engine sound before the fader
local OUTPUT_GAIN = 3 -- (calibration) fader gain, the AudioFader maximum; Nikolas found 1 far too quiet
local STOPPED_RPM = 30 -- Below this the engine is treated as stopped
local MOTORING_VOLUME_FRACTION = 0.15 -- Cranking or spinning down: mechanical noise only
local SMOOTHING_RATE = 12 -- 1/s, how fast loudness and tone follow the engine (avoids clicks)
local OVERRUN_FROM_FRACTION = 0.2 -- Treble cut on overrun starts above this share of the rev limit
local BLOW_OFF_FROM_THROTTLE = 0.5 -- Throttle must have been above this...
local BLOW_OFF_TO_THROTTLE = 0.15 -- ...and drop below this in one step for a blow-off
local CHAIN_WARM_LAYERS = 2 -- Chain layers on each side of the sounding ones kept playing silently
local CHAIN_SWITCH_TIME = 0.025 -- s, fade from one chain layer to the next; short, as the two cancel partly mid-fade
local CHAIN_HYSTERESIS = 0.01 -- Share of rpm past the midpoint between two chain layers before switching

local EngineAudio = {}

--SETUP--

local function Connect(parent: Instance, source: Instance, target: Instance)
    local wire = Instance.new("Wire")
    wire.SourceInstance = source
    wire.TargetInstance = target
    wire.Parent = parent
end

local function NewEffectPlayer(folder: Folder, output: AudioFader, effect: EffectSound): AudioPlayer
    local player = Instance.new("AudioPlayer")
    player.Name = effect.Name
    player.Asset = effect.Asset
    player.Volume = 0
    player.Looping = effect.LoopStart ~= nil
    if effect.LoopStart and effect.LoopEnd then
        player.LoopRegion = NumberRange.new(effect.LoopStart, effect.LoopEnd)
    end
    player.Parent = folder
    Connect(folder, player, output)
    return player
end

local function NewLoop(folder: Folder, equalizer: AudioEqualizer, name: string): LoopState
    local players = {}
    for index = 1, 2 do
        local player = Instance.new("AudioPlayer")
        player.Name = name .. index
        player.Looping = false
        player.Volume = 0
        player.Parent = folder
        Connect(folder, player, equalizer)
        players[index] = player
    end
    return { Players = players, Active = 1, Layer = nil }
end

-- With an emitter part the engine is heard from that part (other riders), through the camera's
-- default listener (SoundService.DefaultListenerLocation = Camera); without one it plays straight
-- to the speakers (the player's own engine).
function EngineAudio.New(parent: Instance, emitterPart: BasePart?): Voice
    local folder = Instance.new("Folder")
    folder.Name = "EngineAudio"

    local equalizer = Instance.new("AudioEqualizer")
    equalizer.Parent = folder

    local output = Instance.new("AudioFader")
    output.Volume = OUTPUT_GAIN
    output.Parent = folder
    Connect(folder, equalizer, output)

    if emitterPart then
        local emitter = Instance.new("AudioEmitter")
        emitter.Name = "EngineEmitter"
        emitter.Parent = emitterPart
        Connect(folder, output, emitter)
        folder.Destroying:Connect(function() emitter:Destroy() end)
    else
        local device = Instance.new("AudioDeviceOutput")
        device.Parent = folder
        Connect(folder, output, device)
    end

    local effects = EngineSoundConfig.Effects
    local voice = {
        Folder = folder,
        Low = NewLoop(folder, equalizer, "Loop"),
        Mid = NewLoop(folder, equalizer, "Mid"),
        High = NewLoop(folder, equalizer, "High"),
        Top = NewLoop(folder, equalizer, "Top"),
        Chain = {},
        ChainIndex = 1,
        ChainGains = {},
        Level = 0,
        Equalizer = equalizer,
        Profile = nil,
        Starter = NewEffectPlayer(folder, output, effects.Starter),
        StarterLevel = 0,
        Whistle = NewEffectPlayer(folder, output, effects.TurboWhistle),
        WhistleLevel = 0,
        BlowOff = NewEffectPlayer(folder, output, effects.BlowOff),
        Shift = NewEffectPlayer(folder, output, effects.GearShift),
        LastThrottle = 0,
    }
    folder.Parent = parent
    return voice
end

local function StopLoop(loop: LoopState)
    for _, player in loop.Players do
        if player.IsPlaying then player:Stop() end
        player.Volume = 0
    end
    loop.Active = 1
end

local function StopAll(voice: Voice)
    StopLoop(voice.Low)
    StopLoop(voice.Mid)
    StopLoop(voice.High)
    StopLoop(voice.Top)
    for _, loop in voice.Chain do
        StopLoop(loop)
    end
    voice.Level = 0
end

local function SetLayer(loop: LoopState, layer: LoopLayer?)
    loop.Layer = layer
    if not layer then return end
    local seamless = layer.Seamless == true
    for _, player in loop.Players do
        player.Asset = layer.Asset
        player.Looping = seamless
        player.LoopRegion = if seamless then NumberRange.new(layer.LoopStart, layer.LoopEnd) else NumberRange.new(0, 0)
    end
end

function EngineAudio.SetProfile(voice: Voice, profile: SoundProfile)
    if voice.Profile == profile then return end

    voice.Profile = profile
    StopAll(voice)
    SetLayer(voice.Low, profile)
    SetLayer(voice.Mid, profile.Mid)
    SetLayer(voice.High, profile.High)
    SetLayer(voice.Top, profile.Top)

    for _, loop in voice.Chain do
        for _, player in loop.Players do
            player:Destroy()
        end
    end
    voice.Chain = {}
    voice.ChainIndex = 1
    voice.ChainGains = {}
    if profile.Chain then
        local equalizer = voice.Equalizer
        for index, layer in profile.Chain do
            local loop = NewLoop(voice.Folder, equalizer, "Chain" .. index .. "_")
            SetLayer(loop, layer)
            voice.Chain[index] = loop
        end
    end

    local starter = profile.Starter or EngineSoundConfig.Effects.Starter
    if voice.Starter.Asset ~= starter.Asset then
        voice.Starter:Stop()
        voice.Starter.Asset = starter.Asset
        voice.Starter.LoopRegion = NumberRange.new(starter.LoopStart or 0, starter.LoopEnd or 0)
    end
end

--ONE SHOTS--

local function PlayOnce(player: AudioPlayer, effect: EffectSound, gain: number)
    if not player.IsReady then return end
    player.Volume = MASTER_VOLUME * effect.Volume * gain
    player.PlaybackSpeed = effect.PlaybackSpeed
    player.TimePosition = effect.Start or 0
    player:Play()
end

function EngineAudio.PlayShift(voice: Voice)
    PlayOnce(voice.Shift, EngineSoundConfig.Effects.GearShift, 1)
end

--UPDATE--

local function Approach(current: number, target: number, dt: number): number
    local blend = 1 - math.exp(-SMOOTHING_RATE * dt)
    return current + (target - current) * blend
end

-- Starts or stops a looping effect so it only plays while it can be heard
local function SetLooping(player: AudioPlayer, effect: EffectSound, level: number)
    player.Volume = level
    if level > 0.001 then
        if not player.IsPlaying and player.IsReady then
            player.TimePosition = effect.LoopStart or 0
            player:Play()
        end
    elseif player.IsPlaying then
        player:Stop()
    end
end

local function UpdateEffects(voice: Voice, sound: EngineSoundInput, dt: number)
    local effects = EngineSoundConfig.Effects

    local profile = voice.Profile
    local starter = if profile and profile.Starter then profile.Starter else effects.Starter
    local cranking = sound.StarterEngaged == true
    voice.StarterLevel = Approach(voice.StarterLevel, if cranking then MASTER_VOLUME * starter.Volume else 0, dt)
    voice.Starter.PlaybackSpeed = starter.PlaybackSpeed * math.clamp(sound.Rpm / starter.ReferenceRpm, 0.7, 1.3)
    SetLooping(voice.Starter, starter, voice.StarterLevel)

    local whistle = effects.TurboWhistle
    local spool = math.clamp(sound.TurboSpeedFraction or 0, 0, 1)
    voice.WhistleLevel = Approach(voice.WhistleLevel, MASTER_VOLUME * whistle.Volume * spool * spool, dt)
    voice.Whistle.PlaybackSpeed = whistle.PlaybackSpeed * (0.5 + spool)
    SetLooping(voice.Whistle, whistle, voice.WhistleLevel)

    local throttle = sound.Throttle
    if throttle == nil then return end
    local blowOff = effects.BlowOff
    local boost = sound.BoostPressure or 0
    local snappedShut = voice.LastThrottle > BLOW_OFF_FROM_THROTTLE and throttle < BLOW_OFF_TO_THROTTLE
    if snappedShut and boost >= (blowOff.MinBoost or 0) then
        PlayOnce(voice.BlowOff, blowOff, math.clamp(boost / (2 * (blowOff.MinBoost or 1)), 0.5, 1))
    end
    voice.LastThrottle = throttle
end

-- Advances a two-player loop and returns the gains of the active and the incoming player.
local function UpdateLoop(loop: LoopState, layer: LoopLayer): (number, number)
    local active = loop.Players[loop.Active]
    local incoming = loop.Players[3 - loop.Active]

    if not active.IsPlaying then
        if not active.IsReady then return 0, 0 end
        active.TimePosition = layer.LoopStart
        active:Play()
        return 1, 0
    end
    if layer.Seamless then return 1, 0 end

    local fadeStart = layer.LoopEnd - layer.Crossfade
    local position = active.TimePosition
    if position < fadeStart then return 1, 0 end

    if not incoming.IsPlaying then
        incoming.TimePosition = layer.LoopStart
        incoming:Play()
    end

    local progress = math.clamp((position - fadeStart) / layer.Crossfade, 0, 1)
    if progress >= 1 then
        active:Stop()
        active.Volume = 0
        loop.Active = 3 - loop.Active
        return 1, 0
    end

    -- Equal power: the two recordings are uncorrelated, so cos/sin keeps the loudness steady
    return math.cos(progress * math.pi / 2), math.sin(progress * math.pi / 2)
end

-- Pitches, plays and sets the loudness of one layer; a layer at zero gain is stopped, unless it is
-- kept warm: playing silently so it is already sounding when its gain comes up (an AudioPlayer takes
-- a moment to start, which left a gap in the middle of a chain handover)
local function DriveLoop(loop: LoopState, rpm: number, level: number, keepWarm: boolean?)
    local layer = loop.Layer
    if not layer then return end

    if level <= 0.001 and not keepWarm then
        if loop.Players[loop.Active].IsPlaying then StopLoop(loop) end
        return
    end
    level = math.max(level, 0)

    local speed = math.clamp(rpm / layer.RecordedRpm, layer.MinPlaybackSpeed, layer.MaxPlaybackSpeed)
    local pitchCurve = layer.PitchCurve
    for _, player in loop.Players do
        local drift = if pitchCurve then Interpolation.EvaluateCurve(pitchCurve, player.TimePosition) else 1
        player.PlaybackSpeed = speed / drift
    end

    local activeGain, incomingGain = UpdateLoop(loop, layer)
    loop.Players[loop.Active].Volume = level * layer.Volume * activeGain
    loop.Players[3 - loop.Active].Volume = level * layer.Volume * incomingGain
end

function EngineAudio.Update(voice: Voice, sound: EngineSoundInput, dt: number)
    local profile = voice.Profile
    if not profile then return end

    UpdateEffects(voice, sound, dt)

    if sound.Rpm < STOPPED_RPM then
        StopAll(voice)
        return
    end

    local targetLevel
    local targetTreble
    if sound.IsRunning then
        local load = math.clamp(sound.LoadFraction, 0, 1)
        local speedFraction = math.clamp(sound.Rpm / sound.MaxRpm, 0, 1)
        local fraction = profile.IdleVolumeFraction + (1 - profile.IdleVolumeFraction) * (0.5 * load + 0.5 * speedFraction)
        targetLevel = MASTER_VOLUME * fraction
        -- Engine braking sounds duller, but idle (low rpm, closed throttle) keeps its full tone
        local overrun = math.clamp((speedFraction - OVERRUN_FROM_FRACTION) / 0.15, 0, 1)
        targetTreble = profile.OverrunMuffleDb * (1 - load) * overrun
    else
        targetLevel = MASTER_VOLUME * MOTORING_VOLUME_FRACTION
        targetTreble = profile.OverrunMuffleDb
    end

    voice.Level = Approach(voice.Level, targetLevel, dt)
    voice.Equalizer.LowGain = profile.LowGainDb
    voice.Equalizer.HighGain = Approach(voice.Equalizer.HighGain, profile.HighGainDb + targetTreble, dt)
    voice.Equalizer.MidGain = Approach(voice.Equalizer.MidGain, targetTreble * 0.5, dt)

    -- A profile pitched for one rev limit sounds the same at the same share of another
    local scaledRpm = if profile.ReferenceMaxRpm then sound.Rpm * profile.ReferenceMaxRpm / sound.MaxRpm else sound.Rpm

    -- Chain: closely spaced recordings along one rev sweep; the one nearest the rpm (in log rpm) sounds,
    -- so each plays within half a gap of its own pitch.
    local chain = profile.Chain
    if chain then
        local count = #chain
        local function Center(index: number): number
            local layer = chain[index]
            return layer.CenterRpm or layer.RecordedRpm
        end
        -- One layer sounds at a time. Neighbours are cut from the same recording, so two of them
        -- together comb-filter (they swell and cancel by turns); a switch is a short fade in time instead.
        local current = math.clamp(voice.ChainIndex, 1, count)
        while current < count and scaledRpm > math.sqrt(Center(current) * Center(current + 1)) * (1 + CHAIN_HYSTERESIS) do
            current += 1
        end
        while current > 1 and scaledRpm < math.sqrt(Center(current - 1) * Center(current)) * (1 - CHAIN_HYSTERESIS) do
            current -= 1
        end
        voice.ChainIndex = current
        local gains = voice.ChainGains
        local step = dt / CHAIN_SWITCH_TIME
        for index = 1, count do
            local target = if index == current then 1 else 0
            local gain = gains[index] or 0
            gains[index] = if gain < target then math.min(gain + step, target) else math.max(gain - step, target)
        end        local first, last = count, 1
        for index = 1, count do
            if gains[index] > 0 then
                first = math.min(first, index)
                last = math.max(last, index)
            end
        end
        for index, loop in voice.Chain do
            local warm = index >= first - CHAIN_WARM_LAYERS and index <= last + CHAIN_WARM_LAYERS
            DriveLoop(loop, scaledRpm, voice.Level * gains[index], warm)
        end
        return
    end

    -- Each layer's share of the sound as rpm rises; equal power keeps the loudness steady
    local fraction = sound.Rpm / sound.MaxRpm
    local gains = { 1, 0, 0, 0 } -- Low, Mid, High, Top
    local function HandOver(index: number, start: number, finish: number)
        local share = math.clamp((fraction - start) / math.max(finish - start, 0.01), 0, 1)
        local keep = math.cos(share * math.pi / 2)
        for other = 1, index - 1 do
            gains[other] *= keep
        end
        gains[index] = math.sin(share * math.pi / 2)
    end
    if profile.Mid then HandOver(2, profile.MidBlendStart or 0.15, profile.MidBlendEnd or 0.35) end
    if profile.High then HandOver(3, profile.HighBlendStart or 0.35, profile.HighBlendEnd or 0.65) end
    if profile.Top then HandOver(4, profile.TopBlendStart or 0.65, profile.TopBlendEnd or 0.85) end
    local rpm = scaledRpm
    DriveLoop(voice.Low, rpm, voice.Level * gains[1])
    DriveLoop(voice.Mid, rpm, voice.Level * gains[2])
    DriveLoop(voice.High, rpm, voice.Level * gains[3])
    DriveLoop(voice.Top, rpm, voice.Level * gains[4])
end

function EngineAudio.Destroy(voice: Voice)
    voice.Folder:Destroy()
end

return EngineAudio

--!strict

--[[
    Engine sound for one engine, driven by its simulated state. 2D (bench UI), built on the
    Audio API: two AudioPlayers -> AudioEqualizer -> AudioDeviceOutput for the engine loop, and
    effect players (starter, turbo whistle, blow-off, gear shift) wired straight to the output.

    Pitch follows RPM. Loudness follows load (manifold pressure, i.e. how much charge each
    cylinder burns) and RPM. With the throttle shut the treble is cut, so engine braking and the limiter's fuel cut
    sound different from pulling. Cranking and spinning down play quietly with no combustion.

    Seamless loop: the recordings are not cut to loop cleanly, so instead of Looping the two
    players take turns over the profile's LoopStart..LoopEnd. Before the active one reaches
    LoopEnd the other starts at LoopStart and they crossfade with equal power over Crossfade
    seconds of clip time. If the recording's own pitch drifts, PitchCurve corrects each
    player's speed so both sound at the simulated rpm.

    Effects are optional inputs: a caller that leaves StarterEngaged, Throttle and
    TurboSpeedFraction out hears the engine loop alone.
    - Starter: loops while StarterEngaged, pitched by cranking speed.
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

export type Voice = {
    Folder: Folder,
    Players: { AudioPlayer },
    Active: number, -- Index of the player carrying the loop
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

local MASTER_VOLUME = 1.5 -- Scales every engine sound; lower to make the bench quieter
local STOPPED_RPM = 30 -- Below this the engine is treated as stopped
local MOTORING_VOLUME_FRACTION = 0.15 -- Cranking or spinning down: mechanical noise only
local SMOOTHING_RATE = 12 -- 1/s, how fast loudness and tone follow the engine (avoids clicks)
local BLOW_OFF_FROM_THROTTLE = 0.5 -- Throttle must have been above this...
local BLOW_OFF_TO_THROTTLE = 0.15 -- ...and drop below this in one step for a blow-off

local EngineAudio = {}

--SETUP--

local function Connect(parent: Instance, source: Instance, target: Instance)
    local wire = Instance.new("Wire")
    wire.SourceInstance = source
    wire.TargetInstance = target
    wire.Parent = parent
end

local function NewEffectPlayer(folder: Folder, output: AudioDeviceOutput, effect: EffectSound): AudioPlayer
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

function EngineAudio.New(parent: Instance): Voice
    local folder = Instance.new("Folder")
    folder.Name = "EngineAudio"

    local equalizer = Instance.new("AudioEqualizer")
    equalizer.Parent = folder

    local output = Instance.new("AudioDeviceOutput")
    output.Parent = folder
    Connect(folder, equalizer, output)

    local players = {}
    for index = 1, 2 do
        local player = Instance.new("AudioPlayer")
        player.Name = "Loop" .. index
        player.Looping = false
        player.Volume = 0
        player.Parent = folder
        Connect(folder, player, equalizer)
        players[index] = player
    end

    local effects = EngineSoundConfig.Effects
    local voice = {
        Folder = folder,
        Players = players,
        Active = 1,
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

local function StopAll(voice: Voice)
    for _, player in voice.Players do
        if player.IsPlaying then player:Stop() end
        player.Volume = 0
    end
    voice.Active = 1
    voice.Level = 0
end

function EngineAudio.SetProfile(voice: Voice, profile: SoundProfile)
    if voice.Profile == profile then return end

    voice.Profile = profile
    StopAll(voice)
    for _, player in voice.Players do
        player.Asset = profile.Asset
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

    local starter = effects.Starter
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

-- Advances the two-player loop and returns the gains of the active and the incoming player.
local function UpdateLoop(voice: Voice, profile: SoundProfile): (number, number)
    local active = voice.Players[voice.Active]
    local incoming = voice.Players[3 - voice.Active]

    if not active.IsPlaying then
        if not active.IsReady then return 0, 0 end
        active.TimePosition = profile.LoopStart
        active:Play()
        return 1, 0
    end

    local fadeStart = profile.LoopEnd - profile.Crossfade
    local position = active.TimePosition
    if position < fadeStart then return 1, 0 end

    if not incoming.IsPlaying then
        incoming.TimePosition = profile.LoopStart
        incoming:Play()
    end

    local progress = math.clamp((position - fadeStart) / profile.Crossfade, 0, 1)
    if progress >= 1 then
        active:Stop()
        active.Volume = 0
        voice.Active = 3 - voice.Active
        return 1, 0
    end

    -- Equal power: the two recordings are uncorrelated, so cos/sin keeps the loudness steady
    return math.cos(progress * math.pi / 2), math.sin(progress * math.pi / 2)
end

function EngineAudio.Update(voice: Voice, sound: EngineSoundInput, dt: number)
    local profile = voice.Profile
    if not profile then return end

    UpdateEffects(voice, sound, dt)

    if sound.Rpm < STOPPED_RPM then
        if voice.Players[voice.Active].IsPlaying then StopAll(voice) end
        return
    end

    local speed = math.clamp(sound.Rpm / profile.RecordedRpm, profile.MinPlaybackSpeed, profile.MaxPlaybackSpeed)
    local pitchCurve = profile.PitchCurve
    for _, player in voice.Players do
        local drift = if pitchCurve then Interpolation.EvaluateCurve(pitchCurve, player.TimePosition) else 1
        player.PlaybackSpeed = speed / drift
    end

    local targetLevel
    local targetTreble
    if sound.IsRunning then
        local load = math.clamp(sound.LoadFraction, 0, 1)
        local speedFraction = math.clamp(sound.Rpm / sound.MaxRpm, 0, 1)
        local fraction = profile.IdleVolumeFraction + (1 - profile.IdleVolumeFraction) * (0.5 * load + 0.5 * speedFraction)
        targetLevel = MASTER_VOLUME * profile.Volume * fraction
        targetTreble = profile.OverrunMuffleDb * (1 - load)
    else
        targetLevel = MASTER_VOLUME * profile.Volume * MOTORING_VOLUME_FRACTION
        targetTreble = profile.OverrunMuffleDb
    end

    voice.Level = Approach(voice.Level, targetLevel, dt)
    voice.Equalizer.LowGain = profile.LowGainDb
    voice.Equalizer.HighGain = Approach(voice.Equalizer.HighGain, profile.HighGainDb + targetTreble, dt)
    voice.Equalizer.MidGain = Approach(voice.Equalizer.MidGain, targetTreble * 0.5, dt)

    local activeGain, incomingGain = UpdateLoop(voice, profile)
    voice.Players[voice.Active].Volume = voice.Level * activeGain
    voice.Players[3 - voice.Active].Volume = voice.Level * incomingGain
end

function EngineAudio.Destroy(voice: Voice)
    voice.Folder:Destroy()
end

return EngineAudio

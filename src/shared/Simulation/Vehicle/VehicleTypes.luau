--!strict

-- Vehicle and drivetrain types. SI units. The engine is a separate system: vehicles hold an
-- EngineState and talk to it only through EngineInput.LoadTorque.

local EngineTypes = require("../Engine/EngineTypes")

export type VehicleKind = "Car" | "Motorcycle"
export type DrivenAxle = "Front" | "Rear"
-- How the player changes gear: Automatic shifts by itself, Sequential shifts on E/Q with the automatic
-- clutch, Manual shifts on E/Q only with the clutch pedal down and has no automatic clutch at all
export type TransmissionMode = "Automatic" | "Sequential" | "Manual"

export type DrivetrainConfiguration = {
    GearRatios: { number }, -- Gearbox ratios, 1st first; engine turns this many times per output turn
    FinalDriveRatio: number, -- Everything after the gearbox (final drive, or primary x sprockets on a bike)
    Efficiency: number, -- Fraction of clutch torque that reaches the driven wheels
    ClutchMaxTorque: number, -- N*m the fully engaged clutch can carry before it slips
    -- Automatic clutch (when the pedal is not used): while pulling away it starts to bite at the start
    -- RPM and then comes fully in over a fixed time (VehicleSimulator), or by the full RPM if sooner;
    -- once it has locked it stays in until the engine drops below the release RPM, so it never stalls.
    ClutchEngageStartRpm: number,
    ClutchEngageFullRpm: number,
    ClutchReleaseRpm: number,
    ShiftTime: number, -- s with no drive (and no combustion) while changing gear
    -- Rev-matched downshifts (auto-blipper on a bike quickshifter, heel-and-toe in a car): while the
    -- clutch is out the throttle is blipped until the engine reaches the new gear's speed, or the
    -- limiter, or RevMatchMaxTime has passed. The clutch then engages with little slip.
    RevMatchDownshifts: boolean,
    RevMatchMaxTime: number, -- s a downshift may wait for the blip
    -- Clutch heating from slip (lumped friction surfaces). Friction fades linearly from FadeStart to
    -- FadeFull, down to FadeMinFactor of ClutchMaxTorque.
    ClutchHeatCapacity: number, -- J/K
    ClutchCooling: number, -- W/K to ambient air (dry) or oil (wet)
    ClutchFadeStartTemperature: number, -- K
    ClutchFadeFullTemperature: number, -- K
    ClutchFadeMinFactor: number,
}

-- A selectable gearset or final drive, as offered by Vehicle/GearingConfig
export type GearsetOption = {
    Id: string,
    Name: string,
    GearRatios: { number },
}

export type FinalDriveOption = {
    Id: string,
    Name: string,
    Ratio: number,
}

export type GearChartRow = {
    Gear: number,
    Ratio: number,
    OverallRatio: number,
    SpeedAtRpm: number, -- m/s at the chart RPM
    RpmAfterUpshift: number?, -- Engine RPM in the next gear after shifting at the chart RPM
}

export type DrivetrainIssue = {
    Code: string,
    Severity: "Error" | "Warning",
    Field: string,
    Message: string,
}

-- Service brakes. Demand is split front/rear; each axle can only use the grip it has.
export type BrakeConfiguration = {
    MaxForce: number, -- N at the road with the pedal fully pressed, both axles
    FrontFraction: number, -- Share of brake force on the front axle
    Abs: boolean, -- Holds each axle at peak grip instead of locking it
}

export type VehicleConfiguration = {
    Name: string,
    Kind: VehicleKind,
    Mass: number, -- kg with driver or rider
    WheelRadius: number, -- m, driven wheel rolling radius
    WheelInertia: number, -- kg*m^2, all wheels together (they all turn with road speed)
    DragArea: number, -- m^2, drag coefficient x frontal area
    RollingResistance: number, -- Rolling resistance coefficient
    Wheelbase: number, -- m
    CgHeight: number, -- m, centre of mass above the ground
    StaticRearFraction: number, -- Share of weight on the rear axle at rest
    DrivenAxle: DrivenAxle,
    TireFriction: number, -- Peak tyre-road friction coefficient
    -- Slip curve: full TireFriction up to TireSlipPeak, then falling linearly to TireSlidingFactor x peak
    -- at slip ratio 1 (wheel locked, or spinning on a car that is not moving)
    TireSlipPeak: number,
    TireSlidingFactor: number,
    TireLateralFriction: number?, -- Peak friction across the tyre when it differs from TireFriction (race slicks' lean allowance); used by the live bike dynamics only
    LiftAreaFront: number, -- m^2, lift coefficient x area on the front axle (negative = downforce)
    LiftAreaRear: number, -- m^2, on the rear axle
    Brakes: BrakeConfiguration,
    RadiatorConductance: number, -- W/K at 30 m/s with the thermostat open (see EngineThermal)
    Drivetrain: DrivetrainConfiguration,
}

-- The road under the vehicle, set by the track or test. nil fields mean flat, still air, dry.
export type RoadConditions = {
    Grade: number?, -- Rise over run, positive uphill
    HeadWind: number?, -- m/s of air against the direction of travel
    SurfaceFriction: number?, -- Multiplies tyre friction (1 = dry tarmac, about 0.7 wet)
    SurfaceDrag: number?, -- Extra rolling resistance coefficient of soft ground (grass, gravel); bike dynamics only
    CornerRadius: number?, -- m of the path being followed; nil or 0 = straight
}

-- What the driver or rider asks for each step. Gear changes go through VehicleSimulator.Shift.
export type VehicleInput = {
    Throttle: number, -- 0 to 1
    Brake: number, -- 0 to 1
    IgnitionOn: boolean,
    StarterEngaged: boolean,
    DynoLoadTorque: number, -- N*m extra engine load, applied only in neutral (bench testing)
    -- Clutch pedal, 0 = released (engaged) to 1 = pressed (disengaged). nil = automatic clutch.
    ClutchPedal: number?,
    Road: RoadConditions?,
}

export type DriveLimit = "None" | "Clutch" | "Traction" | "Wheelie"

-- What the vehicle is doing. Owned and mutated only by VehicleSimulator.
export type VehicleState = {
    Engine: EngineTypes.EngineState,
    Time: number, -- s
    TimeAccumulator: number, -- s carried between Advance calls

    Gear: number, -- 0 = neutral
    TargetGear: number, -- Gear being shifted into
    ShiftTimer: number, -- s left in the current shift, 0 when not shifting
    ShiftElapsed: number, -- s since the current shift started
    RevMatching: boolean, -- Blipping the throttle during a downshift this step

    Speed: number, -- m/s, never negative (no reverse)
    Distance: number, -- m
    Acceleration: number, -- m/s^2, last step

    ClutchEngagement: number, -- 0 to 1
    ClutchTorque: number, -- N*m transmitted, positive when the engine drives the wheels
    ClutchLocked: boolean,
    ClutchHeld: boolean, -- Locked since pulling away; stays engaged until ClutchReleaseRpm
    ClutchLaunch: number, -- 0 to 1, how far the automatic clutch has come out while pulling away
    RiderThrottleCut: number, -- 0 to 1, share of the throttle a motorcycle's rider/electronics take back on a wheelie or wheelspin
    DriveLimit: DriveLimit, -- What capped the drive torque this step
    DriveForce: number, -- N at the road
    ResistanceForce: number, -- N, drag + rolling + brakes
    ClutchTemperature: number, -- K
    ClutchSlipPower: number, -- W turned into heat at the clutch this step
    TyreSliding: boolean, -- Driven tyre past its grip (wheelspin, or skid on engine braking)
    WheelSpeed: number, -- m/s at the driven tyre's surface
    SlipRatio: number, -- (wheel - road) / max(|wheel|, |road|), driven tyre
    FrontLocked: boolean, -- Brakes have locked the front wheel(s) this step
    RearLocked: boolean,
    FrontLoad: number, -- N on the front axle this step
    RearLoad: number,
    LateralAcceleration: number, -- m/s^2 the corner asks for (v^2 / R)
    GripUsage: number, -- Lateral force / total tyre grip; above 1 the vehicle cannot hold the line
}

-- One sample of a run (RunRecorder)
export type RunSample = {
    Time: number, -- s since the recorder started
    Distance: number, -- m
    Speed: number, -- m/s
    Acceleration: number, -- m/s^2
    Rpm: number,
    Gear: number,
    ManifoldPressure: number, -- Pa
    SlipRatio: number,
}

export type RunRecorder = {
    Interval: number, -- s between samples
    StartTime: number,
    StartDistance: number,
    NextSampleTime: number,
    Samples: { RunSample },
}

return {}

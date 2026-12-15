--!strict

-- Vehicle and drivetrain types. SI units. The engine is a separate system: vehicles hold an
-- EngineState and talk to it only through EngineInput.LoadTorque.

local EngineTypes = require("../Engine/EngineTypes")

export type VehicleKind = "Car" | "Motorcycle"
export type DrivenAxle = "Front" | "Rear"

export type DrivetrainConfiguration = {
    GearRatios: { number }, -- Gearbox ratios, 1st first; engine turns this many times per output turn
    FinalDriveRatio: number, -- Everything after the gearbox (final drive, or primary x sprockets on a bike)
    Efficiency: number, -- Fraction of clutch torque that reaches the driven wheels
    ClutchMaxTorque: number, -- N*m the fully engaged clutch can carry before it slips
    -- Automatic clutch, until a clutch control exists: while pulling away it bites from the start RPM
    -- and is fully in at the full RPM (this sets the launch RPM); once it has locked it stays in
    -- until the engine drops below the release RPM, so it never stalls the engine.
    ClutchEngageStartRpm: number,
    ClutchEngageFullRpm: number,
    ClutchReleaseRpm: number,
    ShiftTime: number, -- s with no drive (and no combustion) while changing gear
    -- Rev-matched downshifts (auto-blipper on a bike quickshifter, heel-and-toe in a car): while the
    -- clutch is out the throttle is blipped until the engine reaches the new gear's speed, or the
    -- limiter, or RevMatchMaxTime has passed. The clutch then engages with little slip.
    RevMatchDownshifts: boolean,
    RevMatchMaxTime: number, -- s a downshift may wait for the blip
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
    RadiatorConductance: number, -- W/K at 30 m/s with the thermostat open (see EngineThermal)
    Drivetrain: DrivetrainConfiguration,
}

-- What the driver or rider asks for each step. Gear changes go through VehicleSimulator.Shift.
export type VehicleInput = {
    Throttle: number, -- 0 to 1
    Brake: number, -- 0 to 1
    IgnitionOn: boolean,
    StarterEngaged: boolean,
    DynoLoadTorque: number, -- N*m extra engine load, applied only in neutral (bench testing)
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
    DriveLimit: DriveLimit, -- What capped the drive torque this step
    DriveForce: number, -- N at the road
    ResistanceForce: number, -- N, drag + rolling + brakes
}

return {}

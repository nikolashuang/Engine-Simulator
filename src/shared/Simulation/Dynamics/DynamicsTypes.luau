--!strict

-- Types for motorcycle dynamics (live racing). SI units, radians. Body axes: x forward, y left, z up;
-- yaw, heading, steering and lean are positive to the left (a left turn leans left). Pitch is positive
-- nose down. Wheelie angle is positive with the front wheel up, negative with the rear up (stoppie).

local VehicleTypes = require("../Vehicle/VehicleTypes")

export type TyreSetup = {
    Friction: number, -- Peak friction coefficient along the tyre at NominalLoad
    LateralFriction: number, -- Peak friction coefficient across it (race slicks get a game allowance here)
    SlipPeak: number, -- Slip ratio at peak longitudinal grip
    SlipAnglePeak: number, -- rad, slip angle at peak cornering grip
    SlidingFactor: number, -- Share of peak grip left when fully sliding
    LoadSensitivity: number, -- Fall in friction per unit of load above NominalLoad (load / NominalLoad - 1)
    NominalLoad: number, -- N
    RollingResistance: number,
    CamberStiffness: number, -- Side force per newton of load per radian of lean (camber thrust), linear region
    CrownRadius: number, -- m, radius of the tread's cross-section: the contact patch moves out to the side as the bike leans
}

export type SuspensionSetup = {
    SpringRate: number, -- N/m at the wheel
    DamperRate: number, -- N*s/m at the wheel
    Travel: number, -- m of wheel travel
}

-- Everything the bike dynamics needs beyond the powertrain (VehicleConfiguration)
export type BikeSetup = {
    Mass: number, -- kg with rider
    Wheelbase: number, -- m
    FrontDistance: number, -- m from the centre of mass forward to the front contact patch
    RearDistance: number, -- m back to the rear contact patch
    CgHeight: number, -- m
    YawInertia: number, -- kg*m^2
    LeanInertia: number, -- kg*m^2 about the line through both contact patches
    PitchInertia: number, -- kg*m^2 about the centre of mass
    AntiPitch: number, -- Share of longitudinal load transfer taken by the geometry instead of the springs
    Fork: SuspensionSetup,
    Shock: SuspensionSetup,
    WheelRadius: number, -- m
    WheelInertia: number, -- kg*m^2 per wheel
    MaxSteerAngle: number, -- rad at the front wheel
    MaxLean: number, -- rad, ground clearance: pegs and fairing touch down here
    MaxLeanRate: number, -- rad/s the rider can roll the bike at
    HangOff: number, -- m the rider moves the combined centre of mass toward the inside at full hang-off
    BrakeTorque: number, -- N*m, both wheels at full lever and pedal
    BrakeFrontFraction: number,
    Abs: boolean, -- Per wheel, with rear-lift mitigation
    TractionControl: boolean, -- Cuts throttle when the rear tyre spins past its peak
    WheelieControl: boolean, -- Cuts throttle as the front lifts
    SlipperClutch: boolean, -- Limits engine braking torque through the clutch
    LeanAssist: boolean, -- The rider holds lean to what the tyres can take (off = pro: ask too much and you fall)
    FrontTyre: TyreSetup,
    RearTyre: TyreSetup, -- Wider section: stiffer in cornering, which keeps the bike stable at speed
    DragArea: number, -- m^2
    LiftAreaFront: number, -- m^2 (negative = downforce)
    LiftAreaRear: number,
}

-- Rider controls for one step. Extends VehicleInput (throttle, brake, clutch, ignition) so the
-- powertrain helpers in VehicleSimulator take it directly. Brake works both wheels with the bike's bias.
export type BikeInput = VehicleTypes.VehicleInput & {
    LeanTarget: number, -- rad, positive left: the lean the rider is asking for; the bike counter-steers itself to get there
}

export type CrashKind = "Lowside" | "Highside" | "Looped" | "Endo" | "Barrier" -- Barrier: set by the live session when the bike reaches the track wall

export type WheelState = {
    AngularVelocity: number, -- rad/s, positive rolling forward
    Load: number, -- N
    SlipRatio: number,
    SlipAngle: number, -- rad
    ForceX: number, -- N along the wheel's heading
    ForceY: number, -- N across it, positive left
    Compression: number, -- m of suspension compression
    Sliding: boolean, -- Past peak grip
    Locked: boolean, -- Braked to a stop while the bike moves
    BrakeTorque: number, -- N*m applied this step
    CombinedSlip: number, -- Normalized slip; above 1 the tyre is past its peak
}

export type BikeState = {
    -- Engine, gearbox and clutch state, shared with VehicleSimulator's helpers (Speed = forward speed,
    -- Distance = path travelled, WheelSpeed = rear tyre surface speed)
    Powertrain: VehicleTypes.VehicleState,
    Time: number, -- s
    TimeAccumulator: number,

    X: number, -- m, world plane
    Y: number,
    Heading: number, -- rad, 0 = +X
    VelocityX: number, -- m/s forward, body axes
    VelocityY: number, -- m/s to the left
    YawRate: number, -- rad/s
    AccelerationX: number, -- m/s^2 of the centre of mass, last step
    AccelerationY: number,
    Lean: number, -- rad, positive left
    LeanRate: number,
    Pitch: number, -- rad on the suspension, nose down
    PitchRate: number,
    Wheelie: number, -- rad, front up positive, rear up (stoppie) negative
    WheelieRate: number,
    SteerAngle: number, -- rad at the front wheel
    HangOff: number, -- -1 (hanging off right) to 1 (left)
    SteerTrim: number, -- m/s, the rider's slow steering correction for side force the lean still lacks
    LeanCommand: number, -- rad, the lean the rider is steering toward now (moves to the target at the rider's lean rate)

    Front: WheelState,
    Rear: WheelState,
    SideSlip: number, -- rad between heading and travel
    GripUsage: number, -- Largest tyre force / its grip, 0 to about 1
    ScrapingPegs: boolean, -- At the clearance limit
    RearSlideTime: number, -- s the rear has been sliding sideways
    RegripTimer: number, -- Counts down after a long rear slide; a hard regrip inside it is a highside
    BrakeLever: number, -- 0 to 1, the brake the rider has squeezed so far
    PowerSlide: boolean, -- The rear slide started with the tyre spinning under power
    FrontSlideTime: number, -- s the front has been past its peak
    PegFallTime: number, -- s on the pegs without the side force to hold the lean
    Crash: CrashKind?, -- Set once the bike goes down; Step does nothing more
}

return {}

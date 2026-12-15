--!strict

-- Engine component definitions: what a catalogue part is. Read-only data, never per-player state.
-- SI units throughout (m, m^3, kg, kg*m^2, N); camshaft timing in crank degrees, as cams are specified.

export type ComponentCategory =
    "Block"
    | "Crankshaft"
    | "Pistons"
    | "ConnectingRods"
    | "CylinderHead"
    | "Camshaft"
    | "Intake"
    | "Exhaust"
    | "Flywheel"

export type BlockDefinition = {
    Id: string,
    Name: string,
    Category: "Block",
    Layout: "Inline",
    CylinderCount: number,
    BoreMin: number, -- m, smallest bore the liners can run (overbore range)
    BoreMax: number, -- m, largest safe bore before the cylinder walls get too thin
    DeckHeight: number, -- m, crank centreline to deck face
    MaxStroke: number, -- m, crank throw clearance to the block and cylinder skirts
    HeadInterface: string, -- Must match CylinderHead.Interface
    AccessoryInertia: number, -- kg*m^2, damper, pulleys, cam drive reflected to the crank
    Mass: number, -- kg
}

export type CrankshaftDefinition = {
    Id: string,
    Name: string,
    Category: "Crankshaft",
    Stroke: number, -- m
    RodJournalDiameter: number, -- m, must match ConnectingRods.BigEndDiameter
    Inertia: number, -- kg*m^2 about the crank axis, without rods
    MaxRpm: number, -- Fatigue limit of the crank itself
    Mass: number, -- kg
}

export type PistonDefinition = {
    Id: string,
    Name: string,
    Category: "Pistons",
    Bore: number, -- m
    CompressionHeight: number, -- m, pin centre to crown deck
    CrownVolume: number, -- m^3 per piston; positive = dish (adds clearance), negative = dome
    PinDiameter: number, -- m, must match ConnectingRods.SmallEndDiameter
    MaxValveLift: number, -- m, valve lift the valve reliefs are cut for
    MaxMeanPistonSpeed: number, -- m/s rating for the piston and rings
    FrictionFactor: number, -- Multiplier on speed-dependent friction (ring pack, skirt)
    Mass: number, -- kg per piston with pin and rings
}

export type ConnectingRodDefinition = {
    Id: string,
    Name: string,
    Category: "ConnectingRods",
    Length: number, -- m, centre to centre
    BigEndDiameter: number, -- m
    SmallEndDiameter: number, -- m
    MaxTensileLoad: number, -- N, inertia load the rod survives indefinitely
    Mass: number, -- kg per rod
}

export type CylinderHeadDefinition = {
    Id: string,
    Name: string,
    Category: "CylinderHead",
    Interface: string,
    MinBore: number, -- m, valves need this much bore to clear the cylinder wall
    ChamberVolume: number, -- m^3 per cylinder
    GasketThickness: number, -- m, compressed
    IntakeValvesPerCylinder: number,
    IntakeValveDiameter: number, -- m
    FlowCoefficient: number, -- Mean intake valve discharge coefficient over the lift curve
    ChamberEfficiency: number, -- Burn quality relative to a modern pent-roof 4-valve chamber
    Mass: number, -- kg
}

export type CamshaftDefinition = {
    Id: string,
    Name: string,
    Category: "Camshaft",
    Duration: number, -- crank degrees at 0.050 in (1.27 mm) lift
    LobeSeparation: number, -- crank degrees between intake and exhaust lobe centres
    ValveLift: number, -- m, peak lift at the valve
    MaxValveRpm: number, -- Above this the springs cannot control the valves (float)
    FrictionFactor: number, -- Multiplier on constant friction (stiffer springs cost more)
}

export type IntakeDefinition = {
    Id: string,
    Name: string,
    Category: "Intake",
    ThrottleDiameter: number, -- m
    DuctDiameter: number, -- m, filter and duct upstream of the throttle
    RunnerLength: number, -- m, throttle/plenum to intake valve; shorter runners tune to higher RPM
    LossCoefficient: number, -- Total pressure loss coefficient of filter + duct, on duct velocity
    ManifoldVolume: number, -- m^3, plenum + runners
    IdleBypassMaxArea: number, -- m^2
}

export type ExhaustDefinition = {
    Id: string,
    Name: string,
    Category: "Exhaust",
    PipeDiameter: number, -- m
    LossCoefficient: number, -- Total pressure loss coefficient of manifold, pipes and silencers
}

export type FlywheelDefinition = {
    Id: string,
    Name: string,
    Category: "Flywheel",
    Inertia: number, -- kg*m^2 with clutch
    MaxRpm: number, -- Burst rating
    Mass: number, -- kg
}

export type ComponentDefinition =
    BlockDefinition
    | CrankshaftDefinition
    | PistonDefinition
    | ConnectingRodDefinition
    | CylinderHeadDefinition
    | CamshaftDefinition
    | IntakeDefinition
    | ExhaustDefinition
    | FlywheelDefinition

-- One owned part: what a player has. Condition starts at 1 and is used from Phase 6 (wear).
export type ComponentInstance = {
    InstanceId: string,
    DefinitionId: string,
    OwnerId: number,
    Condition: number, -- 0 (failed) to 1 (new)
}

return {}

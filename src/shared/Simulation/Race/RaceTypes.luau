--!strict

-- Drag racing types. SI units; distances in m from the start line, times in s from the green light.

local EngineTypes = require("../Engine/EngineTypes")
local VehiclePartTypes = require("../Vehicle/VehiclePartTypes")

-- One lane's car or bike as the player configured it. Everything a race needs comes from here.
export type Entrant = {
    Name: string,
    Assembly: EngineTypes.EngineAssembly, -- Engine parts, settings and tune
    Vehicle: VehiclePartTypes.VehicleAssembly, -- Chassis, tyres, suspension, aero and gearing
    LaunchRpm: number, -- Launch control holds the engine here on the line
    ShiftRpm: number, -- Upshift point
    Condition: EngineTypes.EngineCondition?, -- Worn parts of a used engine; nil = new
}

export type TimingSlip = {
    SixtyFoot: number?, -- s, from leaving the stage beam
    ThreeThirtyFoot: number?,
    EighthMile: number?,
    EighthMileSpeed: number?, -- m/s, trap
    ThousandFoot: number?,
    QuarterMile: number?, -- s, elapsed time (ET)
    QuarterMileSpeed: number?, -- m/s, trap
}

export type TelemetrySample = {
    Time: number, -- s from green
    Distance: number, -- m from the start line
    Speed: number, -- m/s
    Rpm: number,
    Gear: number,
    Boost: number, -- Pa above ambient (negative = vacuum)
    SlipRatio: number,
}

export type LaneResult = {
    Name: string,
    VehicleName: string,
    VehicleKind: "Car" | "Motorcycle",
    Outcome: EngineTypes.AssemblyOutcome,
    Finished: boolean,
    DidNotFinish: string?, -- Why the lane did not finish
    FinishTime: number?, -- s from green to the finish line (decides the race)
    Slip: TimingSlip,
    PeakSpeed: number, -- m/s
    WheelspinTime: number, -- s with the driven tyre sliding
    ClutchTemperature: number, -- K at the finish
    Shifts: number,
    Telemetry: { TelemetrySample },
    EngineUse: EngineTypes.EngineUse?, -- Miles and wear this run put on the engine (nil if it never started)
}

export type RaceSettings = {
    Distance: number, -- m
    MaxTime: number, -- s after green before a lane is called DNF
}

export type RaceResult = {
    Distance: number,
    Lanes: { LaneResult },
    Winner: number?, -- Lane index; nil when tied or nobody finished
    Margin: number?, -- s between the lanes at the finish line
}

return {}

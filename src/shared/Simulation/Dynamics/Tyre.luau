--!strict

--[[----------------------------------------------------------------------------------------

TYRE FORCES

Combined slip on one curve. Longitudinal slip ratio and the lateral slip (slip angle, less what
the lean's camber thrust already supplies) are each divided by the slip at which they reach peak
grip, and the length of that normalized slip vector s sets how much of the peak friction the tyre
gives:

    f(s) = s (2 - s)                                        s <= 1   (grip builds, peak at s = 1)
    f(s) = 1 - (1 - sliding) * (s - 1) / (fullSlide - 1)    beyond, down to the sliding share

The force points along the slip vector, so braking or wheelspin in a corner takes cornering grip
(friction ellipse, with its own peak friction along and across) and a locked wheel gives almost no
side force. Camber thrust: a leaned tyre pushes toward the side it leans to with no slip angle at
all, CamberStiffness x load per radian in the linear region; it is written as an equivalent slip so
it shares the same friction limit. Peak friction falls slightly as load rises (load sensitivity).

]]------------------------------------------------------------------------------------------

local DynamicsTypes = require("./DynamicsTypes")

type TyreSetup = DynamicsTypes.TyreSetup

local Tyre = {}

Tyre.MIN_SLIP_SPEED = 2.5 -- m/s (calibration): slip is measured against at least this speed, so it stays finite and the fixed step stable near standstill
Tyre.MIN_FRICTION_SHARE = 0.6 -- Load sensitivity never takes friction below this share of nominal (estimate)
Tyre.MAX_FRICTION_SHARE = 1.25 -- ...or above this share on a light tyre (estimate)

-- Load sensitivity factor at a load (N)
local function LoadShare(tyre: TyreSetup, load: number): number
    return math.clamp(1 - tyre.LoadSensitivity * (load / tyre.NominalLoad - 1), Tyre.MIN_FRICTION_SHARE, Tyre.MAX_FRICTION_SHARE)
end

-- Peak friction coefficients along and across the tyre at a load (N) on a surface (1 = dry tarmac)
function Tyre.GetPeakFriction(tyre: TyreSetup, load: number, surface: number): (number, number)
    local share = LoadShare(tyre, load) * surface
    return tyre.Friction * share, tyre.LateralFriction * share
end

-- Share of peak grip at normalized combined slip s
function Tyre.GetGripFactor(tyre: TyreSetup, s: number): number
    if s <= 1 then return s * (2 - s) end

    local fullSlide = 1 / tyre.SlipPeak
    local fraction = math.min((s - 1) / (fullSlide - 1), 1)
    return 1 - fraction * (1 - tyre.SlidingFactor)
end

-- Slip ratio and tan(slip angle) of a tyre whose contact patch moves at (forward, sideways) m/s in the
-- wheel's own axes while its surface turns at wheelSurfaceSpeed m/s
function Tyre.GetSlip(forward: number, sideways: number, wheelSurfaceSpeed: number): (number, number)
    local reference = math.max(math.abs(forward), Tyre.MIN_SLIP_SPEED)
    return (wheelSurfaceSpeed - forward) / reference, sideways / reference
end

-- Lateral slip, normalized, that the camber thrust of a lean (rad, positive left) stands for:
-- in the linear region f(s) ~ 2 s, so CamberStiffness * lean = 2 * mu * s
function Tyre.GetCamberSlip(tyre: TyreSetup, lean: number): number
    return tyre.CamberStiffness * lean / (2 * tyre.LateralFriction)
end

-- Normalized lateral slip: side slip and the lean's camber thrust together
function Tyre.GetLateralSlip(tyre: TyreSetup, tanSlipAngle: number, lean: number?): number
    return -tanSlipAngle / math.tan(tyre.SlipAnglePeak) + Tyre.GetCamberSlip(tyre, lean or 0)
end

-- Slip ratio that leaves the tyre exactly at its peak with this much lateral slip in use (cornering ABS and traction control)
function Tyre.GetPeakSlipRatio(tyre: TyreSetup, lateralSlip: number): number
    return tyre.SlipPeak * math.sqrt(math.max(1 - lateralSlip * lateralSlip, 0.05))
end

-- Force along (x) and across (y, positive left) the wheel, and the normalized combined slip
function Tyre.GetForces(tyre: TyreSetup, load: number, surface: number, slipRatio: number, tanSlipAngle: number, lean: number?): (number, number, number)
    if load <= 0 then return 0, 0, 0 end

    local sx = slipRatio / tyre.SlipPeak
    -- Side slip to the left pushes right; a lean to the left pushes left
    local sy = Tyre.GetLateralSlip(tyre, tanSlipAngle, lean)
    local s = math.sqrt(sx * sx + sy * sy)
    if s < 1e-9 then return 0, 0, 0 end

    local frictionX, frictionY = Tyre.GetPeakFriction(tyre, load, surface)
    local grip = load * Tyre.GetGripFactor(tyre, s)
    return frictionX * grip * sx / s, frictionY * grip * sy / s, s
end

-- Upper bound of d(ForceX)/d(wheel surface speed) (N per m/s): the linear-region slope, used to
-- solve wheel spin implicitly so the stiff tyre cannot make the fixed step unstable
function Tyre.GetLongitudinalStiffness(tyre: TyreSetup, load: number, surface: number, forward: number): number
    if load <= 0 then return 0 end

    local reference = math.max(math.abs(forward), Tyre.MIN_SLIP_SPEED)
    local frictionX = Tyre.GetPeakFriction(tyre, load, surface)
    return 2 * frictionX * load / (tyre.SlipPeak * reference)
end

return Tyre

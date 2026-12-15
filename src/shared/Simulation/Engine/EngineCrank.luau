--!strict

--[[----------------------------------------------------------------------------------------

CRANK AND CYLINDER ARRANGEMENT

Pure geometry: what the layout (inline or V, bank angle) and the crank (pin angles, firing
order) do, without any extra power. Angles are in degrees of crank rotation.

TDC: cylinder i is at top dead centre when its pin points along its axis:

    crank angle at TDC   a_i = AxisAngle_i - PinAngle_i   (and a_i + 360, once per cycle each)

Firing: each cylinder fires at one of its two TDCs in the 720 deg cycle; the cam decides which.
For a firing order we take the cam phasing that keeps the firings in that order within one cycle
and gives the most even spacing (smallest largest gap). An order no phasing can keep is invalid.

Balance: the reciprocating inertia force of one cylinder along its axis is

    F = m*r*w^2 * (cos t + lambda * cos 2t),   t = crank angle past TDC, lambda = r / L

Summed as vectors in the plane across the crank, each order splits into a part rotating with
the crank and a part rotating against it. Crank counterweights can cancel only the primary
part that rotates with the crank; everything else is left as free shaking force, and the same
with offsets along the crank gives the free rocking couples.

Inertia torque: accelerating the pistons takes and returns torque through the cycle,

    T = m*r^2*w^2 * (lambda/4 * sin t - 1/2 * sin 2t - 3*lambda/4 * sin 3t)   per cylinder

A flat-plane inline four adds these in phase; a crossplane four cancels them, so the crank sees
only combustion torque. Cycle-averaged torque is unchanged either way.

]]------------------------------------------------------------------------------------------

local EngineTypes = require("./EngineTypes")

type EngineConfiguration = EngineTypes.EngineConfiguration
type CylinderPlacement = EngineTypes.CylinderPlacement
type EngineBalance = EngineTypes.EngineBalance

local CYCLE = 720
local TOLERANCE = 1e-6
local TORQUE_SAMPLES = 720 -- Half-degree samples over one revolution

local EngineCrank = {}

local function Wrap(angle: number, period: number): number
    local wrapped = angle % period
    if wrapped > period - TOLERANCE then return 0 end
    return wrapped
end

-- Crank angle (deg, 0 to 360) at which each cylinder reaches TDC
function EngineCrank.GetTdcAngles(cylinders: { CylinderPlacement }): { number }
    local angles = {}
    for index, cylinder in cylinders do
        angles[index] = Wrap(cylinder.AxisAngle - cylinder.PinAngle, 360)
    end
    return angles
end

-- True when the firing order names every cylinder exactly once and starts with cylinder 1
function EngineCrank.IsPermutation(order: { number }, cylinderCount: number): boolean
    if #order ~= cylinderCount or order[1] ~= 1 then return false end

    local seen = {}
    for _, cylinder in order do
        if type(cylinder) ~= "number" or cylinder ~= math.floor(cylinder) or cylinder < 1 or cylinder > cylinderCount or seen[cylinder] then
            return false
        end
        seen[cylinder] = true
    end
    return true
end

--[[
    Firing angles (deg in the 720 cycle, cylinder 1 first) in firing order, or nil if no cam
    phasing can fire the cylinders in that order. Tries both TDCs for every cylinder after the
    first (2^(n-1) phasings, at most 2048 for twelve cylinders).
]]
function EngineCrank.SolveFiringAngles(cylinders: { CylinderPlacement }, order: { number }): { number }?
    if not EngineCrank.IsPermutation(order, #cylinders) then return nil end

    local tdc = EngineCrank.GetTdcAngles(cylinders)
    local start = tdc[order[1]]
    local count = #order
    local best: { number }? = nil
    local bestGap = math.huge

    for mask = 0, 2 ^ (count - 1) - 1 do
        local angles = { 0 }
        local valid = true
        for position = 2, count do
            local phase = if bit32.band(mask, bit32.lshift(1, position - 2)) ~= 0 then 360 else 0
            local angle = Wrap(tdc[order[position]] + phase - start, CYCLE)
            if angle <= angles[position - 1] + TOLERANCE then
                valid = false
                break
            end
            angles[position] = angle
        end

        if valid then
            local largestGap = CYCLE - angles[count]
            for position = 2, count do
                largestGap = math.max(largestGap, angles[position] - angles[position - 1])
            end
            if largestGap < bestGap - TOLERANCE then
                bestGap = largestGap
                best = angles
            end
        end
    end

    if not best then return nil end

    local firing = table.clone(best)
    for position, angle in firing do
        firing[position] = angle + start
    end
    return firing
end

-- Degrees from each firing to the next, in firing order; sums to 720
function EngineCrank.GetFiringIntervals(firingAngles: { number }): { number }
    local intervals = {}
    for position, angle in firingAngles do
        local nextAngle = firingAngles[position + 1] or firingAngles[1] + CYCLE
        intervals[position] = nextAngle - angle
    end
    return intervals
end

-- Firing angle (deg, 0 to 720) of every cylinder, indexed by cylinder number. Empty if the order is invalid.
function EngineCrank.GetFiringAngles(config: EngineConfiguration): { number }
    local angles = EngineCrank.SolveFiringAngles(config.Cylinders, config.Crank.FiringOrder)
    local byCylinder = {}
    if not angles then return byCylinder end

    for position, cylinder in config.Crank.FiringOrder do
        byCylinder[cylinder] = Wrap(angles[position], CYCLE)
    end
    return byCylinder
end

--BALANCE--

type Complex = { Re: number, Im: number }

local function Polar(magnitude: number, degrees: number): Complex
    local radians = math.rad(degrees)
    return { Re = magnitude * math.cos(radians), Im = magnitude * math.sin(radians) }
end

local function Add(a: Complex, b: Complex): Complex
    return { Re = a.Re + b.Re, Im = a.Im + b.Im }
end

local function Magnitude(a: Complex): number
    return math.sqrt(a.Re * a.Re + a.Im * a.Im)
end

--[[
    Order k force of cylinder i, u_i * cos(k*(phi - a_i)), splits into
    1/2 * e^(i*k*phi) * e^(i*(b_i - k*a_i))  (turns with the crank for k = 1)
    1/2 * e^(-i*k*phi) * e^(i*(b_i + k*a_i)) (turns against it)
    with u_i = e^(i*b_i) the cylinder axis. Weights scale each term (1, or the offset for couples).
]]
local function GetComponents(cylinders: { CylinderPlacement }, tdc: { number }, order: number, weights: { number }): (Complex, Complex)
    local forward: Complex = { Re = 0, Im = 0 }
    local reverse: Complex = { Re = 0, Im = 0 }
    for index, cylinder in cylinders do
        local weight = weights[index] / 2
        forward = Add(forward, Polar(weight, cylinder.AxisAngle - order * tdc[index]))
        reverse = Add(reverse, Polar(weight, cylinder.AxisAngle + order * tdc[index]))
    end
    return forward, reverse
end

local function GetInertiaTorque(tdc: { number }, lambda: number): number
    local peak = 0
    for sample = 0, TORQUE_SAMPLES - 1 do
        local phi = 360 * sample / TORQUE_SAMPLES
        local torque = 0
        for _, angle in tdc do
            local t = math.rad(phi - angle)
            torque += lambda / 4 * math.sin(t) - 0.5 * math.sin(2 * t) - 3 * lambda / 4 * math.sin(3 * t)
        end
        peak = math.max(peak, math.abs(torque))
    end
    return peak
end

-- Free forces, couples and inertia torque as coefficients (see EngineTypes.EngineBalance)
function EngineCrank.GetBalance(cylinders: { CylinderPlacement }, crankRadius: number, rodLength: number): EngineBalance
    local tdc = EngineCrank.GetTdcAngles(cylinders)
    local count = #cylinders

    -- Couples are taken about the middle of the cylinder row
    local centre = 0
    for _, cylinder in cylinders do
        centre += cylinder.Offset / count
    end
    local ones, offsets = {}, {}
    for index, cylinder in cylinders do
        ones[index] = 1
        offsets[index] = cylinder.Offset - centre
    end

    local _, primaryReverse = GetComponents(cylinders, tdc, 1, ones)
    local _, primaryCoupleReverse = GetComponents(cylinders, tdc, 1, offsets)
    local secondaryForward, secondaryReverse = GetComponents(cylinders, tdc, 2, ones)
    local secondaryCoupleForward, secondaryCoupleReverse = GetComponents(cylinders, tdc, 2, offsets)

    return {
        PrimaryForce = Magnitude(primaryReverse),
        SecondaryForce = Magnitude(secondaryForward) + Magnitude(secondaryReverse),
        PrimaryCouple = Magnitude(primaryCoupleReverse),
        SecondaryCouple = Magnitude(secondaryCoupleForward) + Magnitude(secondaryCoupleReverse),
        InertiaTorque = GetInertiaTorque(tdc, crankRadius / rodLength),
    }
end

function EngineCrank.GetConfigBalance(config: EngineConfiguration): EngineBalance
    return EngineCrank.GetBalance(config.Cylinders, config.Stroke / 2, config.ConRodLength)
end

-- Free shaking in SI at an rpm: forces in N, couples in N*m, inertia torque in N*m
function EngineCrank.GetShaking(config: EngineConfiguration, rpm: number): (number, number, number, number, number)
    local balance = EngineCrank.GetConfigBalance(config)
    local crankRadius = config.Stroke / 2
    local lambda = crankRadius / config.ConRodLength
    local omega = rpm * 2 * math.pi / 60
    local unit = config.Inertia.ReciprocatingMass * crankRadius * omega * omega

    return balance.PrimaryForce * unit,
        balance.SecondaryForce * unit * lambda,
        balance.PrimaryCouple * unit,
        balance.SecondaryCouple * unit * lambda,
        balance.InertiaTorque * unit * crankRadius
end

-- Cylinder axes and offsets for a block: inline cylinders stand upright, V banks lean +/- half the bank angle
function EngineCrank.Place(bankAngle: number, banks: { number }, offsets: { number }, pinAngles: { number }): { CylinderPlacement }
    local cylinders = {}
    for index, bank in banks do
        local axis = if bankAngle == 0 then 0 elseif bank == 1 then -bankAngle / 2 else bankAngle / 2
        cylinders[index] = {
            AxisAngle = axis,
            PinAngle = pinAngles[index] or 0,
            Offset = offsets[index] or 0,
        }
    end
    return cylinders
end

return EngineCrank

--!strict

-- 1D piecewise-linear curves. Points are { X, Y } sorted by strictly increasing X.
-- Outside the first/last point the curve holds its end value (clamped), it never extrapolates.

export type CurvePoint = { X: number, Y: number }
export type Curve = { CurvePoint }

local Interpolation = {}

function Interpolation.Lerp(a: number, b: number, alpha: number): number
    return a + (b - a) * alpha
end

function Interpolation.IsCurveValid(curve: Curve): boolean
    if #curve < 2 then return false end

    for index, point in curve do
        if point.X ~= point.X or point.Y ~= point.Y then return false end
        if index > 1 and point.X <= curve[index - 1].X then return false end
    end

    return true
end

function Interpolation.EvaluateCurve(curve: Curve, x: number): number
    local pointCount = #curve
    local first = curve[1]
    local last = curve[pointCount]

    if x <= first.X then return first.Y end
    if x >= last.X then return last.Y end

    -- Binary search for the segment that contains x
    local low = 1
    local high = pointCount
    while high - low > 1 do
        local middle = (low + high) // 2
        if curve[middle].X <= x then
            low = middle
        else
            high = middle
        end
    end

    local left = curve[low]
    local right = curve[high]
    local alpha = (x - left.X) / (right.X - left.X)

    return Interpolation.Lerp(left.Y, right.Y, alpha)
end

return Interpolation

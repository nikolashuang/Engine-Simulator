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

    -- Index of the segment holding x on a strictly increasing axis, and the blend inside it (clamped)
local function Locate(axis: { number }, x: number): (number, number)
    local count = #axis
    if count == 1 or x <= axis[1] then return 1, 0 end
    if x >= axis[count] then return count - 1, 1 end

    local low = 1
    local high = count
    while high - low > 1 do
        local middle = (low + high) // 2
        if axis[middle] <= x then
            low = middle
        else
            high = middle
        end
    end
    return low, (x - axis[low]) / (axis[low + 1] - axis[low])
end

-- Bilinear lookup in a table with values[yIndex][xIndex]; clamped at the edges like EvaluateCurve
function Interpolation.EvaluateTable(xAxis: { number }, yAxis: { number }, values: { { number } }, x: number, y: number): number
    local xi, xt = Locate(xAxis, x)
    local yi, yt = Locate(yAxis, y)
    local xj = math.min(xi + 1, #xAxis)
    local yj = math.min(yi + 1, #yAxis)

    local bottom = Interpolation.Lerp(values[yi][xi], values[yi][xj], xt)
    local top = Interpolation.Lerp(values[yj][xi], values[yj][xj], xt)
    return Interpolation.Lerp(bottom, top, yt)
end

function Interpolation.IsAxisValid(axis: { number }): boolean
    if #axis < 1 then return false end
    for index, value in axis do
        if value ~= value then return false end
        if index > 1 and value <= axis[index - 1] then return false end
    end
    return true
end

return Interpolation.Lerp(left.Y, right.Y, alpha)
end

-- Index of the segment holding x on a strictly increasing axis, and the blend inside it (clamped)
local function Locate(axis: { number }, x: number): (number, number)
    local count = #axis
    if count == 1 or x <= axis[1] then return 1, 0 end
    if x >= axis[count] then return count - 1, 1 end

    local low = 1
    local high = count
    while high - low > 1 do
        local middle = (low + high) // 2
        if axis[middle] <= x then
            low = middle
        else
            high = middle
        end
    end
    return low, (x - axis[low]) / (axis[low + 1] - axis[low])
end

-- Bilinear lookup in a table with values[yIndex][xIndex]; clamped at the edges like EvaluateCurve
function Interpolation.EvaluateTable(xAxis: { number }, yAxis: { number }, values: { { number } }, x: number, y: number): number
    local xi, xt = Locate(xAxis, x)
    local yi, yt = Locate(yAxis, y)
    local xj = math.min(xi + 1, #xAxis)
    local yj = math.min(yi + 1, #yAxis)

    local bottom = Interpolation.Lerp(values[yi][xi], values[yi][xj], xt)
    local top = Interpolation.Lerp(values[yj][xi], values[yj][xj], xt)
    return Interpolation.Lerp(bottom, top, yt)
end

function Interpolation.IsAxisValid(axis: { number }): boolean
    if #axis < 1 then return false end
    for index, value in axis do
        if value ~= value then return false end
        if index > 1 and value <= axis[index - 1] then return false end
    end
    return true
end

return Interpolation

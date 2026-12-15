--!strict

-- Line graph built from Frames: torque and power against RPM from a real EngineDyno sweep.
-- Purely a view; it never computes engine numbers itself.

local DynoGraph = {}

export type Series = {
    Name: string,
    Color: Color3,
    Points: { Vector2 }, -- X = RPM, Y = value in display units
    Dashed: boolean?, -- Drawn dashed, for a comparison run
}

export type Graph = {
    Frame: Frame,
    Plot: Frame,
    Lines: Folder,
    Marker: Frame,
    MinX: number,
    MaxX: number,
}

local PLOT_PADDING = { Left = 46, Right = 46, Top = 26, Bottom = 30 }
local LINE_THICKNESS = 2
local DASH_LENGTH = 6
local DASH_GAP = 5
local GRID_COLOR = Color3.fromRGB(55, 58, 66)
local AXIS_TEXT_COLOR = Color3.fromRGB(170, 175, 185)

local function MakeLabel(parent: Instance, text: string, position: UDim2, anchor: Vector2, color: Color3, size: number?): TextLabel
    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextColor3 = color
    label.Font = Enum.Font.GothamMedium
    label.TextSize = size or 12
    label.Size = UDim2.fromOffset(60, 14)
    label.AnchorPoint = anchor
    label.Position = position
    label.Parent = parent
    return label
end

local function DrawSegment(parent: Instance, from: Vector2, to: Vector2, color: Color3)
    local delta = to - from
    local length = delta.Magnitude
    if length < 0.5 then return end

    local segment = Instance.new("Frame")
    segment.BorderSizePixel = 0
    segment.BackgroundColor3 = color
    segment.AnchorPoint = Vector2.new(0.5, 0.5)
    segment.Size = UDim2.fromOffset(length + 1, LINE_THICKNESS)
    segment.Position = UDim2.fromOffset((from.X + to.X) / 2, (from.Y + to.Y) / 2)
    segment.Rotation = math.deg(math.atan2(delta.Y, delta.X))
    segment.Parent = parent
end

local function DrawDashed(parent: Instance, from: Vector2, to: Vector2, color: Color3, offset: number): number
    local delta = to - from
    local length = delta.Magnitude
    if length < 0.5 then return offset end

    local direction = delta / length
    local period = DASH_LENGTH + DASH_GAP
    local position = -offset
    while position < length do
        local dashStart = math.max(position, 0)
        local dashEnd = math.min(position + DASH_LENGTH, length)
        if dashEnd > dashStart then
            DrawSegment(parent, from + direction * dashStart, from + direction * dashEnd, color)
        end
        position += period
    end
    return (offset + length) % period
end

function DynoGraph.Create(parent: Instance, size: Vector2): Graph
    local frame = Instance.new("Frame")
    frame.Name = "DynoGraph"
    frame.Size = UDim2.fromOffset(size.X, size.Y)
    frame.BackgroundColor3 = Color3.fromRGB(24, 26, 31)
    frame.BorderSizePixel = 0
    frame.Parent = parent

    local plot = Instance.new("Frame")
    plot.Name = "Plot"
    plot.BackgroundTransparency = 1
    plot.Position = UDim2.fromOffset(PLOT_PADDING.Left, PLOT_PADDING.Top)
    plot.Size = UDim2.fromOffset(size.X - PLOT_PADDING.Left - PLOT_PADDING.Right, size.Y - PLOT_PADDING.Top - PLOT_PADDING.Bottom)
    plot.ClipsDescendants = false
    plot.Parent = frame

    local lines = Instance.new("Folder")
    lines.Name = "Lines"
    lines.Parent = plot

    -- Live RPM marker, moved by SetMarker
    local marker = Instance.new("Frame")
    marker.Name = "RpmMarker"
    marker.BorderSizePixel = 0
    marker.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    marker.BackgroundTransparency = 0.6
    marker.Size = UDim2.new(0, 1, 1, 0)
    marker.Visible = false
    marker.ZIndex = 3
    marker.Parent = plot

    return {
        Frame = frame,
        Plot = plot,
        Lines = lines,
        Marker = marker,
        MinX = 0,
        MaxX = 1,
    }
end

local function NiceCeiling(value: number): number
    if value <= 0 then return 1 end
    local magnitude = 10 ^ math.floor(math.log10(value))
    for _, step in { 1, 2, 2.5, 5, 10 } do
        if value <= step * magnitude then return step * magnitude end
    end
    return 10 * magnitude
end

-- Left series use the left axis, right series the right axis; each axis scales to the largest
-- value of its series. The first series on each side names the axis and colours its labels.
-- Optional x axis for graphs that are not against RPM (labels at multiples of Step, shown divided by Divisor)
export type XAxis = {
    Name: string,
    Step: number,
    Divisor: number,
}

function DynoGraph.Draw(graph: Graph, leftSeries: { Series }, rightSeries: { Series }, minX: number, maxX: number, xAxis: XAxis?)
    graph.Lines:ClearAllChildren()
    graph.MinX = minX
    graph.MaxX = maxX
    if #leftSeries == 0 or #rightSeries == 0 or maxX <= minX then return end

    -- Design-space pixels; AbsoluteSize is unreliable before the first layout pass and includes UIScale
    local plotSize = Vector2.new(graph.Plot.Size.X.Offset, graph.Plot.Size.Y.Offset)

    local function AxisMax(seriesList: { Series }): number
        local maximum = 0
        for _, series in seriesList do
            for _, point in series.Points do
                maximum = math.max(maximum, point.Y)
            end
        end
        return NiceCeiling(maximum * 1.05)
    end

    local leftMax = AxisMax(leftSeries)
    local rightMax = AxisMax(rightSeries)
    local leftAxis = leftSeries[1]
    local rightAxis = rightSeries[1]

    local function ToPixel(x: number, y: number, axisMax: number): Vector2
        local px = (x - minX) / (maxX - minX) * plotSize.X
        local py = plotSize.Y - math.clamp(y / axisMax, -0.1, 1.1) * plotSize.Y
        return Vector2.new(px, py)
    end

    -- Grid and axis labels
    local gridSteps = 5
    for step = 0, gridSteps do
        local fraction = step / gridSteps
        local y = plotSize.Y * (1 - fraction)
        local line = Instance.new("Frame")
        line.BorderSizePixel = 0
        line.BackgroundColor3 = GRID_COLOR
        line.Size = UDim2.new(1, 0, 0, 1)
        line.Position = UDim2.fromOffset(0, y)
        line.Parent = graph.Lines

        MakeLabel(graph.Lines, string.format("%d", leftMax * fraction), UDim2.fromOffset(-6, y), Vector2.new(1, 0.5), leftAxis.Color)
        MakeLabel(graph.Lines, string.format("%d", rightMax * fraction), UDim2.new(1, 6, 0, y), Vector2.new(0, 0.5), rightAxis.Color)
    end

    local axis = xAxis or { Name = "RPM x1000", Step = if maxX - minX > 12000 then 2000 else 1000, Divisor = 1000 }
    for value = math.ceil(minX / axis.Step) * axis.Step, maxX, axis.Step do
        local x = (value - minX) / (maxX - minX) * plotSize.X
        MakeLabel(graph.Lines, string.format("%d", value / axis.Divisor), UDim2.new(0, x, 1, 6), Vector2.new(0.5, 0), AXIS_TEXT_COLOR)
    end
    MakeLabel(graph.Lines, axis.Name, UDim2.new(0.5, 0, 1, 18), Vector2.new(0.5, 0), AXIS_TEXT_COLOR, 11)
    MakeLabel(graph.Lines, leftAxis.Name, UDim2.fromOffset(0, -18), Vector2.new(0, 0), leftAxis.Color)
    MakeLabel(graph.Lines, rightAxis.Name, UDim2.new(1, 0, 0, -18), Vector2.new(1, 0), rightAxis.Color)

    -- Curves
    for _, side in { { leftSeries, leftMax }, { rightSeries, rightMax } } do
        local seriesList = side[1] :: { Series }
        local axisMax = side[2] :: number
        for _, series in seriesList do
            local dashOffset = 0
            for index = 2, #series.Points do
                local a = series.Points[index - 1]
                local b = series.Points[index]
                local from = ToPixel(a.X, a.Y, axisMax)
                local to = ToPixel(b.X, b.Y, axisMax)
                if series.Dashed then
                    dashOffset = DrawDashed(graph.Lines, from, to, series.Color, dashOffset)
                else
                    DrawSegment(graph.Lines, from, to, series.Color)
                end
            end
        end
    end
end

function DynoGraph.SetMarker(graph: Graph, rpm: number)
    local span = graph.MaxX - graph.MinX
    if span <= 0 then return end

    local fraction = (rpm - graph.MinX) / span
    graph.Marker.Visible = fraction >= 0 and fraction <= 1
    graph.Marker.Position = UDim2.fromScale(math.clamp(fraction, 0, 1), 0)
end

return DynoGraph

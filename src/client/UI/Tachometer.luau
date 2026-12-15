--!strict

-- Analog tachometer built from Frames: a needle sweeping 270 degrees over a numbered dial with a
-- red zone from the rev limit. Purely a view of EngineState.Rpm; it never computes engine numbers.

local Tachometer = {}

export type Dial = {
    Frame: Frame,
    Face: Frame,
    Marks: Folder,
    Needle: Frame,
    Readout: TextLabel,
    MaxRpm: number,
    ShownRpm: number,
}

local START_ANGLE = -135 -- Degrees from straight up, clockwise; 0 rpm sits here
local SWEEP_ANGLE = 270
local NEEDLE_RATE = 30 -- 1/s, how fast the needle follows (a real needle has a little lag)
local RED_ZONE_SEGMENTS = 40

local FACE_COLOR = Color3.fromRGB(18, 19, 23)
local RIM_COLOR = Color3.fromRGB(70, 74, 84)
local TICK_COLOR = Color3.fromRGB(225, 228, 235)
local MINOR_TICK_COLOR = Color3.fromRGB(130, 134, 145)
local RED_COLOR = Color3.fromRGB(225, 60, 60)
local NEEDLE_COLOR = Color3.fromRGB(255, 120, 40)
local TEXT_COLOR = Color3.fromRGB(225, 228, 235)
local MUTED_TEXT_COLOR = Color3.fromRGB(130, 134, 145)

--BUILD--

local function Round(parent: Instance)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0.5, 0)
    corner.Parent = parent
end

-- A transparent square the size of the face, turned to an angle; marks hang from its top edge
local function Arm(parent: Instance, angle: number): Frame
    local arm = Instance.new("Frame")
    arm.BackgroundTransparency = 1
    arm.AnchorPoint = Vector2.new(0.5, 0.5)
    arm.Position = UDim2.fromScale(0.5, 0.5)
    arm.Size = UDim2.fromScale(1, 1)
    arm.Rotation = angle
    arm.Parent = parent
    return arm
end

local function Mark(parent: Instance, angle: number, width: number, length: number, inset: number, color: Color3)
    local arm = Arm(parent, angle)
    local mark = Instance.new("Frame")
    mark.BorderSizePixel = 0
    mark.BackgroundColor3 = color
    mark.AnchorPoint = Vector2.new(0.5, 0)
    mark.Position = UDim2.new(0.5, 0, 0, inset)
    mark.Size = UDim2.fromOffset(width, length)
    mark.Parent = arm
end

local function Text(parent: Instance, text: string, size: number, color: Color3, position: UDim2): TextLabel
    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.AnchorPoint = Vector2.new(0.5, 0.5)
    label.Position = position
    label.Size = UDim2.fromOffset(60, size + 4)
    label.Font = Enum.Font.GothamBold
    label.TextSize = size
    label.TextColor3 = color
    label.Text = text
    label.ZIndex = 2
    label.Parent = parent
    return label
end

local function GetAngle(dial: Dial, rpm: number): number
    return START_ANGLE + SWEEP_ANGLE * math.clamp(rpm / dial.MaxRpm, 0, 1)
end

function Tachometer.New(parent: Instance, diameter: number): Dial
    local frame = Instance.new("Frame")
    frame.Name = "Tachometer"
    frame.BackgroundColor3 = RIM_COLOR
    frame.BorderSizePixel = 0
    frame.Size = UDim2.fromOffset(diameter, diameter)
    frame.Parent = parent
    Round(frame)

    local face = Instance.new("Frame")
    face.Name = "Face"
    face.BackgroundColor3 = FACE_COLOR
    face.BorderSizePixel = 0
    face.AnchorPoint = Vector2.new(0.5, 0.5)
    face.Position = UDim2.fromScale(0.5, 0.5)
    face.Size = UDim2.new(1, -8, 1, -8)
    face.Parent = frame
    Round(face)

    local marks = Instance.new("Folder")
    marks.Name = "Marks"
    marks.Parent = face

    Text(face, "x1000 rpm", 11, MUTED_TEXT_COLOR, UDim2.fromScale(0.5, 0.33))
    local readout = Text(face, "0", 16, TEXT_COLOR, UDim2.fromScale(0.5, 0.74))
    readout.Size = UDim2.fromOffset(90, 20)

    local needleArm = Arm(face, START_ANGLE)
    needleArm.ZIndex = 3
    local needle = Instance.new("Frame")
    needle.BorderSizePixel = 0
    needle.BackgroundColor3 = NEEDLE_COLOR
    needle.AnchorPoint = Vector2.new(0.5, 1)
    needle.Position = UDim2.new(0.5, 0, 0.5, 10) -- Short tail past the hub
    needle.Size = UDim2.new(0, 3, 0.42, 10)
    needle.ZIndex = 3
    needle.Parent = needleArm

    local hub = Instance.new("Frame")
    hub.BackgroundColor3 = RIM_COLOR
    hub.BorderSizePixel = 0
    hub.AnchorPoint = Vector2.new(0.5, 0.5)
    hub.Position = UDim2.fromScale(0.5, 0.5)
    hub.Size = UDim2.fromOffset(16, 16)
    hub.ZIndex = 4
    hub.Parent = face
    Round(hub)

    return {
        Frame = frame,
        Face = face,
        Marks = marks,
        Needle = needleArm,
        Readout = readout,
        MaxRpm = 10000,
        ShownRpm = 0,
    }
end

-- Redraws the dial for an engine: numbers up to maxRpm, red zone from redlineRpm
function Tachometer.SetRange(dial: Dial, maxRpm: number, redlineRpm: number)
    dial.MaxRpm = maxRpm
    dial.Marks:ClearAllChildren()

    local radius = (dial.Frame.Size.X.Offset - 8) / 2 -- Design size; AbsoluteSize includes UIScale

    -- Red zone: short thick segments along the rim
    local redStart = math.clamp(redlineRpm, 0, maxRpm)
    for index = 0, RED_ZONE_SEGMENTS do
        local rpm = redStart + (maxRpm - redStart) * index / RED_ZONE_SEGMENTS
        Mark(dial.Marks, GetAngle(dial, rpm), 4, 8, 2, RED_COLOR)
    end

    local majorStep = if maxRpm > 14000 then 2000 else 1000
    local minorStep = majorStep / 4
    local labelRadius = (radius - 32) / (radius * 2) -- As a fraction of the face size

    local rpm = 0
    while rpm <= maxRpm + 1e-6 do
        local angle = GetAngle(dial, rpm)
        local isMajor = rpm % majorStep == 0
        local color = if rpm >= redStart then RED_COLOR elseif isMajor then TICK_COLOR else MINOR_TICK_COLOR
        if isMajor then
            Mark(dial.Marks, angle, 3, 14, 4, color)
            local radians = math.rad(angle)
            local label = Text(dial.Marks, tostring(rpm // 1000), 14, color,
                UDim2.fromScale(0.5 + labelRadius * math.sin(radians), 0.5 - labelRadius * math.cos(radians)))
            label.Parent = dial.Marks
        else
            Mark(dial.Marks, angle, 2, 7, 4, color)
        end
        rpm += minorStep
    end
end

--UPDATE--

function Tachometer.Update(dial: Dial, rpm: number, dt: number)
    local blend = 1 - math.exp(-NEEDLE_RATE * dt)
    dial.ShownRpm += (rpm - dial.ShownRpm) * blend
    dial.Needle.Rotation = GetAngle(dial, dial.ShownRpm)
    dial.Readout.Text = string.format("%d rpm", math.floor(rpm + 0.5))
    dial.Readout.TextColor3 = if rpm > dial.MaxRpm then RED_COLOR else TEXT_COLOR
end

return Tachometer

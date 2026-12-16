--!strict

--[[
    Player race HUD for live driving. Pure presentation: the controller hands it a HudView every
    frame and it draws a race progress bar with the time, a countdown and result banner, a shift
    coach, a tachometer with shift lights, gear and speed, an Expert engine panel, and big touch
    buttons for gas, brake and shifting. It never steps the simulation; touch buttons only report
    presses through the input handler.

    Simple shows what a new player needs. Expert adds the engine panel (temperatures, boost,
    mixture, knock) and the exact rpm.
]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Tachometer = require(script.Parent.Tachometer)
local Widgets = require(script.Parent.Widgets)

local COLORS = Widgets.COLORS

export type HudInput = "Throttle" | "Brake" | "ShiftUp" | "ShiftDown" | "Leave"
export type DetailLevel = "Simple" | "Expert"

export type EngineReadout = {
    CoolantTemperature: number, -- K
    OilTemperature: number, -- K
    BoostPressure: number, -- Pa absolute
    Lambda: number,
    KnockRetard: number, -- deg
    HasTurbo: boolean,
}

export type HudView = {
    Title: string, -- "Circuit time trial · Club circuit"
    Phase: string, -- "Countdown" | "Running" | "Finished"
    Countdown: number, -- s left before green
    SinceGreen: number, -- s since green (0 during the countdown)
    TimeText: string, -- Main timer
    Lines: { string }, -- Lap list, records or distance under the timer
    Progress: number, -- 0 to 1 along this lap or run
    Others: { number }, -- Other drivers' progress, 0 to 1
    Banner: string?, -- Result or warning shown in the middle
    BannerKind: ("Good" | "Bad" | "Info")?,

    Speed: number, -- m/s
    Rpm: number,
    Gear: number, -- 0 = neutral
    RevLimitRpm: number,
    GaugeMaxRpm: number,
    ShiftHint: number, -- 1 shift up, -1 shift down, 0 none (from VehicleSimulator's shift rule)
    ManualShifting: boolean, -- false with the automatic gearbox: no coach, no shift buttons
    Throttle: number, -- 0 to 1
    Brake: number, -- 0 to 1
    Engine: EngineReadout?,
}

local DESIGN_SIZE = Vector2.new(1280, 720)
local TACH_SIZE = 220
local SHIFT_LIGHTS = 10
local SHIFT_LIGHTS_FROM = 0.72 -- Share of the rev limit where the first light comes on
local COACH_HOLD = 0.6 -- s the shift coach stays up after the hint ends
local FLASH_RATE = 8 -- Hz, shift lights at the limiter

local GOOD = Color3.fromRGB(93, 211, 158)
local BAD = Color3.fromRGB(224, 80, 74)
local INFO = Color3.fromRGB(143, 194, 255)
local GAS = Color3.fromRGB(93, 211, 158)
local BRAKE = Color3.fromRGB(224, 128, 122)
local DARK = Color3.fromRGB(23, 24, 29)
local GLASS = Color3.fromRGB(18, 19, 23)
local LIGHT_OFF = Color3.fromRGB(58, 63, 74)
local LIGHT_COLORS = { GOOD, GOOD, GOOD, GOOD, COLORS.Accent, COLORS.Accent, COLORS.Accent, BAD, BAD, BAD }

local RaceHud = {}

local root: Frame? = nil
local detail: DetailLevel = "Simple"
local useMph = true
local touchMode: "Auto" | "On" | "Off" = "Auto"
local inputHandler: ((HudInput, boolean) -> ())? = nil
local dial: Tachometer.Dial? = nil
local dialRange = Vector2.zero
local coachTimer = 0
local flashClock = 0

local refs: {
    Title: TextLabel,
    Time: TextLabel,
    Lines: TextLabel,
    Track: Frame,
    Me: Frame,
    OtherDots: { Frame },
    Banner: TextLabel,
    Big: TextLabel,
    Coach: TextLabel,
    Lights: { Frame },
    Gear: TextLabel,
    Speed: TextLabel,
    SpeedUnit: TextButton,
    Engine: Frame,
    EngineRows: { [string]: TextLabel },
    Touch: Frame,
    ShiftButtons: Frame,
    DetailButtons: { [DetailLevel]: TextButton },
    KeyHint: TextLabel,
}? = nil

--BUILD--

local function Corner(parent: Instance, radius: number)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius)
    corner.Parent = parent
end

local function Glass(parent: Instance, name: string, anchor: Vector2, position: UDim2, size: UDim2): Frame
    local frame = Instance.new("Frame")
    frame.Name = name
    frame.BackgroundColor3 = GLASS
    frame.BackgroundTransparency = 0.12
    frame.BorderSizePixel = 0
    frame.AnchorPoint = anchor
    frame.Position = position
    frame.Size = size
    frame.Parent = parent
    Corner(frame, 18)
    return frame
end

local function Text(parent: Instance, text: string, size: number, color: Color3, font: Enum.Font?): TextLabel
    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextSize = size
    label.TextColor3 = color
    label.Font = font or Enum.Font.GothamBold
    label.Size = UDim2.new(1, 0, 0, size + 6)
    label.Parent = parent
    return label
end

local function Report(action: HudInput, down: boolean)
    local handler = inputHandler
    if handler then handler(action, down) end
end

-- A button that reports press and release, so a held finger keeps the pedal down
local function TouchButton(parent: Instance, text: string, color: Color3, size: Vector2, action: HudInput): TextButton
    local button = Instance.new("TextButton")
    button.Name = action
    button.AutoButtonColor = true
    button.BackgroundColor3 = color
    button.Text = text
    button.TextColor3 = DARK
    button.TextSize = 20
    button.Font = Enum.Font.GothamBlack
    button.Size = UDim2.fromOffset(size.X, size.Y)
    button.Parent = parent
    Corner(button, 22)
    button.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            Report(action, true)
        end
    end)
    button.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            Report(action, false)
        end
    end)
    return button
end

local function FitToScreen(scale: UIScale)
    local camera = workspace.CurrentCamera
    if not camera then return end
    local viewport = camera.ViewportSize - GuiService:GetGuiInset()
    scale.Scale = math.min(viewport.X / DESIGN_SIZE.X, viewport.Y / DESIGN_SIZE.Y)
end

local function BuildProgress(parent: Frame)
    local card = Glass(parent, "Progress", Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 14), UDim2.fromOffset(560, 92))
    local padding = Instance.new("UIPadding")
    padding.PaddingLeft = UDim.new(0, 18)
    padding.PaddingRight = UDim.new(0, 18)
    padding.PaddingTop = UDim.new(0, 10)
    padding.Parent = card

    local title = Text(card, "", 13, COLORS.Muted)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Size = UDim2.new(0.6, 0, 0, 18)
    local time = Text(card, "0:00.000", 24, COLORS.Text, Enum.Font.RobotoMono)
    time.TextXAlignment = Enum.TextXAlignment.Right
    time.Position = UDim2.new(0.4, 0, 0, -4)
    time.Size = UDim2.new(0.6, 0, 0, 28)

    local track = Instance.new("Frame")
    track.Name = "Track"
    track.BackgroundColor3 = LIGHT_OFF
    track.BorderSizePixel = 0
    track.Position = UDim2.new(0, 0, 0, 34)
    track.Size = UDim2.new(1, 0, 0, 12)
    track.Parent = card
    Corner(track, 6)

    local fill = Instance.new("Frame")
    fill.Name = "Fill"
    fill.BackgroundColor3 = Color3.fromRGB(62, 124, 196)
    fill.BorderSizePixel = 0
    fill.Size = UDim2.fromScale(0, 1)
    fill.Parent = track
    Corner(fill, 6)

    local me = Instance.new("Frame")
    me.Name = "Me"
    me.BackgroundColor3 = Color3.fromRGB(62, 124, 196)
    me.BorderSizePixel = 0
    me.AnchorPoint = Vector2.new(0.5, 0.5)
    me.Position = UDim2.fromScale(0, 0.5)
    me.Size = UDim2.fromOffset(24, 24)
    me.ZIndex = 3
    me.Parent = track
    Corner(me, 12)
    local stroke = Instance.new("UIStroke")
    stroke.Color = COLORS.Text
    stroke.Thickness = 3
    stroke.Parent = me

    local lines = Text(card, "", 13, COLORS.Muted)
    lines.TextXAlignment = Enum.TextXAlignment.Left
    lines.Position = UDim2.new(0, 0, 0, 52)
    lines.Size = UDim2.new(1, 0, 0, 18)
    lines.TextTruncate = Enum.TextTruncate.AtEnd
    return title, time, track, me, lines
end

local function BuildCluster(parent: Frame)
    local cluster = Instance.new("Frame")
    cluster.Name = "Cluster"
    cluster.BackgroundTransparency = 1
    cluster.AnchorPoint = Vector2.new(0.5, 1)
    cluster.Position = UDim2.new(0.5, 0, 1, -16)
    cluster.Size = UDim2.fromOffset(TACH_SIZE + 190, TACH_SIZE + 34)
    cluster.Parent = parent

    local lightsRow = Instance.new("Frame")
    lightsRow.Name = "ShiftLights"
    lightsRow.BackgroundTransparency = 1
    lightsRow.Size = UDim2.new(1, 0, 0, 20)
    lightsRow.Parent = cluster
    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Horizontal
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.Padding = UDim.new(0, 6)
    layout.Parent = lightsRow
    local lights = {}
    for index = 1, SHIFT_LIGHTS do
        local light = Instance.new("Frame")
        light.BackgroundColor3 = LIGHT_OFF
        light.BorderSizePixel = 0
        light.Size = UDim2.fromOffset(18, 18)
        light.LayoutOrder = index
        light.Parent = lightsRow
        Corner(light, 9)
        lights[index] = light
    end

    local holder = Instance.new("Frame")
    holder.BackgroundTransparency = 1
    holder.Position = UDim2.fromOffset(0, 30)
    holder.Size = UDim2.fromOffset(TACH_SIZE, TACH_SIZE)
    holder.Parent = cluster
    local tach = Tachometer.New(holder, TACH_SIZE)

    local box = Glass(cluster, "GearSpeed", Vector2.new(1, 1), UDim2.new(1, 0, 1, -16), UDim2.fromOffset(176, 168))
    local gearCaption = Text(box, "GEAR", 13, COLORS.Muted)
    gearCaption.Position = UDim2.fromOffset(0, 10)
    local gear = Text(box, "N", 72, COLORS.Text, Enum.Font.RobotoMono)
    gear.Position = UDim2.fromOffset(0, 26)
    gear.Size = UDim2.new(1, 0, 0, 76)
    local speed = Text(box, "0", 32, COLORS.Text, Enum.Font.RobotoMono)
    speed.Position = UDim2.fromOffset(0, 104)
    speed.Size = UDim2.new(1, 0, 0, 34)
    -- Tapping the unit switches mph and km/h, like U on the bench
    local unit = Instance.new("TextButton")
    unit.BackgroundTransparency = 1
    unit.Text = "mph"
    unit.TextSize = 14
    unit.Font = Enum.Font.GothamBold
    unit.TextColor3 = COLORS.Muted
    unit.Position = UDim2.fromOffset(0, 136)
    unit.Size = UDim2.new(1, 0, 0, 24)
    unit.Parent = box
    unit.Activated:Connect(function()
        useMph = not useMph
        unit.Text = if useMph then "mph" else "km/h"
    end)
    return tach, lights, gear, speed, unit
end

local function BuildEnginePanel(parent: Frame)
    local panel = Glass(parent, "Engine", Vector2.new(0, 1), UDim2.new(0, 20, 1, -140), UDim2.fromOffset(240, 190))
    local padding = Instance.new("UIPadding")
    padding.PaddingLeft = UDim.new(0, 14)
    padding.PaddingRight = UDim.new(0, 14)
    padding.PaddingTop = UDim.new(0, 12)
    padding.Parent = panel
    local list = Instance.new("UIListLayout")
    list.Padding = UDim.new(0, 4)
    list.SortOrder = Enum.SortOrder.LayoutOrder
    list.Parent = panel

    local caption = Text(panel, "ENGINE", 12, COLORS.Muted)
    caption.TextXAlignment = Enum.TextXAlignment.Left
    caption.LayoutOrder = 0
    local rows = {}
    for order, name in { "Rpm", "Coolant", "Oil", "Boost", "Mixture", "Knock" } do
        local row = Instance.new("Frame")
        row.BackgroundTransparency = 1
        row.Size = UDim2.new(1, 0, 0, 20)
        row.LayoutOrder = order
        row.Parent = panel
        local key = Text(row, name, 14, COLORS.Muted, Enum.Font.GothamMedium)
        key.TextXAlignment = Enum.TextXAlignment.Left
        key.Size = UDim2.fromScale(1, 1)
        local value = Text(row, "-", 14, COLORS.Text, Enum.Font.RobotoMono)
        value.TextXAlignment = Enum.TextXAlignment.Right
        value.Size = UDim2.fromScale(1, 1)
        rows[name] = value
    end
    return panel, rows
end

local function BuildTouch(parent: Frame)
    local touch = Instance.new("Frame")
    touch.Name = "Touch"
    touch.BackgroundTransparency = 1
    touch.Size = UDim2.fromScale(1, 1)
    touch.Parent = parent

    local brake = TouchButton(touch, "BRAKE", BRAKE, Vector2.new(130, 100), "Brake")
    brake.AnchorPoint = Vector2.new(0, 1)
    brake.Position = UDim2.new(0, 24, 1, -24)

    local gas = TouchButton(touch, "GAS", GAS, Vector2.new(140, 100), "Throttle")
    gas.AnchorPoint = Vector2.new(1, 1)
    gas.Position = UDim2.new(1, -24, 1, -24)

    local shifts = Instance.new("Frame")
    shifts.Name = "Shift"
    shifts.BackgroundTransparency = 1
    shifts.AnchorPoint = Vector2.new(1, 1)
    shifts.Position = UDim2.new(1, -178, 1, -24)
    shifts.Size = UDim2.fromOffset(100, 122)
    shifts.Parent = touch
    local up = TouchButton(shifts, "SHIFT ▲", Color3.fromRGB(43, 47, 56), Vector2.new(100, 56), "ShiftUp")
    up.TextColor3 = COLORS.Text
    up.TextSize = 16
    local down = TouchButton(shifts, "SHIFT ▼", Color3.fromRGB(43, 47, 56), Vector2.new(100, 56), "ShiftDown")
    down.TextColor3 = COLORS.Text
    down.TextSize = 16
    down.Position = UDim2.fromOffset(0, 66)
    return touch, shifts
end

local function BuildTopRight(parent: Frame)
    local bar = Instance.new("Frame")
    bar.Name = "TopRight"
    bar.BackgroundTransparency = 1
    bar.AnchorPoint = Vector2.new(1, 0)
    bar.Position = UDim2.new(1, -20, 0, 14)
    bar.Size = UDim2.fromOffset(300, 48)
    bar.Parent = parent
    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Horizontal
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
    layout.Padding = UDim.new(0, 8)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = bar

    local switch = Glass(bar, "Detail", Vector2.zero, UDim2.new(), UDim2.fromOffset(176, 48))
    switch.LayoutOrder = 1
    local buttons = {}
    for index, level in { "Simple", "Expert" } :: { DetailLevel } do
        local button = Instance.new("TextButton")
        button.Name = level
        button.Text = level
        button.TextSize = 14
        button.Font = Enum.Font.GothamBold
        button.AutoButtonColor = false
        button.Position = UDim2.fromOffset(4 + (index - 1) * 84, 4)
        button.Size = UDim2.fromOffset(84, 40)
        button.Parent = switch
        Corner(button, 14)
        button.Activated:Connect(function() RaceHud.SetDetail(level) end)
        buttons[level] = button
    end

    local leave = Instance.new("TextButton")
    leave.Name = "Leave"
    leave.Text = "Leave"
    leave.TextSize = 14
    leave.Font = Enum.Font.GothamBold
    leave.TextColor3 = COLORS.Text
    leave.BackgroundColor3 = GLASS
    leave.BackgroundTransparency = 0.12
    leave.Size = UDim2.fromOffset(84, 48)
    leave.LayoutOrder = 2
    leave.Parent = bar
    Corner(leave, 18)
    leave.Activated:Connect(function() Report("Leave", true) end)
    return buttons
end

local function ApplyDetail()
    local current = refs
    if not current then return end
    for level, button in current.DetailButtons do
        local on = level == detail
        button.BackgroundColor3 = if on then COLORS.Text else GLASS
        button.BackgroundTransparency = if on then 0 else 1
        button.TextColor3 = if on then DARK else COLORS.Muted
    end
    current.Engine.Visible = detail == "Expert"
    if dial then dial.Readout.Visible = detail == "Expert" end
end

--PUBLIC--

-- Builds the HUD inside parent (the controller's full-screen overlay). Call once.
function RaceHud.Mount(parent: Instance)
    if root then return end
    local frame = Instance.new("Frame")
    frame.Name = "RaceHud"
    frame.BackgroundTransparency = 1
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.Position = UDim2.fromScale(0.5, 0.5)
    frame.Size = UDim2.fromOffset(DESIGN_SIZE.X, DESIGN_SIZE.Y)
    frame.Parent = parent
    root = frame

    local scale = Instance.new("UIScale")
    scale.Parent = frame
    FitToScreen(scale)
    if workspace.CurrentCamera then
        workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function() FitToScreen(scale) end)
    end

    local title, time, track, me, lines = BuildProgress(frame)

    local big = Text(frame, "", 96, COLORS.Text, Enum.Font.GothamBlack)
    big.AnchorPoint = Vector2.new(0.5, 0.5)
    big.Position = UDim2.fromScale(0.5, 0.36)
    big.Size = UDim2.fromOffset(600, 110)
    big.TextStrokeTransparency = 0.5

    local banner = Text(frame, "", 22, DARK, Enum.Font.GothamBlack)
    banner.AnchorPoint = Vector2.new(0.5, 0)
    banner.Position = UDim2.new(0.5, 0, 0, 122)
    banner.Size = UDim2.fromOffset(520, 52)
    banner.BackgroundTransparency = 0
    banner.Visible = false
    Corner(banner, 16)

    local coach = Text(frame, "", 22, DARK, Enum.Font.GothamBlack)
    coach.AnchorPoint = Vector2.new(0.5, 1)
    coach.Position = UDim2.new(0.5, 0, 1, -300)
    coach.Size = UDim2.fromOffset(300, 50)
    coach.BackgroundTransparency = 0
    coach.Visible = false
    Corner(coach, 16)

    local tach, lights, gear, speed, unit = BuildCluster(frame)
    dial = tach
    local engine, rows = BuildEnginePanel(frame)
    local touch, shifts = BuildTouch(frame)
    local detailButtons = BuildTopRight(frame)

    local hint = Text(frame, "W gas   S brake   E / Q shift   Shift clutch   A / D lane", 13, COLORS.Muted)
    hint.AnchorPoint = Vector2.new(0, 1)
    hint.Position = UDim2.new(0, 24, 1, -16)
    hint.Size = UDim2.fromOffset(420, 20)
    hint.TextXAlignment = Enum.TextXAlignment.Left

    refs = {
        Title = title, Time = time, Lines = lines, Track = track, Me = me, OtherDots = {},
        Banner = banner, Big = big, Coach = coach, Lights = lights, Gear = gear, Speed = speed, SpeedUnit = unit,
        Engine = engine, EngineRows = rows, Touch = touch, ShiftButtons = shifts, DetailButtons = detailButtons, KeyHint = hint,
    }
    ApplyDetail()
end

function RaceHud.SetInputHandler(handler: (HudInput, boolean) -> ())
    inputHandler = handler
end

function RaceHud.SetDetail(level: DetailLevel)
    detail = level
    ApplyDetail()
end

function RaceHud.GetDetail(): DetailLevel
    return detail
end

-- Auto shows the touch buttons on touch screens only; On and Off force them (touch laptops, testing)
function RaceHud.SetTouchMode(mode: "Auto" | "On" | "Off")
    touchMode = mode
end

function RaceHud.SetVisible(visible: boolean)
    if root then root.Visible = visible end
end

--UPDATE--

local function SetBanner(label: TextLabel, text: string?, kind: string?)
    label.Visible = text ~= nil and text ~= ""
    if not label.Visible then return end
    label.Text = text :: string
    label.BackgroundColor3 = if kind == "Bad" then BAD elseif kind == "Info" then INFO else GOOD
end

local function UpdateProgress(current: typeof(refs), view: HudView)
    if not current then return end
    current.Title.Text = view.Title
    current.Time.Text = view.TimeText
    current.Lines.Text = table.concat(view.Lines, "    ")
    local progress = math.clamp(view.Progress, 0, 1)
    current.Me.Position = UDim2.fromScale(progress, 0.5)
    ;(current.Track:FindFirstChild("Fill") :: Frame).Size = UDim2.fromScale(progress, 1)

    local dots = current.OtherDots
    for index, other in view.Others do
        local dot = dots[index]
        if not dot then
            dot = Instance.new("Frame")
            dot.BackgroundColor3 = Color3.fromRGB(196, 78, 62)
            dot.BorderSizePixel = 0
            dot.AnchorPoint = Vector2.new(0.5, 0.5)
            dot.Size = UDim2.fromOffset(20, 20)
            dot.ZIndex = 2
            dot.Parent = current.Track
            Corner(dot, 10)
            dots[index] = dot
        end
        dot.Visible = true
        dot.Position = UDim2.fromScale(math.clamp(other, 0, 1), 0.5)
    end
    for index = #view.Others + 1, #dots do
        dots[index].Visible = false
    end
end

local function UpdateCluster(current: typeof(refs), view: HudView, dt: number)
    if not current then return end
    local tach = dial
    if tach then
        local range = Vector2.new(view.GaugeMaxRpm, view.RevLimitRpm)
        if range ~= dialRange then
            Tachometer.SetRange(tach, view.GaugeMaxRpm, view.RevLimitRpm)
            dialRange = range
        end
        Tachometer.Update(tach, view.Rpm, dt)
    end

    -- Lights fill towards the rev limit and flash together on it
    flashClock += dt
    local from = view.RevLimitRpm * SHIFT_LIGHTS_FROM
    local lit = math.clamp((view.Rpm - from) / math.max(view.RevLimitRpm - from, 1) * SHIFT_LIGHTS, 0, SHIFT_LIGHTS)
    local atLimit = view.Rpm >= view.RevLimitRpm * 0.985
    local flashOn = math.floor(flashClock * FLASH_RATE) % 2 == 0
    for index, light in current.Lights do
        local on = if atLimit then flashOn else index <= lit
        light.BackgroundColor3 = if on then (if atLimit then BAD else LIGHT_COLORS[index]) else LIGHT_OFF
    end

    current.Gear.Text = if view.Gear == 0 then "N" else tostring(view.Gear)
    local shown = if useMph then view.Speed * 2.2369363 else view.Speed * 3.6
    current.Speed.Text = tostring(math.floor(shown + 0.5))
end

local function UpdateCoach(current: typeof(refs), view: HudView, dt: number)
    if not current then return end
    local hint = if view.ManualShifting and view.Phase == "Running" then view.ShiftHint else 0
    if hint ~= 0 then
        coachTimer = COACH_HOLD
        current.Coach.Text = if hint > 0 then "Shift up now!" else "Shift down"
        current.Coach.BackgroundColor3 = if hint > 0 then GOOD else INFO
    else
        coachTimer = math.max(coachTimer - dt, 0)
    end
    -- Learners get the coach; experts read the lights
    current.Coach.Visible = detail == "Simple" and coachTimer > 0
end

local function Celsius(kelvin: number): string
    return string.format("%d °C", math.floor(kelvin - 273.15 + 0.5))
end

local function UpdateEngine(current: typeof(refs), view: HudView)
    if not current or detail ~= "Expert" then return end
    local rows = current.EngineRows
    rows.Rpm.Text = string.format("%d", math.floor(view.Rpm + 0.5))
    local engine = view.Engine
    if not engine then return end
    rows.Coolant.Text = Celsius(engine.CoolantTemperature)
    rows.Oil.Text = Celsius(engine.OilTemperature)
    rows.Boost.Text = if engine.HasTurbo then string.format("%+.0f kPa", (engine.BoostPressure - 101325) / 1000) else "none"
    rows.Mixture.Text = string.format("λ %.2f", engine.Lambda)
    rows.Knock.Text = string.format("%.1f°", engine.KnockRetard)
    rows.Knock.TextColor3 = if engine.KnockRetard > 0.05 then COLORS.Accent else COLORS.Text
end

function RaceHud.Update(view: HudView, dt: number)
    local current = refs
    if not current then return end
    UpdateProgress(current, view)
    UpdateCluster(current, view, dt)
    UpdateCoach(current, view, dt)
    UpdateEngine(current, view)

    if view.Phase == "Countdown" then
        current.Big.Text = tostring(math.max(math.ceil(view.Countdown), 1))
    elseif view.SinceGreen < 1 then
        current.Big.Text = "GO!"
    else
        current.Big.Text = ""
    end
    SetBanner(current.Banner, view.Banner, view.BannerKind)

    local touchOn = if touchMode == "Auto" then UserInputService.TouchEnabled else touchMode == "On"
    current.Touch.Visible = touchOn
    current.ShiftButtons.Visible = view.ManualShifting
    current.KeyHint.Visible = not touchOn and detail == "Simple"
    current.Engine.Position = if touchOn then UDim2.new(0, 20, 1, -140) else UDim2.new(0, 20, 1, -44)
end

return RaceHud

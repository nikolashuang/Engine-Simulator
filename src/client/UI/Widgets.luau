--!strict

-- Shared look and basic building blocks for the bench and the dyno room. Presentation only.

local GuiService = game:GetService("GuiService")

local Widgets = {}

Widgets.COLORS = {
    Background = Color3.fromRGB(18, 19, 23),
    Panel = Color3.fromRGB(30, 32, 38),
    Track = Color3.fromRGB(48, 51, 60),
    Text = Color3.fromRGB(232, 234, 240),
    Muted = Color3.fromRGB(150, 155, 168),
    Accent = Color3.fromRGB(255, 170, 60),
    On = Color3.fromRGB(80, 200, 120),
    Off = Color3.fromRGB(200, 70, 70),
    Torque = Color3.fromRGB(90, 170, 255),
    Power = Color3.fromRGB(255, 120, 90),
    TorqueCompare = Color3.fromRGB(150, 205, 255),
    PowerCompare = Color3.fromRGB(255, 185, 160),
}

Widgets.OUTCOME_COLORS = {
    Compatible = Widgets.COLORS.On,
    PoorPerformance = Widgets.COLORS.Accent,
    Unreliable = Color3.fromRGB(255, 120, 60),
    CannotAssemble = Widgets.COLORS.Off,
}

function Widgets.Corner(parent: Instance, radius: number)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius)
    corner.Parent = parent
end

function Widgets.Label(parent: Instance, text: string, size: number, color: Color3, font: Enum.Font?): TextLabel
    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextSize = size
    label.TextColor3 = color
    label.Font = font or Enum.Font.GothamMedium
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Size = UDim2.new(1, 0, 0, size + 6)
    label.Parent = parent
    return label
end

function Widgets.Button(parent: Instance, text: string, color: Color3): TextButton
    local button = Instance.new("TextButton")
    button.AutoButtonColor = true
    button.BackgroundColor3 = color
    button.Text = text
    button.TextColor3 = Widgets.COLORS.Text
    button.TextSize = 15
    button.Font = Enum.Font.GothamBold
    button.Size = UDim2.new(1, 0, 0, 34)
    button.Parent = parent
    Widgets.Corner(button, 6)
    return button
end

function Widgets.Panel(parent: Instance, name: string, position: UDim2, size: UDim2): Frame
    local frame = Instance.new("Frame")
    frame.Name = name
    frame.BackgroundColor3 = Widgets.COLORS.Panel
    frame.BorderSizePixel = 0
    frame.Position = position
    frame.Size = size
    frame.Parent = parent
    Widgets.Corner(frame, 8)

    local padding = Instance.new("UIPadding")
    padding.PaddingTop = UDim.new(0, 12)
    padding.PaddingBottom = UDim.new(0, 12)
    padding.PaddingLeft = UDim.new(0, 12)
    padding.PaddingRight = UDim.new(0, 12)
    padding.Parent = frame

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 8)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = frame

    return frame
end

-- Full-screen root frame at a fixed design size, scaled down to fit small screens
function Widgets.ScaledRoot(gui: ScreenGui, designSize: Vector2): Frame
    local root = Instance.new("Frame")
    root.Name = "Root"
    root.BackgroundColor3 = Widgets.COLORS.Background
    root.BackgroundTransparency = 0.15
    root.BorderSizePixel = 0
    root.AnchorPoint = Vector2.new(0.5, 0.5)
    root.Position = UDim2.fromScale(0.5, 0.5)
    root.Size = UDim2.fromOffset(designSize.X, designSize.Y)
    root.Parent = gui
    Widgets.Corner(root, 10)

    local scale = Instance.new("UIScale")
    scale.Parent = root
    local function FitToScreen()
        local camera = workspace.CurrentCamera
        if not camera then return end
        local viewport = camera.ViewportSize
        local topInset = if gui.IgnoreGuiInset then 0 else GuiService:GetGuiInset().Y
        scale.Scale = math.min(1, (viewport.X - 20) / designSize.X, (viewport.Y - topInset - 20) / designSize.Y)
    end
    FitToScreen()
    if workspace.CurrentCamera then
        workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(FitToScreen)
    end

    return root
end

return Widgets

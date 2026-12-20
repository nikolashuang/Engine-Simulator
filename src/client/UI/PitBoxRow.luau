--!strict

-- One setting in the pit box: a caption and value with touch-sized arrows, and an optional hint
-- sentence under them. Presentation only.

local Widgets = require(script.Parent.Widgets)

export type Content = { Caption: string, Value: string, Hint: string }
export type Row = { Frame: Frame, Caption: TextLabel, Value: TextLabel, Hint: TextLabel }

local PitBoxRow = {}

local COLORS = Widgets.COLORS
local BUTTON_SIZE = 44 -- px, comfortable for a thumb
local BUTTON_GAP = 6

function PitBoxRow.New(parent: Instance, name: string, order: number, onStep: (number) -> ()): Row
    local frame = Instance.new("Frame")
    frame.Name = name
    frame.BackgroundTransparency = 1
    frame.Size = UDim2.new(1, -4, 0, 0)
    frame.AutomaticSize = Enum.AutomaticSize.Y
    frame.LayoutOrder = order
    frame.Parent = parent
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 2)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = frame

    local control = Instance.new("Frame")
    control.Name = "Control"
    control.BackgroundTransparency = 1
    control.Size = UDim2.new(1, 0, 0, BUTTON_SIZE)
    control.LayoutOrder = 1
    control.Parent = frame

    local textWidth = UDim.new(1, -(BUTTON_SIZE * 2 + BUTTON_GAP * 2))
    local caption = Widgets.Label(control, "", 13, COLORS.Muted)
    caption.Name = "Caption"
    caption.Position = UDim2.fromOffset(0, 2)
    caption.Size = UDim2.new(textWidth, UDim.new(0, 16))
    local value = Widgets.Label(control, "", 17, COLORS.Text, Enum.Font.GothamBold)
    value.Name = "Value"
    value.Position = UDim2.fromOffset(0, 19)
    value.Size = UDim2.new(textWidth, UDim.new(0, 22))
    value.TextTruncate = Enum.TextTruncate.AtEnd

    for index, direction in { -1, 1 } do
        local button = Widgets.Button(control, if direction < 0 then "<" else ">", COLORS.Track)
        button.Name = if direction < 0 then "Previous" else "Next"
        button.TextSize = 20
        button.AnchorPoint = Vector2.new(1, 0)
        button.Position = UDim2.new(1, if index == 1 then -(BUTTON_SIZE + BUTTON_GAP) else 0, 0, 0)
        button.Size = UDim2.fromOffset(BUTTON_SIZE, BUTTON_SIZE)
        button.Activated:Connect(function() onStep(direction) end)
    end

    local hint = Widgets.Label(frame, "", 13, COLORS.Muted, Enum.Font.Gotham)
    hint.Name = "Hint"
    hint.Size = UDim2.new(1, 0, 0, 0)
    hint.AutomaticSize = Enum.AutomaticSize.Y
    hint.TextWrapped = true
    hint.LayoutOrder = 2

    return { Frame = frame, Caption = caption, Value = value, Hint = hint }
end

-- nil content hides the row (the setting does not apply right now)
function PitBoxRow.Show(row: Row, content: Content?, showHint: boolean)
    row.Frame.Visible = content ~= nil
    if not content then return end
    row.Caption.Text = content.Caption
    row.Value.Text = content.Value
    row.Hint.Text = content.Hint
    row.Hint.Visible = showHint
end

return PitBoxRow

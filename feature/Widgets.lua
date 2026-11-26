-- Widgets holds what the windows share: colours (blue-black), making
-- instances, a bordered button, the ScreenGui parent and dragging a window by a handle
-- (mouse or touch).
return {
    Name = "Widgets",
    Dependencies = {},

    Start = function(Context)
        local Player = Context.Player
        local Lifetime = Context.Lifetime
        local UserInputService = game:GetService("UserInputService")

        local Widgets = {
            Name = "Widgets",
            ROW_HEIGHT = 26,
            --// Blue-black, after Automated-Industry-Complex's look. The
            --// first six keys are what every window used before; THEME has
            --// the rest (UIKit).
            COLOR = {
                Window = Color3.fromRGB(10, 13, 22),
                Row = Color3.fromRGB(20, 27, 42),
                On = Color3.fromRGB(56, 152, 255),
                Off = Color3.fromRGB(222, 78, 92),
                Text = Color3.fromRGB(228, 236, 248),
                Dim = Color3.fromRGB(120, 138, 166),
            },
            THEME = {
                Background = Color3.fromRGB(8, 11, 18),
                BackgroundLight = Color3.fromRGB(12, 16, 27),
                Panel = Color3.fromRGB(14, 19, 31),
                PanelLight = Color3.fromRGB(24, 32, 50),
                Element = Color3.fromRGB(18, 24, 39),
                ElementHover = Color3.fromRGB(27, 36, 57),
                Text = Color3.fromRGB(228, 236, 248),
                TextSecondary = Color3.fromRGB(160, 176, 202),
                TextMuted = Color3.fromRGB(98, 114, 142),
                Accent = Color3.fromRGB(56, 152, 255),
                AccentDark = Color3.fromRGB(24, 70, 132),
                Border = Color3.fromRGB(50, 68, 100),
                BorderDim = Color3.fromRGB(30, 41, 62),
                Danger = Color3.fromRGB(222, 78, 92),
            },
        }

        function Widgets.GetParent()
            if type(gethui) == "function" then
                local Ok, Hui = pcall(gethui)

                if Ok and Hui then
                    return Hui
                end
            end

            return Player:WaitForChild("PlayerGui")
        end

        function Widgets.Create(ClassName, Properties)
            local Object = Instance.new(ClassName)

            for Key, Value in pairs(Properties) do
                if Key ~= "Parent" then
                    Object[Key] = Value
                end
            end

            Object.Parent = Properties.Parent
            return Object
        end

        function Widgets.Corner(Parent, Radius)
            Widgets.Create("UICorner", { CornerRadius = UDim.new(0, Radius or 3), Parent = Parent })
        end

        function Widgets.Stroke(Parent, Color, Transparency)
            return Widgets.Create("UIStroke", {
                Color = Color or Widgets.THEME.BorderDim,
                Transparency = Transparency or 0,
                Thickness = 1,
                ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
                Parent = Parent,
            })
        end

        function Widgets.Padding(Parent, Pixels)
            local Gap = UDim.new(0, Pixels)
            Widgets.Create("UIPadding", {
                PaddingTop = Gap, PaddingBottom = Gap, PaddingLeft = Gap, PaddingRight = Gap,
                Parent = Parent,
            })
        end

        function Widgets.Button(Parent, Text, Order, Size)
            local Button = Widgets.Create("TextButton", {
                Size = Size or UDim2.new(1, 0, 0, Widgets.ROW_HEIGHT),
                BackgroundColor3 = Widgets.COLOR.Row,
                TextColor3 = Widgets.COLOR.Text,
                Font = Enum.Font.GothamMedium,
                TextSize = 13,
                Text = Text,
                AutoButtonColor = true,
                LayoutOrder = Order or 0,
                Parent = Parent,
            })

            Widgets.Corner(Button)
            Widgets.Stroke(Button)
            return Button
        end

        local function IsPress(Input)
            return Input.UserInputType == Enum.UserInputType.MouseButton1 or Input.UserInputType == Enum.UserInputType.Touch
        end

        --// Dragging Handle moves Target.
        function Widgets.Draggable(Handle, Target)
            local DragStart, StartPosition

            Handle.Active = true

            Lifetime.Connect(Handle.InputBegan, function(Input)
                if IsPress(Input) then
                    DragStart = Input.Position
                    StartPosition = Target.Position
                end
            end)

            Lifetime.Connect(UserInputService.InputChanged, function(Input)
                local Moving = Input.UserInputType == Enum.UserInputType.MouseMovement or Input.UserInputType == Enum.UserInputType.Touch

                if DragStart and Moving then
                    local Delta = Input.Position - DragStart
                    Target.Position = StartPosition + UDim2.fromOffset(Delta.X, Delta.Y)
                end
            end)

            Lifetime.Connect(UserInputService.InputEnded, function(Input)
                if IsPress(Input) then
                    DragStart = nil
                end
            end)
        end

        return Widgets
    end,
}

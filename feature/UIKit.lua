-- UIKit draws the windows the way Automated-Industry-Complex does, in
-- blue-black (Widgets.THEME): a header with the ◇ mark, a title and a status
-- line; tabs down the left (◇, name, 01 / 02, a bar on the open one); pages
-- of sections, each in a thin frame with accent corner marks and a ◇ title;
-- rows for toggles (an ON / OFF switch), buttons (◇ name ›), stats and
-- checks. It only draws: callers connect the buttons it returns.
return {
    Name = "UIKit",
    Dependencies = {"Widgets"},

    Start = function(Context)
        local Widgets = Context.Widgets
        local Lifetime = Context.Lifetime
        local TweenService = game:GetService("TweenService")
        local Create = Widgets.Create
        local THEME = Widgets.THEME

        local FONT = Enum.Font.GothamMedium
        local FONT_BOLD = Enum.Font.GothamBold
        local FAST = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

        local HEADER_HEIGHT = 48
        local TAB_HEIGHT = 38
        local SECTION_HEADER = 38
        local ROW_HEIGHT = 32
        local CORNER_ARM = 16
        --// Room on each side of a page / list row, for the 1px borders
        --// drawn outside the rows and for the scrollbar.
        local PAGE_SIDE = 10
        local LIST_SIDE = 4

        local Kit = { Name = "UIKit", THEME = THEME, ROW_HEIGHT = ROW_HEIGHT }

        local function Tween(Object, Goal)
            TweenService:Create(Object, FAST, Goal):Play()
        end

        function Kit.Text(Parent, Properties)
            Properties.BackgroundTransparency = 1
            Properties.Font = Properties.Font or FONT
            Properties.TextColor3 = Properties.TextColor3 or THEME.Text
            Properties.TextXAlignment = Properties.TextXAlignment or Enum.TextXAlignment.Left
            --// Long text ends in "..." instead of running out of its box.
            Properties.TextTruncate = Properties.TextTruncate or Enum.TextTruncate.AtEnd
            Properties.Parent = Parent
            return Create("TextLabel", Properties)
        end

        function Kit.Line(Parent, Position, Size, Color)
            return Create("Frame", {
                BackgroundColor3 = Color or THEME.BorderDim,
                BorderSizePixel = 0,
                Position = Position,
                Size = Size,
                Parent = Parent,
            })
        end

        --// AIC's accent marks on the four corners of Parent.
        function Kit.Corners(Parent, Color, Arm)
            Arm = Arm or CORNER_ARM
            Color = Color or THEME.Accent

            local Holder = Create("Frame", {
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1),
                ZIndex = Parent.ZIndex + 2,
                Parent = Parent,
            })

            local Short = math.floor(Arm * 0.65)

            for _, X in ipairs({ 0, 1 }) do
                for _, Y in ipairs({ 0, 1 }) do
                    Kit.Line(Holder, UDim2.new(X, X == 1 and -Arm or 0, Y, Y == 1 and -1 or 0), UDim2.fromOffset(Arm, 1), Color)
                    Kit.Line(Holder, UDim2.new(X, X == 1 and -1 or 0, Y, Y == 1 and -Short or 0), UDim2.fromOffset(1, Short), Color)
                end
            end

            return Holder
        end

        --// A frame laid out left to right.
        function Kit.Row(Parent, Height, Order)
            local Frame = Create("Frame", {
                Size = UDim2.new(1, 0, 0, Height),
                BackgroundTransparency = 1,
                LayoutOrder = Order or 0,
                Parent = Parent,
            })

            Create("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal,
                Padding = UDim.new(0, 4),
                SortOrder = Enum.SortOrder.LayoutOrder,
                VerticalAlignment = Enum.VerticalAlignment.Center,
                Parent = Frame,
            })

            return Frame
        end

        --// The dark bordered row every control sits on.
        local function Plate(Parent, Height, Order)
            local Button = Create("TextButton", {
                Size = UDim2.new(1, 0, 0, Height or ROW_HEIGHT),
                BackgroundColor3 = THEME.Element,
                BackgroundTransparency = 0.1,
                BorderSizePixel = 0,
                AutoButtonColor = false,
                ClipsDescendants = true,
                Text = "",
                LayoutOrder = Order or 0,
                Parent = Parent,
            })

            local Stroke = Widgets.Stroke(Button, THEME.BorderDim, 0.2)

            Lifetime.Connect(Button.MouseEnter, function()
                Tween(Button, { BackgroundColor3 = THEME.ElementHover })
                Tween(Stroke, { Color = THEME.Border })
            end)

            Lifetime.Connect(Button.MouseLeave, function()
                Tween(Button, { BackgroundColor3 = THEME.Element })
                Tween(Stroke, { Color = THEME.BorderDim })
            end)

            return Button, Stroke
        end

        --// ◇ NAME ›. SetText / SetTone ("danger", "accent" or nil).
        function Kit.Button(Parent, Name, Order)
            local Button = Plate(Parent, ROW_HEIGHT, Order)

            local Diamond = Kit.Text(Button, {
                Size = UDim2.new(0, 20, 1, 0),
                Position = UDim2.fromOffset(10, 0),
                Text = "◇",
                TextSize = 13,
                Font = FONT_BOLD,
                TextColor3 = THEME.Accent,
            })

            local Label = Kit.Text(Button, {
                Size = UDim2.new(1, -58, 1, 0),
                Position = UDim2.fromOffset(32, 0),
                Text = string.upper(Name),
                TextSize = 11,
                Font = FONT_BOLD,
                TextTruncate = Enum.TextTruncate.AtEnd,
            })

            Kit.Text(Button, {
                Size = UDim2.new(0, 16, 1, 0),
                Position = UDim2.new(1, -22, 0, 0),
                Text = "›",
                TextSize = 18,
                TextColor3 = THEME.TextMuted,
            })

            local Control = { Button = Button }

            function Control.SetText(Text)
                Label.Text = string.upper(Text)
            end

            function Control.SetTone(Tone)
                local Color = Tone == "danger" and THEME.Danger or THEME.Accent
                Diamond.TextColor3 = Color
                Diamond.Text = Tone and "◆" or "◇"
                Label.TextColor3 = Tone == "danger" and THEME.Danger or THEME.Text
            end

            return Control
        end

        --// NAME .... OFF [switch]. Set(Value) paints it.
        function Kit.Toggle(Parent, Name, Order)
            local Button = Plate(Parent, ROW_HEIGHT, Order)

            Kit.Text(Button, {
                Size = UDim2.new(1, -100, 1, 0),
                Position = UDim2.fromOffset(12, 0),
                Text = string.upper(Name),
                TextSize = 11,
                Font = FONT_BOLD,
                TextTruncate = Enum.TextTruncate.AtEnd,
            })

            local State = Kit.Text(Button, {
                Size = UDim2.new(0, 30, 1, 0),
                Position = UDim2.new(1, -86, 0, 0),
                TextSize = 9,
                Font = FONT_BOLD,
                TextXAlignment = Enum.TextXAlignment.Right,
            })

            local Switch = Create("Frame", {
                Size = UDim2.fromOffset(38, 18),
                Position = UDim2.new(1, -48, 0.5, -9),
                BackgroundColor3 = THEME.PanelLight,
                BorderSizePixel = 0,
                Parent = Button,
            })

            Widgets.Corner(Switch, 9)
            Widgets.Stroke(Switch, THEME.Border, 0.15)

            local Knob = Create("Frame", {
                Size = UDim2.fromOffset(12, 12),
                Position = UDim2.fromOffset(3, 3),
                BackgroundColor3 = THEME.TextMuted,
                BorderSizePixel = 0,
                Parent = Switch,
            })

            Widgets.Corner(Knob, 6)

            local Control = { Button = Button }

            function Control.Set(Value)
                Value = Value == true

                --// Repainted often: only a change animates.
                if Control.Value == Value then
                    return
                end

                Control.Value = Value
                State.Text = Value and "ON" or "OFF"
                State.TextColor3 = Value and THEME.Accent or THEME.TextMuted
                Tween(Switch, { BackgroundColor3 = Value and THEME.AccentDark or THEME.PanelLight })
                Tween(Knob, {
                    Position = Value and UDim2.new(1, -15, 0, 3) or UDim2.fromOffset(3, 3),
                    BackgroundColor3 = Value and THEME.Accent or THEME.TextMuted,
                })
            end

            return Control
        end

        --// [ ] Name: a pick in a list. Set(Selected, Text).
        function Kit.Check(Parent, Order)
            local Button = Plate(Parent, 28, Order)

            local Box = Create("Frame", {
                Size = UDim2.fromOffset(12, 12),
                Position = UDim2.new(0, 10, 0.5, -6),
                BackgroundColor3 = THEME.PanelLight,
                BorderSizePixel = 0,
                Parent = Button,
            })

            Widgets.Corner(Box, 2)
            Widgets.Stroke(Box, THEME.Border)

            local Label = Kit.Text(Button, {
                Size = UDim2.new(1, -36, 1, 0),
                Position = UDim2.fromOffset(30, 0),
                TextSize = 11,
                TextTruncate = Enum.TextTruncate.AtEnd,
            })

            local Control = { Button = Button }

            function Control.Set(Selected, Text)
                Label.Text = Text
                Label.TextColor3 = Selected and THEME.Text or THEME.TextSecondary
                Label.Font = Selected and FONT_BOLD or FONT
                Box.BackgroundColor3 = Selected and THEME.Accent or THEME.PanelLight
            end

            return Control
        end

        --// NAME ........ value. Returns the value label.
        function Kit.Stat(Parent, Name, Order)
            local Row = Create("Frame", {
                Size = UDim2.new(1, 0, 0, 20),
                BackgroundTransparency = 1,
                LayoutOrder = Order or 0,
                Parent = Parent,
            })

            Kit.Text(Row, {
                Size = UDim2.new(0.4, 0, 1, 0),
                Position = UDim2.fromOffset(4, 0),
                Text = string.upper(Name),
                TextSize = 9,
                Font = FONT_BOLD,
                TextColor3 = THEME.TextMuted,
            })

            return Kit.Text(Row, {
                Size = UDim2.new(0.6, -4, 1, 0),
                Position = UDim2.fromScale(0.4, 0),
                TextSize = 11,
                Font = FONT_BOLD,
                TextXAlignment = Enum.TextXAlignment.Right,
                TextTruncate = Enum.TextTruncate.AtEnd,
            })
        end

        --// A small square button for rows (waypoints, the compact bar).
        function Kit.Chip(Parent, Text, Order, Width, Height)
            local Button = Create("TextButton", {
                Size = UDim2.fromOffset(Width, Height or 22),
                BackgroundColor3 = THEME.Element,
                BorderSizePixel = 0,
                AutoButtonColor = true,
                Text = Text,
                TextColor3 = THEME.Text,
                TextSize = 10,
                Font = FONT_BOLD,
                LayoutOrder = Order or 0,
                Parent = Parent,
            })

            Widgets.Corner(Button, 2)
            Widgets.Stroke(Button, THEME.BorderDim)
            return Button
        end

        --// A scrolling list of Height.
        function Kit.List(Parent, Height, Order)
            local List = Create("ScrollingFrame", {
                Size = UDim2.new(1, 0, 0, Height),
                CanvasSize = UDim2.new(),
                AutomaticCanvasSize = Enum.AutomaticSize.Y,
                ScrollBarThickness = 3,
                ScrollBarImageColor3 = THEME.AccentDark,
                ScrollingDirection = Enum.ScrollingDirection.Y,
                VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                LayoutOrder = Order or 0,
                Parent = Parent,
            })

            --// The rows go in a plain frame inset from the list's sides:
            --// a ScrollingFrame ignores UIPadding's right side, so rows
            --// sized to it ran under the scrollbar and the border.
            local Rows = Create("Frame", {
                Size = UDim2.new(1, -(LIST_SIDE * 2), 0, 0),
                Position = UDim2.fromOffset(LIST_SIDE, 1),
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                Parent = List,
            })

            Create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = Rows })
            Create("UIPadding", { PaddingBottom = UDim.new(0, 2), Parent = Rows })
            return Rows
        end

        --// The UIScale on Object and its ancestors, multiplied: how much
        --// larger it is on screen than its Size says.
        function Kit.ScaleOf(Object)
            local Factor = 1
            local Node = Object

            while Node do
                local Scale = Node:FindFirstChildOfClass("UIScale")

                if Scale then
                    Factor *= Scale.Scale
                end

                Node = Node.Parent
            end

            return Factor > 0 and Factor or 1
        end

        --// ◇ TITLE / subtitle, then Holder for the rows.
        function Kit.Section(Page, Name, Subtitle, Order)
            local Frame = Create("Frame", {
                Size = UDim2.new(1, 0, 0, SECTION_HEADER),
                BackgroundColor3 = THEME.Panel,
                BackgroundTransparency = 0.1,
                BorderSizePixel = 0,
                LayoutOrder = Order or 0,
                Parent = Page,
            })

            Widgets.Stroke(Frame, THEME.BorderDim, 0.1)
            --// No UIListLayout on Frame: the corner marks (a full-size
            --// child) would be laid out as a row and push the rest out.
            Kit.Corners(Frame)

            local Header = Create("Frame", {
                Size = UDim2.new(1, 0, 0, SECTION_HEADER),
                BackgroundTransparency = 1,
                Parent = Frame,
            })

            Kit.Line(Header, UDim2.fromOffset(6, 9), UDim2.fromOffset(2, 20), THEME.Accent)

            Kit.Text(Header, {
                Size = UDim2.fromOffset(20, SECTION_HEADER),
                Position = UDim2.fromOffset(13, 0),
                Text = "◇",
                TextSize = 14,
                Font = FONT_BOLD,
                TextColor3 = THEME.Accent,
            })

            Kit.Text(Header, {
                Size = UDim2.new(1, -40, 0, 16),
                Position = UDim2.fromOffset(34, 5),
                Text = string.upper(Name),
                TextSize = 12,
                Font = FONT_BOLD,
            })

            Kit.Text(Header, {
                Size = UDim2.new(1, -40, 0, 12),
                Position = UDim2.fromOffset(35, 21),
                Text = string.upper(Subtitle or ""),
                TextSize = 8,
                TextColor3 = THEME.TextMuted,
            })

            Kit.Line(Header, UDim2.new(0, 10, 1, -1), UDim2.new(1, -20, 0, 1))

            local Holder = Create("Frame", {
                Size = UDim2.new(1, 0, 0, 0),
                Position = UDim2.fromOffset(0, SECTION_HEADER),
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                Parent = Frame,
            })

            Create("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = Holder })
            Create("UIPadding", {
                PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 10),
                PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 9),
                Parent = Holder,
            })

            --// Sized from the rows, not AutomaticSize: the corner marks are
            --// sized by scale and would make it measure itself.
            --// AbsoluteSize is after the window's UIScale and Size before
            --// it, so the rows' height is scaled back first.
            local function Fit()
                Frame.Size = UDim2.new(1, 0, 0, SECTION_HEADER + Holder.AbsoluteSize.Y / Kit.ScaleOf(Frame))
            end

            Lifetime.Connect(Holder:GetPropertyChangedSignal("AbsoluteSize"), Fit)
            Fit()

            return { Frame = Frame, Holder = Holder }
        end

        --// Room left around a window on the screen, in pixels.
        local SCREEN_MARGIN = 16
        local MIN_SCALE = 0.5

        --// Shrinks Frame (Width x Height) to fit the screen, and keeps it
        --// on screen, now and whenever the screen changes size.
        function Kit.FitToScreen(Frame, Width, Height)
            local Scale = Create("UIScale", { Parent = Frame })

            local function Fit()
                local Camera = workspace.CurrentCamera

                if not Camera then
                    return
                end

                local Screen = Camera.ViewportSize
                local Factor = math.min(1, (Screen.X - SCREEN_MARGIN * 2) / Width, (Screen.Y - SCREEN_MARGIN * 4) / Height)
                Scale.Scale = math.max(MIN_SCALE, Factor)

                local Shown = Vector2.new(Width, Height) * Scale.Scale
                local At = Frame.AbsolutePosition
                local X = math.clamp(At.X, 0, math.max(0, Screen.X - Shown.X))
                local Y = math.clamp(At.Y, 0, math.max(0, Screen.Y - Shown.Y - SCREEN_MARGIN * 2))

                if X ~= At.X or Y ~= At.Y then
                    Frame.Position = UDim2.fromOffset(X, Y)
                end
            end

            if workspace.CurrentCamera then
                Lifetime.Connect(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), Fit)
            end

            task.defer(Fit)
            return Scale
        end

        --// The main window: header (mark, title, status line, header
        --// buttons), tabs on the left and the open tab's page on the right.
        function Kit.Window(Gui, Title, Width, Height, SidebarWidth)
            local Frame = Create("Frame", {
                Size = UDim2.fromOffset(Width, Height),
                Position = UDim2.new(0, 20, 0.08, 0),
                BackgroundColor3 = THEME.Background,
                BorderSizePixel = 0,
                ClipsDescendants = true,
                Parent = Gui,
            })

            Kit.FitToScreen(Frame, Width, Height)

            Widgets.Stroke(Frame, THEME.Border, 0.15)
            Kit.Corners(Frame, THEME.Accent, 24)

            local Header = Create("Frame", {
                Size = UDim2.new(1, 0, 0, HEADER_HEIGHT),
                BackgroundColor3 = THEME.BackgroundLight,
                BorderSizePixel = 0,
                Parent = Frame,
            })

            Kit.Line(Header, UDim2.new(0, 0, 1, -1), UDim2.new(1, 0, 0, 1))

            Kit.Text(Header, {
                Size = UDim2.fromOffset(30, HEADER_HEIGHT),
                Position = UDim2.fromOffset(12, 0),
                Text = "◇",
                TextSize = 24,
                Font = FONT_BOLD,
                TextColor3 = THEME.Accent,
            })

            local TitleLabel = Kit.Text(Header, {
                Size = UDim2.new(1, -140, 0, 18),
                Position = UDim2.fromOffset(44, 7),
                Text = string.upper(Title),
                TextSize = 14,
                Font = FONT_BOLD,
            })

            local Status = Kit.Text(Header, {
                Size = UDim2.new(1, -140, 0, 14),
                Position = UDim2.fromOffset(45, 26),
                TextSize = 9,
                TextColor3 = THEME.TextMuted,
                TextTruncate = Enum.TextTruncate.AtEnd,
            })

            local Buttons = Kit.Row(Header, 24, 0)
            Buttons.AnchorPoint = Vector2.new(1, 0.5)
            Buttons.Position = UDim2.new(1, -10, 0.5, 0)
            Buttons.Size = UDim2.fromOffset(120, 24)
            Buttons:FindFirstChildOfClass("UIListLayout").HorizontalAlignment = Enum.HorizontalAlignment.Right

            local Sidebar = Create("Frame", {
                Size = UDim2.new(0, SidebarWidth, 1, -HEADER_HEIGHT),
                Position = UDim2.fromOffset(0, HEADER_HEIGHT),
                BackgroundColor3 = THEME.Panel,
                BorderSizePixel = 0,
                ClipsDescendants = true,
                Parent = Frame,
            })

            --// The border is on Frame, not in Sidebar: the tab list would lay
            --// it out as a full-height row and push the tabs out.
            Kit.Line(Frame, UDim2.fromOffset(SidebarWidth - 1, HEADER_HEIGHT), UDim2.new(0, 1, 1, -HEADER_HEIGHT))
            Create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = Sidebar })
            Create("UIPadding", { PaddingTop = UDim.new(0, 8), Parent = Sidebar })

            local Content = Create("ScrollingFrame", {
                Size = UDim2.new(1, -SidebarWidth, 1, -HEADER_HEIGHT),
                Position = UDim2.fromOffset(SidebarWidth, HEADER_HEIGHT),
                CanvasSize = UDim2.new(),
                AutomaticCanvasSize = Enum.AutomaticSize.Y,
                ScrollBarThickness = 3,
                ScrollBarImageColor3 = THEME.AccentDark,
                ScrollingDirection = Enum.ScrollingDirection.Y,
                VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Parent = Frame,
            })

            --// Top and bottom only: a ScrollingFrame ignores the right side
            --// of UIPadding, so each page is inset itself (AddTab).
            Create("UIPadding", {
                PaddingTop = UDim.new(0, PAGE_SIDE), PaddingBottom = UDim.new(0, PAGE_SIDE),
                Parent = Content,
            })

            local Window = {
                Frame = Frame,
                Header = Header,
                Title = TitleLabel,
                Status = Status,
                Tabs = {},
                OnSelect = nil,
            }

            --// A small square button at the header's right.
            function Window.HeaderButton(Text, Order, Width)
                return Kit.Chip(Buttons, Text, Order, Width or 24, 24)
            end

            local function PaintTab(Tab, IsOpen)
                Tab.Bar.BackgroundTransparency = IsOpen and 0 or 1
                Tab.Button.BackgroundTransparency = IsOpen and 0.35 or 1
                Tab.Diamond.Text = IsOpen and "◆" or "◇"
                Tab.Diamond.TextColor3 = IsOpen and THEME.Accent or THEME.TextMuted
                Tab.Label.TextColor3 = IsOpen and THEME.Text or THEME.TextSecondary
                Tab.Page.Visible = IsOpen
            end

            function Window.Select(Key)
                for TabKey, Tab in pairs(Window.Tabs) do
                    PaintTab(Tab, TabKey == Key)
                end

                Content.CanvasPosition = Vector2.zero

                if Window.OnSelect then
                    Window.OnSelect(Key)
                end
            end

            --// A tab and its page. Key names it for Select.
            function Window.AddTab(Key, Name)
                local Count = 0

                for _ in pairs(Window.Tabs) do
                    Count += 1
                end

                local Button = Create("TextButton", {
                    Size = UDim2.new(1, 0, 0, TAB_HEIGHT),
                    BackgroundColor3 = THEME.PanelLight,
                    BackgroundTransparency = 1,
                    BorderSizePixel = 0,
                    AutoButtonColor = false,
                    Text = "",
                    LayoutOrder = Count + 1,
                    Parent = Sidebar,
                })

                local Tab = {
                    Button = Button,
                    Bar = Kit.Line(Button, UDim2.fromOffset(0, 0), UDim2.new(0, 3, 1, 0), THEME.Accent),
                    Diamond = Kit.Text(Button, {
                        Size = UDim2.fromOffset(18, TAB_HEIGHT),
                        Position = UDim2.fromOffset(10, 0),
                        TextSize = 12,
                        Font = FONT_BOLD,
                    }),
                    Label = Kit.Text(Button, {
                        Size = UDim2.new(1, -52, 1, 0),
                        Position = UDim2.fromOffset(28, 0),
                        Text = string.upper(Name),
                        TextSize = 10,
                        Font = FONT_BOLD,
                    }),
                }

                Kit.Text(Button, {
                    Size = UDim2.fromOffset(18, TAB_HEIGHT),
                    Position = UDim2.new(1, -24, 0, 0),
                    Text = string.format("%02d", Count + 1),
                    TextSize = 8,
                    TextColor3 = THEME.TextMuted,
                    TextXAlignment = Enum.TextXAlignment.Right,
                })

                Tab.Page = Create("Frame", {
                    Size = UDim2.new(1, -(PAGE_SIDE * 2), 0, 0),
                    Position = UDim2.fromOffset(PAGE_SIDE, 0),
                    AutomaticSize = Enum.AutomaticSize.Y,
                    BackgroundTransparency = 1,
                    Visible = false,
                    Parent = Content,
                })

                Create("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = Tab.Page })

                Window.Tabs[Key] = Tab
                PaintTab(Tab, false)

                Lifetime.Connect(Button.Activated, function()
                    Window.Select(Key)
                end)

                return Tab
            end

            Widgets.Draggable(Header, Frame)
            return Window
        end

        return Kit
    end,
}

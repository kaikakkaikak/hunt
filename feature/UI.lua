-- UI is the main window, drawn by UIKit in Automated-Industry-Complex's
-- style (blue-black): a header with the title, the status of the open
-- tab's feature, Console ("LOG") and shrink ("-") buttons; tabs on the left
-- (the pick is saved):
--   HUNT     Start / Stop, Hop After Kill, Hop Now; the boss to hunt (each
--            with its kills);
--   DUNGEON  Start / Stop the auto dungeon and its options (check rooms,
--            collect boxes, dodge boss skills, green safe zone, hit from
--            behind); the miniboss / boss points it flies to after the
--            pillar (stand there and press SET); the waypoint route (ADD
--            WAYPOINT HERE, each with its wait / jump, reorder, remove) that
--            scenarios read from DungeonWaypoints;
--   CARDS    the cards got (CardTag), per card, and Stop On Card; and the
--            cards other players got in this server (not saved).
--
-- "-" shrinks it to a bar with only the selected boss (or the dungeon's
-- status), its kills and Play / Stop ("+" opens it again); the choice is
-- saved, so it stays small across hops.
return {
    Name = "UI",
    Dependencies = {"Config", "Settings", "AutoHunt", "AutoDungeon", "DungeonPoints", "DungeonWaypoints", "CardTag", "Widgets", "UIKit", "ConsolePanel"},

    Start = function(Context)
        local Config = Context.Config
        local Settings = Context.Settings
        local AutoHunt = Context.AutoHunt
        local AutoDungeon = Context.AutoDungeon
        local DungeonPoints = Context.DungeonPoints
        local DungeonWaypoints = Context.DungeonWaypoints
        local CardTag = Context.CardTag
        local Widgets = Context.Widgets
        local Kit = Context.UIKit
        local ConsolePanel = Context.ConsolePanel
        local Lifetime = Context.Lifetime
        local Create = Widgets.Create
        local THEME = Widgets.THEME

        local GUI_NAME = "AutoHuntUI"
        local WIDTH = 440
        local HEIGHT = 430
        local SIDEBAR = 108
        local COMPACT_WIDTH = 240
        local BOSS_LIST_HEIGHT = 136
        local WAYPOINT_LIST_HEIGHT = 140
        local WAYPOINT_ROW = 22
        local STATUS_REFRESH = 0.25

        local Data = Settings.Data

        local Old = Widgets.GetParent():FindFirstChild(GUI_NAME)

        if Old then
            Old:Destroy()
        end

        local Gui = Create("ScreenGui", {
            Name = GUI_NAME,
            ResetOnSpawn = false,
            ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
            Parent = Widgets.GetParent(),
        })

        Lifetime.OnEnd(function()
            Gui:Destroy()
        end)

        ------------------------------------------------------------------------
        --// Window
        ------------------------------------------------------------------------

        local Window = Kit.Window(Gui, Context.Title or "AUTO HUNT", WIDTH, HEIGHT, SIDEBAR)
        local ConsoleButton = Window.HeaderButton("LOG", 1, 36)
        local Shrink = Window.HeaderButton("-", 2)

        local Hunt = Window.AddTab("hunt", "Hunt")
        local Dungeon = Window.AddTab("dungeon", "Dungeon")
        local Cards = Window.AddTab("cards", "Cards")

        --// Hunt

        local HuntControl = Kit.Section(Hunt.Page, "Control", "boss hunt  /  server hop", 1)
        local RunHunt = Kit.Button(HuntControl.Holder, "", 1)
        local HopAfterKill = Kit.Toggle(HuntControl.Holder, "Hop after kill", 2)
        local HopNow = Kit.Button(HuntControl.Holder, "Hop now", 3)

        local Bosses = Kit.Section(Hunt.Page, "Bosses", "pick one to hunt", 2)
        local SelectedKills = Kit.Stat(Bosses.Holder, "Selected", 1)
        local TotalKills = Kit.Stat(Bosses.Holder, "Total kills", 2)
        local BossList = Kit.List(Bosses.Holder, BOSS_LIST_HEIGHT, 3)

        --// Dungeon

        local DungeonControl = Kit.Section(Dungeon.Page, "Control", "auto dungeon", 1)
        local RunDungeon = Kit.Button(DungeonControl.Holder, "", 1)
        local DungeonMode = Kit.Button(DungeonControl.Holder, "", 2)
        local DungeonToggles = {
            { Key = "DungeonRooms", Control = Kit.Toggle(DungeonControl.Holder, "Check rooms", 3) },
            { Key = "DungeonLoot", Control = Kit.Toggle(DungeonControl.Holder, "Collect boxes", 4) },
            { Key = "DungeonDodge", Control = Kit.Toggle(DungeonControl.Holder, "Dodge boss skills", 5) },
            { Key = "DungeonSafeZone", Control = Kit.Toggle(DungeonControl.Holder, "Green safe zone", 6) },
            { Key = "DungeonBackstab", Control = Kit.Toggle(DungeonControl.Holder, "Hit boss from behind", 7) },
        }

        local Points = Kit.Section(Dungeon.Page, "Points", "flown to after the pillar", 2)
        local SetMiniboss = Kit.Button(Points.Holder, "", 1)
        local SetBoss = Kit.Button(Points.Holder, "", 2)
        local ClearPoints = Kit.Button(Points.Holder, "Clear points", 3)

        local Route = Kit.Section(Dungeon.Page, "Waypoints", "route for scenarios", 3)
        local WaypointCount = Kit.Stat(Route.Holder, "Waypoints", 1)
        local AddWaypoint = Kit.Button(Route.Holder, "Add waypoint here", 2)
        local Markers = Kit.Toggle(Route.Holder, "Markers", 3)
        local WaypointList = Kit.List(Route.Holder, WAYPOINT_LIST_HEIGHT, 4)
        local ClearWaypoints = Kit.Button(Route.Holder, "Clear waypoints", 5)
        ClearWaypoints.SetTone("danger")

        --// Cards

        local CardSection = Kit.Section(Cards.Page, "Cards", "dropped for us", 1)
        local CardTotal = Kit.Stat(CardSection.Holder, "Total", 1)
        local CardLast = Kit.Stat(CardSection.Holder, "Last", 2)
        local StopOnCard = Kit.Toggle(CardSection.Holder, "Stop on card", 3)
        local CardList = Create("Frame", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            LayoutOrder = 4,
            Parent = CardSection.Holder,
        })

        Create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = CardList })

        local OthersSection = Kit.Section(Cards.Page, "Others", "this server only  /  not saved", 2)
        local OthersTotal = Kit.Stat(OthersSection.Holder, "Total", 1)
        local OthersList = Create("Frame", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            LayoutOrder = 2,
            Parent = OthersSection.Holder,
        })

        Create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = OthersList })

        ------------------------------------------------------------------------
        --// Compact bar: boss (or dungeon), kills, Play / Stop
        ------------------------------------------------------------------------

        local Compact = Create("Frame", {
            Size = UDim2.fromOffset(COMPACT_WIDTH, 40),
            BackgroundColor3 = THEME.Background,
            BorderSizePixel = 0,
            Visible = false,
            Parent = Gui,
        })

        Widgets.Stroke(Compact, THEME.Border, 0.15)
        Kit.Corners(Compact, THEME.Accent, 12)
        Kit.FitToScreen(Compact, COMPACT_WIDTH, 40)
        Widgets.Padding(Compact, 8)

        local CompactRow = Kit.Row(Compact, 24)
        CompactRow.Size = UDim2.fromScale(1, 1)

        Kit.Text(CompactRow, {
            Size = UDim2.fromOffset(16, 24),
            Text = "◇",
            TextSize = 14,
            Font = Enum.Font.GothamBold,
            TextColor3 = THEME.Accent,
            LayoutOrder = 1,
        })

        local CompactLabel = Kit.Text(CompactRow, {
            Size = UDim2.new(1, -(16 + 52 + 24 + 12), 1, 0),
            TextSize = 11,
            Font = Enum.Font.GothamBold,
            TextTruncate = Enum.TextTruncate.AtEnd,
            LayoutOrder = 2,
        })

        local CompactRun = Kit.Chip(CompactRow, "", 3, 52, 24)
        local Grow = Kit.Chip(CompactRow, "+", 4, 24, 24)

        ------------------------------------------------------------------------
        --// Painting
        ------------------------------------------------------------------------

        local function PaintKills()
            local Total = 0

            for _, Count in pairs(Data.Kills) do
                Total += Count
            end

            local Selected = Settings:GetSelected()
            TotalKills.Text = tostring(Total)

            if Selected then
                SelectedKills.Text = string.format("%s  //  %d", Selected, Settings:GetKills(Selected))
                CompactLabel.Text = string.format("%s : %d", Selected, Settings:GetKills(Selected))
            else
                SelectedKills.Text = "NONE"
                CompactLabel.Text = "NO BOSS SELECTED"
            end

            if Data.Dungeon then
                CompactLabel.Text = "DUNGEON: " .. AutoDungeon:GetStatus()
            end
        end

        --// Boss name -> its check, to repaint all when the pick changes.
        local BossChecks = {}

        local function PaintAllBosses()
            for Name, Check in pairs(BossChecks) do
                Check.Set(Data.Selected[Name] == true, string.format("%s  (%d)", Name, Settings:GetKills(Name)))
            end
        end

        --// The DUNGEON page's mode button goes round these.
        local MODE_ORDER = { "easy", "hard", "card" }
        local MODE_NAMES = { easy = "Easy", hard = "Hard", card = "Card farm (Potion Witch)" }

        local function PaintRun(Control, IsRunning, StartText, StopText)
            Control.SetText(IsRunning and StopText or StartText)
            Control.SetTone(IsRunning and "danger" or "accent")
        end

        --// "SET MINIBOSS POINT" while not set, its place once set.
        local function PaintPoint(Control, Name)
            local Point = DungeonPoints.Get(Name)

            if Point then
                Control.SetText(string.format("%s point: %d, %d, %d", Name, math.floor(Point.X), math.floor(Point.Y), math.floor(Point.Z)))
                Control.SetTone("accent")
            else
                Control.SetText("Set " .. Name .. " point")
                Control.SetTone(nil)
            end
        end

        local function PaintControls()
            PaintRun(RunHunt, Data.Running, "Start hunt", "Stop hunt")
            PaintRun(RunDungeon, Data.Dungeon, "Start dungeon", "Stop dungeon")
            DungeonMode.SetText("Mode: " .. (MODE_NAMES[Data.DungeonMode] or "Easy"))
            DungeonMode.SetTone(Data.DungeonMode == "card" and "accent" or nil)
            HopAfterKill.Set(Data.HopAfterKill)

            for _, Entry in ipairs(DungeonToggles) do
                Entry.Control.Set(Data[Entry.Key])
            end

            PaintPoint(SetMiniboss, "Miniboss")
            PaintPoint(SetBoss, "Boss")
            Markers.Set(Data.DungeonWaypointMarkers)
            StopOnCard.Set(Data.StopOnCard)

            --// The compact bar's button stops whichever is running.
            local Running = Data.Running or Data.Dungeon
            CompactRun.Text = Running and "STOP" or "PLAY"
            CompactRun.TextColor3 = Running and THEME.Danger or THEME.Accent
        end

        local function PaintStatus()
            local Source = (Data.Tab == "dungeon" or (Data.Tab == "cards" and Data.Dungeon)) and AutoDungeon or AutoHunt
            Window.Status.Text = "STATUS  //  " .. Source:GetStatus()
        end

        --// Shows the full window or the compact bar, at the same spot.
        local function ApplySize()
            local From, To = Window.Frame, Compact

            if not Data.Compact then
                From, To = Compact, Window.Frame
            end

            if From.Visible then
                To.Position = From.Position
            end

            From.Visible = false
            To.Visible = true
        end

        ------------------------------------------------------------------------
        --// Cards: one row per card, rebuilt when the counts change
        ------------------------------------------------------------------------

        local CardSignature

        local function PaintCards()
            CardTotal.Text = tostring(CardTag.GetTotal())
            CardLast.Text = Data.LastCard or "-"

            local Names = {}

            for Name in pairs(Data.Cards) do
                table.insert(Names, Name)
            end

            table.sort(Names)

            local Parts = {}

            for _, Name in ipairs(Names) do
                table.insert(Parts, Name .. "=" .. Data.Cards[Name])
            end

            local Signature = table.concat(Parts, "|")

            if Signature == CardSignature then
                return
            end

            CardSignature = Signature

            for _, Child in ipairs(CardList:GetChildren()) do
                if Child:IsA("Frame") then
                    Child:Destroy()
                end
            end

            for Index, Name in ipairs(Names) do
                Kit.Stat(CardList, Name, Index).Text = "x" .. Data.Cards[Name]
            end
        end

        --// Others' cards: player -> card xN, rebuilt when they change.
        local OthersVersion

        local function PaintOthers()
            if OthersVersion == CardTag.OthersVersion then
                return
            end

            OthersVersion = CardTag.OthersVersion

            for _, Child in ipairs(OthersList:GetChildren()) do
                if Child:IsA("Frame") then
                    Child:Destroy()
                end
            end

            local Total = 0

            for Index, Entry in ipairs(CardTag.Others) do
                Total += Entry.Count
                Kit.Stat(OthersList, Entry.Owner, Index).Text = string.format("%s  x%d", Entry.Card, Entry.Count)
            end

            OthersTotal.Text = tostring(Total)
        end

        ------------------------------------------------------------------------
        --// Waypoint list: one row per waypoint, rebuilt when the route changes
        ------------------------------------------------------------------------

        local BuiltVersion
        local WaypointConnections = {}

        local function OnPress(Button, Callback)
            table.insert(WaypointConnections, Lifetime.Connect(Button.Activated, Callback))
        end

        --// #NN, wait seconds (typed), JUMP, up, down, remove.
        local function WaypointRow(Index, Point)
            local Line = Kit.Row(WaypointList, WAYPOINT_ROW, Index)

            Kit.Text(Line, {
                Size = UDim2.fromOffset(28, WAYPOINT_ROW),
                Text = string.format("#%02d", Index),
                TextSize = 11,
                Font = Enum.Font.GothamBold,
                TextColor3 = THEME.Accent,
                LayoutOrder = 1,
            })

            local Wait = Create("TextBox", {
                Size = UDim2.fromOffset(44, WAYPOINT_ROW),
                BackgroundColor3 = THEME.Element,
                BorderSizePixel = 0,
                TextColor3 = THEME.Text,
                PlaceholderText = "wait",
                PlaceholderColor3 = THEME.TextMuted,
                Font = Enum.Font.GothamMedium,
                TextSize = 11,
                Text = tostring(Point.Wait) .. "s",
                ClearTextOnFocus = false,
                LayoutOrder = 2,
                Parent = Line,
            })

            Widgets.Corner(Wait, 2)
            Widgets.Stroke(Wait, THEME.BorderDim)

            table.insert(WaypointConnections, Lifetime.Connect(Wait.FocusLost, function()
                local Seconds = tonumber((string.gsub(Wait.Text, "s", "")))

                if Seconds then
                    DungeonWaypoints.SetWait(Index, Seconds)
                else
                    Wait.Text = tostring(Point.Wait) .. "s"
                end
            end))

            local Jump = Kit.Chip(Line, "JUMP", 3, 42)

            if Point.Jump then
                Jump.BackgroundColor3 = THEME.AccentDark
                Jump.TextColor3 = THEME.Accent
            end

            OnPress(Jump, function() DungeonWaypoints.ToggleJump(Index) end)
            OnPress(Kit.Chip(Line, "▲", 4, 22), function() DungeonWaypoints.Move(Index, -1) end)
            OnPress(Kit.Chip(Line, "▼", 5, 22), function() DungeonWaypoints.Move(Index, 1) end)

            local Remove = Kit.Chip(Line, "X", 6, 22)
            Remove.TextColor3 = THEME.Danger
            OnPress(Remove, function() DungeonWaypoints.Remove(Index) end)
        end

        local function PaintWaypoints()
            if BuiltVersion == DungeonWaypoints.Version then
                return
            end

            BuiltVersion = DungeonWaypoints.Version

            for _, Connection in ipairs(WaypointConnections) do
                Connection:Disconnect()
            end

            table.clear(WaypointConnections)

            for _, Child in ipairs(WaypointList:GetChildren()) do
                if Child:IsA("Frame") then
                    Child:Destroy()
                end
            end

            local List = Data.DungeonWaypoints
            WaypointCount.Text = tostring(#List)

            for Index, Point in ipairs(List) do
                WaypointRow(Index, Point)
            end
        end

        ------------------------------------------------------------------------
        --// Input
        ------------------------------------------------------------------------

        Window.OnSelect = function(Key)
            Data.Tab = Key
            Settings:Save()
            PaintStatus()
        end

        --// Only one boss at a time: picking one drops the other, picking
        --// the selected one again clears it.
        for Index, Name in ipairs(Config.BOSS_NAMES) do
            local Check = Kit.Check(BossList, Index)
            BossChecks[Name] = Check

            Lifetime.Connect(Check.Button.Activated, function()
                Settings:Select(Settings:GetSelected() ~= Name and Name or nil)
                Settings:Save()
                PaintAllBosses()
                PaintKills()
            end)
        end

        local function Toggle(Control, Key)
            Lifetime.Connect(Control.Button.Activated, function()
                Data[Key] = not Data[Key]
                Settings:Save()
                PaintControls()
            end)
        end

        Toggle(HopAfterKill, "HopAfterKill")
        Toggle(StopOnCard, "StopOnCard")

        for _, Entry in ipairs(DungeonToggles) do
            Toggle(Entry.Control, Entry.Key)
        end

        --// Pressing a point button sets it to where the character stands.
        for Control, Name in pairs({ [SetMiniboss] = "Miniboss", [SetBoss] = "Boss" }) do
            Lifetime.Connect(Control.Button.Activated, function()
                DungeonPoints.Set(Name)
                PaintControls()
            end)
        end

        Lifetime.Connect(ClearPoints.Button.Activated, function()
            DungeonPoints.Clear()
            PaintControls()
        end)

        Lifetime.Connect(AddWaypoint.Button.Activated, function()
            DungeonWaypoints.AddHere()
            PaintWaypoints()
        end)

        Lifetime.Connect(Markers.Button.Activated, function()
            DungeonWaypoints.SetMarkers(not Data.DungeonWaypointMarkers)
            PaintControls()
        end)

        Lifetime.Connect(ClearWaypoints.Button.Activated, function()
            DungeonWaypoints.Clear()
            PaintWaypoints()
        end)

        Lifetime.Connect(DungeonMode.Button.Activated, function()
            local Next = MODE_ORDER[1]

            for Index, Mode in ipairs(MODE_ORDER) do
                if Mode == Data.DungeonMode then
                    Next = MODE_ORDER[Index % #MODE_ORDER + 1]
                end
            end

            AutoDungeon:SetMode(Next)
            PaintControls()
        end)

        Lifetime.Connect(RunDungeon.Button.Activated, function()
            AutoDungeon:SetRunning(not Data.Dungeon)
            PaintControls()
        end)

        Lifetime.Connect(RunHunt.Button.Activated, function()
            if not Data.Running then
                AutoDungeon:SetRunning(false)
            end

            AutoHunt:SetRunning(not Data.Running)
            PaintControls()
        end)

        Lifetime.Connect(CompactRun.Activated, function()
            if Data.Dungeon then
                AutoDungeon:SetRunning(false)
            elseif Data.Running then
                AutoHunt:SetRunning(false)
            elseif Data.Tab == "dungeon" then
                AutoDungeon:SetRunning(true)
            else
                AutoHunt:SetRunning(true)
            end

            PaintControls()
        end)

        Lifetime.Connect(HopNow.Button.Activated, function()
            AutoHunt:HopNow()
        end)

        Lifetime.Connect(ConsoleButton.Activated, function()
            ConsolePanel:Toggle()
        end)

        for _, Button in ipairs({ Shrink, Grow }) do
            Lifetime.Connect(Button.Activated, function()
                Data.Compact = Button == Shrink
                Settings:Save()
                ApplySize()
            end)
        end

        Widgets.Draggable(CompactLabel, Compact)

        Compact.Position = Window.Frame.Position
        PaintAllBosses()
        PaintKills()
        PaintControls()
        PaintWaypoints()
        PaintCards()
        PaintOthers()
        Window.Select(Window.Tabs[Data.Tab] and Data.Tab or "hunt")
        ApplySize()

        task.spawn(function()
            while Lifetime.Alive do
                PaintStatus()
                --// Picks up new kill / card counts, a Stop from elsewhere
                --// and waypoint changes made from the console.
                PaintAllBosses()
                PaintKills()
                PaintControls()
                PaintWaypoints()
                PaintCards()
                PaintOthers()
                task.wait(STATUS_REFRESH)
            end
        end)

        return { Name = "UI", Gui = Gui }
    end,
}

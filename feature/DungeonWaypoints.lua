-- DungeonWaypoints keeps a route of points set in the dungeon, the way
-- Automated-Industry-Complex sets its waypoints: stand somewhere, press
-- ADD WAYPOINT HERE, and the spot (rounded) goes to the end of the list.
-- Each waypoint has a Wait (seconds to stand there) and a Jump flag (jump on
-- reaching it, for a gap's edge); the list can be reordered, trimmed or
-- cleared from the DUNGEON page, and is saved by Settings.
--
-- Nothing walks the route here: scenarios read it with List() / Get(Index)
-- (getgenv().AutoHunt.DungeonWaypoints from the console), and Dump() prints
-- it for writing one. Markers (a numbered label on each point, a line to the
-- next) show the route in the world while it is being set.

--// Pure helpers, tested in tests/run.luau. Waypoints are records
--// { X, Y, Z, Wait, Jump }; every change returns a new list.
local Core = {}

--// Seconds a waypoint may wait, at most (as in AIC).
Core.MAX_WAIT = 600
--// Decimals a waypoint's position is rounded to.
Core.DECIMALS = 2

function Core.Round(Value)
    local Scale = 10 ^ Core.DECIMALS
    return math.round(Value * Scale) / Scale
end

local function IsNumber(Value)
    return type(Value) == "number" and Value == Value and Value ~= math.huge and Value ~= -math.huge
end

function Core.ClampWait(Seconds)
    if not IsNumber(Seconds) then
        return 0
    end

    return math.clamp(Seconds, 0, Core.MAX_WAIT)
end

--// The valid waypoints of a save, in order; anything else is dropped.
function Core.CleanList(Saved)
    local List = {}

    if type(Saved) ~= "table" then
        return List
    end

    for _, Point in ipairs(Saved) do
        if type(Point) == "table" and IsNumber(Point.X) and IsNumber(Point.Y) and IsNumber(Point.Z) then
            table.insert(List, {
                X = Point.X,
                Y = Point.Y,
                Z = Point.Z,
                Wait = Core.ClampWait(Point.Wait),
                Jump = Point.Jump == true,
            })
        end
    end

    return List
end

--// The list with a waypoint at X, Y, Z (rounded) added last.
function Core.Add(List, X, Y, Z)
    local Copy = table.clone(List)
    table.insert(Copy, { X = Core.Round(X), Y = Core.Round(Y), Z = Core.Round(Z), Wait = 0, Jump = false })
    return Copy
end

function Core.Remove(List, Index)
    local Copy = table.clone(List)

    if Copy[Index] then
        table.remove(Copy, Index)
    end

    return Copy
end

--// Waypoint Index swapped with its neighbour Index + Delta (-1 up, 1
--// down), with its Wait and Jump. Unchanged at either end.
function Core.Move(List, Index, Delta)
    local Other = Index + Delta
    local Copy = table.clone(List)

    if Copy[Index] and Copy[Other] then
        Copy[Index], Copy[Other] = Copy[Other], Copy[Index]
    end

    return Copy
end

--// The list with waypoint Index's Key set to Value.
local function With(List, Index, Key, Value)
    local Copy = table.clone(List)

    if Copy[Index] then
        local Point = table.clone(Copy[Index])
        Point[Key] = Value
        Copy[Index] = Point
    end

    return Copy
end

function Core.SetWait(List, Index, Seconds)
    return With(List, Index, "Wait", Core.ClampWait(Seconds))
end

function Core.SetJump(List, Index, Jump)
    return With(List, Index, "Jump", Jump == true)
end

--// The list as Lua source, to paste into a scenario.
function Core.Format(List)
    local Lines = { "{" }

    for Index, Point in ipairs(List) do
        table.insert(Lines, string.format(
            "    { X = %s, Y = %s, Z = %s, Wait = %s, Jump = %s }, -- #%d",
            tostring(Point.X), tostring(Point.Y), tostring(Point.Z),
            tostring(Point.Wait), tostring(Point.Jump), Index
        ))
    end

    table.insert(Lines, "}")
    return table.concat(Lines, "\n")
end

return {
    Name = "DungeonWaypoints",
    Dependencies = {"Settings", "Widgets"},
    Core = Core,

    Start = function(Context)
        local Settings = Context.Settings
        local Widgets = Context.Widgets
        local Player = Context.Player
        local Lifetime = Context.Lifetime
        local Create = Widgets.Create

        local FOLDER_NAME = "AutoHuntWaypoints"
        local MARKER_DISTANCE = 300
        local LINE_WIDTH = 0.25
        local MARKER_COLOR = Widgets.COLOR.On
        local JUMP_COLOR = Color3.fromRGB(230, 180, 60)

        local Data = Settings.Data
        Data.DungeonWaypoints = Core.CleanList(Data.DungeonWaypoints)

        local DungeonWaypoints = {
            Name = "DungeonWaypoints",
            Core = Core,
            --// Goes up on every change, so the UI knows to rebuild its list.
            Version = 0,
        }

        local Folder

        local function ClearMarkers()
            if Folder then
                Folder:Destroy()
                Folder = nil
            end
        end

        local function Label(Point, Index)
            local Text = string.format("WP %02d", Index)

            if Point.Wait > 0 then
                Text ..= string.format("  %ss", tostring(Point.Wait))
            end

            if Point.Jump then
                Text ..= "  JUMP"
            end

            return Text
        end

        local function Marker(Point, Index)
            local Part = Create("Part", {
                Name = "Waypoint_" .. Index,
                Anchored = true,
                CanCollide = false,
                CanTouch = false,
                CanQuery = false,
                CastShadow = false,
                Shape = Enum.PartType.Ball,
                Size = Vector3.new(0.8, 0.8, 0.8),
                Material = Enum.Material.Neon,
                Color = Point.Jump and JUMP_COLOR or MARKER_COLOR,
                Transparency = 0.3,
                Position = Vector3.new(Point.X, Point.Y, Point.Z),
                Parent = Folder,
            })

            local Billboard = Create("BillboardGui", {
                Adornee = Part,
                AlwaysOnTop = true,
                MaxDistance = MARKER_DISTANCE,
                Size = UDim2.fromOffset(110, 20),
                StudsOffsetWorldSpace = Vector3.new(0, 1.5, 0),
                Parent = Part,
            })

            local Text = Create("TextLabel", {
                Size = UDim2.fromScale(1, 1),
                BackgroundColor3 = Widgets.COLOR.Window,
                BackgroundTransparency = 0.2,
                TextColor3 = Widgets.COLOR.Text,
                Font = Enum.Font.GothamBold,
                TextSize = 12,
                Text = Label(Point, Index),
                Parent = Billboard,
            })

            Widgets.Corner(Text)
            return Create("Attachment", { Parent = Part })
        end

        --// Redraws every marker and the line from each to the next.
        local function DrawMarkers()
            ClearMarkers()

            if not Data.DungeonWaypointMarkers or #Data.DungeonWaypoints == 0 then
                return
            end

            Folder = Create("Folder", { Name = FOLDER_NAME, Parent = workspace })
            local Previous

            for Index, Point in ipairs(Data.DungeonWaypoints) do
                local Attachment = Marker(Point, Index)

                if Previous then
                    Create("Beam", {
                        Attachment0 = Previous,
                        Attachment1 = Attachment,
                        Color = ColorSequence.new(MARKER_COLOR),
                        Width0 = LINE_WIDTH,
                        Width1 = LINE_WIDTH,
                        FaceCamera = true,
                        Segments = 1,
                        Parent = Previous.Parent,
                    })
                end

                Previous = Attachment
            end
        end

        Lifetime.OnEnd(ClearMarkers)

        --// Stores the new list, saves it and redraws.
        local function Commit(List)
            Data.DungeonWaypoints = List
            DungeonWaypoints.Version += 1
            Settings:Save()
            DrawMarkers()
        end

        function DungeonWaypoints.Count()
            return #Data.DungeonWaypoints
        end

        --// Waypoint Index as { Index, Position, Wait, Jump }, or nil.
        function DungeonWaypoints.Get(Index)
            local Point = Data.DungeonWaypoints[Index]

            if not Point then
                return nil
            end

            return {
                Index = Index,
                Position = Vector3.new(Point.X, Point.Y, Point.Z),
                Wait = Point.Wait,
                Jump = Point.Jump,
            }
        end

        --// Every waypoint, in route order, as Get returns them.
        function DungeonWaypoints.List()
            local List = {}

            for Index in ipairs(Data.DungeonWaypoints) do
                table.insert(List, DungeonWaypoints.Get(Index))
            end

            return List
        end

        --// Adds where the character stands as the last waypoint. Its index,
        --// or nil when there is no character.
        function DungeonWaypoints.AddHere()
            local Character = Player.Character
            local Root = Character and Character:FindFirstChild("HumanoidRootPart")

            if not Root then
                warn("[Waypoint] Character not ready")
                return nil
            end

            local Position = Root.Position
            Commit(Core.Add(Data.DungeonWaypoints, Position.X, Position.Y, Position.Z))

            local Index = #Data.DungeonWaypoints
            print(string.format("[Waypoint] #%d added: %d, %d, %d", Index, math.floor(Position.X), math.floor(Position.Y), math.floor(Position.Z)))
            return Index
        end

        function DungeonWaypoints.Remove(Index)
            Commit(Core.Remove(Data.DungeonWaypoints, Index))
            print("[Waypoint] #" .. Index .. " removed")
        end

        function DungeonWaypoints.Move(Index, Delta)
            Commit(Core.Move(Data.DungeonWaypoints, Index, Delta))
        end

        function DungeonWaypoints.SetWait(Index, Seconds)
            Commit(Core.SetWait(Data.DungeonWaypoints, Index, Seconds))
        end

        function DungeonWaypoints.ToggleJump(Index)
            local Point = Data.DungeonWaypoints[Index]

            if Point then
                Commit(Core.SetJump(Data.DungeonWaypoints, Index, not Point.Jump))
            end
        end

        function DungeonWaypoints.Clear()
            Commit({})
            print("[Waypoint] Cleared")
        end

        function DungeonWaypoints.SetMarkers(Visible)
            Data.DungeonWaypointMarkers = Visible == true
            Settings:Save()
            DrawMarkers()
        end

        --// Prints the route as Lua source, for writing a scenario.
        function DungeonWaypoints.Dump()
            local Text = Core.Format(Data.DungeonWaypoints)
            print("[Waypoint] " .. #Data.DungeonWaypoints .. " waypoints:\n" .. Text)
            return Text
        end

        DrawMarkers()
        return DungeonWaypoints
    end,
}

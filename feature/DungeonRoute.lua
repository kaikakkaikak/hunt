-- DungeonRoute runs the dungeon along the waypoints set on the DUNGEON page
-- (their numbers are in Config.DUNGEON_ROUTE_WAYPOINTS), one step at a time,
-- in place of looking for rooms:
--   monsters 1-5, pillars 1-3, (hard: monsters 6-7), the miniboss, the boss.
-- With COLLECT BOXES on, a box step follows monster 1 and 2 (boxes 1, 2)
-- and the miniboss (boxes 3, 4): the nearest box within
-- DUNGEON_ROUTE_BOX_RADIUS of its waypoint (waypoints can be a bit off),
-- skipped when there is none.
--
-- A step flies to its waypoint and fights what is near it (the same fight
-- as before: AutoDungeon's), and is done once nothing near it has been
-- seen for DUNGEON_ROUTE_QUIET seconds after arriving (a monster step: only
-- within DUNGEON_ROUTE_CLEAR_RADIUS, for DUNGEON_ROUTE_CLEAR_QUIET). No
-- pillar near the first pillar's waypoint: the pillars and the hard
-- monsters are skipped, straight to the miniboss past any monsters. The boss's step
-- opens the door on the way and is never done: the boss dying ends the run
-- (AutoDungeon's end chest and Replay).
--
-- Card farm (mode "card"): the easy route, and once the miniboss is dead,
-- a look for its card (DUNGEON_CARD_NAME) for DUNGEON_CARD_WAIT seconds:
--   got it: the run goes on to the boss, and stops after it (no Replay);
--   no card: Leave Dungeon; outside, DungeonEntry walks back to the gate and
--   enters again (a new dungeon server), and the loop goes on.
local Core = {}

--// Steps { Kind, Waypoint, Label } for Mode ("easy", "hard", "card")
--// with or without the box steps (Loot), from Wp
--// (Config.DUNGEON_ROUTE_WAYPOINTS). Kinds: "clear", "pillar", "box",
--// "miniboss", "boss".
function Core.BuildRoute(Mode, Loot, Wp)
    local Route = {}
    local Boxes = 0

    local function Add(Kind, Waypoint, Label)
        table.insert(Route, { Kind = Kind, Waypoint = Waypoint, Label = Label })
    end

    local function AddBox(Waypoint)
        Boxes += 1
        Add("box", Waypoint, "BOX " .. Boxes)
    end

    for Number, Waypoint in ipairs(Wp.MOBS) do
        Add("clear", Waypoint, "MONSTERS " .. Number)

        if Loot and Wp.BOXES_AFTER_MOB[Number] then
            AddBox(Wp.BOXES_AFTER_MOB[Number])
        end
    end

    for Number, Waypoint in ipairs(Wp.PILLARS) do
        Add("pillar", Waypoint, "PILLAR " .. Number)
        Route[#Route].FirstPillar = Number == 1
    end

    if Mode == "hard" then
        for Number, Waypoint in ipairs(Wp.HARD_MOBS) do
            Add("clear", Waypoint, "MONSTERS " .. (#Wp.MOBS + Number))
        end
    end

    Add("miniboss", Wp.MINIBOSS, "MINIBOSS")

    if Loot then
        for _, Waypoint in ipairs(Wp.BOXES_AFTER_MINIBOSS) do
            AddBox(Waypoint)
        end
    end

    Add("boss", Wp.BOSS, "BOSS")
    return Route
end

--// After dying: the waypoints to fly back through to step Index, as
--// waypoint numbers. Points = { [waypoint number] = { X, Y, Z } } (a
--// waypoint not set is left out), From = where we came back to life. The
--// way back follows the route's own waypoints (the path walked when they
--// were set), starting at the passed one nearest to From, so a respawn
--// part way in does not go back to the start.
function Core.ReturnPath(Route, Index, Points, From)
    local Passed = {}

    for StepIndex = 1, math.min(Index, #Route) do
        local Waypoint = Route[StepIndex].Waypoint

        if Points[Waypoint] and Passed[#Passed] ~= Waypoint then
            table.insert(Passed, Waypoint)
        end
    end

    local Start, Nearest = 1, math.huge

    for Position, Waypoint in ipairs(Passed) do
        local Point = Points[Waypoint]
        local Gap = (Point.X - From.X) ^ 2 + (Point.Y - From.Y) ^ 2 + (Point.Z - From.Z) ^ 2

        if Gap < Nearest then
            Start, Nearest = Position, Gap
        end
    end

    return table.move(Passed, Start, #Passed, 1, {})
end

--// The miniboss's step after Index, or nil.
function Core.MinibossAfter(Route, Index)
    for StepIndex = Index + 1, #Route do
        if Route[StepIndex].Kind == "miniboss" then
            return StepIndex
        end
    end

    return nil
end

--// At the first pillar's step: true once it is time to give up on the
--// pillars (none within PILLAR_CHECK_RADIUS after PILLAR_CHECK_WAIT
--// seconds there). Found: a pillar was seen there during the step.
function Core.NoPillars(Found, Arrived, Waited, Cfg)
    return not Found and Arrived and Waited >= Cfg.DUNGEON_ROUTE_PILLAR_CHECK_WAIT
end

--// The highest waypoint number a route in the dungeon uses.
function Core.MaxWaypoint(Route)
    local Max = 0

    for _, Step in ipairs(Route) do
        Max = math.max(Max, Step.Waypoint)
    end

    return Max
end

--// Whether a fight step is done. F = { Arrived, NearCount, Quiet (seconds
--// nothing was near), Waited (seconds since arriving), SawMajor,
--// PillarsLeft (pillars standing near a pillar step's waypoint, even one
--// left alone for now because it could not be reached) }.
function Core.IsStepDone(Kind, F, Cfg)
    if Kind == "boss" or Kind == "box" or not F.Arrived then
        return false
    end

    --// A pillar step ends with its pillar broken, or after PILLAR_WAIT.
    if Kind == "pillar" and (F.PillarsLeft or 0) > 0 then
        return F.Waited >= Cfg.DUNGEON_ROUTE_PILLAR_WAIT
    end

    if F.NearCount > 0 then
        return false
    end

    if Kind == "miniboss" then
        return (F.SawMajor and F.Quiet >= Cfg.DUNGEON_ROUTE_QUIET) or F.Waited >= Cfg.DUNGEON_ROUTE_MAJOR_WAIT
    end

    --// A monster step: a short look once there, then on.
    if Kind == "clear" then
        return F.Quiet >= Cfg.DUNGEON_ROUTE_CLEAR_QUIET and F.Waited >= Cfg.DUNGEON_ROUTE_CLEAR_QUIET
    end

    return F.Quiet >= Cfg.DUNGEON_ROUTE_QUIET
end

--// Whether a step of Kind fights a target of TargetKind that is Gap studs
--// from the step's waypoint (Visible: close to us and in sight):
--//   * anything near the waypoint or close and in sight;
--//   * at the miniboss's and boss's steps, the bosses wherever they are;
--//   * at the boss's step, the pillars the boss raises at half health
--//     anywhere in its room (DUNGEON_ROUTE_BOSS_PILLAR_RADIUS): Pick puts a
--//     pillar before the boss, so it is broken first;
--//   * never a pillar at a monster or box step: it waits for its own step;
--//   * at a monster step only what is within CLEAR_RADIUS of its waypoint;
--//   * Rush (on the way to the miniboss, pillars skipped): no monsters.
function Core.IsStepTarget(Kind, TargetKind, Gap, Visible, Cfg, Rush)
    if TargetKind == "pillar" then
        if Kind == "clear" or Kind == "box" then
            return false
        end

        if Kind == "pillar" and Gap <= Cfg.DUNGEON_ROUTE_PILLAR_RADIUS then
            return true
        end

        if Kind == "boss" and Gap <= Cfg.DUNGEON_ROUTE_BOSS_PILLAR_RADIUS then
            return true
        end
    end

    if TargetKind == "major" and (Kind == "miniboss" or Kind == "boss") then
        return true
    end

    if Rush then
        return false
    end

    if Kind == "clear" then
        return Gap <= Cfg.DUNGEON_ROUTE_CLEAR_RADIUS
    end

    return Gap <= Cfg.DUNGEON_ROUTE_RADIUS or Visible == true
end

local function Normalize(Name)
    return (string.gsub(string.lower(Name), "[%s_%-]", ""))
end

--// How many of the card Name are counted in Cards (card name -> count),
--// whatever the case or spacing of the name.
function Core.CountCard(Cards, Name)
    local Wanted, Count = Normalize(Name), 0

    for Card, Number in pairs(Cards) do
        if string.find(Normalize(Card), Wanted, 1, true) then
            Count += Number
        end
    end

    return Count
end

return {
    Name = "DungeonRoute",
    Dependencies = {"Config", "Settings", "DungeonWaypoints", "DungeonTargets", "SafeMove"},
    Core = Core,

    Start = function(Context)
        local Config = Context.Config
        local Settings = Context.Settings
        local DungeonWaypoints = Context.DungeonWaypoints
        local DungeonTargets = Context.DungeonTargets
        local SafeMove = Context.SafeMove
        local Player = Context.Player
        local Lifetime = Context.Lifetime
        local TargetCore = DungeonTargets.Core

        local Data = Settings.Data
        local DungeonRoute = { Name = "DungeonRoute", Core = Core, S = {} }
        local S = DungeonRoute.S

        local function Log(Text)
            print("[Route] " .. Text)
        end

        local function Mode()
            return Data.DungeonMode or "easy"
        end

        local function Build()
            --// Box steps always: skipped while COLLECT BOXES is off, so
            --// switching it mid-run does not start the route over.
            return Core.BuildRoute(Mode(), true, Config.DUNGEON_ROUTE_WAYPOINTS)
        end

        local function WitchCards()
            return Core.CountCard(Data.Cards, Config.DUNGEON_CARD_NAME)
        end

        --// The route can run: every waypoint it uses is set.
        function DungeonRoute.IsActive()
            local Needed = Core.MaxWaypoint(Build())
            local Has = DungeonWaypoints.Count()
            local Ready = Has >= Needed

            if not Ready and S.MissingLogged ~= Has then
                S.MissingLogged = Has
                Log(string.format("Only %d waypoints set, the route needs %d: looking for rooms instead", Has, Needed))
            end

            return Ready
        end

        local function StartStep(Index)
            S.Index = Index
            S.Arrived, S.ArrivedAt, S.QuietSince = false, nil, nil
            S.SawMajor, S.Blocked = false, 0
            S.PillarFound, S.Rush = false, false

            local Step = S.Route[Index]

            if Step then
                Log(string.format("Step %d/%d: %s (waypoint %d)", Index, #S.Route, Step.Label, Step.Waypoint))
            end
        end

        --// A new run: the route from its first step.
        function DungeonRoute.Reset()
            S.Route = Build()
            S.CardBase = WitchCards()
            S.CardCheckSince, S.GotCard, S.Leaving = nil, false, false
            S.Respawned, S.Return = false, nil
            Log(string.format("Mode %s: %d steps", Mode(), #S.Route))
            StartStep(1)
        end

        --// Card farm got the card: stop after the boss, not Replay.
        function DungeonRoute.StopAtEnd()
            return Mode() == "card" and S.GotCard == true
        end

        local function Advance(Why)
            local Step = S.Route[S.Index]
            Log(string.format("%s done%s", Step and Step.Label or "?", Why and (": " .. Why) or ""))

            if Step and Step.Kind == "miniboss" and Mode() == "card" then
                S.CardCheckSince = os.clock()
                Log("Looking for the " .. Config.DUNGEON_CARD_NAME .. " card")
            end

            StartStep(S.Index + 1)
        end

        --// Card farm, right after the miniboss: true while it still waits.
        local function CheckCard(Driver)
            if not S.CardCheckSince then
                return false
            end

            if WitchCards() > S.CardBase then
                Log("Got the " .. Config.DUNGEON_CARD_NAME .. " card: finishing this run, then stopping")
                S.CardCheckSince, S.GotCard = nil, true
                return false
            end

            if os.clock() - S.CardCheckSince < Config.DUNGEON_CARD_WAIT then
                Driver.Wait("LOOKING FOR THE " .. string.upper(Config.DUNGEON_CARD_NAME) .. " CARD")
                return true
            end

            Log("No " .. Config.DUNGEON_CARD_NAME .. " card: leaving to enter again")
            S.CardCheckSince, S.Leaving = nil, true
            return false
        end

        --// What the step fights: anything near its waypoint or close and in
        --// sight, and at the miniboss's and boss's steps the bosses
        --// wherever they are (a big room).
        local function Near(Targets, Point, Kind)
            local List = {}
            local Rush = S.Rush and not S.Arrived

            for _, Target in ipairs(Targets) do
                local Gap = (Vector3.new(Target.X, Target.Y, Target.Z) - Point).Magnitude

                if not Target.Skipped and Core.IsStepTarget(Kind, Target.Kind, Gap, Target.Visible, Config, Rush) then
                    table.insert(List, Target)
                end
            end

            return List
        end

        --// Standing pillars within Radius of Point, skipped or not.
        local function PillarsNear(Targets, Point, Radius)
            local Count = 0

            for _, Target in ipairs(Targets) do
                if Target.Kind == "pillar"
                    and (Vector3.new(Target.X, Target.Y, Target.Z) - Point).Magnitude <= Radius then
                    Count += 1
                end
            end

            return Count
        end

        --// Once per pillar step: the pillars the scan sees, to tell a
        --// pillar too far from its waypoint from one not found at all.
        local function LogPillars(Step, Targets, Point)
            if S.PillarsLogged == S.Index then
                return
            end

            S.PillarsLogged = S.Index
            local Lines = {}

            for _, Target in ipairs(Targets) do
                if Target.Kind == "pillar" then
                    local Gap = (Vector3.new(Target.X, Target.Y, Target.Z) - Point).Magnitude
                    table.insert(Lines, string.format("%s %d studs%s", Target.Entry.Model:GetFullName(), math.floor(Gap),
                        Target.Skipped and " (skipped for now)" or ""))
                end
            end

            Log(string.format("%s: pillars from WP %d: %s", Step.Label, Step.Waypoint,
                #Lines > 0 and table.concat(Lines, "; ") or "none in the scan (check DUNGEON_PILLAR_NAMES)"))
        end

        local function FlyToWaypoint(Driver, Step, Point)
            local Result, Why = Driver.FlyTo(Point, Step.Label .. " (WP " .. Step.Waypoint .. ")")

            if Result == "arrived" then
                S.Arrived, S.ArrivedAt = true, os.clock()
                S.QuietSince = S.QuietSince or os.clock()
                Log("At waypoint " .. Step.Waypoint)
            elseif Result == "blocked" and Why ~= "no character" then
                S.Blocked += 1

                if S.Blocked >= Config.DUNGEON_ROUTE_BLOCKED_SKIP then
                    Advance("waypoint " .. Step.Waypoint .. " unreachable (" .. tostring(Why) .. "), skipped")
                end
            end
        end

        --// At the first pillar's waypoint: true once the pillars were given
        --// up on and the route jumped to the miniboss.
        local function SkipPillars(Step, Targets, Point)
            if not Step.FirstPillar or S.PillarFound then
                return false
            end

            if PillarsNear(Targets, Point, Config.DUNGEON_ROUTE_PILLAR_CHECK_RADIUS) > 0 then
                S.PillarFound = true
                return false
            end

            if not Core.NoPillars(false, S.Arrived, S.ArrivedAt and os.clock() - S.ArrivedAt or 0, Config) then
                return false
            end

            local Miniboss = Core.MinibossAfter(S.Route, S.Index)

            if not Miniboss then
                return false
            end

            LogPillars(Step, Targets, Point)
            Log(string.format("No pillar within %d studs of WP %d: straight to the miniboss",
                Config.DUNGEON_ROUTE_PILLAR_CHECK_RADIUS, Step.Waypoint))
            StartStep(Miniboss)
            S.Rush = true
            return true
        end

        local function BoxStep(Driver, Step, Point, Position)
            local Box = DungeonTargets.FindLoot(Point, Driver.CanTryPrompt, Config.DUNGEON_ROUTE_BOX_RADIUS)

            if Box then
                return Driver.UsePrompt(Box, Position, "COLLECTING " .. Step.Label)
            end

            if os.clock() - S.ArrivedAt < Config.DUNGEON_ROUTE_BOX_WAIT then
                return Driver.Wait("LOOKING FOR " .. Step.Label)
            end

            Advance("no box left there")
        end

        --// One step of the route. Driver: AutoDungeon's Fight, UsePrompt,
        --// OpenDoor, FlyTo, Wait, Leave, CanTryPrompt, CurrentModel, PillarId.
        --// Died: back along the route's waypoints to the step we were on.
        Lifetime.Connect(Player.CharacterAdded, function()
            if Data.Dungeon then
                S.Respawned = true
            end
        end)

        local function PlanReturn(Position)
            local Points = {}

            for Index = 1, DungeonWaypoints.Count() do
                local Waypoint = DungeonWaypoints.Get(Index)
                Points[Index] = { X = Waypoint.Position.X, Y = Waypoint.Position.Y, Z = Waypoint.Position.Z }
            end

            S.Return = Core.ReturnPath(S.Route, S.Index, Points, { X = Position.X, Y = Position.Y, Z = Position.Z })
            local Step = S.Route[S.Index]
            Log(string.format("Died: back to %s via waypoints %s", Step and Step.Label or "the route",
                table.concat(S.Return, ", ")))
        end

        --// True while flying back after dying.
        local function Return(Driver)
            local Waypoint = S.Return and S.Return[1] and DungeonWaypoints.Get(S.Return[1])

            if not Waypoint then
                if S.Return then
                    S.Return = nil
                    --// The step starts over from its waypoint.
                    S.Arrived, S.ArrivedAt, S.QuietSince, S.Blocked = false, nil, nil, 0
                end

                return false
            end

            local Result = Driver.FlyTo(Waypoint.Position, "GOING BACK (WP " .. Waypoint.Index .. ")")

            if Result == "arrived" then
                table.remove(S.Return, 1)
            end

            return true
        end

        function DungeonRoute.Step(Driver, Position, Targets, Hazards)
            if S.Leaving then
                return Driver.Leave()
            end

            if S.Respawned then
                S.Respawned = false
                PlanReturn(Position)
            end

            if Return(Driver) then
                return
            end

            if CheckCard(Driver) or S.Leaving then
                return
            end

            local Step = S.Route[S.Index]

            if not Step then
                return Driver.Wait("ROUTE DONE")
            end

            local Waypoint = DungeonWaypoints.Get(Step.Waypoint)

            if not Waypoint then
                return Advance("waypoint " .. Step.Waypoint .. " is not set, skipped")
            end

            if Step.Kind == "box" and not Data.DungeonLoot then
                return Advance("collect boxes is off")
            end

            local Point = Waypoint.Position

            if SkipPillars(Step, Targets, Point) then
                return
            end

            local Close = Near(Targets, Point, Step.Kind)

            for _, Target in ipairs(Close) do
                S.SawMajor = S.SawMajor or Target.Kind == "major"
            end

            local Picked = TargetCore.Pick(Close, { X = Position.X, Y = Position.Y, Z = Position.Z },
                Driver.CurrentModel(), Config, Driver.PillarId())

            if Picked then
                S.QuietSince = nil
                return Driver.Fight(Picked.Entry, Position, Hazards)
            end

            S.QuietSince = S.QuietSince or os.clock()

            --// The boss door is on the way to the boss's waypoint.
            local Door = Step.Kind == "boss" and DungeonTargets.FindDoor()

            if Door then
                return Driver.OpenDoor(Door, Position)
            end

            if not S.Arrived then
                return FlyToWaypoint(Driver, Step, Point)
            end

            if Step.Kind == "box" then
                return BoxStep(Driver, Step, Point, Position)
            end

            local PillarsLeft = 0

            if Step.Kind == "pillar" then
                LogPillars(Step, Targets, Point)
                PillarsLeft = PillarsNear(Targets, Point, Config.DUNGEON_ROUTE_PILLAR_RADIUS)
            end

            local Done = Core.IsStepDone(Step.Kind, {
                Arrived = S.Arrived,
                NearCount = #Close,
                Quiet = os.clock() - S.QuietSince,
                Waited = os.clock() - S.ArrivedAt,
                SawMajor = S.SawMajor,
                PillarsLeft = PillarsLeft,
            }, Config)

            if Done then
                return Advance(PillarsLeft > 0 and "pillar still standing after " .. Config.DUNGEON_ROUTE_PILLAR_WAIT .. "s, moving on" or nil)
            end

            --// Stay on the waypoint while waiting for what spawns there.
            SafeMove.StepToward(Point, Config.DUNGEON_ROOM_ARRIVE)
            Driver.Wait("WAITING AT " .. Step.Label)
        end

        DungeonRoute.Reset()
        return DungeonRoute
    end,
}

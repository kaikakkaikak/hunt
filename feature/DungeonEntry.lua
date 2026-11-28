-- DungeonEntry gets in and out of the dungeon the way a player does:
--
-- Enter (outside, on a normal server): walk (ZoneWalk) to the gate's
-- waypoint (Config.DUNGEON_ROUTE_WAYPOINTS.GATE), use the gate keeper's
-- prompt, then send what the game's ENTER button sends:
--   Remotes.DungeonAction:FireServer("selectEnter", DUNGEON_ENTER_ID, difficulty)
-- (difficulty from the mode, Config.DUNGEON_DIFFICULTY). The game counts
-- down and teleports us to a dungeon server; the script is queued to run
-- again there (AutoHunt:QueueReload) with the same settings.
--
-- Leave (inside): press the button with one of DUNGEON_LEAVE_TEXTS, then a
-- confirm button if one shows. The game sends us back to a normal server,
-- where Enter takes over again.
return {
    Name = "DungeonEntry",
    Dependencies = {"Config", "Settings", "DungeonWaypoints", "ZoneWalk", "GuiClick", "GameAuto", "AutoHunt"},

    Start = function(Context)
        local Config = Context.Config
        local Settings = Context.Settings
        local DungeonWaypoints = Context.DungeonWaypoints
        local ZoneWalk = Context.ZoneWalk
        local GuiClick = Context.GuiClick
        local GameAuto = Context.GameAuto
        local AutoHunt = Context.AutoHunt
        local Player = Context.Player
        local Lifetime = Context.Lifetime

        local ReplicatedStorage = game:GetService("ReplicatedStorage")

        --// Waits around the prompt and the select window.
        local SELECT_WAIT = 6
        local POLL = 0.25
        local RETRY_WAIT = 3
        local CONFIRM_WAIT = 3

        local Data = Settings.Data
        local DungeonEntry = { Name = "DungeonEntry" }
        local S = { LeaveLogged = false, LastLeave = -math.huge, Teleporting = false, TeleportSince = nil }
        local TeleportService = game:GetService("TeleportService")

        local function Log(Text)
            print("[Entry] " .. Text)
        end

        local function Remote(Name)
            local Folder = ReplicatedStorage:FindFirstChild(Config.DUNGEON_REMOTES)
            return Folder and Folder:FindFirstChild(Name)
        end

        --// What the server says about the dungeon (dungeonselect, ready,
        --// countdown, teleporting or an error), in the log.
        local Watched = setmetatable({}, { __mode = "k" })

        local function WatchPrompts()
            local Prompts = Remote(Config.DUNGEON_PROMPT_REMOTE)

            if not Prompts or Watched[Prompts] or not Prompts:IsA("RemoteEvent") then
                return
            end

            Watched[Prompts] = true
            Lifetime.Connect(Prompts.OnClientEvent, function(Kind, ...)
                S.LastServer, S.LastServerAt = tostring(Kind), os.clock()
                local Extra = select("#", ...) > 0 and type((...)) ~= "table" and (" " .. tostring((...))) or ""
                Log("Server: " .. tostring(Kind) .. Extra)
            end)
        end

        local function SetTeleporting(Teleporting)
            if Teleporting and not S.Teleporting then
                S.TeleportSince = os.clock()
            end

            S.Teleporting = Teleporting
        end

        Lifetime.Connect(Player.OnTeleport, function(State)
            Log("Teleport " .. tostring(State))
            SetTeleporting(State ~= Enum.TeleportState.Failed)
        end)

        --// A failed teleport often only shows here, not in OnTeleport.
        Lifetime.Connect(TeleportService.TeleportInitFailed, function(Who, Result, Message)
            if Who == Player then
                Log("Teleport failed: " .. tostring(Result) .. " " .. tostring(Message))
                SetTeleporting(false)
            end
        end)

        --// Teleporting for longer than TELEPORT_TIMEOUT: it is not coming.
        local function TeleportStalled()
            if S.Teleporting and os.clock() - S.TeleportSince >= Config.TELEPORT_TIMEOUT then
                Log("No teleport after " .. Config.TELEPORT_TIMEOUT .. "s: trying again")
                SetTeleporting(false)
                return true
            end

            return false
        end

        --// In a dungeon server: never try to enter from there.
        function DungeonEntry.InDungeonPlace()
            return game.PlaceId == Config.DUNGEON_PLACE_ID
        end

        local function GetRoot()
            local Character = Player.Character
            return Character and Character:FindFirstChild("HumanoidRootPart")
        end

        --// The gate keeper's prompt within DUNGEON_GATE_RADIUS of us, or nil.
        local function FindGatePrompt(Position)
            local Best, BestGap = nil, math.huge

            for _, Prompt in ipairs(workspace:GetDescendants()) do
                if Prompt:IsA("ProximityPrompt") and Prompt.Enabled and Prompt:FindFirstAncestor(Config.DUNGEON_GATE_NAME) then
                    local Part = Prompt.Parent
                    local Place = Part and Part:IsA("BasePart") and Part.Position
                    local Gap = Place and (Place - Position).Magnitude

                    if Gap and Gap <= Config.DUNGEON_GATE_RADIUS and Gap < BestGap then
                        Best, BestGap = Prompt, Gap
                    end
                end
            end

            return Best
        end

        local function FirePrompt(Prompt)
            if type(fireproximityprompt) == "function" and pcall(fireproximityprompt, Prompt) then
                return "fireproximityprompt"
            end

            local Ok = pcall(function()
                Prompt:InputHoldBegin()
                task.wait(Prompt.HoldDuration + 0.1)
                Prompt:InputHoldEnd()
            end)

            return Ok and "hold" or nil
        end

        local function WaitFor(Check, Seconds)
            local Deadline = os.clock() + Seconds

            while Lifetime.Alive and os.clock() < Deadline do
                if Check() then
                    return true
                end

                task.wait(POLL)
            end

            return Check()
        end

        --// One try at entering from outside. SetStatus shows where it is;
        --// IsActive says whether to go on. Yields (walk, countdown).
        function DungeonEntry.Enter(SetStatus, IsActive)
            WatchPrompts()

            local Gate = DungeonWaypoints.Get(Config.DUNGEON_ROUTE_WAYPOINTS.GATE)

            if not Gate then
                SetStatus("SET WAYPOINT " .. Config.DUNGEON_ROUTE_WAYPOINTS.GATE .. " AT THE DUNGEON GATE")
                return task.wait(RETRY_WAIT)
            end

            SetStatus("WALKING TO THE DUNGEON GATE")
            local Arrived, Why, Kind = ZoneWalk.WalkToPoint(Gate.Position, "the dungeon gate")

            if not Arrived then
                Log("Walk to the gate: " .. tostring(Why))

                --// The game's auto walked us off: switch it off and retry.
                if Kind == "hijacked" then
                    GameAuto:Disable()
                end

                return task.wait(1)
            end

            local Root = GetRoot()
            local Prompt = Root and FindGatePrompt(Root.Position)

            if not Prompt then
                SetStatus("NO GATE PROMPT NEAR WAYPOINT " .. Config.DUNGEON_ROUTE_WAYPOINTS.GATE)
                Log("No " .. Config.DUNGEON_GATE_NAME .. " prompt within " .. Config.DUNGEON_GATE_RADIUS .. " studs")
                return task.wait(RETRY_WAIT)
            end

            SetStatus("TALKING TO THE GATE")
            S.LastServer = nil
            Log("Gate prompt " .. Prompt:GetFullName() .. " via " .. tostring(FirePrompt(Prompt)))

            if not WaitFor(function() return S.LastServer == "dungeonselect" end, SELECT_WAIT) then
                Log("The gate did not answer: trying again")
                return task.wait(1)
            end

            local Enter = Remote(Config.DUNGEON_ENTER_REMOTE)

            if not (Enter and Enter:IsA("RemoteEvent")) then
                SetStatus("NO " .. Config.DUNGEON_ENTER_REMOTE .. " REMOTE")
                return task.wait(RETRY_WAIT)
            end

            if not IsActive() then
                return
            end

            local Difficulty = Config.DUNGEON_DIFFICULTY[Data.DungeonMode] or "easy"

            --// Queued before, so the dungeon server runs the script too.
            if not AutoHunt:QueueReload() then
                Context.NotifyAction("AUTO DUNGEON", "queue_on_teleport unavailable: run the script again in the dungeon", 8)
            end

            Log(string.format("Entering %s (%s)", Config.DUNGEON_ENTER_ID, Difficulty))
            Enter:FireServer("selectEnter", Config.DUNGEON_ENTER_ID, Difficulty)
            SetStatus("ENTERING THE DUNGEON (" .. Difficulty .. ")")

            if not WaitFor(function() return S.Teleporting or not IsActive() end, Config.DUNGEON_ENTER_TIMEOUT) then
                Log("No teleport after " .. Config.DUNGEON_ENTER_TIMEOUT .. "s (last from the server: " .. tostring(S.LastServer) .. "): trying again")
            end

            --// Teleporting: wait here for it, the script ends with it.
            WaitFor(function() return not S.Teleporting end, Config.TELEPORT_TIMEOUT)
            SetTeleporting(false)
        end

        ------------------------------------------------------------------------
        --// Leaving
        ------------------------------------------------------------------------

        local function TextsOf(Button)
            local Texts = { Button.Name }

            if Button:IsA("TextButton") then
                table.insert(Texts, Button.Text)
            end

            for _, Child in ipairs(Button:GetDescendants()) do
                if Child:IsA("TextLabel") then
                    table.insert(Texts, Child.Text)
                end
            end

            return Texts
        end

        local function HasText(Button, Wanted)
            for _, Text in ipairs(TextsOf(Button)) do
                local Lower = string.lower(Text)

                for _, Word in ipairs(Wanted) do
                    if Lower == Word or string.find(Lower, Word, 1, true) then
                        return true
                    end
                end
            end

            return false
        end

        --// The first button on screen with one of Wanted, leaving out Skip.
        local function FindButton(Wanted, Skip)
            local PlayerGui = Player:FindFirstChildOfClass("PlayerGui")

            for _, Gui in ipairs(PlayerGui and PlayerGui:GetDescendants() or {}) do
                if Gui:IsA("GuiButton") and Gui ~= Skip and GuiClick.IsOnScreen(Gui) and HasText(Gui, Wanted) then
                    return Gui
                end
            end

            return nil
        end

        --// Every button on screen and its texts, once, to see what Leave is.
        local function LogButtons()
            local PlayerGui = Player:FindFirstChildOfClass("PlayerGui")

            for _, Gui in ipairs(PlayerGui and PlayerGui:GetDescendants() or {}) do
                if Gui:IsA("GuiButton") and GuiClick.IsOnScreen(Gui) then
                    Log("  button " .. Gui:GetFullName() .. "  " .. table.concat(TextsOf(Gui), " | "))
                end
            end
        end

        --// Presses Leave Dungeon (and its confirm), every DUNGEON_LEAVE_RETRY
        --// seconds until the teleport. SetStatus shows where it is.
        function DungeonEntry.Leave(SetStatus)
            TeleportStalled()

            if S.Teleporting then
                SetStatus("LEAVING (TELEPORTING)")
                return task.wait(POLL)
            end

            if os.clock() - S.LastLeave < Config.DUNGEON_LEAVE_RETRY then
                return task.wait(POLL)
            end

            S.LastLeave = os.clock()
            local Button = FindButton(Config.DUNGEON_LEAVE_TEXTS)

            if not Button then
                SetStatus("NO LEAVE DUNGEON BUTTON")

                if not S.LeaveLogged then
                    S.LeaveLogged = true
                    Log("No button with " .. table.concat(Config.DUNGEON_LEAVE_TEXTS, " / ") .. " on screen. Buttons:")
                    LogButtons()
                end

                return
            end

            --// Found again: if it goes missing after this press, the
            --// buttons are listed again.
            S.LeaveLogged = false
            S.LeavePresses = (S.LeavePresses or 0) + 1

            --// The game's auto off before leaving: left on, it fights and
            --// walks the character off on the next server, away from the gate.
            if GameAuto:ReadState() == true then
                GameAuto:ForceOff()
            else
                GameAuto:Disable()
            end

            Log("Game auto switched off before leaving")
            AutoHunt:QueueReload()
            SetStatus("PRESSING LEAVE DUNGEON (try " .. S.LeavePresses .. ")")
            Log("Leave: " .. Button:GetFullName() .. " via " .. tostring(GuiClick.Click(Button)))

            local Confirm
            WaitFor(function()
                Confirm = FindButton(Config.DUNGEON_LEAVE_CONFIRM_TEXTS, Button)
                return Confirm ~= nil or S.Teleporting
            end, CONFIRM_WAIT)

            if Confirm and not S.Teleporting then
                Log("Confirm: " .. Confirm:GetFullName() .. " via " .. tostring(GuiClick.Click(Confirm)))
            end
        end

        return DungeonEntry
    end,
}

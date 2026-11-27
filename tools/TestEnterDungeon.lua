-- Tests entering a dungeon from where you stand, on its own (no AutoHunt):
--   1. fires the nearest ProximityPrompt within RADIUS (the gate keeper),
--      or touches the nearest touch pad when there is no prompt;
--   2. waits for the dungeon select window (SELECT_GUI) and lists every
--      button in it, with its texts and how many handlers each signal has;
--   3. presses its Enter button one way at a time (PRESS_METHODS), stopping
--      once the game sends something to the server, the window closes or
--      we teleport;
--   4. logs what the server sends on REMOTES and, where the executor has
--      hookmetamethod, what the game sends (FireServer / InvokeServer):
--      the call to copy so the bot can enter by itself.
--
-- MANUAL = true: nothing is pressed; choose and press Enter yourself, and
-- the game's call is logged.
--
-- Stand next to the dungeon gate, run it, then send the lines starting
-- with [TestEnter].
local RADIUS = 25
local WATCH_SECONDS = 30
local MANUAL = false
local SELECT_GUI = "HuntDungeonSelect"
local ENTER_TEXT = "enter"
local SELECT_WAIT = 10
local PRESS_SETTLE = 2
local REMOTES = { DungeonPrompt = true, DungeonAction = true }
local MAX_DEPTH = 4
local POLL = 0.25

local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")

local Player = Players.LocalPlayer
local Character = Player.Character or Player.CharacterAdded:Wait()
local Root = Character:WaitForChild("HumanoidRootPart")
local PlayerGui = Player:WaitForChild("PlayerGui")

local function Log(Line)
    print("[TestEnter] " .. Line)
end

local function Show(Value, Depth)
    Depth = Depth or 0

    if typeof(Value) == "Instance" then
        return "<" .. Value.ClassName .. " " .. Value:GetFullName() .. ">"
    end

    if type(Value) == "string" then
        return string.format("%q", Value)
    end

    if type(Value) ~= "table" then
        return typeof(Value) .. "(" .. tostring(Value) .. ")"
    end

    if Depth >= MAX_DEPTH then
        return "{...}"
    end

    local Parts = {}

    for Key, Item in pairs(Value) do
        table.insert(Parts, tostring(Key) .. "=" .. Show(Item, Depth + 1))
    end

    return "{" .. table.concat(Parts, ", ") .. "}"
end

local function ShowArgs(Args)
    local Parts = {}

    for Index = 1, Args.n do
        table.insert(Parts, Show(Args[Index]))
    end

    return "(" .. table.concat(Parts, ", ") .. ")"
end

------------------------------------------------------------------------
--// Listening first, so nothing sent right away is missed
------------------------------------------------------------------------

local Connections = {}
local Active = true
local ClientCalls = 0
local Teleported = false

for _, Object in ipairs(game:GetDescendants()) do
    if REMOTES[Object.Name] and (Object:IsA("RemoteEvent") or Object:IsA("UnreliableRemoteEvent")) then
        Log("Listening on " .. Object:GetFullName())
        table.insert(Connections, Object.OnClientEvent:Connect(function(...)
            Log("SERVER -> " .. Object.Name .. ShowArgs(table.pack(...)))
        end))
    end
end

table.insert(Connections, Player.OnTeleport:Connect(function(State, PlaceId)
    Teleported = true
    Log(string.format("Teleport %s to PlaceId=%s", tostring(State), tostring(PlaceId)))
end))

--// What the game itself sends. The hook stays for the session (it cannot
--// be removed safely) but does nothing once Active is false. A C closure
--// where the executor can make one, every check inside pcall, so the
--// game's own calls cannot fail through it.
if type(hookmetamethod) == "function" and type(getnamecallmethod) == "function" then
    local Wrap = type(newcclosure) == "function" and newcclosure or function(Fn)
        return Fn
    end
    local Original
    Original = hookmetamethod(game, "__namecall", Wrap(function(Self, ...)
        local Method = getnamecallmethod()

        if Active and (Method == "FireServer" or Method == "InvokeServer") then
            local Args = table.pack(...)
            pcall(function()
                if typeof(Self) == "Instance" and REMOTES[Self.Name] then
                    ClientCalls += 1
                    Log("CLIENT -> " .. Self.Name .. ":" .. Method .. ShowArgs(Args))
                end
            end)
        end

        return Original(Self, ...)
    end))
    Log("Logging what the game sends too")
else
    Log("No hookmetamethod: only what the server sends is logged")
end

------------------------------------------------------------------------
--// The gate
------------------------------------------------------------------------

local function PositionOf(Object)
    if Object:IsA("BasePart") then
        return Object.Position
    end

    if Object:IsA("Attachment") then
        return Object.WorldPosition
    end

    if Object:IsA("Model") then
        return Object:GetPivot().Position
    end

    return nil
end

--// Things matching Test within RADIUS, nearest first, as { Object, Distance }.
local function FindNear(Test)
    local Found = {}

    for _, Object in ipairs(workspace:GetDescendants()) do
        if Test(Object) then
            local Position = Object.Parent and PositionOf(Object.Parent)
            local Distance = Position and (Position - Root.Position).Magnitude

            if Distance and Distance <= RADIUS then
                table.insert(Found, { Object = Object, Distance = Distance })
            end
        end
    end

    table.sort(Found, function(A, B)
        return A.Distance < B.Distance
    end)

    return Found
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

    return Ok and "InputHold" or "nothing (failed)"
end

local function OpenGate()
    local Prompts = FindNear(function(Object)
        return Object:IsA("ProximityPrompt") and Object.Enabled
    end)

    if Prompts[1] then
        local Prompt = Prompts[1].Object
        Log(string.format("Firing %s (%q, %.1f studs) with %s",
            Prompt:GetFullName(), Prompt.ObjectText, Prompts[1].Distance, FirePrompt(Prompt)))
        return
    end

    local Pads = FindNear(function(Object)
        return Object:IsA("TouchTransmitter") and not Object:IsDescendantOf(Character)
    end)

    if Pads[1] and type(firetouchinterest) == "function" then
        local Part = Pads[1].Object.Parent
        firetouchinterest(Root, Part, 0)
        task.wait(0.1)
        firetouchinterest(Root, Part, 1)
        Log("No prompt: touched " .. Part:GetFullName())
    else
        Log("Nothing to fire near you: stand closer or raise RADIUS")
    end
end

------------------------------------------------------------------------
--// The select window
------------------------------------------------------------------------

local function IsOnScreen(Gui)
    local Node = Gui

    while Node do
        if Node:IsA("GuiObject") and not Node.Visible then
            return false
        end

        if Node:IsA("LayerCollector") then
            return Node.Enabled
        end

        Node = Node.Parent
    end

    return false
end

local function TextsOf(Button)
    local Texts = {}

    if Button:IsA("TextButton") and Button.Text ~= "" then
        table.insert(Texts, Button.Text)
    end

    for _, Child in ipairs(Button:GetDescendants()) do
        if Child:IsA("TextLabel") and Child.Text ~= "" then
            table.insert(Texts, Child.Text)
        end
    end

    return Texts
end

local function HandlerCount(Signal)
    if type(getconnections) ~= "function" then
        return "?"
    end

    local Ok, List = pcall(getconnections, Signal)
    return Ok and type(List) == "table" and tostring(#List) or "?"
end

local function WaitForWindow()
    local Deadline = os.clock() + SELECT_WAIT

    repeat
        local Gui = PlayerGui:FindFirstChild(SELECT_GUI)

        if Gui and Gui:IsA("LayerCollector") and Gui.Enabled then
            return Gui
        end

        task.wait(POLL)
    until os.clock() > Deadline

    return nil
end

--// Lists the window's buttons; returns its Enter button, or nil.
local function ListButtons(Window)
    local Enter

    for _, Gui in ipairs(Window:GetDescendants()) do
        if Gui:IsA("GuiButton") and IsOnScreen(Gui) then
            local Texts = TextsOf(Gui)
            Log(string.format("  button %s  texts=%s  click=%s activated=%s down=%s",
                Gui:GetFullName(), Show(Texts),
                HandlerCount(Gui.MouseButton1Click), HandlerCount(Gui.Activated), HandlerCount(Gui.MouseButton1Down)))

            local Name = string.lower(Gui.Name)
            local First = string.lower(Texts[1] or "")

            if not Enter and (Name == ENTER_TEXT or First == ENTER_TEXT) then
                Enter = Gui
            end
        end
    end

    return Enter
end

------------------------------------------------------------------------
--// Pressing Enter, one way at a time
------------------------------------------------------------------------

local function FireHandlers(Signal)
    if type(getconnections) ~= "function" then
        return false
    end

    local Ok, List = pcall(getconnections, Signal)

    if not Ok or type(List) ~= "table" or #List == 0 then
        return false
    end

    for _, Connection in ipairs(List) do
        task.spawn(pcall, Connection.Fire, Connection)
    end

    return true
end

local function FireSignal(Signal)
    return type(firesignal) == "function" and (pcall(firesignal, Signal))
end

local function Tap(Button)
    local VirtualInputManager = game:GetService("VirtualInputManager")
    local Center = Button.AbsolutePosition + Button.AbsoluteSize / 2
    local ScreenGui = Button:FindFirstAncestorWhichIsA("ScreenGui")

    if not (ScreenGui and ScreenGui.IgnoreGuiInset) then
        Center += GuiService:GetGuiInset()
    end

    return (pcall(function()
        VirtualInputManager:SendMouseButtonEvent(Center.X, Center.Y, 0, true, game, 0)
        task.wait(0.05)
        VirtualInputManager:SendMouseButtonEvent(Center.X, Center.Y, 0, false, game, 0)
    end))
end

local PRESS_METHODS = {
    { "getconnections MouseButton1Click", function(B) return FireHandlers(B.MouseButton1Click) end },
    { "getconnections Activated", function(B) return FireHandlers(B.Activated) end },
    { "getconnections MouseButton1Down", function(B) return FireHandlers(B.MouseButton1Down) end },
    { "firesignal MouseButton1Click", function(B) return FireSignal(B.MouseButton1Click) end },
    { "VirtualInputManager tap", Tap },
}

local function PressEnter(Enter, Window)
    for _, Method in ipairs(PRESS_METHODS) do
        local Name, Press = Method[1], Method[2]
        local CallsBefore = ClientCalls

        if not Press(Enter) then
            Log("  " .. Name .. ": not available")
        else
            task.wait(PRESS_SETTLE)

            local Worked = Teleported or ClientCalls > CallsBefore or not Window.Enabled or not IsOnScreen(Enter)
            Log("  " .. Name .. ": " .. (Worked and "WORKED" or "no effect"))

            if Worked then
                return
            end
        end
    end

    Log("No way of pressing Enter worked: run with MANUAL = true and press it yourself")
end

------------------------------------------------------------------------
--// Run
------------------------------------------------------------------------

OpenGate()

local Window = WaitForWindow()

if not Window then
    Log("The " .. SELECT_GUI .. " window did not open within " .. SELECT_WAIT .. "s")
else
    Log("Window open: " .. Window:GetFullName())
    task.wait(0.5)
    local Enter = ListButtons(Window)

    if MANUAL then
        Log("MANUAL: choose a dungeon and press Enter yourself")
    elseif Enter then
        Log("Pressing " .. Enter:GetFullName())
        PressEnter(Enter, Window)
    else
        Log("No Enter button found in the window")
    end
end

local Deadline = os.clock() + WATCH_SECONDS

while os.clock() < Deadline and not Teleported do
    task.wait(POLL)
end

Active = false

for _, Connection in ipairs(Connections) do
    Connection:Disconnect()
end

Log(Teleported and "Done: teleported" or "Done (no teleport means it did not enter)")

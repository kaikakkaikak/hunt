-- Tests entering a dungeon from where you stand, on its own (no AutoHunt):
--   1. lists every ProximityPrompt within RADIUS, nearest first, and fires
--      the nearest (fireproximityprompt, else the prompt's own hold);
--   2. no prompt near: touches the nearest part with a TouchInterest
--      (firetouchinterest), in case the entrance is a pad you walk on;
--   3. then for WATCH_SECONDS logs what the server sends on the dungeon
--      remotes, and each button that shows with one of CONFIRM_TEXTS
--      (AUTO_CONFIRM: presses it too), and the teleport if it happens.
--
-- Stand next to the dungeon entrance, run it, then send the console lines
-- starting with [TestEnter].
local RADIUS = 25
local WATCH_SECONDS = 30
local AUTO_CONFIRM = true
local REMOTES = { DungeonPrompt = true, DungeonAction = true }
local CONFIRM_TEXTS = { "enter", "start", "confirm", "yes", "join", "play", "go", "ok" }
local POLL = 0.25

local Players = game:GetService("Players")
local VirtualInputManager = game:GetService("VirtualInputManager")

local Player = Players.LocalPlayer
local Character = Player.Character or Player.CharacterAdded:Wait()
local Root = Character:WaitForChild("HumanoidRootPart")

local function Log(Line)
    print("[TestEnter] " .. Line)
end

local function Show(Value)
    if typeof(Value) == "Instance" then
        return "<" .. Value.ClassName .. " " .. Value:GetFullName() .. ">"
    end

    if type(Value) == "table" then
        local Parts = {}

        for Key, Item in pairs(Value) do
            table.insert(Parts, tostring(Key) .. "=" .. Show(Item))
        end

        return "{" .. table.concat(Parts, ", ") .. "}"
    end

    return typeof(Value) .. "(" .. tostring(Value) .. ")"
end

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
local function FindNear(Test, Where)
    local Found = {}

    for _, Object in ipairs(Where:GetDescendants()) do
        if Test(Object) then
            local Position = Object.Parent and PositionOf(Object.Parent) or PositionOf(Object)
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

------------------------------------------------------------------------
--// Listening first, so nothing the server sends right away is missed
------------------------------------------------------------------------

local Connections = {}

for _, Object in ipairs(game:GetDescendants()) do
    if REMOTES[Object.Name] and (Object:IsA("RemoteEvent") or Object:IsA("UnreliableRemoteEvent")) then
        Log("Listening on " .. Object:GetFullName())
        table.insert(Connections, Object.OnClientEvent:Connect(function(...)
            local Parts = {}

            for Index = 1, select("#", ...) do
                table.insert(Parts, Show((select(Index, ...))))
            end

            Log(string.format("SERVER -> %s(%s)", Object.Name, table.concat(Parts, ", ")))
        end))
    end
end

table.insert(Connections, Player.OnTeleport:Connect(function(State, PlaceId)
    Log(string.format("Teleport %s to PlaceId=%s", tostring(State), tostring(PlaceId)))
end))

------------------------------------------------------------------------
--// Firing
------------------------------------------------------------------------

local function FirePrompt(Prompt)
    if type(fireproximityprompt) == "function" and pcall(fireproximityprompt, Prompt) then
        return "fireproximityprompt"
    end

    local Ok = pcall(function()
        Prompt:InputHoldBegin()
        task.wait(Prompt.HoldDuration + 0.1)
        Prompt:InputHoldEnd()
    end)

    return Ok and "InputHold" or nil
end

local function Touch(Part)
    if type(firetouchinterest) ~= "function" then
        return nil
    end

    local Ok = pcall(function()
        firetouchinterest(Root, Part, 0)
        task.wait(0.1)
        firetouchinterest(Root, Part, 1)
    end)

    return Ok and "firetouchinterest" or nil
end

local Prompts = FindNear(function(Object)
    return Object:IsA("ProximityPrompt") and Object.Enabled
end, workspace)

Log(string.format("%d prompt(s) within %d studs", #Prompts, RADIUS))

for _, Entry in ipairs(Prompts) do
    local Prompt = Entry.Object
    Log(string.format("  %.1f  %s  action=%q object=%q hold=%.1fs",
        Entry.Distance, Prompt:GetFullName(), Prompt.ActionText, Prompt.ObjectText, Prompt.HoldDuration))
end

if Prompts[1] then
    local Prompt = Prompts[1].Object
    Log("Firing " .. Prompt:GetFullName() .. " with " .. tostring(FirePrompt(Prompt) or "nothing (failed)"))
else
    local Pads = FindNear(function(Object)
        return Object:IsA("TouchTransmitter") and not Object:IsDescendantOf(Character)
    end, workspace)

    if Pads[1] then
        local Part = Pads[1].Object.Parent
        Log(string.format("No prompt: touching %s (%.1f studs) with %s",
            Part:GetFullName(), Pads[1].Distance, tostring(Touch(Part) or "nothing (no firetouchinterest)")))
    else
        Log("Nothing to fire near you: stand closer or raise RADIUS")
    end
end

------------------------------------------------------------------------
--// Watching for the confirm window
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

local function ConfirmText(Button)
    local Texts = { Button.Name }

    if Button:IsA("TextButton") then
        table.insert(Texts, Button.Text)
    end

    for _, Child in ipairs(Button:GetDescendants()) do
        if Child:IsA("TextLabel") then
            table.insert(Texts, Child.Text)
        end
    end

    for _, Text in ipairs(Texts) do
        local Lower = string.lower(Text)

        for _, Wanted in ipairs(CONFIRM_TEXTS) do
            if Lower == Wanted or string.find(Lower, "%f[%a]" .. Wanted .. "%f[%A]") then
                return Text
            end
        end
    end

    return nil
end

local function Press(Button)
    if type(firesignal) == "function" and pcall(firesignal, Button.Activated) then
        return "firesignal"
    end

    local Center = Button.AbsolutePosition + Button.AbsoluteSize / 2
    local Ok = pcall(function()
        VirtualInputManager:SendMouseButtonEvent(Center.X, Center.Y, 0, true, game, 0)
        task.wait(0.05)
        VirtualInputManager:SendMouseButtonEvent(Center.X, Center.Y, 0, false, game, 0)
    end)

    return Ok and "VirtualInputManager" or nil
end

--// Buttons already on screen before firing are not the confirm window.
local PlayerGui = Player:WaitForChild("PlayerGui")
local Seen = {}

for _, Gui in ipairs(PlayerGui:GetDescendants()) do
    if Gui:IsA("GuiButton") and IsOnScreen(Gui) then
        Seen[Gui] = true
    end
end

local Deadline = os.clock() + WATCH_SECONDS

while os.clock() < Deadline do
    for _, Gui in ipairs(PlayerGui:GetDescendants()) do
        if Gui:IsA("GuiButton") and not Seen[Gui] and IsOnScreen(Gui) then
            Seen[Gui] = true
            local Text = ConfirmText(Gui)

            if Text then
                Log(string.format("Button showed: %s  text=%q", Gui:GetFullName(), Text))

                if AUTO_CONFIRM then
                    Log("  pressed with " .. tostring(Press(Gui) or "nothing (failed)"))
                end
            end
        end
    end

    task.wait(POLL)
end

for _, Connection in ipairs(Connections) do
    Connection:Disconnect()
end

Log("Done (no teleport means it did not enter)")

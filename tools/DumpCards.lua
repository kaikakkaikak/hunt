-- Prints how the game says a card was got, for the card tag feature: run it,
-- then kill / open what drops cards within WATCH_SECONDS and send the output.
-- It watches every way the news could come:
--   GUI     new text on screen (PlayerGui), a new ScreenGui or one shown;
--   CHAT    every chat message (TextChatService and the old chat);
--   PLAYER  anything added or changed under the Player (Backpack, data
--           folders, values, attributes);
--   REMOTE  every RemoteEvent the server fires to us (the first few of
--           each, then only those that mention a keyword).
-- Lines that mention a KEYWORDS word start with "!!".
local WATCH_SECONDS = 180
local KEYWORDS = { "card", "การ์ด" }
--// Each remote prints its first this many calls, then only keyword ones.
local REMOTE_FIRST = 3
local MAX_TEXT = 200

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local Player = Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")

local Connections = {}
local Started = os.clock()

local function Connect(Signal, Callback)
    local Ok, Connection = pcall(function()
        return Signal:Connect(Callback)
    end)

    if Ok then
        table.insert(Connections, Connection)
    end
end

local function HasKeyword(Text)
    local Lower = string.lower(tostring(Text))

    for _, Word in ipairs(KEYWORDS) do
        if string.find(Lower, string.lower(Word), 1, true) then
            return true
        end
    end

    return false
end

local function Short(Text)
    Text = tostring(Text)
    return #Text > MAX_TEXT and string.sub(Text, 1, MAX_TEXT) .. "..." or Text
end

local function Log(Kind, Text)
    local Mark = HasKeyword(Text) and "!! " or "   "
    print(string.format("%s[%6.1fs] %-6s %s", Mark, os.clock() - Started, Kind, Short(Text)))
end

--// A remote's arguments as text, two tables deep.
local function Describe(Value, Depth)
    Depth = Depth or 0

    if type(Value) == "table" then
        if Depth >= 2 then
            return "{...}"
        end

        local Parts = {}

        for Key, Item in pairs(Value) do
            table.insert(Parts, tostring(Key) .. "=" .. Describe(Item, Depth + 1))

            if #Parts >= 12 then
                table.insert(Parts, "...")
                break
            end
        end

        return "{" .. table.concat(Parts, ", ") .. "}"
    end

    if typeof(Value) == "Instance" then
        return Value.ClassName .. ":" .. Value:GetFullName()
    end

    return typeof(Value) == "string" and string.format("%q", Value) or tostring(Value)
end

print("==== DumpCards: watching " .. WATCH_SECONDS .. "s, go get a card ====")

------------------------------------------------------------------------
--// GUI
------------------------------------------------------------------------

local function IsText(Object)
    return Object:IsA("TextLabel") or Object:IsA("TextButton") or Object:IsA("TextBox")
end

local function WatchText(Object)
    Connect(Object:GetPropertyChangedSignal("Text"), function()
        if Object.Text ~= "" and Object:IsDescendantOf(PlayerGui) then
            Log("GUI", Object.Text .. "   <" .. Object:GetFullName() .. ">")
        end
    end)
end

for _, Object in ipairs(PlayerGui:GetDescendants()) do
    if IsText(Object) then
        WatchText(Object)
    elseif Object:IsA("ScreenGui") then
        Connect(Object:GetPropertyChangedSignal("Enabled"), function()
            if Object.Enabled then
                Log("GUI", "shown ScreenGui <" .. Object:GetFullName() .. ">")
            end
        end)
    end
end

Connect(PlayerGui.DescendantAdded, function(Object)
    if Object:IsA("ScreenGui") then
        Log("GUI", "new ScreenGui <" .. Object:GetFullName() .. ">")
    elseif IsText(Object) then
        WatchText(Object)

        --// Text is often set right after the label is added.
        task.defer(function()
            if Object.Text ~= "" then
                Log("GUI", Object.Text .. "   <" .. Object:GetFullName() .. ">")
            end
        end)
    elseif Object:IsA("ImageLabel") and HasKeyword(Object.Name) then
        Log("GUI", "new image <" .. Object:GetFullName() .. ">")
    end
end)

------------------------------------------------------------------------
--// Chat
------------------------------------------------------------------------

Connect(TextChatService.MessageReceived, function(Message)
    local From = Message.TextSource and Message.TextSource.Name or "system"
    Log("CHAT", From .. ": " .. Message.Text)
end)

------------------------------------------------------------------------
--// Player (Backpack, data folders, values, attributes)
------------------------------------------------------------------------

local function WatchValue(Object)
    if Object:IsA("ValueBase") then
        Connect(Object.Changed, function(Value)
            Log("PLAYER", Object:GetFullName() .. " = " .. tostring(Value))
        end)
    end

    Connect(Object.AttributeChanged, function(Name)
        Log("PLAYER", Object:GetFullName() .. " @" .. Name .. " = " .. tostring(Object:GetAttribute(Name)))
    end)
end

for _, Object in ipairs(Player:GetDescendants()) do
    if not Object:IsDescendantOf(PlayerGui) then
        WatchValue(Object)
    end
end

WatchValue(Player)

Connect(Player.DescendantAdded, function(Object)
    if Object:IsDescendantOf(PlayerGui) then
        return
    end

    Log("PLAYER", "added " .. Object.ClassName .. " <" .. Object:GetFullName() .. ">")
    WatchValue(Object)
end)

------------------------------------------------------------------------
--// Remotes the server fires to us
------------------------------------------------------------------------

local Calls = {}

local function WatchRemote(Remote)
    if not (Remote:IsA("RemoteEvent") or Remote:IsA("UnreliableRemoteEvent")) then
        return
    end

    Connect(Remote.OnClientEvent, function(...)
        local Name = Remote:GetFullName()
        Calls[Name] = (Calls[Name] or 0) + 1

        local Text = Name .. " (" .. Describe({ ... }) .. ")"

        if Calls[Name] <= REMOTE_FIRST or HasKeyword(Text) then
            Log("REMOTE", Text)
        end
    end)
end

for _, Object in ipairs(ReplicatedStorage:GetDescendants()) do
    WatchRemote(Object)
end

Connect(ReplicatedStorage.DescendantAdded, WatchRemote)

------------------------------------------------------------------------

task.delay(WATCH_SECONDS, function()
    for _, Connection in ipairs(Connections) do
        Connection:Disconnect()
    end

    print("==== DumpCards: done. Remote calls seen: ====")

    for Name, Count in pairs(Calls) do
        print(string.format("   %4d  %s", Count, Name))
    end
end)

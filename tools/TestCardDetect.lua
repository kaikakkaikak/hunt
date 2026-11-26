-- Tests CardTag's way of finding cards, on its own (no AutoHunt, nothing
-- stopped or counted): the big popup outside, and the dungeon's line
-- "Cards dropped for <player> · <card>" (LINE_MARKER):
--   1. right away: every label with MARKER in PlayerGui, shown or hidden.
--      A hidden one is the popup waiting to be used: found = it will work;
--   2. then for WATCH_SECONDS: each time the popup shows, the card read
--      from it, the same way CardTag reads it.
local MARKER = "dropped by"
local LINE_MARKER = "dropped for"
local WATCH_SECONDS = 600
local MAX_LEVELS = 6
local POLL = 0.25

local Player = game:GetService("Players").LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")

local function Clean(Text)
    local Plain = string.gsub(tostring(Text), "<[^>]->", "")
    Plain = string.gsub(Plain, "%s+", " ")
    return (string.match(Plain, "^%s*(.-)%s*$"))
end

local function IsMarker(Text)
    return string.find(string.lower(Clean(Text)), MARKER, 1, true) ~= nil
end

local function IsStat(Text)
    return string.find(Clean(Text), "%+%s*%d") ~= nil
end

local function IsText(Object)
    return Object:IsA("TextLabel") or Object:IsA("TextButton") or Object:IsA("TextBox")
end

local function IsShown(Object)
    local Node = Object

    while Node and Node ~= PlayerGui do
        if Node:IsA("LayerCollector") then
            return Node.Enabled
        end

        if Node:IsA("GuiObject") and not Node.Visible then
            return false
        end

        Node = Node.Parent
    end

    return false
end

--// Texts under Frame, top to bottom (OnlyShown: the visible ones).
local function TextsIn(Frame, OnlyShown)
    local Found = {}

    for _, Object in ipairs(Frame:GetDescendants()) do
        if IsText(Object) and Object.Text ~= "" and (not OnlyShown or IsShown(Object)) then
            table.insert(Found, Object)
        end
    end

    table.sort(Found, function(A, B)
        if A.AbsolutePosition.Y ~= B.AbsolutePosition.Y then
            return A.AbsolutePosition.Y < B.AbsolutePosition.Y
        end

        return A.AbsolutePosition.X < B.AbsolutePosition.X
    end)

    local Texts = {}

    for _, Label in ipairs(Found) do
        table.insert(Texts, Label.Text)
    end

    return Texts
end

local function ReadCard(Texts)
    local Skip = { [string.lower(Player.Name)] = true, [string.lower(Player.DisplayName)] = true }

    for _, Text in ipairs(Texts) do
        local Plain = Clean(Text)

        if string.find(Plain, "%a") and not Skip[string.lower(Plain)] and not IsMarker(Plain) and not IsStat(Plain) then
            return Plain
        end
    end

    return nil
end

--// "Cards dropped for <player> · <card>" -> player, card.
local function ReadLine(Text)
    local Plain = Clean(Text)
    local _, Finish = string.find(string.lower(Plain), LINE_MARKER, 1, true)

    if not Finish then
        return nil
    end

    local Rest = Clean(string.sub(Plain, Finish + 1))

    for _, Separator in ipairs({ "·", "•", " | ", " - ", ": " }) do
        local At = string.find(Rest, Separator, 1, true)

        if At then
            return Clean(string.sub(Rest, 1, At - 1)), Clean(string.sub(Rest, At + #Separator))
        end
    end

    return string.match(Rest, "^(%S+)%s+(.+)$")
end

local function FindPopup(Marker, OnlyShown)
    local Node = Marker.Parent

    for _ = 1, MAX_LEVELS do
        if not Node or Node == PlayerGui or Node:IsA("LayerCollector") then
            return nil
        end

        local Texts = TextsIn(Node, OnlyShown)
        local Card = ReadCard(Texts)

        if Card then
            return Node, Card, Texts
        end

        Node = Node.Parent
    end

    return nil
end

------------------------------------------------------------------------
--// 1. Right away
------------------------------------------------------------------------

print("==== TestCardDetect ====")
local Markers = 0

for _, Object in ipairs(PlayerGui:GetDescendants()) do
    if IsText(Object) and IsMarker(Object.Text) then
        Markers += 1
        local Frame, Card, Texts = FindPopup(Object, false)

        print(string.format("FOUND marker %q  shown=%s  <%s>", Object.Text, tostring(IsShown(Object)), Object:GetFullName()))

        if Frame then
            print("   popup <" .. Frame:GetFullName() .. ">  card read now: " .. tostring(Card))
            print("   texts: " .. table.concat(Texts, " | "))
        else
            print("   no card name around it yet (may be filled in when it shows)")
        end
    end
end

if Markers == 0 then
    print("No '" .. MARKER .. "' text in PlayerGui yet: it may be made only when a card drops (watching), or be an image")
end

------------------------------------------------------------------------
--// 2. Watch
------------------------------------------------------------------------

print("Watching " .. WATCH_SECONDS .. "s for the popup...")

local Seen = {}
local Deadline = os.clock() + WATCH_SECONDS

while os.clock() < Deadline do
    for _, Object in ipairs(PlayerGui:GetDescendants()) do
        if IsText(Object) and string.find(string.lower(Object.Text), LINE_MARKER, 1, true) and IsShown(Object) and Seen[Object] ~= Object.Text then
            Seen[Object] = Object.Text
            local Owner, Card = ReadLine(Object.Text)
            local Mine = Owner and (string.lower(Owner) == string.lower(Player.Name) or string.lower(Owner) == string.lower(Player.DisplayName))

            print(string.format("LINE %q  <%s>", Object.Text, Object:GetFullName()))
            print(string.format("   player=%s  card=%s  ours=%s", tostring(Owner), tostring(Card), tostring(Mine)))

            if Card and Mine then
                pcall(function()
                    game:GetService("StarterGui"):SetCore("SendNotification", { Title = "CARD DETECTED", Text = Card, Duration = 8 })
                end)
            end
        elseif IsText(Object) and IsMarker(Object.Text) and IsShown(Object) then
            local Frame, Card, Texts = FindPopup(Object, true)
            local Signature = Frame and table.concat(Texts, "\n")

            if Frame and Seen[Frame] ~= Signature then
                Seen[Frame] = Signature
                print("DETECTED card: " .. Card)
                print("   texts: " .. table.concat(Texts, " | "))
                pcall(function()
                    game:GetService("StarterGui"):SetCore("SendNotification", { Title = "CARD DETECTED", Text = Card, Duration = 8 })
                end)
            elseif not Frame and not Seen[Object] then
                Seen[Object] = true
                print("Marker shown but no card name read: <" .. Object:GetFullName() .. ">")
            end
        end
    end

    for Frame in pairs(Seen) do
        if typeof(Frame) == "Instance" and (not Frame.Parent or not IsShown(Frame)) then
            Seen[Frame] = nil
        end
    end

    task.wait(POLL)
end

print("==== TestCardDetect: done ====")

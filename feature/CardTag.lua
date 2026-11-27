-- CardTag notices the cards we get, from what the game shows:
--   * outside: a popup (only our own cards pop up), the card's name on top,
--     "DROPPED BY" and our name, then stat lines like "ATK +25 - MATK +25";
--   * in the dungeon: a line "Cards dropped for <player> · <card> Card",
--     which may name another player (only ours count).
-- A card's name is kept without a trailing " Card", so both count as one.
-- Cards the line names for other players are tagged too (who got what, how
-- many), for this server only: kept in memory, gone after a hop.
-- For each card of ours it:
--   * counts it, per card, kept across hops like the kills;
--   * shows a notification;
--   * with Stop On Card, stops the hunt / dungeon and any hop under way, so
--     we stay in the server with it.
--
-- Both are found by their text, wherever they are in PlayerGui: from a
-- label with Config.CARD_DROP_WORD ("dropped") up to the frame whose text,
-- joined into lines (the game may draw a word per label), has a card line
-- (Config.CARD_LINE_MARKER, "dropped for") or a popup (CARD_POPUP_MARKER,
-- "dropped by"). What is read is printed, and so is a "dropped" read as no
-- card, to see why.

--// Pure helpers, tested in tests/run.luau.
local Core = {}

--// Text without rich text tags, trimmed, spaces collapsed.
function Core.CleanText(Text)
    local Plain = string.gsub(tostring(Text), "<[^>]->", "")
    Plain = string.gsub(Plain, "%s+", " ")
    return (string.match(Plain, "^%s*(.-)%s*$"))
end

function Core.IsMarker(Text, Marker)
    return string.find(string.lower(Core.CleanText(Text)), string.lower(Marker), 1, true) ~= nil
end

--// A stat line: "ATK +25 - MATK +25", "Attack Speed +8%".
function Core.IsStat(Text)
    return string.find(Core.CleanText(Text), "%+%s*%d") ~= nil
end

--// The card named by a popup's texts, top to bottom: the top text that is
--// not the marker, a stat line or one of Names (players). nil when there is
--// no marker in them or no such text.
function Core.ReadPopup(Texts, Names, Marker)
    local HasMarker = false

    for _, Text in ipairs(Texts) do
        HasMarker = HasMarker or Core.IsMarker(Text, Marker)
    end

    if not HasMarker then
        return nil
    end

    local Skip = {}

    for _, Name in ipairs(Names) do
        Skip[string.lower(Name)] = true
    end

    for _, Text in ipairs(Texts) do
        local Clean = Core.CleanText(Text)

        if string.find(Clean, "%a")
            and not Skip[string.lower(Clean)]
            and not Core.IsMarker(Clean, Marker)
            and not Core.IsStat(Clean)
        then
            return Clean
        end
    end

    return nil
end

--// A card's name without a trailing " Card" ("Spiked Stone Golem Card").
function Core.CardName(Text)
    local Clean = Core.CleanText(Text)
    return (string.gsub(Clean, "%s+[Cc][Aa][Rr][Dd]$", ""))
end

--// Separators between the player and the card on the dungeon line.
local LINE_SEPARATORS = { "·", "•", " | ", " - ", ": " }

--// Reads "Cards dropped for <player> · <card>": Owner, Card, or nil when
--// Text is not such a line.
function Core.ReadDropLine(Text, Marker)
    local Clean = Core.CleanText(Text)
    local _, Finish = string.find(string.lower(Clean), string.lower(Marker), 1, true)

    if not Finish then
        return nil
    end

    local Rest = Core.CleanText(string.sub(Clean, Finish + 1))

    for _, Separator in ipairs(LINE_SEPARATORS) do
        local At = string.find(Rest, Separator, 1, true)

        if At then
            local Owner = Core.CleanText(string.sub(Rest, 1, At - 1))
            local Card = Core.CardName(string.sub(Rest, At + #Separator))

            if Owner ~= "" and string.find(Card, "%a") then
                return Owner, Card
            end

            return nil
        end
    end

    --// No separator: a player name has no spaces, the card is the rest.
    local Owner, Card = string.match(Rest, "^(%S+)%s+(.+)$")

    if Owner and string.find(Card, "%a") then
        return Owner, Core.CardName(Card)
    end

    return nil
end

--// Owner is one of Names (case-insensitive).
function Core.IsOwner(Owner, Names)
    for _, Name in ipairs(Names) do
        if string.lower(Owner) == string.lower(Name) then
            return true
        end
    end

    return false
end

--// Others' cards ({ Owner, Card, Count } in the order first seen) with
--// one more for Owner's Card, as a new list.
function Core.AddOther(Others, Owner, Card)
    local Copy = {}
    local Found = false

    for _, Entry in ipairs(Others) do
        if Entry.Owner == Owner and Entry.Card == Card then
            Found = true
            table.insert(Copy, { Owner = Owner, Card = Card, Count = Entry.Count + 1 })
        else
            table.insert(Copy, Entry)
        end
    end

    if not Found then
        table.insert(Copy, { Owner = Owner, Card = Card, Count = 1 })
    end

    return Copy
end

--// Text items ({ Text, X, Y, Width, Height } on screen) as lines, top to
--// bottom: items whose middles are level join left to right, split where
--// the gap between two is wide (another text on the same row).
function Core.GroupLines(Items)
    local Sorted = table.clone(Items)

    table.sort(Sorted, function(A, B)
        return A.Y + A.Height / 2 < B.Y + B.Height / 2
    end)

    local Rows = {}

    for _, Item in ipairs(Sorted) do
        local Middle = Item.Y + Item.Height / 2
        local Row = Rows[#Rows]

        if Row and math.abs(Middle - Row.Middle) <= math.max(4, math.min(Item.Height, Row.Height) / 2) then
            table.insert(Row.Items, Item)
        else
            table.insert(Rows, { Middle = Middle, Height = Item.Height, Items = { Item } })
        end
    end

    local Lines = {}

    for _, Row in ipairs(Rows) do
        table.sort(Row.Items, function(A, B)
            return A.X < B.X
        end)

        local Words, Right = {}, nil

        for _, Item in ipairs(Row.Items) do
            if Right and Item.X - Right > math.max(30, Item.Height * 2) then
                table.insert(Lines, table.concat(Words, " "))
                Words = {}
            end

            table.insert(Words, Core.CleanText(Item.Text))
            Right = math.max(Right or 0, Item.X + Item.Width)
        end

        table.insert(Lines, table.concat(Words, " "))
    end

    return Lines
end

--// Counts (card -> count) with one more for Card, as a new table.
function Core.AddCard(Cards, Card)
    local Copy = table.clone(Cards)
    Copy[Card] = (Copy[Card] or 0) + 1
    return Copy
end

return {
    Name = "CardTag",
    Dependencies = {"Config", "Settings", "ServerHop", "AutoHunt", "AutoDungeon"},
    Core = Core,

    Start = function(Context)
        local Config = Context.Config
        local Settings = Context.Settings
        local ServerHop = Context.ServerHop
        local AutoHunt = Context.AutoHunt
        local AutoDungeon = Context.AutoDungeon
        local Lifetime = Context.Lifetime
        local Player = Context.Player

        local POLL = 0.25
        --// How far up from a "dropped" label the card's frame may be.
        local MAX_LEVELS = 6

        local Data = Settings.Data
        local PlayerGui = Player:WaitForChild("PlayerGui")

        local CardTag = {
            Name = "CardTag",
            Core = Core,
            --// Others' cards this server: { Owner, Card, Count }. Not saved.
            Others = {},
            --// Goes up on every change to Others, for the UI.
            OthersVersion = 0,
        }

        --// Every text label (its text may be set later) -> true.
        local Labels = setmetatable({}, { __mode = "k" })
        --// Frame -> { [line or popup] = true } read there last time, so each
        --// card is counted once while it stays on screen.
        local Seen = setmetatable({}, { __mode = "k" })
        --// Label -> its text, once a "dropped" that could not be read was
        --// printed for it.
        local Unread = setmetatable({}, { __mode = "k" })

        local function IsText(Object)
            return Object:IsA("TextLabel") or Object:IsA("TextButton") or Object:IsA("TextBox")
        end

        --// On screen: every GuiObject up to the ScreenGui visible, and the
        --// ScreenGui enabled.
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

        --// The visible text under Frame as lines, top to bottom: labels
        --// side by side (one per word, say) are joined into one.
        local function LinesIn(Frame)
            local Items = {}

            for _, Object in ipairs(Frame:GetDescendants()) do
                if IsText(Object) and Object.Text ~= "" and IsShown(Object) then
                    table.insert(Items, {
                        Text = Object.Text,
                        X = Object.AbsolutePosition.X,
                        Y = Object.AbsolutePosition.Y,
                        Width = Object.AbsoluteSize.X,
                        Height = Object.AbsoluteSize.Y,
                    })
                end
            end

            return Core.GroupLines(Items)
        end

        local function Stop(Card)
            local Stopped = false

            if Data.Running then
                AutoHunt:SetRunning(false)
                Stopped = true
            end

            --// Card farm decides itself: on to the boss, then stop.
            if Data.Dungeon and Data.DungeonMode ~= "card" then
                AutoDungeon:SetRunning(false)
                Stopped = true
            end

            if ServerHop:IsBusy() then
                ServerHop:CancelTeleport()
                Stopped = true
            end

            if Stopped then
                print("[Card] Stopped farming: got " .. Card)
            end
        end

        local function OnCard(Card)
            Data.Cards = Core.AddCard(Data.Cards, Card)
            Data.LastCard = Card
            Settings:Save()

            print(string.format("[Card] GOT %s (%d so far)", Card, Data.Cards[Card]))
            Context.NotifyAction("CARD: " .. Card, Data.StopOnCard and "Farming stopped" or "Counted", 15)

            if Data.StopOnCard then
                Stop(Card)
            end
        end

        --// False for the first look: what is on screen when the script
        --// starts (an old line in a drop feed) is remembered, not counted.
        local Primed = false

        local function OnLine(Line, Owner, Card)
            print("[Card] Line: " .. Line)

            if not Primed then
                print(string.format("[Card] Already on screen: %s dropped for %s", Card, Owner))
            elseif Core.IsOwner(Owner, { Player.Name, Player.DisplayName }) then
                OnCard(Card)
            else
                CardTag.Others = Core.AddOther(CardTag.Others, Owner, Card)
                CardTag.OthersVersion += 1
                print(string.format("[Card] %s got %s", Owner, Card))
            end
        end

        --// What Frame shows: { [key] = handler } for every card line and a
        --// card popup in it (nil when none), and its lines.
        local function ReadFrame(Frame)
            local Lines = LinesIn(Frame)
            local Found = {}

            for _, Line in ipairs(Lines) do
                local Owner, Card = Core.ReadDropLine(Line, Config.CARD_LINE_MARKER)

                if Card then
                    Found["line:" .. Line] = function()
                        OnLine(Line, Owner, Card)
                    end
                end
            end

            local Card = Core.ReadPopup(Lines, { Player.Name, Player.DisplayName }, Config.CARD_POPUP_MARKER)

            if Card then
                Found["popup:" .. table.concat(Lines, "\n")] = function()
                    print("[Card] Popup: " .. table.concat(Lines, " | "))

                    if Primed then
                        OnCard(Core.CardName(Card))
                    end
                end
            end

            return next(Found) and Found or nil, Lines
        end

        --// From Label up: the first frame with a card line or popup in it.
        --// Each card there is handled once while it stays on screen.
        local function CheckAround(Label)
            local Node = Label.Parent
            local Lines

            for _ = 1, MAX_LEVELS do
                if not Node or Node == PlayerGui or Node:IsA("LayerCollector") then
                    break
                end

                local Found
                Found, Lines = ReadFrame(Node)

                if Found then
                    local Before = Seen[Node] or {}
                    local Now = {}

                    for Key, Handle in pairs(Found) do
                        Now[Key] = true

                        if not Before[Key] then
                            Handle()
                        end
                    end

                    Seen[Node] = Now
                    Unread[Label] = nil
                    return
                end

                Node = Node.Parent
            end

            --// Printed once per text, to see what the game shows instead.
            if Unread[Label] ~= Label.Text then
                Unread[Label] = Label.Text
                print(string.format("[Card] Saw %q but read no card <%s>", Core.CleanText(Label.Text), Label:GetFullName()))
                print("[Card]    around it: " .. table.concat(Lines or {}, " | "))
            end
        end

        local function Check()
            for Label in pairs(Labels) do
                if not Label:IsDescendantOf(PlayerGui) then
                    Labels[Label] = nil
                elseif Core.IsMarker(Label.Text, Config.CARD_DROP_WORD) and IsShown(Label) then
                    CheckAround(Label)
                end
            end

            Primed = true

            --// A card no longer shown may show again.
            for Frame in pairs(Seen) do
                if not Frame:IsDescendantOf(PlayerGui) or not IsShown(Frame) then
                    Seen[Frame] = nil
                end
            end
        end

        local function Track(Object)
            if IsText(Object) then
                Labels[Object] = true
            end
        end

        for _, Object in ipairs(PlayerGui:GetDescendants()) do
            Track(Object)
        end

        Lifetime.Connect(PlayerGui.DescendantAdded, Track)

        function CardTag.GetTotal()
            local Total = 0

            for _, Count in pairs(Data.Cards) do
                Total += Count
            end

            return Total
        end

        task.spawn(function()
            while Lifetime.Alive do
                local Ok, Error = pcall(Check)

                if not Ok then
                    warn("[Card] Check failed:", Error)
                end

                task.wait(POLL)
            end
        end)

        return CardTag
    end,
}

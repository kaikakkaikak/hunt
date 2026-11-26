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
-- Both are found by their text, wherever they are in PlayerGui: a label
-- with Config.CARD_POPUP_MARKER ("dropped by") and the frame around it that
-- also has the card's name; or a label with Config.CARD_LINE_MARKER
-- ("dropped for"), read with the labels beside it. What is read is printed,
-- to check the reading when it gets something wrong.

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
        --// How far up from the marker label the popup's frame may be.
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
        --// Popup frame -> its texts when last read, so each card is counted
        --// once while the popup stays up.
        local Seen = setmetatable({}, { __mode = "k" })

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

        --// The visible texts under Frame, top to bottom.
        local function TextsIn(Frame)
            local Found = {}

            for _, Object in ipairs(Frame:GetDescendants()) do
                if IsText(Object) and Object.Text ~= "" and IsShown(Object) then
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

        --// The smallest frame around Marker with a card name in it.
        --// Frame, Card, Texts; nil when there is none.
        local function FindPopup(Marker)
            local Names = { Player.Name, Player.DisplayName }
            local Node = Marker.Parent

            for _ = 1, MAX_LEVELS do
                if not Node or Node == PlayerGui or Node:IsA("LayerCollector") then
                    return nil
                end

                local Texts = TextsIn(Node)
                local Card = Core.ReadPopup(Texts, Names, Config.CARD_POPUP_MARKER)

                if Card then
                    return Node, Core.CardName(Card), Texts
                end

                Node = Node.Parent
            end

            return nil
        end

        local function Stop(Card)
            local Stopped = false

            if Data.Running then
                AutoHunt:SetRunning(false)
                Stopped = true
            end

            if Data.Dungeon then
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

        --// The dungeon line: Label's text, or its text with the labels
        --// beside it (left to right) when the card is in a label of its own.
        local function LineAround(Label)
            local Parent = Label.Parent
            local Beside = {}

            for _, Object in ipairs(Parent and Parent:GetChildren() or {}) do
                if IsText(Object) and Object.Text ~= "" and IsShown(Object) then
                    table.insert(Beside, Object)
                end
            end

            table.sort(Beside, function(A, B)
                return A.AbsolutePosition.X < B.AbsolutePosition.X
            end)

            local Texts = {}

            for _, Object in ipairs(Beside) do
                table.insert(Texts, Core.CleanText(Object.Text))
            end

            return #Texts > 0 and table.concat(Texts, " ") or Label.Text
        end

        --// False for the first look: what is on screen when the script
        --// starts (an old line in a drop feed) is remembered, not counted.
        local Primed = false

        local function CheckLine(Label)
            local Text = LineAround(Label)

            if Seen[Label] == Text then
                return
            end

            Seen[Label] = Text

            local Owner, Card = Core.ReadDropLine(Label.Text, Config.CARD_LINE_MARKER)

            if not Card then
                Owner, Card = Core.ReadDropLine(Text, Config.CARD_LINE_MARKER)
            end

            if not Card then
                print("[Card] Line not read: " .. Core.CleanText(Text))
                return
            end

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

        local function Check()
            for Label in pairs(Labels) do
                if not Label:IsDescendantOf(PlayerGui) then
                    Labels[Label] = nil
                elseif Core.IsMarker(Label.Text, Config.CARD_LINE_MARKER) and IsShown(Label) then
                    CheckLine(Label)
                elseif Core.IsMarker(Label.Text, Config.CARD_POPUP_MARKER) and IsShown(Label) then
                    local Frame, Card, Texts = FindPopup(Label)
                    local Signature = Frame and table.concat(Texts, "\n")

                    if Frame and Seen[Frame] ~= Signature then
                        Seen[Frame] = Signature
                        print("[Card] Popup: " .. table.concat(Texts, " | "))

                        if Primed then
                            OnCard(Card)
                        end
                    end
                end
            end

            Primed = true

            --// A popup or line no longer shown may show the same card again.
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

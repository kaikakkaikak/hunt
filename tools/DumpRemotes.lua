-- Logs the game's bot / dungeon remotes: where each one is, what the server
-- sends on it (OnClientEvent) and, when the executor has hookmetamethod, what
-- the game's own scripts send (FireServer / InvokeServer) with every argument.
-- Run it, then by hand: press the game's auto button on and off, the buff
-- button, enter a dungeon and answer its prompt. Send the whole output.
-- Run it again to stop the old copy's logging.
local NAMES = { "BotState", "BotAutoState", "BotAutoBuff", "DungeonAction", "DungeonPrompt" }
local MAX_DEPTH = 4

local Env = (getgenv and getgenv()) or _G

if Env.__DumpRemotesStop then
    Env.__DumpRemotesStop()
end

local Wanted = {}

for _, Name in ipairs(NAMES) do
    Wanted[Name] = true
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
        table.insert(Parts, "[" .. Show(Key, Depth + 1) .. "]=" .. Show(Item, Depth + 1))
    end

    return "{" .. table.concat(Parts, ", ") .. "}"
end

local function ShowArgs(...)
    local Count = select("#", ...)
    local Parts = {}

    for Index = 1, Count do
        table.insert(Parts, Show((select(Index, ...))))
    end

    return "(" .. table.concat(Parts, ", ") .. ")"
end

local Connections = {}
local Running = true

print("[DumpRemotes] ---- remotes found ----")

for _, Object in ipairs(game:GetDescendants()) do
    if Wanted[Object.Name] and (Object:IsA("RemoteEvent") or Object:IsA("RemoteFunction") or Object:IsA("UnreliableRemoteEvent")) then
        print(string.format("[DumpRemotes] %s  %s", Object.ClassName, Object:GetFullName()))

        if Object:IsA("RemoteEvent") or Object:IsA("UnreliableRemoteEvent") then
            table.insert(Connections, Object.OnClientEvent:Connect(function(...)
                print(string.format("[DumpRemotes] %.2f  SERVER -> %s%s", os.clock(), Object.Name, ShowArgs(...)))
            end))
        end
    end
end

if hookmetamethod and getnamecallmethod then
    local Original
    Original = hookmetamethod(game, "__namecall", function(Self, ...)
        if Running and typeof(Self) == "Instance" and Wanted[Self.Name] then
            local Method = getnamecallmethod()

            if Method == "FireServer" or Method == "InvokeServer" then
                print(string.format("[DumpRemotes] %.2f  CLIENT -> %s:%s%s", os.clock(), Self.Name, Method, ShowArgs(...)))
            end
        end

        return Original(Self, ...)
    end)
    print("[DumpRemotes] Logging the game's own FireServer / InvokeServer calls too")
else
    print("[DumpRemotes] No hookmetamethod: only what the server sends is logged")
end

Env.__DumpRemotesStop = function()
    Running = false

    for _, Connection in ipairs(Connections) do
        Connection:Disconnect()
    end

    print("[DumpRemotes] Stopped")
end

print("[DumpRemotes] ---- now press auto on/off, buff, enter a dungeon ----")

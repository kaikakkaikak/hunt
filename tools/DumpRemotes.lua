-- Logs the game's bot / dungeon remotes: where each one is, what the server
-- sends on it (OnClientEvent) and, when the executor has hookmetamethod, what
-- the game's own scripts send (FireServer / InvokeServer) with every argument.
--
-- Entering a dungeon moves to another server and clears the console, so every
-- line also goes to LOG_FILE (in the executor's workspace folder), and the
-- tool queues itself with queue_on_teleport to keep logging on the next
-- server, appending to the same file.
--
-- Run it, then by hand: press the game's auto button on and off, the buff
-- button, enter a dungeon and answer its prompt, finish or leave it. Then send
-- LOG_FILE (each run adds to it, under a header naming the server).
local NAMES = { "BotState", "BotAutoState", "BotAutoBuff", "DungeonAction", "DungeonPrompt" }
local MAX_DEPTH = 4
local FOLDER = "autoHunt"
local LOG_FILE = FOLDER .. "/remotes.log"
local LOCAL_SOURCE = FOLDER .. "/tools/DumpRemotes.lua"
local REMOTE_SOURCE = "https://raw.githubusercontent.com/kaikakkaikak/hunt/refs/heads/master/tools/DumpRemotes.lua"
--// The next server's game can take a while to build its remotes.
local FIND_WAIT = 10
local MAX_LOG_BYTES = 300000

local Env = (getgenv and getgenv()) or _G
local Resumed = Env.DumpRemotesResume == true
Env.DumpRemotesResume = nil

if Env.__DumpRemotesStop then
    Env.__DumpRemotesStop()
end

------------------------------------------------------------------------
--// The log file
------------------------------------------------------------------------

local CanWrite = type(writefile) == "function"

local function Append(Line)
    if not CanWrite then
        return
    end

    pcall(function()
        if type(appendfile) == "function" and type(isfile) == "function" and isfile(LOG_FILE) then
            appendfile(LOG_FILE, Line .. "\n")
        elseif type(readfile) == "function" and type(isfile) == "function" and isfile(LOG_FILE) then
            writefile(LOG_FILE, readfile(LOG_FILE) .. Line .. "\n")
        else
            writefile(LOG_FILE, Line .. "\n")
        end
    end)
end

local function Log(Line)
    Line = "[DumpRemotes] " .. Line
    print(Line)
    Append(Line)
end

if CanWrite then
    pcall(function()
        if type(makefolder) == "function" and type(isfolder) == "function" and not isfolder(FOLDER) then
            makefolder(FOLDER)
        end

        --// Kept across runs (AutoHunt runs this on every server too), so
        --// it is only started over once it grows past MAX_LOG_BYTES.
        if type(readfile) == "function" and type(isfile) == "function" and isfile(LOG_FILE)
            and #readfile(LOG_FILE) > MAX_LOG_BYTES then
            writefile(LOG_FILE, "")
        end
    end)
end

if not game:IsLoaded() then
    game.Loaded:Wait()
end

Log(string.rep("=", 60))
Log(string.format("Server  PlaceId=%s  JobId=%s  %s", tostring(game.PlaceId), game.JobId, Resumed and "(after teleport)" or "(started by hand)"))

if not CanWrite then
    Log("No writefile: the log is only in the console and is lost on teleport")
end

------------------------------------------------------------------------
--// Showing arguments
------------------------------------------------------------------------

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
    local Parts = {}

    for Index = 1, select("#", ...) do
        table.insert(Parts, Show((select(Index, ...))))
    end

    return "(" .. table.concat(Parts, ", ") .. ")"
end

------------------------------------------------------------------------
--// Listening
------------------------------------------------------------------------

local Connections = {}
local Watched = {}
local Running = true

local function IsRemote(Object)
    return Object:IsA("RemoteEvent") or Object:IsA("RemoteFunction") or Object:IsA("UnreliableRemoteEvent")
end

local function Watch(Object)
    if Watched[Object] or not Wanted[Object.Name] or not IsRemote(Object) then
        return
    end

    Watched[Object] = true
    Log(string.format("Found %s  %s", Object.ClassName, Object:GetFullName()))

    if not Object:IsA("RemoteFunction") then
        table.insert(Connections, Object.OnClientEvent:Connect(function(...)
            Log(string.format("%.2f  SERVER -> %s%s", os.clock(), Object.Name, ShowArgs(...)))
        end))
    end
end

for _, Object in ipairs(game:GetDescendants()) do
    Watch(Object)
end

--// Remotes the game makes later (a dungeon's, built after it loads).
table.insert(Connections, game.DescendantAdded:Connect(function(Object)
    if Running then
        Watch(Object)
    end
end))

task.delay(FIND_WAIT, function()
    for _, Name in ipairs(NAMES) do
        local Seen = false

        for Object in pairs(Watched) do
            Seen = Seen or Object.Name == Name
        end

        if not Seen and Running then
            Log("Not on this server: " .. Name)
        end
    end
end)

--// One hook per game session: it outlives a stopped copy, so it only
--// logs through whichever copy is running now (Env.__DumpRemotesLog).
Env.__DumpRemotesLog = function(Remote, Method, ...)
    Log(string.format("%.2f  CLIENT -> %s:%s%s", os.clock(), Remote.Name, Method, ShowArgs(...)))
end

if Env.__DumpRemotesHooked then
    Log("Logging the game's own FireServer / InvokeServer calls too")
elseif type(hookmetamethod) == "function" and type(getnamecallmethod) == "function" then
    --// A C closure where the executor can make one: a plain Lua function
    --// as the metamethod breaks or gets caught in some games. Nothing in
    --// it may throw outside pcall, or the game's own call fails with it.
    local Wrap = type(newcclosure) == "function" and newcclosure or function(Fn)
        return Fn
    end
    local Original
    Original = hookmetamethod(game, "__namecall", Wrap(function(Self, ...)
        local Method = getnamecallmethod()

        if Method == "FireServer" or Method == "InvokeServer" then
            local Logger = Env.__DumpRemotesLog

            if Logger then
                local Args = table.pack(...)
                pcall(function()
                    if typeof(Self) == "Instance" and Wanted[Self.Name] then
                        Logger(Self, Method, table.unpack(Args, 1, Args.n))
                    end
                end)
            end
        end

        return Original(Self, ...)
    end))
    Env.__DumpRemotesHooked = true
    Log("Logging the game's own FireServer / InvokeServer calls too")
else
    Log("No hookmetamethod: only what the server sends is logged")
end

------------------------------------------------------------------------
--// Following teleports
------------------------------------------------------------------------

local function GetQueueFunction()
    return (type(queue_on_teleport) == "function" and queue_on_teleport)
        or (type(queueonteleport) == "function" and queueonteleport)
        or (type(syn) == "table" and syn.queue_on_teleport)
        or (type(fluxus) == "table" and fluxus.queue_on_teleport)
        or nil
end

--// The next server reads this tool from the workspace folder if it is
--// there, from GitHub otherwise.
local RELOAD = string.format([[
getgenv().DumpRemotesResume = true
local Source = (isfile and isfile(%q)) and readfile(%q) or game:HttpGet(%q, true)
loadstring(Source)()
]], LOCAL_SOURCE, LOCAL_SOURCE, REMOTE_SOURCE)

local Queue = GetQueueFunction()

if Queue and pcall(Queue, RELOAD) then
    Log("Queued to keep logging after a teleport")
else
    Log("No queue_on_teleport: run this again by hand on the next server")
end

local LocalPlayer = game:GetService("Players").LocalPlayer

if LocalPlayer then
    table.insert(Connections, LocalPlayer.OnTeleport:Connect(function(State, PlaceId)
        Log(string.format("Teleport %s  to PlaceId=%s", tostring(State), tostring(PlaceId)))
    end))
end

Env.__DumpRemotesStop = function()
    Running = false
    Env.__DumpRemotesLog = nil

    for _, Connection in ipairs(Connections) do
        Connection:Disconnect()
    end

    print("[DumpRemotes] Stopped")
end

Log("Now press auto on/off, buff, enter a dungeon and answer its prompt")

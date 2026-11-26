-- RemoteLog runs tools/DumpRemotes.lua with the script, so the game's bot and
-- dungeon remotes are logged (LOG panel and autoHunt/remotes.log) without
-- running the tool by hand. Temporary: until those remotes are understood.
-- It runs on its own thread: a failure is logged and the rest goes on.
local TOOL = "tools/DumpRemotes.lua"

return {
    Name = "RemoteLog",
    Dependencies = {"Console"},

    Start = function(Context)
        local Env = Context.Lifetime.Env or ((getgenv and getgenv()) or _G)

        --// Already started on this server by its own teleport queue.
        if Env.__DumpRemotesStop then
            print("[DumpRemotes] Already running on this server")
            return { Name = "RemoteLog" }
        end

        task.spawn(function()
            local Source = Context.ReadFile and Context.ReadFile(TOOL)

            if not Source then
                warn("[DumpRemotes] Could not load " .. TOOL)
                return
            end

            local Chunk, CompileError = loadstring(Source, "@" .. TOOL)

            if not Chunk then
                warn("[DumpRemotes] Failed to compile: " .. tostring(CompileError))
                return
            end

            local Ok, RunError = xpcall(Chunk, debug.traceback)

            if not Ok then
                warn("[DumpRemotes] Failed: " .. tostring(RunError))
            end
        end)

        return { Name = "RemoteLog" }
    end,
}

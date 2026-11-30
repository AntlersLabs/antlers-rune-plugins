--!strict
-- git itself: one status read per refresh (status then the recent log), and the four actions the
-- panel offers. Everything runs in the session's folder with prompts off, so a push without
-- credentials fails instead of waiting on a terminal it doesn't have.

local machine = require("./machine")

local git = {}

local ENV = table.freeze({
    GIT_TERMINAL_PROMPT = "0",
    GIT_OPTIONAL_LOCKS = "0",
    LC_ALL = "C",
})

export type Read = { ok: true, status: machine.Status } | { ok: false, message: string }
export type Result = { ok: boolean, message: string? }

local function trim(text: string): string
    return string.match(text, "^%s*(.-)%s*$") or text
end

local function run(process: ProcessService, directory: string, args: { string }, timeout: number): ProcessOutput
    return process:RunAsync({
        program = "git",
        args = args,
        cwd = directory,
        env = ENV,
        timeout = timeout,
    })
end

local function emptyStatus(): machine.Status
    return {
        repo = false,
        branch = nil,
        detached = false,
        upstream = nil,
        ahead = 0,
        behind = 0,
        files = {},
        commits = {},
        staged = 0,
        changed = 0,
        untracked = 0,
        conflicted = 0,
    }
end

-- "## main...origin/main [ahead 2, behind 1]" and its no-commit and detached forms.
local function header(status: machine.Status, head: string)
    local bracket = string.find(head, " [", 1, true)
    local meta: string? = nil
    if bracket then
        meta = string.sub(head, bracket + 2, -2)
        head = string.sub(head, 1, bracket - 1)
    end
    local unborn = string.match(head, "^No commits yet on (.+)$")
    if unborn then
        status.branch = unborn
    elseif head == "HEAD (no branch)" then
        status.detached = true
    else
        local name, upstream = string.match(head, "^(.-)%.%.%.(.+)$")
        if name then
            status.branch = name
            status.upstream = upstream
        else
            status.branch = head
        end
    end
    if meta then
        local ahead = string.match(meta, "ahead (%d+)")
        local behind = string.match(meta, "behind (%d+)")
        status.ahead = if ahead then tonumber(ahead) or 0 else 0
        status.behind = if behind then tonumber(behind) or 0 else 0
    end
end

-- Porcelain v1 marks an unmodified side with a space (" M", "M ", "R  "), not a dot as v2 does.
local function unmodified(code: string): boolean
    return code == " " or code == "." or code == "?"
end

local function change(status: machine.Status, x: string, y: string, path: string)
    local conflicted = x == "U" or y == "U" or (x == "A" and y == "A") or (x == "D" and y == "D")
    local staged = not conflicted and not unmodified(x)
    local changed = not conflicted and not unmodified(y)
    table.insert(status.files, {
        path = path,
        x = x,
        y = y,
        staged = staged,
        changed = changed,
        untracked = false,
        conflicted = conflicted,
    })
    if conflicted then
        status.conflicted += 1
    else
        if staged then
            status.staged += 1
        end
        if changed then
            status.changed += 1
        end
    end
end

-- Porcelain v1: one line an entry, a rename's path as "old -> new".
local function porcelain(status: machine.Status, text: string)
    for line in string.gmatch(text, "[^\r\n]+") do
        if string.sub(line, 1, 3) == "## " then
            header(status, string.sub(line, 4))
        elseif string.sub(line, 1, 2) == "??" then
            -- The path starts at byte 4 and may begin or end with a space: never trim it.
            local path = string.sub(line, 4)
            if path ~= "" then
                table.insert(status.files, {
                    path = path,
                    x = "?",
                    y = "?",
                    staged = false,
                    changed = false,
                    untracked = true,
                    conflicted = false,
                })
                status.untracked += 1
            end
        elseif #line >= 3 then
            local x, y = string.sub(line, 1, 1), string.sub(line, 2, 2)
            if x ~= "!" then
                local path = string.sub(line, 4)
                if string.sub(path, 1, 1) == '"' and string.sub(path, -1) == '"' then
                    path = string.sub(path, 2, -2)
                end
                local arrow = string.find(path, " -> ", 1, true)
                if arrow then
                    path = string.sub(path, arrow + 4)
                end
                if path ~= "" then
                    change(status, x, y, path)
                end
            end
        end
    end
end

local function log(stdout: string): { machine.Commit }
    local commits: { machine.Commit } = {}
    for line in string.gmatch(stdout, "[^\r\n]+") do
        local hash, subject = string.match(line, "^(%S+)\t(.*)$")
        if hash and subject then
            table.insert(commits, { hash = hash, subject = subject })
        end
    end
    return commits
end

-- What a failed process said, or the best sentence the host gives when it said nothing.
local function outcome(res: ProcessOutput): Result
    if res.error then
        return { ok = false, message = res.error }
    end
    if res.ok then
        return { ok = true }
    end
    local message = trim(res.stderr)
    if message == "" then
        message = trim(res.stdout)
    end
    if message == "" then
        message = if res.timedOut then "git timed out" else `git exited with code {tostring(res.code)}`
    end
    return { ok = false, message = message }
end

function git.read(process: ProcessService, directory: string): Read
    local status = run(process, directory, {
        "-c",
        "core.quotePath=false",
        "status",
        "--porcelain=v1",
        "--branch",
        "--untracked-files=normal",
    }, 15)
    if status.error then
        return { ok = false, message = status.error }
    end
    if not status.ok then
        local detail = trim(status.stderr)
        -- A plain folder is a valid answer: the panel says so and the pill hides.
        if
            string.find(detail, "not a git repository", 1, true) or string.find(detail, "not a git work tree", 1, true)
        then
            return { ok = true, status = emptyStatus() }
        end
        if detail == "" then
            detail = if status.timedOut
                then "git status timed out"
                else `git status exited with code {tostring(status.code)}`
        end
        return { ok = false, message = detail }
    end
    local parsed = emptyStatus()
    parsed.repo = true
    porcelain(parsed, status.stdout)
    local commits = run(process, directory, { "-c", "core.quotePath=false", "log", "-n", "5", "--format=%h%x09%s" }, 15)
    if commits.ok then
        parsed.commits = log(commits.stdout)
    end
    return { ok = true, status = parsed }
end

local ARGS: { [machine.Action]: { timeout: number, args: { string } } } = {
    stage = { timeout = 30, args = { "add", "-A" } },
    commit = { timeout = 60, args = { "commit" } },
    push = { timeout = 60, args = { "push" } },
    pull = { timeout = 60, args = { "pull", "--ff-only" } },
}

function git.action(process: ProcessService, directory: string, action: machine.Action, message: string?): Result
    local args = ARGS[action].args
    if action == "commit" then
        local text = if message then trim(message) else ""
        if text == "" then
            return { ok = false, message = "A commit needs a message." }
        end
        args = { "commit", "-m", text }
    end
    return outcome(run(process, directory, args, ARGS[action].timeout))
end

return git

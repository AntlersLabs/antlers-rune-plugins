--!strict
-- The git state this window knows, by folder: one snapshot per directory, the read in flight,
-- and the one action (stage, commit, push, pull) per directory. Every answer carries the attempt
-- that asked for it, so a slow read of a folder the window has left is dropped, not shown.

local machine = {}

export type Change = {
    path: string,
    -- Porcelain's index and worktree letters: a space (or "." in v2) for unchanged, "?" for untracked.
    x: string,
    y: string,
    staged: boolean,
    changed: boolean,
    untracked: boolean,
    conflicted: boolean,
}

export type Commit = { hash: string, subject: string }

export type Status = {
    repo: boolean,
    branch: string?,
    detached: boolean,
    upstream: string?,
    ahead: number,
    behind: number,
    files: { Change },
    commits: { Commit },
    staged: number,
    changed: number,
    untracked: number,
    conflicted: number,
}

export type Action = "stage" | "commit" | "push" | "pull"

-- One folder's snapshot: loading keeps the last good one, so a refresh doesn't blank the panel.
export type Entry =
    { kind: "loading", attempt: number, status: Status? }
    | { kind: "ready", status: Status }
    | { kind: "failed", attempt: number, message: string, status: Status? }

export type State = {
    issued: number,
    -- The routed session's folder: what the titlebar pill reads.
    directory: string?,
    entries: { [string]: Entry },
    running: { [string]: { attempt: number, action: Action } },
}

export type Event =
    { type: "attach", directory: string? }
    | { type: "refresh", directory: string }
    | { type: "loaded", directory: string, attempt: number, status: Status }
    | { type: "failed", directory: string, attempt: number, message: string }
    | { type: "action", directory: string, action: Action, message: string? }
    | { type: "settled", directory: string, attempt: number, ok: boolean, message: string? }

export type Effect =
    { type: "read", directory: string, attempt: number }
    | { type: "run", directory: string, attempt: number, action: Action, message: string? }
    | { type: "toast-error", message: string? }

function machine.new(): State
    return { issued = 0, directory = nil, entries = {}, running = {} }
end

-- The snapshot to show: the last good one while a read runs, or the one a failed read kept.
function machine.status(state: State, directory: string): Status?
    local entry = state.entries[directory]
    if entry == nil then
        return nil
    elseif entry.kind == "ready" then
        return entry.status
    end
    return entry.status
end

function machine.error(state: State, directory: string): string?
    local entry = state.entries[directory]
    if entry ~= nil and entry.kind == "failed" then
        return entry.message
    end
    return nil
end

function machine.loading(state: State, directory: string): boolean
    local entry = state.entries[directory]
    return entry ~= nil and entry.kind == "loading"
end

-- The action in flight for a folder, if any.
function machine.action(state: State, directory: string): Action?
    local running = state.running[directory]
    if running == nil then
        return nil
    end
    return running.action
end

-- Starts a read, keeping what the folder last showed.
local function begin(state: State, directory: string): Effect
    state.issued += 1
    local attempt = state.issued
    local cached = machine.status(state, directory)
    state.entries[directory] = { kind = "loading", attempt = attempt, status = cached } :: Entry
    return { type = "read", directory = directory, attempt = attempt }
end

function machine.step(state: State, event: Event): { Effect }
    local effects: { Effect } = {}
    if event.type == "attach" then
        -- No routed folder (Home, a draft, a remote server): keep what was read, show nothing.
        if event.directory == nil then
            state.directory = nil
            return effects
        end
        if state.directory == event.directory then
            if state.entries[event.directory] == nil then
                table.insert(effects, begin(state, event.directory))
            end
            return effects
        end
        state.directory = event.directory
        table.insert(effects, begin(state, event.directory))
        return effects
    elseif event.type == "refresh" then
        table.insert(effects, begin(state, event.directory))
        return effects
    elseif event.type == "loaded" then
        local entry = state.entries[event.directory]
        if entry ~= nil and entry.kind == "loading" and entry.attempt == event.attempt then
            state.entries[event.directory] = { kind = "ready", status = event.status } :: Entry
        end
        return effects
    elseif event.type == "failed" then
        local entry = state.entries[event.directory]
        if entry ~= nil and entry.kind == "loading" and entry.attempt == event.attempt then
            state.entries[event.directory] = {
                kind = "failed",
                attempt = event.attempt,
                message = event.message,
                status = entry.status,
            } :: Entry
        end
        return effects
    elseif event.type == "action" then
        -- One action a folder at a time: a second press while one runs would race it.
        if state.running[event.directory] ~= nil then
            return effects
        end
        state.issued += 1
        local attempt = state.issued
        state.running[event.directory] = { attempt = attempt, action = event.action }
        table.insert(effects, {
            type = "run",
            directory = event.directory,
            attempt = attempt,
            action = event.action,
            message = event.message,
        })
        return effects
    end

    -- A stage, commit, push or pull settled: show what it changed, and say when it failed.
    local running = state.running[event.directory]
    if running == nil or running.attempt ~= event.attempt then
        return effects
    end
    state.running[event.directory] = nil
    table.insert(effects, begin(state, event.directory))
    if not event.ok then
        table.insert(effects, { type = "toast-error", message = event.message })
    end
    return effects
end

return machine

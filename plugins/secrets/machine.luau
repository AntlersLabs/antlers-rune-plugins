--!strict
-- What this window knows of each folder's staged files: the scan in flight, the findings it last
-- produced, and whether the folder is a git repository at all. Attempt tokens drop a slow scan of
-- a folder the panel has left; the last findings stay on screen while a newer scan runs.

local machine = {}

export type Finding = {
    -- The rule's id and the message key its label lives under.
    rule: string,
    label: string,
    path: string,
    line: number,
}

export type Entry =
    -- Scanning; `findings` and `repo` are the previous answer, if there is one.
    { kind: "scanning", attempt: number, findings: { Finding }?, repo: boolean? }
    | { kind: "ready", findings: { Finding }, repo: boolean }
    | { kind: "failed", attempt: number, message: string, findings: { Finding }?, repo: boolean? }

export type State = {
    issued: number,
    entries: { [string]: Entry },
}

export type Event =
    { type: "scan", directory: string }
    | { type: "scanned", directory: string, attempt: number, findings: { Finding }, repo: boolean }
    | { type: "failed", directory: string, attempt: number, message: string }

export type Effect = { type: "scan", directory: string, attempt: number }

function machine.new(): State
    return { issued = 0, entries = {} }
end

function machine.started(state: State, directory: string): boolean
    return state.entries[directory] ~= nil
end

-- The findings to show: the last scan's, kept while a newer one runs or after it fails.
function machine.findings(state: State, directory: string): { Finding }?
    local entry = state.entries[directory]
    if entry == nil then
        return nil
    elseif entry.kind == "ready" then
        return entry.findings
    end
    return entry.findings
end

-- False once a scan says the folder is not a repository; nil before the first answer.
function machine.repo(state: State, directory: string): boolean?
    local entry = state.entries[directory]
    if entry == nil then
        return nil
    end
    return entry.repo
end

function machine.scanning(state: State, directory: string): boolean
    local entry = state.entries[directory]
    return entry ~= nil and entry.kind == "scanning"
end

function machine.error(state: State, directory: string): string?
    local entry = state.entries[directory]
    if entry ~= nil and entry.kind == "failed" then
        return entry.message
    end
    return nil
end

local function begin(state: State, directory: string): Effect
    state.issued += 1
    local attempt = state.issued
    state.entries[directory] = {
        kind = "scanning",
        attempt = attempt,
        findings = machine.findings(state, directory),
        repo = machine.repo(state, directory),
    } :: Entry
    return { type = "scan", directory = directory, attempt = attempt }
end

function machine.step(state: State, event: Event): { Effect }
    local effects: { Effect } = {}
    if event.type == "scan" then
        -- A second request while the first runs would only repeat the same greps.
        if machine.scanning(state, event.directory) then
            return effects
        end
        table.insert(effects, begin(state, event.directory))
        return effects
    elseif event.type == "scanned" then
        local entry = state.entries[event.directory]
        if entry ~= nil and entry.kind == "scanning" and entry.attempt == event.attempt then
            state.entries[event.directory] = {
                kind = "ready",
                findings = event.findings,
                repo = event.repo,
            } :: Entry
        end
        return effects
    end

    -- The scan failed: keep the last findings and say why the newer answer didn't come.
    local entry = state.entries[event.directory]
    if entry ~= nil and entry.kind == "scanning" and entry.attempt == event.attempt then
        state.entries[event.directory] = {
            kind = "failed",
            attempt = event.attempt,
            message = event.message,
            findings = entry.findings,
            repo = entry.repo,
        } :: Entry
    end
    return effects
end

return machine

--!strict
-- The scan itself: one `git grep --cached` per high-confidence rule, over the index the commit
-- would write. Test keys, passwords and generic assignments are deliberately left out: a finding
-- here should be worth stopping a commit for. No value is ever read out of the match, so none can
-- be shown; the panel opens the file at the line instead.

local machine = require("./machine")

local scan = {}

-- git prompts off, and an index read that takes no optional locks.
local ENV = table.freeze({
    GIT_TERMINAL_PROMPT = "0",
    GIT_OPTIONAL_LOCKS = "0",
    LC_ALL = "C",
})

export type Rule = { id: string, label: string, pattern: string }

-- POSIX ERE, as `git grep -E` reads it. A label is the catalog key the view translates.
local RULES: { Rule } = {
    { id = "aws", label = "rule.aws", pattern = "AKIA[0-9A-Z]{16}" },
    { id = "github", label = "rule.github", pattern = "gh[pousr]_[A-Za-z0-9]{36,}" },
    { id = "github_pat", label = "rule.github_pat", pattern = "github_pat_[A-Za-z0-9_]{22,}" },
    { id = "gitlab", label = "rule.gitlab", pattern = "glpat-[A-Za-z0-9_-]{20,}" },
    { id = "slack", label = "rule.slack", pattern = "xox[abposr]-[A-Za-z0-9-]{10,}" },
    { id = "stripe", label = "rule.stripe", pattern = "(sk|rk)_live_[0-9A-Za-z]{24,}" },
    { id = "openai", label = "rule.openai", pattern = "(sk-proj-[A-Za-z0-9_-]{32,}|sk-[A-Za-z0-9]{32,})" },
    { id = "anthropic", label = "rule.anthropic", pattern = "sk-ant-[A-Za-z0-9_-]{20,}" },
    { id = "google", label = "rule.google", pattern = "AIza[0-9A-Za-z_-]{35}" },
    { id = "npm", label = "rule.npm", pattern = "npm_[A-Za-z0-9]{36}" },
    { id = "sendgrid", label = "rule.sendgrid", pattern = "SG[.][A-Za-z0-9_-]{22}[.][A-Za-z0-9_-]{43}" },
    { id = "jwt", label = "rule.jwt", pattern = "eyJ[A-Za-z0-9_-]{10,}[.][A-Za-z0-9_-]{10,}[.][A-Za-z0-9_-]{10,}" },
    {
        id = "private_key",
        label = "rule.private_key",
        pattern = "-----BEGIN (RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----",
    },
}

export type Read = { ok: true, repo: boolean, findings: { machine.Finding } } | { ok: false, message: string }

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

local function grep(process: ProcessService, directory: string, pattern: string): ProcessOutput
    -- -z: NUL between the path and the line, so a colon in a path can't split it wrong.
    return run(process, directory, {
        "-c",
        "core.quotePath=false",
        "grep",
        "--cached",
        "-n",
        "-I",
        "-z",
        "-E",
        "-e",
        pattern,
        "--",
    }, 20)
end

-- The files a commit would write, relative to the session folder. Scanning every tracked file
-- would flag a secret that was committed long ago; these are the files with staged changes.
local function staged(
    process: ProcessService,
    directory: string
): { ok: true, repo: boolean, paths: { [string]: boolean } } | { ok: false, message: string }
    local result = run(process, directory, {
        "-c",
        "core.quotePath=false",
        "diff",
        "--cached",
        "--name-only",
        "--relative",
        "-z",
        "--",
    }, 20)
    if result.error then
        return { ok = false, message = result.error }
    end
    if not result.ok then
        local detail = trim(result.stderr)
        if result.code == 128 and string.find(detail, "not a git repository", 1, true) then
            return { ok = true, repo = false, paths = {} }
        end
        if detail == "" then
            detail = if result.timedOut
                then "git diff timed out"
                else `git diff exited with code {tostring(result.code)}`
        end
        return { ok = false, message = detail }
    end
    local paths: { [string]: boolean } = {}
    local start = 1
    while true do
        local at = string.find(result.stdout, "\0", start, true)
        if at == nil then
            local tail = string.sub(result.stdout, start)
            if tail ~= "" then
                paths[tail] = true
            end
            break
        end
        local path = string.sub(result.stdout, start, at - 1)
        if path ~= "" then
            paths[path] = true
        end
        start = at + 1
    end
    return { ok = true, repo = true, paths = paths }
end

-- One record a match: "path\0line\0content". The path is relative to the session folder, the
-- way the panel opens it; the content is never read, so a value can't reach the view.
local function parse(stdout: string, rule: Rule): { machine.Finding }
    local out: { machine.Finding } = {}
    for record in string.gmatch(stdout, "[^\n]+") do
        local first = string.find(record, "\0", 1, true)
        local second = if first then string.find(record, "\0", first + 1, true) else nil
        if first and second then
            local path = string.sub(record, 1, first - 1)
            local number = string.sub(record, first + 1, second - 1)
            table.insert(out, {
                rule = rule.id,
                label = rule.label,
                path = path,
                line = tonumber(number) or 0,
            })
        end
    end
    return out
end

local function before(a: machine.Finding, b: machine.Finding): boolean
    if a.path ~= b.path then
        return a.path < b.path
    elseif a.line ~= b.line then
        return a.line < b.line
    end
    return a.label < b.label
end

function scan.run(process: ProcessService, directory: string): Read
    local stagedResult = staged(process, directory)
    if not stagedResult.ok then
        return { ok = false, message = stagedResult.message }
    end
    if not stagedResult.repo then
        return { ok = true, repo = false, findings = {} }
    end
    if next(stagedResult.paths) == nil then
        return { ok = true, repo = true, findings = {} }
    end
    local findings: { machine.Finding } = {}
    local seen: { [string]: boolean } = {}
    for _, rule in RULES do
        local result = grep(process, directory, rule.pattern)
        if result.error then
            return { ok = false, message = result.error }
        end
        if result.ok then
            for _, finding in parse(result.stdout, rule) do
                local key = `{finding.path}:{finding.line}:{finding.rule}`
                if stagedResult.paths[finding.path] and not seen[key] then
                    seen[key] = true
                    table.insert(findings, finding)
                end
            end
        elseif result.code ~= 1 then
            -- 1 is "no matches"; anything else is git failing to answer.
            local detail = trim(result.stderr)
            if string.find(detail, "not a git repository", 1, true) then
                return { ok = true, repo = false, findings = {} }
            end
            if detail == "" then
                detail = if result.timedOut
                    then "git grep timed out"
                    else `git grep exited with code {tostring(result.code)}`
            end
            return { ok = false, message = detail }
        end
    end
    table.sort(findings, before)
    return { ok = true, repo = true, findings = findings }
end

return scan

--!strict
-- A session's git state in the titlebar and a side panel: the branch, ahead and behind, the
-- changed files by group, a commit box, Stage all / Commit / Push / Pull, and the last five
-- commits. git runs on this machine, in the session's folder; a remote server's folder is not
-- here, so its session says so instead.

local plugin = require("@opencode/plugin")
local machine = require("@self/machine")
local git = require("@self/git")
local view = require("@self/view")

-- 24 characters, not bytes: a branch may be named in any script.
local function short(text: string): string
    local count = utf8.len(text)
    if count == nil or count <= 24 then
        return text
    end
    local cut = utf8.offset(text, 25)
    if cut == nil then
        return text
    end
    return string.sub(text, 1, cut - 1) .. "…"
end

return plugin.defineWindow(function(ctx)
    local I18n = ctx:GetService("I18n")
    local Sessions = ctx:GetService("Sessions")
    local Server = ctx:GetService("Server")
    local Process = ctx:GetService("Process")
    local Layout = ctx:GetService("Layout")
    local Toast = ctx:GetService("Toast")

    local state = machine.new()
    -- Fired on every step: redraws the pill and keys the panel's memo.
    local changed = ctx:CreateSignal()
    local message = ctx:CreateEditor("")
    local dispatch: (event: machine.Event) -> ()
    local attached: string? = nil
    local lastBusy = false

    -- The snapshot the titlebar pill shows: only the routed folder is ever read for it.
    local function shown(): machine.Status?
        local directory = state.directory
        if directory == nil then
            return nil
        end
        return machine.status(state, directory)
    end

    local function run(effects: { machine.Effect })
        for _, effect in effects do
            if effect.type == "read" then
                local directory, attempt = effect.directory, effect.attempt
                task.spawn(function()
                    local result = git.read(Process, directory)
                    if result.ok then
                        dispatch({ type = "loaded", directory = directory, attempt = attempt, status = result.status })
                    else
                        dispatch({ type = "failed", directory = directory, attempt = attempt, message = result.message })
                    end
                end)
            elseif effect.type == "run" then
                local directory, attempt = effect.directory, effect.attempt
                local action: machine.Action = effect.action
                task.spawn(function()
                    local result = git.action(Process, directory, action, effect.message)
                    if result.ok and action == "commit" then
                        message:SetText("")
                    end
                    dispatch({
                        type = "settled",
                        directory = directory,
                        attempt = attempt,
                        ok = result.ok,
                        message = result.message,
                    })
                end)
            elseif effect.type == "toast-error" then
                Toast:Error(I18n:T("error.title"), effect.message or I18n:T("error.unknown"))
            end
        end
    end

    dispatch = function(event)
        local effects = machine.step(state, event)
        changed:Fire()
        run(effects)
    end

    -- Attach to the routed session's folder. A message typed for one folder is not carried to
    -- another: switching repositories clears it rather than committing the wrong words.
    local function attach(session: Session?)
        local directory = if session ~= nil and Server:IsLocal() then session.directory else nil
        if directory ~= attached then
            attached = directory
            if message:Text() ~= "" then
                message:SetText("")
            end
        end
        lastBusy = if session ~= nil then session.busy else false
        dispatch({ type = "attach", directory = directory })
    end

    message.Changed:Connect(function()
        changed:Fire()
    end)

    attach(Sessions:Routed())
    Sessions.RoutedChanged:Connect(attach)
    -- When the routed server comes back, locality may have changed with it.
    Server.Connected:Connect(function()
        attach(Sessions:Routed())
    end)

    -- A finished turn is when the agent's edits are all in: read git again then, not on every
    -- streamed message.
    Sessions.Changed:Connect(function(session)
        local routed = Sessions:Routed()
        if routed == nil or routed.id ~= session.id then
            return
        end
        if lastBusy and not session.busy and Server:IsLocal() then
            dispatch({ type = "refresh", directory = session.directory })
        end
        lastBusy = session.busy
    end)

    ctx:AddTitlebarItem({
        id = "branch",
        show = function()
            local session = Sessions:Routed()
            if session == nil or not Server:IsLocal() then
                return nil
            end
            local status = shown()
            if status == nil or not status.repo then
                return nil
            end
            local branch = status.branch or I18n:T("titlebar.detached")
            -- Unique paths: a file edited in the index and again in the worktree is one change.
            local dirty = #status.files
            local label = short(branch)
            if dirty > 0 then
                label = `{label} •`
            end
            return {
                label = label,
                title = I18n:T(
                    if dirty > 0 then "titlebar.changes" else "titlebar.clean",
                    { branch = branch, count = dirty }
                ),
                icon = "antlers",
            }
        end,
        run = function()
            local session = Sessions:Routed()
            if session ~= nil then
                Layout:TogglePanel("status", { sessionId = session.id })
            end
        end,
    })

    ctx:AddPanel({
        id = "status",
        title = I18n:T("panel.title"),
        description = I18n:T("panel.description"),
        icon = "antlers",
        width = 320,
        order = 30,
        mobile = {
            title = I18n:T("panel.title"),
            order = 30,
            kind = "tab",
            icon = "antlers",
        },
        render = function(v, props)
            return view.panel({
                I18n = I18n,
                Server = Server,
                state = state,
                message = message,
                version = function()
                    return changed:Version()
                end,
                dispatch = dispatch,
            }, v, props)
        end,
        onFocus = function(props)
            if Server:IsLocal() then
                dispatch({ type = "refresh", directory = props.directory })
            end
        end,
    })

    ctx:AddCommand({
        id = "show",
        title = I18n:T("command.show"),
        run = function()
            local session = Sessions:Routed()
            if session ~= nil then
                Layout:OpenPanel("status", { sessionId = session.id })
            end
        end,
    })

    ctx:AddCommand({
        id = "refresh",
        title = I18n:T("command.refresh"),
        run = function()
            local session = Sessions:Routed()
            if session ~= nil and Server:IsLocal() then
                dispatch({ type = "refresh", directory = session.directory })
            end
        end,
    })
end)

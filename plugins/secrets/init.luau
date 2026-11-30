--!strict
-- Antlers Labs Secrets Guard: a pre-commit scan of the staged files, a finding per high-confidence
-- credential pattern, and a click that opens the file at its line. git runs on this machine; a
-- remote server's index is not here, so its panel says so instead.

local plugin = require("@opencode/plugin")
local machine = require("@self/machine")
local scan = require("@self/scan")
local view = require("@self/view")

return plugin.defineWindow(function(ctx)
    local I18n = ctx:GetService("I18n")
    local Sessions = ctx:GetService("Sessions")
    local Server = ctx:GetService("Server")
    local Process = ctx:GetService("Process")
    local Layout = ctx:GetService("Layout")
    local Toast = ctx:GetService("Toast")
    local Workspace = ctx:GetService("Workspace")

    local state = machine.new()
    -- Fired on every step: redraws the panel.
    local changed = ctx:CreateSignal()
    local dispatch: (event: machine.Event) -> ()

    local function run(effects: { machine.Effect })
        for _, effect in effects do
            local directory, attempt = effect.directory, effect.attempt
            task.spawn(function()
                local result = scan.run(Process, directory)
                if result.ok then
                    dispatch({
                        type = "scanned",
                        directory = directory,
                        attempt = attempt,
                        findings = result.findings,
                        repo = result.repo,
                    })
                else
                    dispatch({
                        type = "failed",
                        directory = directory,
                        attempt = attempt,
                        message = result.message,
                    })
                end
            end)
        end
    end

    dispatch = function(event)
        local effects = machine.step(state, event)
        changed:Fire()
        run(effects)
    end

    local routed = Sessions:Routed()
    local lastBusy = routed ~= nil and routed.busy or false
    Sessions.RoutedChanged:Connect(function(session)
        lastBusy = session ~= nil and session.busy or false
    end)

    -- A finished turn is when the agent's edits are all staged or saved: rescan while the panel is
    -- part of the session, so the next look is current without running git on every message.
    Sessions.Changed:Connect(function(session)
        local current = Sessions:Routed()
        if current == nil or current.id ~= session.id then
            return
        end
        if lastBusy and not session.busy and Server:IsLocal() and Layout:PanelState("scan", current.id) ~= "closed" then
            dispatch({ type = "scan", directory = session.directory })
        end
        lastBusy = session.busy
    end)

    ctx:AddPanel({
        id = "scan",
        title = I18n:T("panel.title"),
        description = I18n:T("panel.description"),
        icon = "shield",
        width = 320,
        order = 31,
        mobile = {
            title = I18n:T("panel.title"),
            order = 31,
            kind = "tab",
            icon = "shield",
        },
        render = function(v, props)
            return view.panel({
                I18n = I18n,
                Server = Server,
                Workspace = Workspace,
                Toast = Toast,
                state = state,
                version = function()
                    return changed:Version()
                end,
                dispatch = dispatch,
            }, v, props)
        end,
        onFocus = function(props)
            if Server:IsLocal() then
                dispatch({ type = "scan", directory = props.directory })
            end
        end,
    })

    ctx:AddCommand({
        id = "scan",
        title = I18n:T("command.scan"),
        run = function()
            local session = Sessions:Routed()
            if session ~= nil and Server:IsLocal() then
                Layout:OpenPanel("scan", { sessionId = session.id })
                dispatch({ type = "scan", directory = session.directory })
            end
        end,
    })
end)

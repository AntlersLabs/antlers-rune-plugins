--!strict
-- What the Git panel draws: the branch and its upstream, the commit box and the four actions,
-- the changed files by group, and the last five commits. A plain folder says so; a folder on a
-- remote server says git lives on this machine instead.

local ui = require("@opencode/ui")
local machine = require("./machine")

local view = {}

export type Env = {
    I18n: I18nService,
    Server: ServerService,
    state: machine.State,
    message: Editor,
    -- The window's change counter, so a step redraws the panel.
    version: () -> number,
    dispatch: (event: machine.Event) -> (),
}

-- Frozen styles are decoded once and copied per node.
local TITLE =
    table.freeze({ size = 13, weight = "medium" :: FontWeight, lineHeight = 18, color = "text-strong" } :: UiTextProps)
local LABEL =
    table.freeze({ size = 11, weight = "medium" :: FontWeight, lineHeight = 15, color = "text-weak" } :: UiTextProps)
local BODY = table.freeze({ size = 12, lineHeight = 17, color = "text-base" } :: UiTextProps)
local MONO = table.freeze({ size = 12, mono = true, lineHeight = 17, color = "text-base" } :: UiTextProps)
local META = table.freeze({ size = 11, lineHeight = 15, color = "text-weaker" } :: UiTextProps)
local BRAND = table.freeze({
    size = 10,
    weight = "medium" :: FontWeight,
    lineHeight = 14,
    tracking = 0.02,
    color = "text-weaker",
} :: UiTextProps)
local PRODUCT = table.freeze({ size = 10, lineHeight = 14, color = "text-faint" } :: UiTextProps)
local ROW = table.freeze({ w = "full", gap = 6, align = "center" :: UiAlign, minW = 0 } :: UiBoxProps)

local ACTION_LABEL: { [machine.Action]: string } = {
    stage = "panel.stageAll",
    commit = "panel.commit",
    push = "panel.push",
    pull = "panel.pull",
}

local ACTION_BUSY: { [machine.Action]: string } = {
    stage = "panel.staging",
    commit = "panel.committing",
    push = "panel.pushing",
    pull = "panel.pulling",
}

local function trim(text: string): string
    return string.match(text, "^%s*(.-)%s*$") or text
end

local function ink(change: machine.Change, group: string): Color
    if change.conflicted then
        return "status-danger-strong"
    elseif group == "untracked" then
        return "text-weaker"
    end
    local code = if group == "staged" then change.x else change.y
    if code == "A" then
        return "status-success"
    elseif code == "D" then
        return "status-danger"
    elseif code == "R" or code == "C" then
        return "status-info"
    end
    return "text-weak"
end

local function notice(env: Env, v: View, title: string, body: string, retry: (() -> ())?): UiNode
    local children: { UiNode } = {
        ui.icon("antlers", { size = 24, color = "icon-weaker" }),
        ui.text(title, TITLE, { textAlign = "center" :: Align }),
        ui.text(body, META, { textAlign = "center" :: Align, wrap = true, selectable = true }),
    }
    if retry then
        table.insert(
            children,
            ui.button({
                key = "retry",
                text = env.I18n:T("panel.retry"),
                size = "small",
                variant = "outline",
                onPress = v:Handler(retry),
            })
        )
    end
    return ui.col({ w = "full", grow = 1, minH = 0, center = true, scrollY = true, gap = 8, pad = 24 }, children)
end

-- The brand's foot: the antler mark and the lab on the start, the product on the end.
local function footer(): UiNode
    return ui.col({ w = "full", shrink = false }, {
        ui.divider({ key = "brand-divider", color = "border-weak" }),
        ui.row({ w = "full", gap = 6, align = "center", px = 12, pt = 6, pb = 8, minW = 0 }, {
            ui.icon("antlers", { size = 12, color = "icon-weaker" }),
            ui.text("Antlers Labs", BRAND),
            ui.spacer(),
            ui.text("Git Cockpit", PRODUCT),
        }),
    })
end

-- Every state, notices and loading included, sits above the footer.
local function framed(body: UiNode): UiNode
    return ui.col({ key = "git", w = "full", h = "full", minH = 0 }, { body, footer() })
end

local function header(
    env: Env,
    v: View,
    directory: string,
    status: machine.Status,
    running: machine.Action?,
    loading: boolean
): UiNode
    local branch = status.branch or env.I18n:T("panel.detached")
    local marks: { UiNode } = {}
    if status.ahead > 0 then
        table.insert(marks, ui.text(`↑{status.ahead}`, META, { color = "status-success" }))
    end
    if status.behind > 0 then
        table.insert(marks, ui.text(`↓{status.behind}`, META, { color = "status-warning" }))
    end
    local subtitle: { UiNode } = {
        ui.text(branch, TITLE, { truncate = true, minW = 0 }),
    }
    if status.upstream then
        table.insert(subtitle, ui.text(status.upstream, META, { truncate = true, minW = 0 }))
    end
    local items: { UiNode } = {
        ui.icon("branch", { size = 16, color = "icon-weak" }),
        ui.col({ gap = 1, grow = 1, minW = 0, shrink = true }, subtitle),
    }
    for _, mark in marks do
        table.insert(items, mark)
    end
    if loading or running ~= nil then
        table.insert(items, ui.loader({ size = 12 }))
    end
    table.insert(
        items,
        ui.iconButton({
            key = "refresh",
            icon = "refresh",
            label = env.I18n:T("panel.refresh"),
            help = env.I18n:T("panel.refresh"),
            size = "small",
            disabled = running ~= nil,
            onPress = v:Handler(function()
                env.dispatch({ type = "refresh", directory = directory })
            end),
        })
    )
    return ui.row({ w = "full", gap = 8, align = "center", minW = 0 }, items)
end

local function errorRow(env: Env, v: View, directory: string, message: string): UiNode
    return ui.col({ w = "full", gap = 6, pad = 8, radius = 6, fill = "status-danger-bg" }, {
        ui.text(
            message,
            { size = 12, lineHeight = 17, color = "status-danger-strong", wrap = true, selectable = true }
        ),
        ui.button({
            key = "error-retry",
            text = env.I18n:T("panel.retry"),
            size = "small",
            variant = "ghost",
            onPress = v:Handler(function()
                env.dispatch({ type = "refresh", directory = directory })
            end),
        }),
    })
end

local function commitBox(
    env: Env,
    v: View,
    directory: string,
    status: machine.Status,
    running: machine.Action?,
    text: string
): UiNode
    local function actionButton(key: string, action: machine.Action, variant: ButtonVariant, enabled: boolean): UiNode
        return ui.button({
            key = key,
            text = env.I18n:T(if running == action then ACTION_BUSY[action] else ACTION_LABEL[action]),
            size = "small",
            variant = variant,
            disabled = running ~= nil or not enabled,
            onPress = v:Handler(function()
                env.dispatch({ type = "action", directory = directory, action = action, message = env.message:Text() })
            end),
        })
    end
    return ui.col({ w = "full", gap = 6 }, {
        ui.text(env.I18n:T("panel.commitTitle"), LABEL),
        ui.field({
            key = "commit-message",
            editor = env.message,
            label = env.I18n:T("panel.commitPlaceholder"),
            placeholder = env.I18n:T("panel.commitPlaceholder"),
            multiline = true,
            minH = 56,
        }),
        ui.row({ w = "full", gap = 6, wrap = true }, {
            actionButton("stage", "stage", "ghost", status.changed + status.untracked > 0),
            actionButton("commit", "commit", "primary", status.staged > 0 and trim(text) ~= ""),
            actionButton("push", "push", "outline", status.ahead > 0),
            actionButton("pull", "pull", "ghost", status.behind > 0),
        }),
    })
end

local function fileRow(change: machine.Change, group: string): UiNode
    local code = if group == "staged"
        then change.x
        elseif group == "changed" then change.y
        elseif group == "untracked" then "?"
        else "!"
    return ui.row(ROW, { key = `{group}:{change.path}` }, {
        ui.text(
            code,
            { size = 11, mono = true, weight = "medium", lineHeight = 16, color = ink(change, group), w = 14 }
        ),
        ui.text(change.path, MONO, { truncate = true, minW = 0, grow = 1, shrink = true, selectable = true }),
    })
end

local function section(env: Env, key: string, items: { machine.Change }, group: string): UiNode?
    if #items == 0 then
        return nil
    end
    local rows: { UiNode } = {
        ui.row({ w = "full", gap = 6, align = "center" }, {
            ui.text(env.I18n:T(key), LABEL),
            ui.text(tostring(#items), META),
        }),
    }
    for _, change in items do
        table.insert(rows, fileRow(change, group))
    end
    return ui.col({ key = `section:{group}`, w = "full", gap = 3 }, rows)
end

local function changes(env: Env, status: machine.Status): { UiNode }
    local staged: { machine.Change } = {}
    local changed: { machine.Change } = {}
    local untracked: { machine.Change } = {}
    local conflicted: { machine.Change } = {}
    for _, change in status.files do
        if change.conflicted then
            table.insert(conflicted, change)
        else
            if change.staged then
                table.insert(staged, change)
            end
            if change.changed then
                table.insert(changed, change)
            end
            if change.untracked then
                table.insert(untracked, change)
            end
        end
    end
    local out: { UiNode } = {}
    local conflictedSection = section(env, "panel.conflicted", conflicted, "conflicted")
    if conflictedSection then
        table.insert(out, conflictedSection)
    end
    local stagedSection = section(env, "panel.staged", staged, "staged")
    if stagedSection then
        table.insert(out, stagedSection)
    end
    local changedSection = section(env, "panel.changed", changed, "changed")
    if changedSection then
        table.insert(out, changedSection)
    end
    local untrackedSection = section(env, "panel.untracked", untracked, "untracked")
    if untrackedSection then
        table.insert(out, untrackedSection)
    end
    if #out == 0 then
        table.insert(out, ui.text(env.I18n:T("panel.noChanges"), META))
    end
    return out
end

local function commits(env: Env, status: machine.Status): UiNode?
    if #status.commits == 0 then
        return nil
    end
    local rows: { UiNode } = { ui.text(env.I18n:T("panel.commits"), LABEL) }
    for _, commit in status.commits do
        table.insert(
            rows,
            ui.row(ROW, { key = `commit:{commit.hash}`, gap = 8 }, {
                ui.text(commit.hash, { size = 11, mono = true, lineHeight = 16, color = "text-weaker", w = 52 }),
                ui.text(
                    commit.subject,
                    BODY,
                    { truncate = true, minW = 0, grow = 1, shrink = true, selectable = true }
                ),
            })
        )
    end
    return ui.col({ w = "full", gap = 3 }, rows)
end

function view.panel(env: Env, v: View, props: PanelProps): UiNode?
    local directory = props.directory
    local version =
        `{env.version()}:{env.message:Version()}:{env.I18n:Locale().id}:{tostring(env.Server:IsLocal())}:{directory}`
    return v:Memo("git-panel", version, function()
        if not env.Server:IsLocal() then
            return framed(notice(env, v, env.I18n:T("panel.remote.title"), env.I18n:T("panel.remote.body"), nil))
        end
        local status = machine.status(env.state, directory)
        local error = machine.error(env.state, directory)
        if status == nil then
            if error then
                return framed(notice(env, v, env.I18n:T("panel.failed.title"), error, function()
                    env.dispatch({ type = "refresh", directory = directory })
                end))
            end
            return framed(ui.col({ w = "full", grow = 1, minH = 0, center = true, gap = 8, pad = 24 }, {
                ui.loader({ size = 16 }),
                ui.text(env.I18n:T("panel.loading"), META),
            }))
        end
        if not status.repo then
            return framed(notice(env, v, env.I18n:T("panel.notRepo.title"), env.I18n:T("panel.notRepo.body"), nil))
        end
        local running: machine.Action? = machine.action(env.state, directory)
        local loading = machine.loading(env.state, directory)
        local children: { UiNode } = {
            header(env, v, directory, status, running, loading),
        }
        if error then
            table.insert(children, errorRow(env, v, directory, error))
        end
        table.insert(children, commitBox(env, v, directory, status, running, env.message:Text()))
        for _, node in changes(env, status) do
            table.insert(children, node)
        end
        local recent = commits(env, status)
        if recent then
            table.insert(children, recent)
        end
        return framed(
            ui.col({ key = "git-body", w = "full", grow = 1, minH = 0, scrollY = true, gap = 14, pad = 12 }, children)
        )
    end)
end

return view

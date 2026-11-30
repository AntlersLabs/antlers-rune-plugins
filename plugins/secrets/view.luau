--!strict
-- What the Secrets Guard panel draws: the scan's state, the findings grouped by file, and a click
-- that opens the file at the finding's line. Values are never shown here: a finding says which
-- rule matched and where, and the file is where it is inspected.

local ui = require("@opencode/ui")
local machine = require("./machine")

local view = {}

export type Env = {
    I18n: I18nService,
    Server: ServerService,
    Workspace: WorkspaceService,
    Toast: ToastService,
    state: machine.State,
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
local MONO = table.freeze({ size = 11, mono = true, lineHeight = 15, color = "text-weak" } :: UiTextProps)
local META = table.freeze({ size = 11, lineHeight = 15, color = "text-weaker" } :: UiTextProps)
local BRAND = table.freeze({
    size = 10,
    weight = "medium" :: FontWeight,
    lineHeight = 14,
    tracking = 0.02,
    color = "text-weaker",
} :: UiTextProps)
local PRODUCT = table.freeze({ size = 10, lineHeight = 14, color = "text-faint" } :: UiTextProps)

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
            ui.text("Secrets Guard", PRODUCT),
        }),
    })
end

local function framed(body: UiNode): UiNode
    return ui.col({ key = "secrets", w = "full", h = "full", minH = 0 }, { body, footer() })
end

local function fileCount(findings: { machine.Finding }): number
    local seen: { [string]: boolean } = {}
    local count = 0
    for _, finding in findings do
        if not seen[finding.path] then
            seen[finding.path] = true
            count += 1
        end
    end
    return count
end

local function summary(env: Env, findings: { machine.Finding }): string
    local secrets = env.I18n:T("status.secret", { count = #findings })
    local files = env.I18n:T("status.file", { count = fileCount(findings) })
    return env.I18n:T("status.danger", { secrets = secrets, files = files })
end

local function header(env: Env, v: View, directory: string, scanning: boolean, findings: { machine.Finding }?): UiNode
    local dangerous = findings ~= nil and #findings > 0
    local items: { UiNode } = {
        ui.icon("shield", { size = 16, color = if dangerous then "status-danger" else "icon-weak" }),
        ui.col({ gap = 1, grow = 1, minW = 0, shrink = true }, {
            ui.text(env.I18n:T("panel.title"), TITLE, { truncate = true, minW = 0 }),
            ui.text(env.I18n:T("panel.staged"), META),
        }),
    }
    if scanning then
        table.insert(items, ui.loader({ size = 12 }))
    end
    table.insert(
        items,
        ui.iconButton({
            key = "scan",
            icon = "refresh",
            label = env.I18n:T("panel.scan"),
            help = env.I18n:T("panel.scan"),
            size = "small",
            disabled = scanning,
            onPress = v:Handler(function()
                env.dispatch({ type = "scan", directory = directory })
            end),
        })
    )
    return ui.row({ w = "full", gap = 8, align = "center", minW = 0 }, items)
end

local function errorCard(env: Env, v: View, directory: string, message: string): UiNode
    return ui.col({ w = "full", gap = 6, pad = 8, radius = 6, fill = "status-danger-bg" }, {
        ui.text(
            env.I18n:T("panel.failed.title"),
            { size = 12, weight = "medium" :: FontWeight, lineHeight = 17, color = "status-danger-strong", wrap = true }
        ),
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
                env.dispatch({ type = "scan", directory = directory })
            end),
        }),
    })
end

local function intro(env: Env, v: View, directory: string): UiNode
    return ui.col({ w = "full", gap = 10, pad = 16, radius = 8, fill = "surface-1" }, {
        ui.row({ gap = 8, align = "center", minW = 0 }, {
            ui.icon("shield", { size = 18, color = "icon-weak" }),
            ui.text(env.I18n:T("intro.title"), TITLE, { grow = 1, minW = 0, wrap = true }),
        }),
        ui.text(env.I18n:T("intro.body"), META, { wrap = true }),
        ui.button({
            key = "scan-intro",
            text = env.I18n:T("panel.scan"),
            size = "small",
            variant = "primary",
            onPress = v:Handler(function()
                env.dispatch({ type = "scan", directory = directory })
            end),
        }),
    })
end

local function scanningCard(env: Env): UiNode
    return ui.col({ w = "full", minH = 140, center = true, gap = 8, pad = 24 }, {
        ui.loader({ size = 16 }),
        ui.text(env.I18n:T("panel.scanning"), META),
    })
end

local function cleanCard(env: Env): UiNode
    return ui.col({ w = "full", gap = 6, pad = 12, radius = 8, fill = "surface-1" }, {
        ui.row({ gap = 8, align = "center", minW = 0 }, {
            ui.icon("shield", { size = 18, color = "status-success" }),
            ui.text(env.I18n:T("status.clean.title"), TITLE, { color = "status-success", grow = 1, minW = 0 }),
        }),
        ui.text(env.I18n:T("status.clean.body"), META, { wrap = true }),
    })
end

local function dangerCard(env: Env, findings: { machine.Finding }): UiNode
    return ui.col({ w = "full", gap = 6, pad = 12, radius = 8, fill = "status-danger-bg" }, {
        ui.row({ gap = 8, align = "center", minW = 0 }, {
            ui.icon("shield", { size = 18, color = "status-danger-strong" }),
            ui.text(summary(env, findings), TITLE, {
                color = "status-danger-strong",
                grow = 1,
                minW = 0,
                wrap = true,
            }),
        }),
        ui.text(env.I18n:T("status.hint"), META, { wrap = true }),
    })
end

local function open(env: Env, sessionId: string, finding: machine.Finding)
    local ok, err = pcall(function()
        env.Workspace:OpenFile(sessionId, finding.path, {
            startLine = finding.line,
            endLine = finding.line,
            preview = true,
        })
        return nil
    end)
    if not ok then
        env.Toast:Error(env.I18n:T("error.title"), tostring(err))
    end
end

local function findingRow(env: Env, v: View, sessionId: string, finding: machine.Finding): UiNode
    return ui.row({
        key = `{finding.rule}:{finding.path}:{finding.line}`,
        w = "full",
        gap = 8,
        align = "center",
        pad = 4,
        radius = 5,
        hover = "surface-hover",
        role = "button",
        label = `{env.I18n:T(finding.label)} — {finding.path}:{finding.line}`,
        onPress = v:Handler(function()
            open(env, sessionId, finding)
        end),
    }, {
        ui.icon("shield", { size = 12, color = "status-danger" }),
        ui.text(env.I18n:T(finding.label), BODY, { grow = 1, minW = 0, truncate = true }),
        ui.text(`L{finding.line}`, MONO, { color = "text-weaker" }),
    })
end

local function findingsList(env: Env, v: View, sessionId: string, findings: { machine.Finding }): UiNode
    local children: { UiNode } = {
        ui.row({ w = "full", gap = 6, align = "center" }, {
            ui.text(env.I18n:T("findings.title"), LABEL),
            ui.text(tostring(#findings), META),
        }),
    }
    local groups: { [string]: { UiNode } } = {}
    local order: { string } = {}
    for _, finding in findings do
        local rows = groups[finding.path]
        if rows == nil then
            rows = {}
            groups[finding.path] = rows
            table.insert(order, finding.path)
        end
        table.insert(rows, findingRow(env, v, sessionId, finding))
    end
    for _, path in order do
        local rows = groups[path]
        local file: { UiNode } = {
            ui.row({ w = "full", gap = 6, align = "center", minW = 0 }, {
                ui.text(path, MONO, {
                    grow = 1,
                    minW = 0,
                    shrink = true,
                    truncate = true,
                    selectable = true,
                }),
                ui.text(tostring(#rows), META),
            }),
        }
        for _, row in rows do
            table.insert(file, row)
        end
        table.insert(children, ui.col({ key = `file:{path}`, w = "full", gap = 3 }, file))
    end
    return ui.col({ w = "full", gap = 10 }, children)
end

function view.panel(env: Env, v: View, props: PanelProps): UiNode?
    local directory = props.directory
    local version =
        `{env.version()}:{env.I18n:Locale().id}:{tostring(env.Server:IsLocal())}:{directory}:{props.sessionId}`
    return v:Memo("secrets-panel", version, function()
        if not env.Server:IsLocal() then
            return framed(notice(env, v, env.I18n:T("panel.remote.title"), env.I18n:T("panel.remote.body"), nil))
        end
        local findings = machine.findings(env.state, directory)
        local error = machine.error(env.state, directory)
        local scanning = machine.scanning(env.state, directory)
        local repo = machine.repo(env.state, directory)
        if repo == false then
            return framed(notice(env, v, env.I18n:T("panel.notRepo.title"), env.I18n:T("panel.notRepo.body"), nil))
        end
        local children: { UiNode } = {
            header(env, v, directory, scanning, findings),
        }
        if scanning then
            table.insert(children, ui.text(env.I18n:T("panel.scanning"), META))
        end
        if error then
            table.insert(children, errorCard(env, v, directory, error))
        end
        if scanning and findings == nil then
            table.insert(children, scanningCard(env))
        elseif findings == nil then
            -- The error card above carries the retry, so a failed first scan has no intro below it.
            if error == nil then
                table.insert(children, intro(env, v, directory))
            end
        elseif #findings == 0 then
            table.insert(children, cleanCard(env))
        else
            table.insert(children, dangerCard(env, findings))
            table.insert(children, findingsList(env, v, props.sessionId, findings))
        end
        return framed(ui.col({
            key = "secrets-body",
            w = "full",
            grow = 1,
            minH = 0,
            scrollY = true,
            gap = 12,
            pad = 12,
        }, children))
    end)
end

return view

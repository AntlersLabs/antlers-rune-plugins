--!strict
-- What the Antler Duck panel draws: the duck and its next question, the explanation field, and
-- the two buttons. A Quack moves the question on; Start over clears this session's note.

local ui = require("@opencode/ui")
local duck = require("./duck")

local view = {}

export type Env = {
    I18n: I18nService,
    message: Editor,
    step: SessionStoreValue<number>,
    quacks: StoreValue<number>,
    -- The window's change counter, so a step redraws the panel.
    version: () -> number,
    quack: (sessionId: string) -> (),
    reset: (sessionId: string) -> (),
}

-- Frozen styles are decoded once and copied per node.
local TITLE =
    table.freeze({ size = 13, weight = "medium" :: FontWeight, lineHeight = 18, color = "text-strong" } :: UiTextProps)
local LABEL =
    table.freeze({ size = 11, weight = "medium" :: FontWeight, lineHeight = 15, color = "text-weak" } :: UiTextProps)
local BODY = table.freeze({ size = 12, lineHeight = 17, color = "text-base" } :: UiTextProps)
local META = table.freeze({ size = 11, lineHeight = 15, color = "text-weaker" } :: UiTextProps)
local BRAND = table.freeze({
    size = 10,
    weight = "medium" :: FontWeight,
    lineHeight = 14,
    tracking = 0.02,
    color = "text-weaker",
} :: UiTextProps)
local PRODUCT = table.freeze({ size = 10, lineHeight = 14, color = "text-faint" } :: UiTextProps)

-- The brand's foot: the antler mark and the lab on the start, the product on the end.
local function footer(): UiNode
    return ui.col({ w = "full", shrink = false }, {
        ui.divider({ key = "brand-divider", color = "border-weak" }),
        ui.row({ w = "full", gap = 6, align = "center", px = 12, pt = 6, pb = 8, minW = 0 }, {
            ui.icon("antlers", { size = 12, color = "icon-weaker" }),
            ui.text("Antlers Labs", BRAND),
            ui.spacer(),
            ui.text("Antler Duck", PRODUCT),
        }),
    })
end

local function framed(body: UiNode): UiNode
    return ui.col({ key = "duck", w = "full", h = "full", minH = 0 }, { body, footer() })
end

local function header(env: Env, count: number): UiNode
    return ui.row({ w = "full", gap = 8, align = "center", minW = 0 }, {
        ui.icon("duck", { size = 16, color = "icon-weak" }),
        ui.col({ gap = 1, grow = 1, minW = 0, shrink = true }, {
            ui.text(env.I18n:T("panel.title"), TITLE, { truncate = true, minW = 0 }),
            ui.text(env.I18n:T("panel.subtitle"), META, { truncate = true, minW = 0 }),
        }),
        ui.pill({
            key = "quack-count",
            text = env.I18n:T("panel.count", { count = count }),
            icon = "duck",
            tone = "accent",
        }),
    })
end

local function bubble(env: Env, sessionId: string): UiNode
    local index = math.floor(env.step:Get(sessionId)) % #duck.QUESTIONS
    local question = duck.QUESTIONS[index + 1]
    return ui.col({ fill = "surface-1", radius = 10, pad = 10, gap = 4, grow = 1, minW = 0 }, {
        ui.text(env.I18n:T("duck.says"), LABEL),
        ui.text(env.I18n:T(question), BODY, { wrap = true, selectable = true }),
    })
end

function view.panel(env: Env, v: View, props: PanelProps): UiNode?
    local sessionId = props.sessionId
    local count = env.quacks:Get()
    local version =
        `{env.version()}:{env.message:Version()}:{env.step:Version()}:{env.quacks:Version()}:{env.I18n:Locale().id}:{sessionId}`
    return v:Memo("duck-panel", version, function()
        return framed(ui.col({
            key = "duck-body",
            w = "full",
            grow = 1,
            minH = 0,
            scrollY = true,
            gap = 12,
            pad = 12,
        }, {
            header(env, count),
            ui.row({ w = "full", gap = 10, align = "center", minW = 0 }, {
                ui.icon("duck", { size = 64, color = "icon-strong" }),
                bubble(env, sessionId),
            }),
            ui.text(env.I18n:T("panel.hint"), META, { wrap = true }),
            ui.col({ w = "full", gap = 6 }, {
                ui.text(env.I18n:T("panel.note"), LABEL),
                ui.field({
                    key = "duck-note",
                    editor = env.message,
                    label = env.I18n:T("panel.note"),
                    placeholder = env.I18n:T("panel.placeholder"),
                    multiline = true,
                    minH = 120,
                }),
            }),
            ui.row({ w = "full", gap = 6, wrap = true }, {
                ui.button({
                    key = "quack",
                    text = env.I18n:T("panel.quack"),
                    icon = "duck",
                    variant = "primary",
                    size = "small",
                    onPress = v:Handler(function()
                        env.quack(sessionId)
                    end),
                }),
                ui.button({
                    key = "reset",
                    text = env.I18n:T("panel.reset"),
                    variant = "ghost",
                    size = "small",
                    onPress = v:Handler(function()
                        env.reset(sessionId)
                    end),
                }),
            }),
        }))
    end)
end

return view

--!strict
-- Antlers Labs Antler Duck: a panel that asks the next debugging question while the user explains
-- the bug to it. The explanation and the question are kept per session; the Quack count is kept
-- for the whole app. Nothing here leaves the app.

local plugin = require("@opencode/plugin")
local duck = require("@self/duck")
local view = require("@self/view")

return plugin.defineWindow(function(ctx)
    local I18n = ctx:GetService("I18n")
    local Sessions = ctx:GetService("Sessions")
    local Store = ctx:GetService("Store")
    local Layout = ctx:GetService("Layout")
    local Toast = ctx:GetService("Toast")

    local note = Store:SessionValue("note", "") :: SessionStoreValue<string>
    local step = Store:SessionValue("step", 0) :: SessionStoreValue<number>
    local quacks = Store:Value("quacks", 0) :: StoreValue<number>
    local message = ctx:CreateEditor("")
    local changed = ctx:CreateSignal()
    -- The session whose note the editor holds; nil until the first panel is looked at.
    local active: string? = nil

    local function load(sessionId: string)
        if active == sessionId then
            return
        end
        active = sessionId
        local text = note:Get(sessionId)
        if message:Text() ~= text then
            message:SetText(text)
        end
    end

    message.Changed:Connect(function(text)
        if active ~= nil then
            note:Set(active, text)
        end
        changed:Fire()
    end)

    local function quack(sessionId: string)
        local nextStep = (math.floor(step:Get(sessionId)) + 1) % #duck.QUESTIONS
        step:Set(sessionId, nextStep)
        quacks:Set(quacks:Get() + 1)
        changed:Fire()
        if nextStep == 0 then
            Toast:Show({
                title = I18n:T("panel.fresh.title"),
                description = I18n:T("panel.fresh.body"),
                variant = "success",
            })
        end
    end

    local function reset(sessionId: string)
        step:Set(sessionId, 0)
        note:Set(sessionId, "")
        if active == sessionId then
            message:SetText("")
        end
        changed:Fire()
    end

    ctx:AddPanel({
        id = "duck",
        title = I18n:T("panel.title"),
        description = I18n:T("panel.description"),
        icon = "duck",
        width = 320,
        order = 32,
        mobile = {
            title = I18n:T("panel.title"),
            order = 32,
            kind = "tab",
            icon = "duck",
        },
        render = function(v, props)
            return view.panel({
                I18n = I18n,
                message = message,
                step = step,
                quacks = quacks,
                version = function()
                    return changed:Version()
                end,
                quack = quack,
                reset = reset,
            }, v, props)
        end,
        onFocus = function(props)
            load(props.sessionId)
            changed:Fire()
        end,
    })

    ctx:AddCommand({
        id = "open",
        title = I18n:T("command.open"),
        run = function()
            local session = Sessions:Routed()
            if session ~= nil then
                Layout:OpenPanel("duck", { sessionId = session.id })
                load(session.id)
            end
        end,
    })

    -- A panel restored with its session needs its note without a focus event.
    local current = Sessions:Routed()
    if current ~= nil and Layout:PanelState("duck", current.id) ~= "closed" then
        load(current.id)
    end
    Sessions.RoutedChanged:Connect(function(session)
        if session ~= nil and Layout:PanelState("duck", session.id) ~= "closed" then
            load(session.id)
            changed:Fire()
        end
    end)
end)

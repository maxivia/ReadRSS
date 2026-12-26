local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local Icons = require("readrss/ui/icons")
local _ = require("readrss/ui/zh")
local Dispatcher = require("dispatcher")
local Diagnostic = require("readrss/data/diagnostic")
local Memory = require("readrss/data/memory")
local active_view

local QuickRSS = WidgetContainer:extend{
    name = "readrss",
    is_doc_only = false,
}

-- Separate data directory and independent dispatcher actions. Register legacy
-- shortcut aliases only if original QuickRSS is not enabled.
function QuickRSS:_legacyEnabled()
    local ok, loader = pcall(require, "pluginloader")
    if not ok or not loader.loadPlugins then return false end
    local enabled = loader:loadPlugins()
    for _, plugin in ipairs(enabled or {}) do
        if plugin.name == "quickrss" then return true end
    end
    return false
end

function QuickRSS:init()
    Diagnostic.stage("ReadRSS 1.0.5-test.5: init",true)
    self._legacy_active = self:_legacyEnabled()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    Diagnostic.stage("init complete")
end

function QuickRSS:onDispatcherRegisterActions()
    Dispatcher:registerAction("readrss_open", {
        category="none", event="ReadRSSOpen", title="ReadRSS 新闻", general=true,
    })
    Dispatcher:registerAction("readrss_today", {
        category="none", event="ReadRSSToday", title="ReadRSS 今日新闻", general=true,
    })
    if self._legacy_active then return end
    Dispatcher:registerAction("quickrss_open", {
        category="none", event="QuickRSSOpen", title="ReadRSS 新闻（旧快捷操作兼容）", general=true,
    })
    Dispatcher:registerAction("quickrss_today", {
        category="none", event="QuickRSSToday", title="ReadRSS 今日新闻（旧快捷操作兼容）", general=true,
    })
end

function QuickRSS:_open(today)
    -- One live ReadRSS view across dispatcher shortcuts and plugin instances.
    -- A second in-memory cache could overwrite newer article flags on close.
    if active_view and not active_view._closed then
        if not active_view._reading and active_view.filter_today~=today and active_view._switchView then
            active_view:_switchView(today)
        end
        return
    end
    Memory.collect()
    Diagnostic.stage("open requested; "..Memory.describe())
    local ok, err=xpcall(function()
        local QuickRSSUI = require("readrss/ui/feed_view")
        Diagnostic.stage("feed module loaded")
        local widget
        widget=QuickRSSUI:new{start_today=today,safe_thumbnails=false,on_closed=function()
            if active_view==widget then active_view=nil end
        end}
        Diagnostic.stage("widget constructed")
        UIManager:show(widget)
        active_view=widget
        Diagnostic.stage("UIManager show returned")
    end, Diagnostic.trace)
    if not ok then
        -- Report without attempting any cache deletion or retry.
        Diagnostic.stage("open Lua error: "..tostring(err):sub(1,8000))
        UIManager:show(require("ui/widget/infomessage"):new{
            text="ReadRSS 打开失败，原新闻缓存未清除。\n请将 koreader/readrss/readrss-startup.log 发给维护者。\n"..tostring(err):sub(1,600),
        })
    end
end
function QuickRSS:onReadRSSOpen()
    self:_open(false)
    return true
end
function QuickRSS:onReadRSSToday()
    self:_open(true)
    return true
end
function QuickRSS:onQuickRSSOpen()
    if self._legacy_active then return end
    self:_open(false)
    return true
end
function QuickRSS:onQuickRSSToday()
    if self._legacy_active then return end
    self:_open(true)
    return true
end

function QuickRSS:addToMainMenu(menu_items)
    menu_items.readrss = {
        text = Icons.FEEDS .. " " .. "ReadRSS",
        sorting_hint = "search",
        callback = function()
            self:_open(false)
        end,
    }
end

return QuickRSS

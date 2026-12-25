local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local Icons = require("readrss/ui/icons")
local _ = require("readrss/ui/zh")
local Dispatcher = require("dispatcher")

local QuickRSS = WidgetContainer:extend{
    name = "readrss",
    is_doc_only = false,
}

-- Both plugins share the old data directory and legacy shortcut IDs. Refuse
-- to use these while the original is enabled; do not modify other plugins.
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
    self._legacy_active = self:_legacyEnabled()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function QuickRSS:onDispatcherRegisterActions()
    if self._legacy_active then return end
    Dispatcher:registerAction("quickrss_open", {
        category="none", event="QuickRSSOpen", title="ReadRSS 新闻", general=true,
    })
    Dispatcher:registerAction("quickrss_today", {
        category="none", event="QuickRSSToday", title="ReadRSS 今日新闻", general=true,
    })
end

function QuickRSS:_open(today)
    if self._legacy_active then
        UIManager:show(require("ui/widget/infomessage"):new{
            text = "请先在 KOReader 插件管理中禁用旧 QuickRSS（quickrss.koplugin），重启后再打开 ReadRSS。请保留 koreader/quickrss 数据目录。",
        })
        return
    end
    local QuickRSSUI = require("readrss/ui/feed_view")
    UIManager:show(QuickRSSUI:new{start_today=today})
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

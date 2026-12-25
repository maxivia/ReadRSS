local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local Icons = require("modules/ui/icons")
local _ = require("modules/ui/zh")
local Dispatcher = require("dispatcher")

local QuickRSS = WidgetContainer:extend{
    name = "quickrss",
    is_doc_only = false,
}

function QuickRSS:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function QuickRSS:onDispatcherRegisterActions()
    Dispatcher:registerAction("quickrss_open", {
        category="none", event="QuickRSSOpen", title="ReadRSS 新闻", general=true,
    })
    Dispatcher:registerAction("quickrss_today", {
        category="none", event="QuickRSSToday", title="ReadRSS 今日新闻", general=true,
    })
end

function QuickRSS:_open(today)
    local QuickRSSUI = require("modules/ui/feed_view")
    UIManager:show(QuickRSSUI:new{start_today=today})
end
function QuickRSS:onQuickRSSOpen()
    self:_open(false)
    return true
end
function QuickRSS:onQuickRSSToday()
    self:_open(true)
    return true
end

function QuickRSS:addToMainMenu(menu_items)
    menu_items.quickrss = {
        text = Icons.FEEDS .. " " .. "ReadRSS",
        sorting_hint = "search",
        callback = function()
            self:_open(false)
        end,
    }
end

return QuickRSS

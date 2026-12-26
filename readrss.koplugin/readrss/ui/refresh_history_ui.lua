local History=require("readrss/data/refresh_history")
local Hub=require("readrss/data/hub_failover")
local Config=require("readrss/data/config")
local Menu=require("ui/widget/menu")
local TextViewer=require("ui/widget/textviewer")
local UIManager=require("ui/uimanager")

local UI={}
local function summary(record)
    local msg="完成 "..record.done.."/"..record.total.." · 失败 "..record.failed
    if record.completed_at and record.completed_at>0 then
        msg=os.date("%Y-%m-%d %H:%M:%S",record.completed_at).."\n"..msg
    end
    if record.source then msg=msg.."\n订阅："..record.source end
    if record.hub_instance then msg=msg.."\n使用实例："..record.hub_instance end
    if record.hub_health then msg=msg.."\n公共实例可连接 "..record.hub_health.available.."/"..record.hub_health.total end
    if record.switched and #record.switched>0 then msg=msg.."\n\n使用不同实例 "..#record.switched.." 个源\n"..table.concat(record.switched,"\n") end
    if record.errors and #record.errors>0 then msg=msg.."\n\n失败详情\n"..table.concat(record.errors,"\n") end
    if record.truncated then msg=msg.."\n\n历史记录达到安全体积限制，部分详细信息未保留。" end
    return msg
end
local function menu(title,items,back)
    local m
    m=Menu:new{title=title,item_table=items,covers_fullscreen=true,is_borderless=true,is_popout=false,
        title_bar_fm_style=true,
        onMenuSelect=function(widget,item)
            if not item.callback then return end
            UIManager:close(widget);item.callback()
        end,
        close_callback=back}
    UIManager:show(m)
end
function UI.open(view)
    local root,details
    details=function(record)
        local failures=History.currentFailures(record,Config.getFeeds())
        local eligible=Hub.eligible(failures)
        local rows={
            {text="成功 "..(record.done-record.failed).."/"..record.total.." · 失败 "..record.failed},
            {text="查看完整记录",callback=function()
                details(record);UIManager:show(TextViewer:new{title="刷新结果详情",text=summary(record)})
            end},
        }
        if #failures>0 then
            rows[#rows+1]={text="使用当前实例重试失败源",mandatory=tostring(#failures),bold=true,callback=function()
                view:_retryRecord(record)
            end}
            rows[#rows+1]={text="检测本次失败源",mandatory=tostring(#failures),callback=function()
                view:_openCatalog(true,record)
            end}
        end
        if #eligible>0 then
            rows[#rows+1]={text="检查可切换的 RSSHub 备用路径",mandatory=tostring(#eligible),callback=function()
                view:_openCatalog("alternatives",record)
            end}
            for _,f in ipairs(eligible) do
                local feed=f
                rows[#rows+1]={text="检查 · "..feed.name,mandatory="RSSHub",callback=function()
                    view:_openCatalog("alternatives",{failed_feeds={feed}})
                end}
            end
        else
            rows[#rows+1]={text="没有可检查的公共 RSSHub 失败源"}
        end
        rows[#rows+1]={text="检测当前公共实例",callback=function()view:_openCatalog("instances")end}
        rows[#rows+1]={text="返回刷新记录",callback=root}
        menu("刷新记录 · "..os.date("%m-%d %H:%M",record.completed_at or os.time()),rows,root)
    end
    root=function()
        local rows={}
        local records=History.load()
        if view._last_refresh and not view._last_refresh.history_saved then
            table.insert(records,1,History.snapshot(view._last_refresh))
        end
        if view._refresh then
            local running=view._refresh
            rows[#rows+1]={text="正在刷新",mandatory=running.done.."/"..running.total,callback=function()
                root();UIManager:show(TextViewer:new{title="当前刷新进度",text=summary(running)})
            end}
        end
        for i,r in ipairs(records) do
            local record=r
            local label=i==1 and "最近一次" or "历史记录"
            local timestamp=os.date("%m-%d %H:%M:%S",r.completed_at)
            rows[#rows+1]={text=label.." · "..timestamp..(r.source and (" · "..r.source) or ""),
                mandatory=(r.done-r.failed).."/"..r.total,callback=function()details(record)end}
        end
        if #records==0 and not view._refresh then rows[#rows+1]={text="尚无刷新记录"} end
        rows[#rows+1]={text="检测当前公共实例",callback=function()view:_openCatalog("instances")end}
        menu("ReadRSS 刷新结果",rows,function()end)
    end
    root()
end
return UI

-- Show the latest result first; all recovery operations are here.
local History=require("readrss/data/refresh_history")
local Hub=require("readrss/data/hub_failover")
local Config=require("readrss/data/config")
local Nav=require("readrss/ui/nav_menu")
local TextViewer=require("ui/widget/textviewer")
local UIManager=require("ui/uimanager")
local UI={}
local function instances(record)
    local result={}
    for _,base in ipairs(record.hub_instances or {}) do result[#result+1]=base end
    if #result==0 and record.hub_instance then result[1]=record.hub_instance end
    return result
end
local function summary(record)
    local msg=os.date("%Y-%m-%d %H:%M:%S",record.completed_at or os.time())
        .."\n成功 "..(record.done-record.failed).."/"..record.total.." · 失败 "..record.failed
    if record.source then msg=msg.."\n订阅："..record.source end
    local used=instances(record)
    if #used>0 then msg=msg.."\n本次使用：\n"..table.concat(used,"\n") end
    if record.errors and #record.errors>0 then msg=msg.."\n\n失败详情\n"..table.concat(record.errors,"\n") end
    if record.truncated then msg=msg.."\n\n部分详情超出历史保存上限。" end
    return msg
end
function UI.open(view)
    local details,history
    local records=History.load()
    if view._last_refresh and not view._last_refresh.history_saved then
        table.insert(records,1,History.snapshot(view._last_refresh))
    end
    details=function(record,back)
        local running=view._refresh
        if not record then
            local rows={}
            if running then rows[1]=Nav.row("正在更新",running.done.."/"..running.total) end
            rows[#rows+1]={text="尚无刷新记录"}
            Nav.show("刷新结果",rows,back);return
        end
        local failures=History.currentFailures(record,Config.getFeeds())
        local eligible=Hub.eligible(failures)
        local used=instances(record)
        local rows={Nav.section("刷新时间 · "..os.date("%m-%d %H:%M",record.completed_at or os.time())),
            Nav.row("刷新成功",(record.done-record.failed).."/"..record.total),
        }
        if running then table.insert(rows,1,Nav.row("正在更新",running.done.."/"..running.total)) end
        if #used>0 then
            rows[#rows+1]=Nav.section("本次使用")
            for _,base in ipairs(used) do
                rows[#rows+1]=Nav.row(base,nil,function()
                    details(record,back)
                    UIManager:show(TextViewer:new{title="本次使用",text=table.concat(used,"\n")})
                end)
            end
        end
        if #failures>0 then
            rows[#rows+1]=Nav.section("处理失败订阅")
            if #eligible>0 then rows[#rows+1]=Nav.row("切换实例并重试",#eligible.." 个",function()
                view:_chooseRetryInstance(record,function()details(record,back)end)
            end) end
            rows[#rows+1]=Nav.row("重试失败订阅",#failures.." 个",function()view:_retryRecord(record)end)
        end
        rows[#rows+1]=Nav.row("失败详情",record.failed.." 个",function()
            details(record,back)
            UIManager:show(TextViewer:new{title="刷新结果详情",text=summary(record)})
        end)
        rows[#rows+1]=Nav.row("历史记录",nil,history)
        Nav.show("刷新结果",rows,back)
    end
    history=function()
        local rows={}
        for _,r in ipairs(records) do
            local record=r
            rows[#rows+1]=Nav.row(os.date("%m-%d %H:%M:%S",r.completed_at)..(r.source and " · "..r.source or ""),
                (r.done-r.failed).."/"..r.total,function()details(record,history)end)
        end
        Nav.show("历史记录",rows,function()details(records[1])end)
    end
    details(records[1])
end
return UI

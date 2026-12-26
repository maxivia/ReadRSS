-- Latest refresh first. A visible live result follows the same refresh state
-- as the home title; no network requests, cache reloads or image work.
local History=require("readrss/data/refresh_history")
local Hub=require("readrss/data/hub_failover")
local Config=require("readrss/data/config")
local Nav=require("readrss/ui/nav_menu")
local TextViewer=require("ui/widget/textviewer")
local UIManager=require("ui/uimanager")
local UI={}
local TITLE="刷新结果"
local function instances(record)
    local result,seen={},{}
    for key,value in pairs(record.hub_instances or {}) do
        local base=type(key)=="string" and value==true and key or (type(key)=="number" and value or nil)
        if type(base)=="string" and not seen[base] and #result<64 then
            result[#result+1]=base;seen[base]=true
        end
    end
    table.sort(result)
    if #result==0 and record.hub_instance then result[1]=record.hub_instance end
    return result
end
local function summary(record)
    local msg=os.date("%Y-%m-%d %H:%M:%S",record.completed_at or os.time())
        .."\n成功 "..(record.done-record.failed).."/"..record.total.." · 失败 "..record.failed
    if record.stopped then msg=msg.."\n已停止 · 处理 "..record.done.."/"..record.total end
    if record.cache_save_failed then msg=msg.."\n缓存保存失败" end
    if record.source then msg=msg.."\n订阅："..record.source end
    local used=instances(record)
    if #used>0 then msg=msg.."\n本次使用：\n"..table.concat(used,"\n") end
    if record.errors and #record.errors>0 then msg=msg.."\n\n失败详情\n"..table.concat(record.errors,"\n") end
    if record.truncated then msg=msg.."\n\n部分详情超出历史保存上限。" end
    return msg
end
function UI.open(view)
    local details,history,root,live
    local function records()
        local list=History.load()
        if view._last_refresh and not view._last_refresh.history_saved then
            table.insert(list,1,History.snapshot(view._last_refresh))
        end
        return list
    end
    local function stopLive()
        live=nil -- queued callback checks the session identity before painting
    end
    local function instanceRows(rows,record,action)
        local used=instances(record)
        if #used>0 then
            rows[#rows+1]=Nav.section("本次使用")
            for _,base in ipairs(used) do rows[#rows+1]=Nav.row(base,nil,action) end
        end
    end
    details=function(record,back)
        stopLive()
        if not record then Nav.show(TITLE,{{text="尚无刷新记录"}},back);return end
        local failures=History.currentFailures(record,Config.getFeeds())
        local eligible=Hub.eligible(failures)
        local rows={Nav.section("刷新时间 · "..os.date("%m-%d %H:%M",record.completed_at or os.time())),
            Nav.row(record.stopped and "已停止更新" or "刷新成功",(record.done-record.failed).."/"..record.total),
        }
        if record.stopped then rows[#rows+1]=Nav.row("已处理",record.done.."/"..record.total) end
        if record.cache_save_failed then rows[#rows+1]=Nav.row("缓存保存失败","检查存储空间") end
        instanceRows(rows,record,function()
            details(record,back)
            UIManager:show(TextViewer:new{title="本次使用",text=table.concat(instances(record),"\n")})
        end)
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
        Nav.show(TITLE,rows,back)
    end
    history=function()
        stopLive()
        local rows={}
        for _,r in ipairs(records()) do
            local record=r
            rows[#rows+1]=Nav.row(os.date("%m-%d %H:%M:%S",r.completed_at)..(r.source and " · "..r.source or "")..(r.stopped and " · 已停止" or ""),
                (r.done-r.failed).."/"..r.total,function()details(record,history)end)
        end
        if #rows==0 then rows[1]={text="尚无刷新记录"} end
        Nav.show("历史记录",rows,root)
    end
    local function activeRows(state,progress,stopped)
        local rows={
            Nav.row(stopped and "已停止更新" or "正在更新",progress),
            Nav.row("成功",tostring(state.done-state.failed)),
            Nav.row("失败",tostring(state.failed)),
        }
        if state.source then rows[#rows+1]=Nav.row("更新范围",state.source) end
        instanceRows(rows,state)
        if not stopped then rows[#rows+1]=Nav.row("历史记录",nil,history)
        else
            rows[#rows+1]=Nav.row("失败详情",state.failed.." 个",function()
                Nav.show(TITLE,activeRows(state,progress,true))
                UIManager:show(TextViewer:new{title="刷新结果详情",text=summary(state)})
            end)
            rows[#rows+1]=Nav.row("历史记录",nil,history)
        end
        return rows
    end
    local function signature(rows)
        local parts={}
        for _,r in ipairs(rows) do
            parts[#parts+1]=r.text;parts[#parts+1]=r.mandatory or ""
        end
        return table.concat(parts,"\0")
    end
    local function showLive(state)
        stopLive()
        local session={state=state}
        live=session
        local function back() if live==session then stopLive()end end
        local function progress()
            return (view._refreshProgressLabel and view:_refreshProgressLabel()) or state.done.."/"..state.total
        end
        local function render()
            local rows=activeRows(state,progress(),false)
            session.signature=signature(rows)
            session.menu=Nav.show(TITLE,rows,back)
        end
        render()
        local function tick()
            if live~=session then return end
            if view._closed then stopLive();return end
            if view._refresh~=state then
                stopLive()
                UIManager:close(session.menu)
                if state.finalized or view._last_refresh==state then
                    details(History.snapshot(state))
                elseif view._refresh then
                    root()
                else
                    Nav.show(TITLE,activeRows(state,state.done.."/"..state.total,true))
                end
                return
            end
            local rows=activeRows(state,progress(),false)
            local key=signature(rows)
            if key~=session.signature then
                session.signature=key
                -- Native menu updates only when displayed values change,
                -- bounded to once a second rather than per fetch worker.
                if session.menu.switchItemTable then
                    session.menu:switchItemTable(TITLE,rows)
                else
                    UIManager:close(session.menu)
                    session.menu=Nav.show(TITLE,rows,back)
                end
            end
            UIManager:scheduleIn(1,tick)
        end
        UIManager:scheduleIn(1,tick)
    end
    root=function()
        if view._refresh then showLive(view._refresh)
        else details(records()[1]) end
    end
    root()
end
return UI

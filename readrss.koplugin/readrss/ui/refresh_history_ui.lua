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
    if record.new_count~=nil then
        msg=msg.."\n服务器返回 "..record.received_count.." 条 · 有效正文 "..record.readable_count.." 篇 · 新增 "..record.new_count.." 篇"
    end
    if record.source then msg=msg.."\n订阅："..record.source end
    local used=instances(record)
    if #used>0 then msg=msg.."\n本次使用：\n"..table.concat(used,"\n") end
    local reason=require("readrss/data/instance_settings").reasonLabel(record.hub_selection_reason)
    if reason then msg=msg.."\n选择原因："..reason end
    if record.hub_local_probe then msg=msg.."\n本地检测："..record.hub_local_probe end
    if record.hub_local_probe_error then msg=msg.."\n检测结果："..record.hub_local_probe_error end
    if record.errors and #record.errors>0 then msg=msg.."\n\n失败详情\n"..table.concat(record.errors,"\n") end
    if record.feed_details and #record.feed_details>0 then
        local lines,bytes={},0
        for _,d in ipairs(record.feed_details) do
            local status=d.ok and ("返回 "..d.received.." · 有效 "..d.readable.." · 新增 "..d.added) or d.error
            if d.cache_status=="HIT" then status=status.." · RSSHub 缓存命中"
            elseif d.cache_status=="MISS" then status=status.." · RSSHub 未命中缓存" end
            local line=d.name.."："..status.."\n"..d.requested
            if bytes+#line>32768 then
                lines[#lines+1]="其余详情见 readrss/refresh_history.json"
                break
            end
            lines[#lines+1]=line;bytes=bytes+#line
        end
        msg=msg.."\n\n订阅更新详情\n"..table.concat(lines,"\n\n")
    end
    if record.truncated then msg=msg.."\n\n部分详情超出历史保存上限。" end
    return msg
end
function UI.open(view,on_close)
    local details,history,root,live,unsubscribe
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
    unsubscribe=function(record,back)
        stopLive()
        local rows={}
        for _,feed in ipairs(History.currentFailures(record,Config.getFeeds())) do
            local selected=feed
            rows[#rows+1]=Nav.row(selected.name,"退订",function()
                local menu=unsubscribe(record,back)
                if view._refresh then
                    view:_notify("请在本次刷新结束后退订")
                    return
                end
                UIManager:show(require("ui/widget/confirmbox"):new{
                    text="退订「"..selected.name.."」？\n仅停止以后更新，已下载新闻、收藏和刷新历史不删除。",
                    ok_text="退订",
                    ok_callback=function()
                        if view._refresh then view:_notify("请在本次刷新结束后退订");return end
                        -- Re-read the actual saved subscriptions at confirmation.
                        -- Never remove an unrelated feed with the same name.
                        local remaining,removed={},false
                        for _,f in ipairs(Config.getFeeds()) do
                            if f.url==selected.url then removed=true
                            else remaining[#remaining+1]=f end
                        end
                        if not removed then
                            UIManager:close(menu);unsubscribe(record,back)
                            view:_notify("该订阅已退订");return
                        end
                        if not Config.saveFeeds(remaining) then
                            view:_notify("退订失败，原订阅未更改");return
                        end
                        if view._updateFilterButton then view:_updateFilterButton() end
                        UIManager:close(menu);unsubscribe(record,back)
                        view:_notify("已退订「"..selected.name.."」")
                    end,
                })
            end)
        end
        if #rows==0 then rows[1]={text="没有仍在订阅的失败源"} end
        return Nav.show("退订失败源",rows,function()details(record,back)end)
    end
    details=function(record,back)
        stopLive()
        if not record then Nav.show(TITLE,{{text="尚无刷新记录"}},back);return end
        local failures=History.currentFailures(record,Config.getFeeds())
        local eligible=Hub.eligible(failures)
        local rows={Nav.section("刷新时间 · "..os.date("%m-%d %H:%M",record.completed_at or os.time())),
            Nav.row(record.stopped and "已停止更新" or "刷新成功",(record.done-record.failed).."/"..record.total),
        }
        if record.new_count~=nil then rows[#rows+1]=Nav.row("新增新闻",record.new_count.." 篇") end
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
            rows[#rows+1]=Nav.row("退订失败源",#failures.." 个",function()unsubscribe(record,back)end)
        end
        rows[#rows+1]=Nav.row("更新详情",record.failed>0 and ("失败 "..record.failed.." 个") or nil,function()
            details(record,back)
            UIManager:show(TextViewer:new{title="刷新结果详情",text=summary(record)})
        end)
        rows[#rows+1]=Nav.row("分享诊断报告",nil,function()
            details(record,back)
            require("readrss/ui/share_diagnostics").open(record)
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
        if state.new_count~=nil then rows[#rows+1]=Nav.row("新增新闻",state.new_count.." 篇") end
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
        local function back() if live==session then stopLive();if on_close then on_close()end end end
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
                    details(History.snapshot(state),on_close)
                elseif view._refresh then
                    root()
                else
                    Nav.show(TITLE,activeRows(state,state.done.."/"..state.total,true),on_close)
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
        else details(records()[1],on_close) end
    end
    root()
end
return UI

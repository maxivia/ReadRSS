-- Generate a concise report from locally stored refresh data only.
-- No article bodies, account credentials, complete OPML or automatic upload.
local R={MAX_BYTES=98304}
local function clean(value)
    if type(value)~="string" then return "" end
    return value:gsub("[%c]"," "):gsub("%s+"," ")
end
local function errorText(value)
    local s=clean(value)
    -- Errors from network libraries can contain full URLs or authorization.
    -- The safe actual route is reported separately, never the raw error URL.
    s=s:gsub("https?://[^%s]+","<地址已省略>")
         :gsub("[Aa]uthorization%s*[:=]%s*[^;]+","<认证信息已省略>")
         :gsub("[Bb]earer%s+[^%s]+","<认证信息已省略>")
    return s:sub(1,500)
end
local function safeAddress(value)
    local s=clean(value)
    local profiles={}
    local ok,config=pcall(require,"readrss/data/config")
    if ok and config.getHubProfiles then
        local good,p=pcall(config.getHubProfiles)
        if good then profiles=p end
    end
    s=require("readrss/data/instance_settings").redact(s,profiles)
    -- Preserve diagnostic parameters without sharing arbitrary query values.
    s=s:gsub("(https?://)[^/%s@]+@","%1<凭据已省略>@")
    s=s:gsub("([?&])([%w_%-]+)=([^&%s]+)",function(sep,key,val)
        local k=key:lower()
        if (k=="limit" or k=="filter_time") and val:match("^%d+$") then return sep..key.."="..val end
        return sep..key.."=<已省略>"
    end)
    return s:sub(1,900)
end
function R.format(record,version)
    local lines,bytes={},0
    local truncated=false
    local function add(s)
        if bytes+#s+1>R.MAX_BYTES-120 then truncated=true;return false end
        lines[#lines+1]=s;bytes=bytes+#s+1;return true
    end
    add("ReadRSS 诊断报告 · "..clean(version))
    add("时间："..os.date("%Y-%m-%d %H:%M:%S",record.completed_at or os.time()))
    local done,failed,total=tonumber(record.done) or 0,tonumber(record.failed) or 0,tonumber(record.total) or 0
    add((record.stopped and "已停止" or "已结束").."；处理 "..done.."/"..total.."；成功 "..math.max(0,done-failed).."；失败 "..failed)
    if record.new_count~=nil then
        add("服务器条目 "..record.received_count.."；有效正文 "..record.readable_count.."；新增 "..record.new_count)
    end
    if record.source then add("范围："..clean(record.source)) end
    if record.cache_save_failed then add("缓存保存失败") end
    if record.hub_instances and #record.hub_instances>0 then
        for _,addr in ipairs(record.hub_instances) do if not add("实例："..safeAddress(addr)) then break end end
    elseif record.hub_instance then add("实例："..safeAddress(record.hub_instance)) end
    local reason=require("readrss/data/instance_settings").reasonLabel(record.hub_selection_reason)
    if reason then add("选择原因："..reason) end
    if record.hub_local_probe then add("本地检测："..safeAddress(record.hub_local_probe)) end
    if record.hub_local_probe_error then add("检测结果："..errorText(record.hub_local_probe_error)) end
    if record.feed_details and #record.feed_details>0 then
        for _,d in ipairs(record.feed_details) do
            local status=d.ok and ("返回 "..d.received.."；有效 "..d.readable.."；新增 "..d.added) or errorText(d.error)
            if d.cache_status then status=status.."；RSSHub cache="..d.cache_status end
            if not add(clean(d.name).."："..status.."\n  "..safeAddress(d.requested)) then break end
            if type(d.network_trace)=="string" and d.network_trace~="" then
                if not add("  网络阶段（毫秒）\n"..d.network_trace:sub(1,12500)) then break end
            end
        end
    else
        for _,err in ipairs(record.errors or {}) do if not add(errorText(err)) then break end end
    end
    if truncated or record.truncated then lines[#lines+1]="部分详情超出安全体积上限，完整记录保留在设备本地。" end
    return table.concat(lines,"\n")
end
return R

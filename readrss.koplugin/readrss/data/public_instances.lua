-- Official docs registry, not arbitrary mirror discovery. Read literal URLs
-- from the official Vue component only; never execute downloaded code.
local Network=require("readrss/data/network")
local snapshot=require("readrss/data/public_instance_snapshot")
local P={SOURCE="https://raw.githubusercontent.com/RSSNext/rsshub-docs/main/.vitepress/theme/components/InstanceList.vue"}
local official="https://rsshub.app"
local cached,day,last_attempt,last_scan
local historical={}
local function dnsSettings()
    local ok,s=pcall(function()return require("readrss/data/config").getArticleSettings()end)
    return ok and s or nil
end
local function applyDNS(settings)
    if Network.applyCustomDNS then Network.applyCustomDNS(settings) end
end
local function valid(base)
    if type(base)~="string" then return nil end
    base=base:gsub("/+$","")
    local host,path=base:match("^https://([%w%.%-]+)(.*)$")
    if not host or not host:match("^[%w][%w%.%-]*%.[%a][%w%-]*$") or host:find("%.%.")
        or host:match("%.local$") or host:match("%.internal$")
        or path:find("..",1,true) or not path:match("^[/A-Za-z0-9_%-]*$") then return nil end
    return base
end
local function clean(list)
    local out,seen={official},{[official]=true}
    for _,url in ipairs(list or {}) do
        local base=valid(url)
        if not base then return nil end
        if not seen[base] then seen[base]=true;out[#out+1]=base end
        if #out>64 then return nil end
    end
    if #out<2 then return nil end
    return out
end
function P.parse(raw)
    if type(raw)~="string" or #raw>128*1024 then return nil,"实例列表格式异常" end
    local body=raw:match("const%s+instances%s*=%s*%[(.-)%]%s*;")
    if not body then return nil,"实例列表结构变化" end
    local entries={}
    for line in body:gmatch("[^\r\n]+") do
        local url=line:match("^%s*url:%s*['\"]([^'\"]+)['\"]%s*,?%s*$")
        if url then entries[#entries+1]=url
        elseif line:match("^%s*url%s*:") then return nil,"实例地址字段异常" end
    end
    local result=clean(entries)
    if not result then return nil,"实例列表无效" end
    return result
end
local function filename()
    local ok,storage=pcall(require,"datastorage")
    if ok then return storage:getDataDir().."/readrss/public_instances.txt" end
end
local function load()
    if cached then return end
    cached=snapshot;day="2026-12-26"
    local file=filename()
    local f=file and io.open(file,"rb")
    if not f then return end
    local raw=f:read(128*1024+1);f:close()
    if not raw or #raw>128*1024 then return end
    local date,rest=raw:match("^(%d%d%d%d%-%d%d%-%d%d)\n(.*)$")
    if not date then return end
    local rows,history={},{}
    local in_history=false
    for url in rest:gmatch("[^\r\n]+") do
        if url=="#history" then in_history=true
        elseif in_history then
            if not valid(url) or #history>=128 then return end
            history[#history+1]=url
        else rows[#rows+1]=url end
    end
    local verified=clean(rows)
    if verified then cached=verified;day=date;historical=history end
end
function P.list()
    load()
    local copy={}
    for i,b in ipairs(cached) do copy[i]=b end
    return copy
end
function P.date() load();return day end
-- Session-only measurements; never treated as a current-network verdict.
function P.lastScan()return last_scan end
function P.known()
    local known={}
    -- Retired endpoints remain recognizable as original RSSHub routes, but
    -- aren't auto-selected from the old snapshot after an official update.
    for _,b in ipairs(snapshot) do known[b]=true end
    for _,b in ipairs(P.list()) do known[b]=true end
    for _,b in ipairs(historical) do known[b]=true end
    return known
end
function P.refresh(owner,force,callback)
    load()
    local today=os.date("%Y-%m-%d")
    if not force and (day==today or last_attempt==today) then callback(P.list());return end
    local settings=dnsSettings()
    require("readrss/data/worker"):submit(owner,1,15,function()
        applyDNS(settings)
        local raw,err=Network.get(P.SOURCE,{block=4,total=10,limit=128*1024,accept="text/plain",no_redirect=true})
        if not raw then return nil,err end
        return P.parse(raw)
    end,function(list,err)
        last_attempt=today -- cancelled work does not consume the daily check
        if list then
            local seen={}
            for _,b in ipairs(historical) do seen[b]=true end
            for _,b in ipairs(cached) do
                if not seen[b] then historical[#historical+1]=b;seen[b]=true end
            end
            while #historical>128 do table.remove(historical,1) end
            cached=list;day=today
            local file=filename()
            local f=file and io.open(file..".tmp","wb")
            if f then
                local ok=f:write(today.."\n"..table.concat(list,"\n").."\n#history\n"..table.concat(historical,"\n").."\n")
                local closed=f:close()
                if ok and closed then os.rename(file..".tmp",file) else os.remove(file..".tmp") end
            end
        end
        callback(P.list(),err)
    end)
end
local function now()
    local ok,socket=pcall(require,"socket")
    if ok and socket.gettime then return socket.gettime() end
    return os.time()
end
-- Health endpoint from the official public-instance table. A successful
-- health probe means reachable, not that every route can produce RSS.
function P.scan(owner,callback,on_progress,force_list)
    local settings=dnsSettings()
    P.refresh(owner,force_list,function(list,update_err)
        local state={total=#list,done=0,available=0,results={},update_err=update_err}
        if on_progress then on_progress(state) end
        local Worker=require("readrss/data/worker")
        for i,b in ipairs(list) do
            local idx,base=i,b
            Worker:submit(owner,1,8,function()
                applyDNS(settings)
                local started=now()
                local raw,err=Network.get(base.."/healthz",{block=3,total=5,limit=2048,accept="text/plain",no_redirect=true})
                if not raw then return nil,err end
                if raw:match("^%s*(.-)%s*$"):lower()~="ok" then return nil,"健康接口返回非 OK 内容" end
                return {ms=math.max(0,math.floor((now()-started)*1000))}
            end,function(result,err)
                local row={base=base,ok=result~=nil,ms=result and result.ms,error=err,index=idx}
                state.results[idx]=row
                state.done=state.done+1
                if row.ok then state.available=state.available+1 end
                if on_progress then on_progress(state) end
                if state.done==state.total then
                    state.checked_at=os.time();state.ranked={}
                    for _,r in ipairs(state.results) do if r.ok then state.ranked[#state.ranked+1]=r end end
                    table.sort(state.ranked,function(a,b)if a.ms==b.ms then return a.index<b.index end;return a.ms<b.ms end)
                    last_scan=state
                    callback(state)
                end
            end)
        end
    end)
end
return P

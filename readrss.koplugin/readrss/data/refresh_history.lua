-- Compact local history. Never serialize article bodies, workers, network
-- state, or callbacks. Store only completed refresh metadata.
local History={MAX_RECORDS=10,MAX_BYTES=1024*1024,MAX_DETAILS=500}
local function filename()
    local ok,storage=pcall(require,"datastorage")
    if ok then return storage:getDataDir().."/readrss/refresh_history.json" end
end
local function str(value,limit)
    if type(value)~="string" then return "" end
    if #value<=limit then return value end
    local n=limit
    while n>0 and value:byte(n+1) and value:byte(n+1)>=128 and value:byte(n+1)<192 do n=n-1 end
    return value:sub(1,n).."…"
end
local function n(value) return math.max(0,math.floor(tonumber(value) or 0)) end
function History.snapshot(state)
    local r={started_at=n(state.started_at),completed_at=n(state.completed_at or os.time()),
        total=n(state.total),done=n(state.done),failed=n(state.failed),
        source=state.source and str(state.source,300) or nil,
        errors={},switched={},failed_feeds={},truncated=false,stopped=state.stopped==true,cache_save_failed=state.cache_save_failed==true}
    if type(state.new_count)=="number" then
        r.new_count=n(state.new_count);r.received_count=n(state.received_count);r.readable_count=n(state.readable_count)
    end
    r.feed_details={}
    for i,d in ipairs(state.feed_details or {}) do
        if i>History.MAX_DETAILS then r.truncated=true;break end
        if type(d)=="table" then
            r.feed_details[#r.feed_details+1]={name=str(d.name,300),ok=d.ok==true,
                requested=str(d.requested,600),error=str(d.error,1000),
                network_trace=type(d.network_trace)=="string" and str(d.network_trace,12500) or nil,
                received=n(d.received),readable=n(d.readable),added=n(d.added),
                cache_status=(d.cache_status=="HIT" or d.cache_status=="MISS") and d.cache_status or nil}
        end
    end
    if type(state.hub_instance)=="string" then r.hub_instance=str(state.hub_instance,512) end
    if type(state.hub_selection_reason)=="string" then r.hub_selection_reason=str(state.hub_selection_reason,80) end
    if type(state.hub_local_probe)=="string" then r.hub_local_probe=str(state.hub_local_probe,512) end
    if type(state.hub_local_probe_error)=="string" then r.hub_local_probe_error=str(state.hub_local_probe_error,500) end
    r.hub_instances={}
    for key,value in pairs(state.hub_instances or {}) do
        local base=type(key)=="string" and value==true and key or (type(key)=="number" and value or nil)
        if type(base)=="string" and #r.hub_instances<64 then r.hub_instances[#r.hub_instances+1]=str(base,512) end
    end
    table.sort(r.hub_instances)
    if type(state.hub_health)=="table" then
        r.hub_health={total=n(state.hub_health.total),available=n(state.hub_health.available)}
    end
    for _,key in ipairs({"errors","switched"}) do
        for i,v in ipairs(state[key] or {}) do
            if i>History.MAX_DETAILS then r.truncated=true;break end
            r[key][#r[key]+1]=str(v,1000)
        end
    end
    for i,f in ipairs(state.failed_feeds or {}) do
        if i>History.MAX_DETAILS then r.truncated=true;break end
        if type(f)=="table" and type(f.url)=="string" and #f.url<=8192 then
            r.failed_feeds[#r.failed_feeds+1]={name=str(f.name,300),url=f.url}
        else r.truncated=true end
    end
    if state.truncated then r.truncated=true end
    return r
end
function History.load()
    local file=filename()
    local f=file and io.open(file,"rb")
    if not f then return {} end
    local raw=f:read(History.MAX_BYTES+1);f:close()
    if not raw or #raw>History.MAX_BYTES then return {} end
    local ok,json=pcall(require,"rapidjson")
    if not ok then return {} end
    local valid,decoded=pcall(json.decode,raw)
    if not valid or type(decoded)~="table" then return {} end
    local out={}
    for i,r in ipairs(decoded) do
        if i>History.MAX_RECORDS then break end
        if type(r)=="table" and type(r.errors)=="table" and type(r.switched)=="table"
            and type(r.failed_feeds)=="table" and type(r.completed_at)=="number" then
            out[#out+1]=History.snapshot(r)
        end
    end
    return out
end
function History.append(state)
    local file=filename()
    local ok,json=pcall(require,"rapidjson")
    if not file or not ok then return false end
    local list=History.load()
    table.insert(list,1,History.snapshot(state))
    while #list>History.MAX_RECORDS do table.remove(list) end
    local good,raw=pcall(json.encode,list)
    while good and type(raw)=="string" and #raw>History.MAX_BYTES and #list>1 do
        table.remove(list);good,raw=pcall(json.encode,list)
    end
    -- Keep summary even when a single unusually large collection cannot fit.
    if good and type(raw)=="string" and #raw>History.MAX_BYTES then
        list[1].errors={};list[1].switched={};list[1].failed_feeds={};list[1].feed_details={};list[1].truncated=true
        good,raw=pcall(json.encode,list)
    end
    if not good or type(raw)~="string" or #raw>History.MAX_BYTES then return false end
    local f=io.open(file..".tmp","wb")
    if not f then return false end
    local wrote=f:write(raw);local closed=f:close()
    if not wrote or not closed or not os.rename(file..".tmp",file) then
        os.remove(file..".tmp");return false
    end
    return true
end
function History.currentFailures(state,feeds)
    local current={}
    for _,f in ipairs(feeds or {}) do current[f.url]=f end
    local out,seen={},{}
    for _,f in ipairs(state and state.failed_feeds or {}) do
        if current[f.url] and not seen[f.url] then
            out[#out+1]=current[f.url];seen[f.url]=true
        end
    end
    return out
end
return History

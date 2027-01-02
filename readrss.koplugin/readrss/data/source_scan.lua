-- Current-network checks run through the existing bounded worker queue.
-- Results never modify subscriptions, news, or read/favorite state.
local Worker=require("readrss/data/worker")
local Parser=require("readrss/data/parser")
local Network=require("readrss/data/network")
local Hub=require("readrss/data/hub_failover")
local Scan={}
function Scan.start(owner,feeds,settings,callback,config,all_feeds,alternate_only)
    local state={total=0,done=0,available=0,failed=0,untested=0,results={},limited={},alternate_only=alternate_only==true}
    if alternate_only then feeds=Hub.eligible(feeds) end
    local seen={}
    local queue={}
    for _,f in ipairs(feeds or {}) do
        if type(f.url)=="string" and f.url~="" and not seen[f.url] then
            seen[f.url]=true
            queue[#queue+1]={name=f.name or f.url,url=f.url}
        end
    end
    state.total=#queue
    state.hub=Hub.context(config)
    local hub_jobs={}
    for i,feed in ipairs(queue) do
        local index=i
        local url=feed.url:match("^https?://") and feed.url or ("https://"..feed.url)
        local host=Network.host(url)
        local is_hub=Hub.match(state.hub,feed.url)~=nil
        local function submit()
        Worker:submit(owner,1,alternate_only and 35 or Network.FEED_WORKER,function()
            -- After this host returns HTTP 429, do not keep hitting it.
            if not is_hub and host and state.limited[host] then return {deferred=true} end
            Network.applyCustomDNS(settings)
            if is_hub then
                return Hub.run(state.hub,feed,function(candidate)
                    return Parser.probeFeed(candidate,alternate_only and {block=4,total=9,limit=8*1024*1024} or nil)
                end,alternate_only)
            end
            local candidate,auth_err=Hub.directFeed(state.hub,feed)
            if not candidate then return nil,auth_err end
            return Parser.probeFeed(candidate)
        end,function(result,err)
            local row={feed=feed}
            if is_hub and result then
                local outcome=result
                Hub.apply(state.hub,outcome)
                row.base=outcome.base
                row.alternate_url=outcome.url
                row.switched=outcome.base and outcome.base~=outcome.origin
                row.attempts=outcome.attempts
                result,err=outcome.value,outcome.err
                if outcome.deferred then result={deferred=true,detail=outcome.err} end
            end
            if result and result.deferred then
                row.status="untested";row.detail=result.detail or "同一服务器已限流，本轮暂未检测"
            elseif result and type(result.count)=="number" then
                row.status="available";row.count=result.count
                row.detail=result.count==0 and "可用 · 暂无新文章" or ("可用 · "..result.count.." 篇")
                if row.base then
                    row.detail=row.detail.."\n"..(row.switched and (alternate_only and "可切换至：" or "已切换实例：") or "使用实例：")..row.base
                end
            else
                row.status="failed"
                row.detail,row.kind=Network.describeError(err)
                if not is_hub and row.kind=="rate_limit" and host then state.limited[host]=true end
            end
            state[row.status]=state[row.status]+1
            state.results[index]=row
            state.done=state.done+1
            callback(state)
        end)
        end
        if is_hub then hub_jobs[#hub_jobs+1]=submit else submit() end
    end
    if #hub_jobs>0 then
        local function launch()
            for _,submit in ipairs(hub_jobs) do submit() end
        end
        if alternate_only then
            Hub.prepare(owner,state.hub,function(health) state.health=health;launch() end)
        else Hub.resolve(owner,state.hub,launch) end
    end
    if state.total==0 then callback(state) end
    return state
end
return Scan

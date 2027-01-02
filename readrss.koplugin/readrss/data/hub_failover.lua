-- Change only the RSSHub instance, never the subscription URI on disk.
-- Direct RSS/Atom URLs are never rewritten. Preferred/failed instances are
-- scoped to a single refresh/scan; no stale network verdict survives Wi-Fi changes.
local Network=require("readrss/data/network")
local Hub={}
local Public=require("readrss/data/public_instances")
local Instances=require("readrss/data/instance_settings")
-- Restrict automatic routing to the official documentation's public list.
-- A manually configured self-hosted instance is not a public destination.
function Hub.context(config)
    local bases=Public.list()
    local listed={}
    for _,b in ipairs(bases) do listed[b]=true end
    local selected=config and ((config.getHubSelection and config.getHubSelection()) or (config.getHubInstance and config.getHubInstance()))
    if selected=="auto" then selected="https://rsshub.app" end
    local profiles=config and config.getHubProfiles and config.getHubProfiles() or {}
    local legacy=config and config.getLegacyHubInstance and config.getLegacyHubInstance()
    local settings=config and config.getArticleSettings and config.getArticleSettings()
    local ctx={bases=bases,known=Public.known(),listed=listed,limited={},transport_failures={},selected=selected,profiles=profiles,legacy=legacy,settings=settings}
    return ctx
end
function Hub.applyHealth(ctx,state)
    ctx.known=Public.known()
    ctx.bases={};ctx.listed={};ctx.health=state
    for _,r in ipairs(state.results) do
        ctx.listed[r.base]=true
    end
    for _,r in ipairs(state.ranked) do ctx.bases[#ctx.bases+1]=r.base end
    ctx.preferred=nil
    for _,r in ipairs(state.ranked) do
        if r.base==ctx.selected then ctx.preferred=r.base;break end
    end
end
function Hub.prepare(owner,ctx,callback,progress)
    Public.scan(owner,function(state) Hub.applyHealth(ctx,state);callback(state) end,progress)
end
-- Resolve once per refresh after the network is connected. Only an explicit
-- reachability rule makes one short, credential-free local probe.
function Hub.resolve(owner,ctx,callback)
    ctx.fixed=true
    if ctx.override then ctx.active=ctx.override;ctx.selection_reason="explicit_retry";callback();return end
    local default=ctx.selected or "https://rsshub.app"
    if default=="original" then
        ctx.active="original";ctx.selection_reason="original";callback();return
    end
    local base,probe,reason=Instances.resolve(default,ctx.profiles)
    ctx.active=base;ctx.selection_reason=reason;ctx.local_probe=probe
    if not probe then callback();return end
    require("readrss/data/worker"):submit(owner,1,6,function()
        Network.applyCustomDNS(ctx.settings)
        local url,auth_err=Instances.requestURL(probe,"/healthz",ctx.profiles)
        if not url then return false,auth_err end
        local raw,err=Network.get(url,{block=2,total=4,limit=2048,accept="text/plain",no_redirect=true})
        if type(raw)=="string" and raw:match("^%s*(.-)%s*$"):lower()=="ok" then return true end
        return false,err or "RSSHub /healthz 响应不符"
    end,function(ok,err)
        if ok then ctx.active=probe;ctx.selection_reason="local_reachable"
        else ctx.selection_reason="local_unreachable";ctx.local_probe_error=Instances.redact(Network.describeError(err),ctx.profiles) end
        callback()
    end)
end
local public_query={
    limit=true,filter_time=true,filter=true,filterout=true,filter_title=true,filterout_title=true,
    filter_description=true,filterout_description=true,filter_author=true,filterout_author=true,
    filter_category=true,filterout_category=true,filter_case_sensitive=true,mode=true,
    format=true,sort=true,order=true,brief=true,output=true,
}
local function safeRoute(route)
    if not route or route:sub(1,1)~="/" or route:sub(1,2)=="/" or route:find("[#%s%c]") then return false end
    local path,query=route:match("^([^?]+)%??(.*)$")
    if not path or path=="/" then return false end
    local lower=path:lower()
    -- Do not pass credentials, signed URLs, or embedded remote URLs to a
    -- different instance. Unrecognized query options stay on their origin.
    for _,word in ipairs({"token","secret","password","apikey","api_key","access_key","cookie","/auth","/login","/private","/credential","http:","https:","@","%2f","%3a","%40","%2e"}) do
        if lower:find(word,1,true) then return false end
    end
    if path:find("..",1,true) then return false end
    for part in query:gmatch("[^&]+") do
        local key=part:match("^([^=]+)=")
        if not key or not public_query[key:lower()] then return false end
    end
    return true
end
function Hub.origin(ctx,url)
    if type(url)~="string" then return nil end
    local best
    for base in pairs(ctx.known) do
        if url:sub(1,#base+1)==base.."/" and (not best or #base>#best) then best=base end
    end
    return best
end
-- Report actual fixed origins, without allowing them to migrate to public nodes.
function Hub.actualOrigin(ctx,url)
    local best=Hub.origin(ctx,url)
    if best then return best end
    if type(url)~="string" then return nil end
    local p,_,old=Instances.privateRoute(url,ctx.profiles)
    if p then return old end
    for _,p in ipairs(ctx.profiles or {}) do
        if url:sub(1,#p.base+1)==p.base.."/" and (not best or #p.base>#best) then best=p.base end
    end
    local legacy=Instances.normalise(ctx.legacy)
    if legacy and url:sub(1,#legacy+1)==legacy.."/" then best=best or legacy end
    return best
end
function Hub.diagnosticURL(ctx,url)
    local origin=Hub.actualOrigin(ctx,url)
    if origin and safeRoute(url:sub(#origin+1)) then return url end
    return origin and (origin.."（原订阅地址，路径未记录）") or "原订阅地址"
end
function Hub.match(ctx,url)
    local best=Hub.origin(ctx,url)
    if best then
        local route=url:sub(#best+1)
        if safeRoute(route) then return best,route end
        return nil
    end
    -- Only explicitly configured native private instances can sign direct
    -- feed URLs. No public failover or other destination can receive them.
    local p,route,old=Instances.privateRoute(url,ctx.profiles)
    if not p or not safeRoute(route) then return nil end
    return old,route,p
end
-- Used for fixed, non-portable private routes (e.g. route-specific auth
-- or custom query parameters). Never change an explicit auth query, or
-- forward it to another origin. Other RSS URLs are unchanged.
function Hub.directFeed(ctx,feed)
    local p,route,old=Instances.privateRoute(feed.url,ctx.profiles)
    if not p then return feed end
    if Instances.hasURLCredentials(route) then return {name=feed.name,url=feed.url,authenticated=true} end
    if old~=p.base and (route:find("..",1,true) or route:lower():find("%%2e")) then return feed end
    local url,err=Instances.requestURL(p.base,route,ctx.profiles)
    if not url then return nil,err end
    return {name=feed.name,url=url,authenticated=true}
end
local function candidate(ctx,base,route)
    local url,err=Instances.requestURL(base,route,ctx.profiles)
    if not url then return nil,err end
    local p=Instances.profileFor(base,ctx.profiles)
    local mode=Instances.authMode(p)
    return {base=base,url=url,authenticated=mode=="key" or mode=="code"}
end
function Hub.plan(ctx,feed,alternate_only)
    local origin,route,private=Hub.match(ctx,feed.url)
    if not origin then return nil end
    if private then
        if alternate_only or ctx.limited[private.base] then return {},origin end
        local c,err=candidate(ctx,private.base,route)
        return c and {c} or {},origin,err
    end
    if ctx.fixed and not alternate_only then
        local base=ctx.active or ctx.selected or "https://rsshub.app"
        if base=="original" then
            if ctx.limited[origin] then return {},origin end
            return {{base=origin,url=feed.url}},origin
        end
        -- A slow route is not evidence that every route on the host is broken.
        -- Only explicit rate limiting suppresses subsequent requests.
        if ctx.limited[base] then return {},origin end
        local c,err=candidate(ctx,base,route)
        return c and {c} or {},origin,err
    end
    local plan,seen={},{}
    local function add(base)
        if base and (not alternate_only or base~=origin) and #plan<3 and ctx.listed[base] and not seen[base] and not ctx.limited[base]
            and (ctx.transport_failures[base] or 0)<2 then
            seen[base]=true
            -- The public alternative scan never sends private credentials.
            plan[#plan+1]={base=base,url=base..route}
        end
    end
    add(ctx.preferred)
    if not ctx.health then add(origin) end
    for _,base in ipairs(ctx.bases) do add(base) end
    -- A site can block /healthz but permit an existing user's RSS request.
    -- If no healthcheck succeeded, give the original listed instance a
    -- bounded chance. Never rewrite to unverified or retired public hosts.
    if #plan==0 and (not ctx.health or #ctx.bases==0) then add(origin) end
    return plan,origin
end
function Hub.run(ctx,feed,request,alternate_only)
    local plan,origin,plan_err=Hub.plan(ctx,feed,alternate_only)
    if not plan then return nil end
    local outcome={attempts={},origin=origin}
    if #plan==0 then outcome.deferred=true;outcome.err=plan_err or (alternate_only and "当前网络未发现其他可用公共实例，暂不能切换" or (ctx.fixed and "RSSHub 实例返回 HTTP 429，本轮暂未检测（请稍后重试）" or "当前网络没有可用的公共 RSSHub 实例，本轮暂未检测"));return outcome end
    for _,candidate in ipairs(plan) do
        local value,err=request({name=feed.name,url=candidate.url,authenticated=candidate.authenticated})
        if value~=nil then
            outcome.value=value;outcome.base=candidate.base;outcome.url=candidate.url
            return outcome
        end
        local detail,kind=Network.describeError(err)
        detail=Instances.redact(detail,ctx.profiles)
        outcome.attempts[#outcome.attempts+1]={base=candidate.base,detail=detail,kind=kind,url=candidate.url}
        outcome.err=type(err)=="string" and Instances.redact(err,ctx.profiles) or err
    end
    return outcome
end
function Hub.apply(ctx,outcome)
    if not outcome then return end
    for _,a in ipairs(outcome.attempts or {}) do
        if a.kind=="rate_limit" then ctx.limited[a.base]=true
        elseif a.kind=="timeout" or a.kind=="dns" or a.kind=="tls" then
            ctx.transport_failures[a.base]=(ctx.transport_failures[a.base] or 0)+1
        end
    end
    if outcome.base then
        ctx.preferred=outcome.base;ctx.transport_failures[outcome.base]=0
    elseif ctx.preferred and (ctx.limited[ctx.preferred] or (ctx.transport_failures[ctx.preferred] or 0)>=2) then
        ctx.preferred=nil
    end
end
function Hub.typeLabel(ctx,url,custom)
    local matched,_,private=Hub.match(ctx,url)
    if matched then return private and "私有 RSSHub · 原址" or "公共 RSSHub" end
    if Hub.origin(ctx,url) then return "RSSHub · 原址" end
    for _,p in ipairs(ctx.profiles or {}) do
        if type(url)=="string" and url:sub(1,#p.base+1)==p.base.."/" then return "私有 RSSHub · 原址" end
    end
    if type(custom)=="string" and custom~="" and type(url)=="string"
        and url:sub(1,#custom+1)==custom.."/" then return "私有 RSSHub" end
    return "普通 RSS"
end
function Hub.eligible(feeds)
    local ctx=Hub.context()
    local out={}
    for _,f in ipairs(feeds or {}) do if Hub.match(ctx,f.url) then out[#out+1]=f end end
    return out
end
return Hub

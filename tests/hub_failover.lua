package.path="readrss.koplugin/?.lua;"..package.path
local Hub=require("readrss/data/hub_failover")
local hk="https://rsshub.umzzz.com"
local other="https://rsshub.email-once.com"
local official="https://rsshub.app"
local feed={name="News",url=hk.."/ithome/iphone?filter_time=86400"}
local function health(bases)
    local rows={}
    for i,b in ipairs(bases) do rows[i]={base=b,ok=true,ms=i} end
    return {results=rows,ranked=rows}
end
local ctx=Hub.context()
Hub.applyHealth(ctx,health({other,hk,official}))
assert(Hub.match(ctx,feed.url)==hk)
assert(Hub.match(ctx,"https://rss.littlebaby.life/rsshub/chinanews")=="https://rss.littlebaby.life/rsshub")
assert(not Hub.match(ctx,"http://nas.example:1200/ithome/iphone"))
assert(not Hub.match(ctx,"https://my-rsshub.example/ithome/iphone"))
assert(not Hub.match(ctx,"https://rsshub.app.evil.test/ithome/iphone"))
assert(not Hub.match(ctx,hk.."/a?access_key=123"))
assert(not Hub.match(ctx,hk.."/token/123"))
assert(not Hub.match(ctx,hk.."/a/https%3A%2F%2Fprivate"))
local calls={}
local result=Hub.run(ctx,feed,function(f)
    calls[#calls+1]=f.url
    if f.url:find(other,1,true) then return nil,"wantread" end
    if f.url:find(hk,1,true) then return {} end
    error("should stop at first valid RSS")
end)
assert(result.value and #result.value==0 and result.base==hk and #calls==2)
assert(calls[1]==other.."/ithome/iphone?filter_time=86400")
Hub.apply(ctx,result);assert(ctx.preferred==hk)
local nextnet=Hub.context();Hub.applyHealth(nextnet,health({official,other,hk}))
assert(Hub.plan(nextnet,feed)[1].base==official)
result=Hub.run(ctx,feed,function(f)
    if f.url:find(hk,1,true) then return nil,"HTTP 429" end
    return {count=2}
end)
Hub.apply(ctx,result);assert(ctx.limited[hk] and result.base==other)
for _,p in ipairs(Hub.plan(ctx,feed)) do assert(p.base~=hk) end
assert(feed.url==hk.."/ithome/iphone?filter_time=86400")
print("PASS: official public prefix recognition, ordinary/credential URL isolation, current network ranking, valid empty RSS, rate-limited candidate bypass")
local alt=Hub.context();Hub.applyHealth(alt,health({hk,other,official}))
local checked={}
local alternative=Hub.run(alt,feed,function(f)
    checked[#checked+1]=f.url
    return {count=1}
end,true)
assert(alternative.base==other and alternative.url==other.."/ithome/iphone?filter_time=86400" and #checked==1)
assert(Hub.typeLabel(alt,feed.url)=="公共 RSSHub")
assert(Hub.typeLabel(alt,hk.."/a?token=x")=="RSSHub · 原址")
assert(Hub.typeLabel(alt,"http://nas.example:1200/a","http://nas.example:1200")=="私有 RSSHub")
assert(Hub.typeLabel(alt,"https://example.org/rss")=="普通 RSS")
print("PASS: alternative-only check excludes original instance, preserves route/query, labels public, protected, private and direct subscriptions")
local manual=Hub.context({getHubSelection=function()return hk end})
Hub.applyHealth(manual,health({other,hk,official}))
assert(Hub.plan(manual,feed)[1].base==hk)
Hub.applyHealth(manual,health({other,official}))
assert(Hub.plan(manual,feed)[1].base==other)
print("PASS: manually selected public instance preferred only when currently reachable; automatic failover remains")

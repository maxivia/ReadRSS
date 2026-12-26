package.path="readrss.koplugin/?.lua;"..package.path
local queue={}
local calls=0
package.loaded["readrss/data/worker"]={submit=function(_,owner,priority,timeout,task,callback)
    assert(priority==1 and (timeout==32 or timeout==35))
    queue[#queue+1]={task=task,callback=callback}
end}
package.loaded["readrss/data/parser"]={probeFeed=function(f)
    calls=calls+1
    if f.name=="hub" then
        if f.url:find("rsshub.email-once.com",1,true) or f.url:find("nas.example:1200",1,true) then return {count=4} end
        return nil,"wantread"
    elseif f.name=="good" then return {count=12}
    elseif f.name=="empty" then return {count=0}
    elseif f.name=="timeout" then return nil,"wantread"
    elseif f.name=="limited" then return nil,"HTTP 429"
    elseif f.name=="bad" then return nil,"Unrecognised feed format"
    else error("blocked host should not be re-requested") end
end}
local N=require("readrss/data/network")
local Scan=require("readrss/data/source_scan")
local feeds={
    {name="good",url="https://a/ok"},
    {name="empty",url="http://b/empty"},
    {name="timeout",url="https://c/slow"},
    {name="limited",url="https://d/limit"},
    {name="deferred",url="https://d/another"},
    {name="bad",url="https://e/html"},
    {name="duplicate",url="https://a/ok"},
}
local last
local state=Scan.start({},feeds,{},function(s)last=s end)
for _,job in ipairs(queue) do local v,e=job.task();job.callback(v,e) end
assert(last==state and state.total==6 and state.done==6 and state.available==2 and state.failed==3 and state.untested==1)
assert(state.results[2].count==0 and state.results[2].status=="available")
assert(state.results[3].kind=="timeout" and state.results[3].detail:find("wantread"))
assert(state.results[4].kind=="rate_limit" and state.results[5].status=="untested")
assert(state.results[6].kind=="invalid_feed" and calls==5)
assert(#feeds==7 and feeds[1].url=="https://a/ok")
assert(select(2,N.describeError("HTTP 503 · 服务器暂不可用"))=="upstream")
assert(select(2,N.describeError("certificate verify failed"))=="tls")
Scan.start({}, {}, {}, function(s)assert(s.total==0 and s.done==0)end)
print("PASS: bounded source scan, valid empty feed, TLS wait, rate-limit deferral, invalid format, duplicates, no subscription edits")

queue={}
local Public=require("readrss/data/public_instances")
local scans=0
Public.scan=function(owner,callback)
    scans=scans+1
    local r={base="https://rsshub.email-once.com",ok=true,ms=1}
    callback({results={r},ranked={r},total=1,available=1})
end
local hf={name="hub",url="https://rsshub.umzzz.com/ithome/iphone?limit=10"}
local scanned=Scan.start({}, {hf}, {}, function(s)last=s end,
    {getHubInstance=function()return "http://nas.example:1200" end}, {hf})
for _,job in ipairs(queue) do local v,e=job.task();job.callback(v,e) end
assert(scans==0 and scanned.available==1 and scanned.results[1].switched and scanned.results[1].count==4)
assert(scanned.results[1].detail:find("已切换实例",1,true) and hf.url=="https://rsshub.umzzz.com/ithome/iphone?limit=10")
print("PASS: scan uses selected RSSHub without public scan, records selected instance without changing URL")
queue={}
local alt=Scan.start({}, {hf,{name="direct",url="https://example.org/rss"}}, {}, function(s)last=s end,
    {}, {hf}, true)
for _,job in ipairs(queue) do local v,e=job.task();job.callback(v,e) end
assert(scans==1 and alt.total==1 and alt.available==1 and alt.alternate_only and alt.results[1].switched)
assert(alt.results[1].alternate_url=="https://rsshub.email-once.com/ithome/iphone?limit=10")
print("PASS: alternative-only diagnostic excludes ordinary RSS and returns verified alternative path")

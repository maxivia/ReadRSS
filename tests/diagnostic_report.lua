package.path="readrss.koplugin/?.lua;"..package.path
local R=require("readrss/data/diagnostic_report")
local record={done=3,total=3,failed=1,completed_at=100,received_count=5,readable_count=3,new_count=0,
    hub_instances={"http://nas.example:1200"},feed_details={
        {name="Test",ok=true,requested="http://nas.example:1200/ithome/iphone?limit=5&filter=private",received=5,readable=3,added=0,cache_status="HIT"},
        {name="Failed",ok=false,requested="原订阅地址",error="HTTP 503 https://user:pass@private.example/token/SECRET?access_key=private-key"},
    },failed_feeds={{url="https://private.example/secret?token=hidden"}},articles={{content="article body secret"}}}
local text=R.format(record,"1.0.5-test.3")
assert(text:find("http://nas.example:1200/ithome/iphone?limit=5",1,true))
assert(text:find("RSSHub cache=HIT",1,true) and text:find("HTTP 503",1,true))
for _,secret in ipairs({"private-key","user:pass","SECRET","token=hidden","article body secret","filter=private"})do assert(not text:find(secret,1,true),secret)end
local old=R.format({failed=1,total=2,done=2,errors={"A: wantread"}}, "old")
assert(old:find("wantread",1,true))
for i=1,500 do record.feed_details[i]={name=string.rep("a",300),ok=false,error=string.rep("b",500),requested="原订阅地址"}end
assert(#R.format(record,"test")<=R.MAX_BYTES)
print("PASS: share report preserves diagnostic fields, omits raw subscription and article data, redacts credentials, bounds size")

local pathkey=string.rep("a",40)
local base="https://rss.example/"..pathkey
local report=R.format({failed=0,total=1,done=1,hub_instances={base},feed_details={{name="Private",ok=true,requested=base.."/healthz",received=1,readable=1,added=1}}},"test")
assert(not report:find(pathkey,1,true))
assert(report:find("https://rss.example/",1,true))
print("PASS: path credentials masked in shared report")

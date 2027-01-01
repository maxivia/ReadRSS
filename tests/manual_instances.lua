package.path="readrss.koplugin/?.lua;"..package.path
local I=require("readrss/data/instance_settings")
local Hub=require("readrss/data/hub_failover")
local P=require("readrss/data/public_instances")
local N=require("readrss/data/network")
local public="https://rsshub.umzzz.com"
local localbase="http://nas.example:1200/rsshub"
assert(I.normalise(" http://192.168.1.4:1200/ ")=="http://192.168.1.4:1200")
assert(I.normalise(localbase)==localbase)
assert(I.normalise("https://EXAMPLE.org/RSS")=="https://example.org/RSS")
for _,bad in ipairs({"ftp://a","http://a:99999","http://user:pw@a","http://a/a?key=1","http://a/../b","http://a/#x","http://","http://a:abc"}) do assert(not I.normalise(bad),bad)end
local function ctx(rules)
    return Hub.context({getHubSelection=function()return public end,getHubProfiles=function()return rules or {} end})
end
P.scan=function()error("public scan called during fixed refresh")end
local probes=0
local healthy=true
N.get=function(url,opts)
    probes=probes+1
    assert(url==localbase.."/healthz" and opts.no_redirect and opts.total==4)
    return healthy and "OK" or nil
end
package.loaded["readrss/data/worker"]={submit=function(_,_,_,timeout,fn,cb)assert(timeout==6);cb(fn())end}
local feed={name="News",url="https://rsshub.app/ithome/iphone?limit=10"}
local function check(rules,expected)
    local c=ctx(rules)
    Hub.resolve({},c,function()end)
    local urls={}
    local result=Hub.run(c,feed,function(f)urls[#urls+1]=f.url;return nil,"timeout"end)
    assert(c.active==expected and #urls==1 and urls[1]==expected.."/ithome/iphone?limit=10")
    assert(not result.value and #result.attempts==1)
    if expected==localbase and c.local_probe then
        assert(c.selection_reason=="local_reachable" and not c.local_probe_error)
    elseif c.local_probe then
        assert(c.selection_reason=="local_unreachable" and c.local_probe_error)
    end
    assert(not Hub.match(c,"https://direct.example/rss"))
    assert(not Hub.match(c,localbase.."/private?access_key=x"))
    assert(feed.url=="https://rsshub.app/ithome/iphone?limit=10")
end
check({},public);assert(probes==0)
check({{base=localbase,ssid="Home",reachable=false}},public);assert(probes==0)
check({{base=localbase,reachable=false}},public);assert(probes==0)
check({{base=localbase,reachable=true}},localbase);assert(probes==1)
healthy=false;check({{base=localbase,reachable=true}},public);assert(probes==2)
print("PASS: fixed public-only selection, no public scans, HTTP custom URL, old disabled binding ignored, opt-in single local probe and fallback")

local c=ctx({})
Hub.resolve({},c,function()end)
local requested=0
local function fetch(f)
    requested=requested+1
    if requested<=2 then return nil,"wantread" end
    return {count=1}
end
for i=1,3 do
    local outcome=Hub.run(c,feed,fetch)
    Hub.apply(c,outcome)
    if i==3 then assert(outcome.value and outcome.base==public) end
end
assert(requested==3,"a route timeout must not skip unrelated feeds")
local limited=Hub.run(c,feed,function()return nil,"HTTP 429"end)
Hub.apply(c,limited)
assert(Hub.run(c,feed,function()error("rate-limited host called")end).deferred)
local original=Hub.context({getHubSelection=function()return "original"end,
    getHubProfiles=function()return {{base=localbase,reachable=true}} end})
Hub.resolve({},original,function()end)
local old={name="old",url=public.."/ithome/iphone?limit=5"}
assert(original.active=="original")
assert(Hub.run(original,old,function(f)assert(f.url==old.url);return {}end).base==public)
assert(Hub.run(original,feed,function(f)assert(f.url==feed.url);return {}end).base=="https://rsshub.app")
assert(probes==2)
print("PASS: transient route timeouts do not disable the selected instance; explicit 429 backoff and original URL mode without probing")

local profile_base="https://private.example/"..string.rep("a",40)
local pctx=Hub.context({getHubSelection=function()return profile_base end,
    getHubProfiles=function()return {{base=profile_base,reachable=false}} end})
Hub.resolve({},pctx,function()end)
assert(Hub.plan(pctx,feed)[1].url==profile_base.."/ithome/iphone?limit=10")
assert(Hub.match(pctx,feed.url) and not Hub.match(pctx,profile_base.."/ithome/iphone"))
print("PASS: private default preserves official route and filters, explicit private subscription remains fixed")

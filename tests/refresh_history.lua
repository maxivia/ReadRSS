package.path="readrss.koplugin/?.lua;"..package.path
local dir="/tmp/readrss-history-test-"..tostring({}):gsub("[^%w]","")
os.execute("mkdir -p "..dir.."/readrss")
package.loaded.datastorage={getDataDir=function()return dir end}
local objects,count={},0
package.loaded.rapidjson={
    encode=function(value)count=count+1;objects["JSON"..count]=value;return "JSON"..count end,
    decode=function(raw)assert(objects[raw]);return objects[raw] end,
}
local H=require("readrss/data/refresh_history")
local feed={name="IT",url="https://rsshub.umzzz.com/ithome/iphone"}
local gone={name="Gone",url="https://example.org/news"}
for i=1,12 do
    assert(H.append({started_at=100+i,completed_at=200+i,total=42,done=42,failed=2,
        hub_selection_reason="local_unreachable",hub_local_probe="http://nas.example:1200",hub_local_probe_error="timeout",
        hub_health={total=19,available=5,results={{secret="do not persist"}}},
        stopped=i==12,cache_save_failed=i==12,
        hub_instances={["http://nas.example:1200"]=true,["https://rsshub.app"]=true},
        errors={"IT: wantread","Gone: timeout"},switched={"one → https://rsshub.app"},
        failed_feeds={feed,gone},articles={{content="do not persist"}},worker={}}))
end
package.loaded["readrss/data/refresh_history"]=nil;H=require("readrss/data/refresh_history")
local list=H.load()
assert(#list==10 and list[1].completed_at==212 and list[10].completed_at==203)
assert(list[1].stopped and list[1].cache_save_failed and not list[2].stopped)
assert(not list[1].articles and not list[1].worker and not list[1].hub_health.results)
assert(#list[1].hub_instances==2 and list[1].hub_instances[1]=="http://nas.example:1200")
assert(list[1].hub_selection_reason=="local_unreachable" and list[1].hub_local_probe=="http://nas.example:1200" and list[1].hub_local_probe_error=="timeout")
assert(list[1].hub_health.available==5 and #list[1].errors==2 and #list[1].switched==1)
local still=H.currentFailures(list[1],{{name="Renamed",url=feed.url}})
assert(#still==1 and still[1].name=="Renamed")
local f=assert(io.open(dir.."/readrss/refresh_history.json","wb"));f:write("garbage");f:close()
assert(#H.load()==0)
os.execute("rm -rf "..dir)
print("PASS: latest 10 completed refreshes persisted/reloaded in order, compact metadata, removed subscriptions excluded, invalid history safe")

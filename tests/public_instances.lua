package.path="readrss.koplugin/?.lua;"..package.path
local dir="/tmp/readrss-public-test-"..tostring({}):gsub("[^%w]","")
os.execute("mkdir -p "..dir.."/readrss")
package.loaded.datastorage={getDataDir=function()return dir end}
local P
local mode="valid"
local urls={}
local fresh=[[const instances = [
  { 
    url: 'https://one.example',
  },
  {
    url: "https://two.example/rsshub",
  },
];]]
package.loaded["readrss/data/network"]={get=function(url,opts)
    urls[#urls+1]=url
    assert(opts.no_redirect and opts.limit<=128*1024)
    if url==P.SOURCE then
        if mode=="invalid" then return "not a Vue component" end
        if mode=="new" then return fresh:gsub("one.example","three.example") end
        return fresh
    elseif url=="https://one.example/healthz" then return "ok"
    elseif url=="https://two.example/rsshub/healthz" then return "<html>challenge</html>"
    else return nil,"wantread" end
end}
-- Immediate worker double; production uses three slots and actual subprocesses.
package.loaded["readrss/data/worker"]={submit=function(_,owner,priority,timeout,task,cb)
    local a,b=task();cb(a,b)
end}
P=require("readrss/data/public_instances")
assert(#P.list()==19)
local f=io.open("/tmp/readrss_instance_fixture.vue")
if f then local raw=f:read("*a");f:close();assert(#assert(P.parse(raw))==19) end
assert(not P.parse("const instances = [\n url: 'http://localhost',\n];"))
assert(not P.parse("const instances = [\n url: 'https://127.0.0.1',\n];"))
assert(not P.parse("const instances = [\n url: 'https://foo.local',\n];"))
assert(not P.parse("bad html"))
P.scan({},function(result)
    assert(result.total==3 and result.available==1 and result.ranked[1].base=="https://one.example")
end,nil,true)
assert(#urls==4 and #P.list()==3)
assert(P.lastScan() and P.lastScan().checked_at and P.lastScan().available==1)
mode="invalid"
P.refresh({},true,function(list,err)assert(#list==3 and err)end)
assert(P.list()[2]=="https://one.example")
mode="new"
P.refresh({},true,function(list,err)assert(#list==3 and not err)end)
assert(P.list()[2]=="https://three.example" and P.known()["https://one.example"])
package.loaded["readrss/data/public_instances"]=nil
P=require("readrss/data/public_instances")
assert(P.list()[2]=="https://three.example" and P.known()["https://one.example"])
-- A stopped directory update must not suppress the next daily attempt.
local olddate=os.date
os.date=function(fmt,...)if fmt=="%Y-%m-%d" then return "2099-01-01" end;return olddate(fmt,...)end
local queued={}
package.loaded["readrss/data/worker"]={submit=function(_,owner,priority,timeout,task,cb)queued[#queued+1]={task=task,cb=cb}end}
P.refresh({},false,function()error("cancelled job callback")end)
P.refresh({},false,function(list)assert(#list==3)end)
assert(#queued==2,"cancel before result must not consume automatic list update")
local a,b=queued[2].task();queued[2].cb(a,b)
P.refresh({},false,function(list)assert(#list==3)end)
assert(#queued==2)
os.date=olddate
os.execute("rm -rf "..dir)
print("PASS: official list parsing (19 snapshot), restricted URL validation, daily cache, valid health response vs HTML/timeout, retain on malformed update, retired origin recognition")

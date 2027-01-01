package.path="readrss.koplugin/?.lua;"..package.path
local data={}
local settings={readSetting=function(_,k)return data[k]end,
    saveSetting=function(self,k,v)data[k]=v;return self end,flush=function(self)return self end}
package.loaded["datastorage"]={getDataDir=function()return "/tmp"end}
package.loaded["libs/libkoreader-lfs"]={mkdir=function()end}
package.loaded["luasettings"]={open=function()return settings end}
package.loaded["readrss/data/opml"]={read=function()return {}end}
local C=require("readrss/data/config")
local a="http://192.168.1.10:1200"
local b="https://local.example/rsshub"
assert(C.getHubSelection()=="https://rsshub.app")
data.hub_selection="auto";assert(C.getHubSelection()=="https://rsshub.app")
assert(not C.saveHubSelection(a))
-- Legacy SSID bindings leave addresses available but never silently enable a probe.
data.hub_profiles={{base=a,ssid="Home",reachable=false},{base=b,reachable=true}}
local migrated=C.getHubProfiles()
assert(#migrated==2 and migrated[1].base==a and migrated[1].ssid==nil and not migrated[1].reachable and migrated[2].reachable)
assert(C.saveHubSelection(a) and C.getHubSelection()==a)
assert(C.saveHubProfile(a,true))
assert(C.getHubProfiles()[1].reachable and not C.getHubProfiles()[2].reachable)
assert(data.hub_profiles[1].ssid==nil)
assert(C.saveHubProfile(b,true))
assert(not C.getHubProfiles()[1].reachable and C.getHubProfiles()[2].reachable)
assert(C.saveHubProfile(b,false) and not C.getHubProfiles()[2].reachable)
assert(C.saveHubProfile(b,true))
assert(not C.saveHubProfile("ftp://bad"))
assert(C.saveHubSelection("https://rsshub.umzzz.com"))
assert(C.getHubSelection()=="https://rsshub.umzzz.com")
assert(C.saveHubSelection(b));C.removeHubProfile(b)
assert(C.getHubSelection()=="https://rsshub.app" and #C.getHubProfiles()==1)
-- Restore from persisted settings in a new module instance.
package.loaded["readrss/data/config"]=nil
C=require("readrss/data/config")
assert(C.getHubProfiles()[1].base==a and C.getHubSelection()=="https://rsshub.app")
print("PASS: persisted custom profiles, HTTP, legacy address preservation, single reachable rule, deletion and non-destructive default migration")

assert(C.saveHubSelection("original") and C.getHubSelection()=="original")
package.loaded["readrss/data/config"]=nil
C=require("readrss/data/config")
assert(C.getHubSelection()=="original")
assert(C.saveHubSelection("https://rsshub.app"))
print("PASS: original subscription URL mode persists and can be changed back")

C.saveHubParamHistory({{key="bilibili/uid",values={"123","456"}}})
package.loaded["readrss/data/config"]=nil;C=require("readrss/data/config")
assert(C.getHubParamHistory()[1].key=="bilibili/uid" and C.getHubParamHistory()[1].values[2]=="456")
C.saveHubParamHistory({})
assert(#C.getHubParamHistory()==0)
print("PASS: local parameter history persists and clears with existing settings")

-- Explicit split address / path key. Existing 40-hex path migrates automatically.
local I=require("readrss/data/instance_settings")
local key=string.rep("a",40)
local root="https://private.example/rsshub"
local full=root.."/"..key
assert(I.compose(root,key)==full)
assert(I.compose(root,"")==root)
assert(not I.compose(root,"abc/def"))
assert(I.compose(root," /"..key.."/ ")==full)
local addr,k=I.split(full)
assert(addr==root and k==key)
assert(I.split(root)==root)
data.hub_profiles={{base=full,reachable=true}}
data.hub_selection=full
local p=C.getHubProfiles()[1]
assert(p.base==full and p.address==root and p.path_key==key and p.reachable)
assert(I.display(full,{p})==root)
assert(not I.redact(full.."/healthz",{p}):find(key,1,true))
local newroot="https://new.example/rss"
local newkey="ABC_123-456"
assert(C.editHubProfile(newroot,newkey,full))
local updated=C.getHubProfiles()[1]
assert(updated.base==newroot.."/"..newkey and updated.address==newroot and updated.path_key==newkey and updated.reachable)
assert(C.getHubSelection()==updated.base)
assert(not I.redact("instance "..updated.base.."/healthz",{updated}):find(newkey,1,true))
assert(C.saveHubProfile(updated.base,false) and C.getHubProfiles()[1].path_key==newkey)
assert(C.editHubProfile(newroot,"",updated.base))
assert(C.getHubSelection()==newroot and C.getHubProfiles()[1].path_key=="")
assert(C.editHubProfile(root,"",nil))
assert(not C.editHubProfile(root,"",newroot))
assert(C.getHubSelection()==newroot and #C.getHubProfiles()==2)
print("PASS: optional path key, legacy migration, edit selection and reachability, duplicate guard, redaction")

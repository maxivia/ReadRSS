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
assert(C.saveHubProfile(a,"Home",false))
assert(C.saveHubSelection(a) and C.getHubSelection()==a)
assert(C.saveHubProfile(b,"Home",false))
assert(C.getHubProfiles()[1].ssid==nil and C.getHubProfiles()[2].ssid=="Home")
assert(C.saveHubProfile(a,nil,true))
assert(C.saveHubProfile(b,nil,true))
assert(not C.getHubProfiles()[1].reachable and C.getHubProfiles()[2].reachable)
assert(not C.saveHubProfile("ftp://bad"))
assert(C.saveHubSelection("https://rsshub.umzzz.com"))
assert(C.getHubSelection()=="https://rsshub.umzzz.com")
assert(C.saveHubSelection(b));C.removeHubProfile(b)
assert(C.getHubSelection()=="https://rsshub.app" and #C.getHubProfiles()==1)
-- Restore from persisted settings in a new module instance.
package.loaded["readrss/data/config"]=nil
C=require("readrss/data/config")
assert(C.getHubProfiles()[1].base==a and C.getHubSelection()=="https://rsshub.app")
print("PASS: persisted custom profiles, HTTP, exact Wi-Fi rules, single reachable rule, deletion and non-destructive default migration")

assert(C.saveHubSelection("original") and C.getHubSelection()=="original")
package.loaded["readrss/data/config"]=nil
C=require("readrss/data/config")
assert(C.getHubSelection()=="original")
assert(C.saveHubSelection("https://rsshub.app"))
print("PASS: original subscription URL mode persists and can be changed back")

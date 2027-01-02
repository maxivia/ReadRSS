package.path="readrss.koplugin/?.lua;"..package.path
local I=require("readrss/data/instance_settings")
local MD5=require("readrss/data/md5")
assert(MD5.hex("")=="d41d8cd98f00b204e9800998ecf8427e")
assert(MD5.hex("abc")=="900150983cd24fb0d6963f7d28e17f72")
assert(MD5.hex(string.rep("a",1000))=="cabe45dcc9ae5b66ba86600cca6b8ba8")
-- Published RSSHub example and upstream access-control test vector.
assert(MD5.hex("/qdaily/column/59ILoveRSSHub")=="0f820530128805ffc10351f22b5fd121")
local root="https://private.example/rsshub"
local key="ILoveRSSHub"
local p=assert(I.makeProfile(root,key,"code"))
local h=assert(I.makeProfile("http://nas.example:1202","an&odd+key=1","key"))
local expected=root.."/qdaily/column/59?limit=3&code=0f820530128805ffc10351f22b5fd121"
assert(I.requestURL(root,"/qdaily/column/59?limit=3",{p})==expected)
assert(I.requestURL(root,"/healthz",{p})==root.."/healthz?code="..MD5.hex("/healthz"..key))
assert(I.requestURL(h.base,"/a",{h})==h.base.."/a?key=an%26odd%2Bkey%3D1")
assert(not I.requestURL(root,"/a?code=existing",{p}))
assert(not I.requestURL(root,"/a?k%65y=existing",{p}))
assert(not I.requestURL(root,"/../outside",{p}))
assert(not I.requestURL(root,"//outside",{p}))
assert(not I.requestURL(root,"/a#frag",{p}))
assert(I.requestURL("https://else.example","/a",{p})=="https://else.example/a")
assert(not I.requestURL(root,"/a",{{base=root,auth_mode="code"}}))
assert(not I.makeProfile(root,"","code"))
assert(not I.redact(expected,{p}):find("0f820530128805ffc10351f22b5fd121",1,true))
assert(not I.redact("error "..key.." "..h.base.."/a?key=an%26odd%2Bkey%3D1",{p,h}):find(key,1,true))
print("PASS: upstream-compatible route code, query encoding, explicit authentication validation, redaction")
local data={}
local st={readSetting=function(_,k)return data[k]end,saveSetting=function(self,k,v)data[k]=v;return self end,flush=function(self)return self end}
package.loaded["datastorage"]={getDataDir=function()return "/tmp"end}
package.loaded["libs/libkoreader-lfs"]={mkdir=function()end}
package.loaded["luasettings"]={open=function()return st end}
package.loaded["readrss/data/opml"]={read=function()return {}end}
local C=require("readrss/data/config")
local old=root.."/"..string.rep("b",40)
data.hub_profiles={{base=old,reachable=false},{base=h.base,reachable=true}}
data.hub_selection=old
assert(C.editHubProfile(root,key,old,"code"))
assert(C.editHubProfile(h.base,h.auth_key,h.base,"key"))
assert(C.getHubSelection()==root)
local profiles=C.getHubProfiles()
assert(profiles[1].base==root and profiles[1].auth_key==key and profiles[1].auth_mode=="code")
assert(profiles[1].legacy_bases[1]==old and profiles[1].path_key=="")
assert(profiles[2].auth_key==h.auth_key and profiles[2].reachable)
assert(C.saveHubProfile(h.base,false));assert(C.getHubProfiles()[2].auth_key==h.auth_key)
assert(C.saveHubProfile(h.base,true));assert(C.getHubProfiles()[2].auth_mode=="key")
package.loaded["readrss/data/config"]=nil;C=require("readrss/data/config")
assert(C.getHubProfiles()[2].auth_key==h.auth_key)
print("PASS: old path -> native authentication migration, local reachability, saved selection and credentials survive reload")
local Hub=require("readrss/data/hub_failover")
local Net=require("readrss/data/network")
local pub="https://rsshub.app"
local portable={name="news",url=pub.."/qdaily/column/59?limit=3"}
local c=Hub.context(C)
local probeUrl
Net.get=function(url,opts) probeUrl=url;assert(opts.no_redirect);return nil,"offline" end
package.loaded["readrss/data/worker"]={submit=function(_,_,_,timeout,fn,cb)assert(timeout==6);cb(fn())end}
Hub.resolve({},c,function()end)
assert(probeUrl==h.base.."/healthz?key=an%26odd%2Bkey%3D1")
assert(c.active==root and c.selection_reason=="local_unreachable")
local o=Hub.run(c,portable,function(f)assert(f.authenticated and f.url==expected);return {count=2}end)
assert(o.value and portable.url==pub.."/qdaily/column/59?limit=3")
local private={name="old",url=old.."/qdaily/column/59?limit=3"}
assert(Hub.run(c,private,function(f)assert(f.url==expected);return {}end).value)
assert(#Hub.plan(c,private,true)==0)
assert(C.feedKey(private.url,c)=="url:"..private.url)
assert(C.feedKey(portable.url,c)=="rsshub:/qdaily/column/59?limit=3")
local direct={name="direct",url=root.."/a?foo=bar"}
assert(Hub.directFeed(c,direct).url==root.."/a?foo=bar&code="..MD5.hex("/a"..key))
local explicit={name="direct",url=root.."/a?code=own"}
assert(Hub.directFeed(c,explicit).url==explicit.url)
local foreign={name="other",url="https://private.example.evil/rsshub/a"}
assert(Hub.directFeed(c,foreign)==foreign)
local public=Hub.context({getHubProfiles=function()return {{base=pub,auth_mode="code",auth_key=key}}end})
Hub.applyHealth(public,{results={{base=pub}},ranked={{base=pub}}})
assert(Hub.plan(public,portable)[1].url==portable.url)
-- Authenticated local preferred, public default unchanged if local is absent.
Net.get=function(url,opts)assert(url==h.base.."/healthz?key=an%26odd%2Bkey%3D1");return "OK" end
local localctx=Hub.context(C);Hub.resolve({},localctx,function()end)
assert(localctx.active==h.base and localctx.selection_reason=="local_reachable")
assert(Hub.plan(localctx,portable)[1].url==h.base.."/qdaily/column/59?limit=3&key=an%26odd%2Bkey%3D1")
assert(Hub.plan(localctx,private)[1].url==expected)
print("PASS: authenticated probe, local-priority/fallback, private origin isolation, migrated source and canonical subscription unchanged")
-- Parser must never follow a secret-bearing redirect; normal requests keep old behavior.
package.loaded["logger"]={warn=function()end,info=function()end}
package.loaded["util"]={}
local Parser=require("readrss/data/parser")
local options={total=25}
Net.get=function(url,opts)assert(opts.no_redirect and not options.no_redirect);return nil,"blocked"end
assert(not Parser.probeFeed({name="n",url=expected,authenticated=true},options))
assert(not Parser.fetchFeed(Hub.directFeed(c,explicit),nil,options))
Net.get=function(url,opts)assert(not opts.no_redirect);return nil,"blocked"end
assert(not Parser.probeFeed(foreign,options))
print("PASS: native credential requests reject redirects while ordinary feeds remain unchanged")

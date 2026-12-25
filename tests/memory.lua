-- Run from repository root: lua tests/memory.lua (or texlua).
package.path="readrss.koplugin/?.lua;"..package.path
local function stub(name,value) package.preload[name]=function()return value end end
local root=os.tmpname()
os.remove(root);os.execute("mkdir -p "..root.."/readrss")
stub("datastorage",{getDataDir=function()return root end})
stub("libs/libkoreader-lfs",{mkdir=function(s)os.execute("mkdir -p "..s)end,attributes=function(p)
    local f=io.open(p,"rb");if f then f:close();return "file" end
end})
stub("logger",{warn=function()end,dbg=function()end})
local settings={}
stub("luasettings",{open=function(_,p)
    assert(p==root.."/readrss/cache.lua")
    return {readSetting=function(_,k)return settings[k]end,saveSetting=function(self,k,v) settings[k]=v;return self end,flush=function(self)return self end}
end})
local cache=require("readrss/data/cache")
local mem=require("readrss/data/memory")
local info=require("readrss/data/image_info")
local content=require("readrss/data/content")
local merge=require("readrss/data/merge")
local png="\137PNG\13\10\26\10"..string.char(0,0,0,13).."IHDR"..string.char(0,0,4,0,0,0,3,0)
assert(info.safe(png,1000000)==1024)
assert(not info.safe(png,500000))
assert(not info.safe("RIFF1234WEBPVP8 ",4000000))
assert(mem.concurrency(64*1048576)==1 and mem.concurrency(200*1048576)==2 and mem.concurrency(512*1048576)==3)
local list={}
for i=1,300 do
    local body=string.rep("<p>Article "..i.." content</p>",1500)
    list[i]={title="Article "..i,link="https://example.org/"..i,source="Test",snippet="Summary "..i,content=body,full_text="Plain",fetched_at=os.time(),saved=i==1,read=i==1}
end
collectgarbage("collect")
local before=collectgarbage("count")
cache.saveArticles(list)
collectgarbage("collect")
local after=collectgarbage("count")
assert(after<before/2)
assert(list[1].saved and list[1].read and list[1].content==nil and content.readable(list[1]))
assert(cache.hydrate(list[1]) and list[1].content:find("Article 1 content",1,true))
cache.releaseBody(list[1])
assert(not list[1].content)
merge.feed(list,{{title="Article 1 updated",link=list[1].link,source="Test",snippet="New",content=string.rep("More complete article",4000),full_text="New text"}},{},os.time())
assert(list[1]._body_dirty and list[1].saved and list[1].read)
cache.saveArticles(list)
local again=cache.loadArticles(10)
assert(#again==300 and again[1].saved and again[1].read and again[1].content==nil)
assert(cache.hydrate(again[1]) and again[1].content:find("More complete article",1,true))
cache.releaseBody(again[1])
print(string.format("PASS: 300 synthetic articles: Lua heap before %.1f MiB, after %.1f MiB; not device RSS",before/1024,after/1024))
print("PASS: independent cache path, body hydration, updates, metadata and image limits")
os.execute("rm -rf "..root)

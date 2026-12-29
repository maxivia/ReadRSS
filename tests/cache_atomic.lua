-- Exercise actual index and body files while injecting failures at I/O boundaries.
package.path="readrss.koplugin/?.lua;"..package.path
local function stub(name,value)package.loaded[name]=nil;package.preload[name]=function()return value end end
local lfs=require("lfs")
local root=os.tmpname();os.remove(root);assert(lfs.mkdir(root));assert(lfs.mkdir(root.."/readrss"))
stub("datastorage",{getDataDir=function()return root end})
stub("libs/libkoreader-lfs",lfs)
stub("logger",{warn=function()end,dbg=function()end})
local sync_fail
stub("ffi/util",{fsyncOpenedFile=function()return sync_fail~="file" end,
    fsyncDirectory=function(path)return not (sync_fail=="directory" and path==root.."/readrss/cache.lua")end})
-- Match real LuaSettings behavior: a failed flush is still truthy. The cache
-- must never depend on that API; use real files for reads and writes.
stub("luasettings",{open=function()return {flush=function(self)return self end}end})
local Cache=require("readrss/data/cache")
local Atomic=require("readrss/data/atomic_file")
local Images=require("readrss/data/images")
local path=root.."/readrss/cache.lua"
local body=root.."/readrss/bodies/"
local now=os.time()
local a={title='中文 "quoted"\nline',link="https://example.invalid/article",content="<p>before</p>",full_text="before",saved=true,read=true,fetched_at=now}
local expired={title="Expired",content='<p>keep on failure</p><img src="https://example.invalid/expired.png">',full_text="keep on failure",fetched_at=now-20*86400}
local image_name=next(Images.cacheNames("https://example.invalid/expired.png"))
local image_file=Images.IMAGE_DIR.."/"..image_name
local img=assert(io.open(image_file,"wb"));assert(img:write("synthetic image"));assert(img:close())
assert(lfs.touch(image_file,now-1000,now-1000))
assert(Cache.saveArticles({a,expired}))
local prior=a._body_ref
local expired_ref=expired._body_ref
local disk=dofile(path)
assert(disk.articles[1].title==a.title)
local real_rename=os.rename
os.rename=function(from,to)if to==path then return nil,"injected rename failure"end;return real_rename(from,to)end
assert(Cache.hydrate(a));a.content="<p>after</p>";a.full_text="after";a._body_dirty=true
assert(Cache.saveArticles({a})==false)
assert(a._body_ref~=prior)
assert(dofile(path).articles[1]._body_ref==prior)
assert(lfs.attributes(body..prior) and lfs.attributes(body..expired_ref) and lfs.attributes(image_file))
assert(Cache.cleanOrphanedImages({},true)==false)
local previous=dofile(path).articles[1]
assert(Cache.hydrate(previous) and previous.full_text=="before")
os.rename=real_rename
assert(Cache.saveArticles({a}))
Cache.cleanOrphanedImages({},true) -- stale UI must not purge persisted article
assert(lfs.attributes(body..a._body_ref))
assert(not lfs.attributes(body..prior) and not lfs.attributes(body..expired_ref) and not lfs.attributes(image_file))
print("PASS: index rename failure retains old article and media; body copy-on-write and stale UI guard")
-- Write, flush, and close failures must not replace the primary file.
local original=io.open
for _,stage in ipairs({"write","flush","close"}) do
    io.open=function(p,m)
        local f,e=original(p,m)
        if p~=path..".tmp" or m~="wb" or not f then return f,e end
        return {write=function(_,...)if stage=="write" then return nil,"disk full" end return f:write(...)end,
            flush=function()if stage=="flush" then return nil,"disk full" end return f:flush()end,
            close=function()local result=f:close();if stage=="close" then return nil,"disk full"end return result end}
    end
    assert(Cache.saveArticles({})==false and Cache.cleanOrphanedImages({},true)==false)
    assert(#dofile(path).articles==1 and lfs.attributes(body..a._body_ref))
    io.open=original
end
sync_fail="file";assert(Cache.saveArticles({})==false);assert(#dofile(path).articles==1)
sync_fail="directory";assert(Cache.saveArticles({})==false);assert(Cache.cleanOrphanedImages({},true)==false)
assert(lfs.attributes(body..a._body_ref))
sync_fail=nil;assert(Cache.saveArticles({a}))
print("PASS: write, flush, close, file sync, and directory sync failure never authorize orphan pruning")
-- Corrupt input must not get replaced by an empty/new index.
local f=assert(io.open(path,"wb"));assert(f:write("broken index"));assert(f:close())
package.loaded["readrss/data/cache"]=nil;Cache=require("readrss/data/cache")
assert(not pcall(Cache.loadArticles,15))
assert(not pcall(Cache.saveArticles,{}))
assert(Cache.cleanOrphanedImages({},true)==false)
f=assert(io.open(path,"rb"));assert(f:read("*a")=="broken index");f:close()
assert(lfs.attributes(body..a._body_ref))
assert(Atomic.writeTable(path..".old",{articles={a},dismissed={["https://example.invalid/old"]=true}}))
package.loaded["readrss/data/cache"]=nil;Cache=require("readrss/data/cache")
assert(#Cache.loadArticles(15)==1 and Cache.loadDismissed()["https://example.invalid/old"])
assert(Cache.saveArticles(Cache.loadArticles(15)))
assert(Cache.clearCache()[1].saved and next(Cache.loadDismissed())==nil)
assert(lfs.attributes(body..a._body_ref))
print("PASS: corrupt index fails closed, legacy backup recovery, clear-cache preserves favorite and clears dismissed atomically")
os.execute("rm -rf "..root)

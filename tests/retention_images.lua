-- Real disk files, isolated mock settings and HTTP. No user data or requests.
package.path="readrss.koplugin/?.lua;"..package.path
local function stub(name,value)package.loaded[name]=nil;package.preload[name]=function()return value end end
local lfs=require("lfs")
local root=os.tmpname();os.remove(root);assert(lfs.mkdir(root));assert(lfs.mkdir(root.."/readrss"))
stub("datastorage",{getDataDir=function()return root end})
stub("libs/libkoreader-lfs",lfs)
stub("logger",{warn=function()end,dbg=function()end})
local stores={}
stub("luasettings",{open=function(_,path)
    local state=stores[path] or {};stores[path]=state
    return {readSetting=function(_,k)return state[k]end,
        saveSetting=function(self,k,v)self.pending=self.pending or {};self.pending[k]={v};return self end,
        flush=function(self)
            for k,v in pairs(self.pending or {}) do state[k]=v[1] end
            self.pending=nil;return self
        end}
end})
local Config=require("readrss/data/config")
assert(Config.getArticleSettings().max_cache_age_days==15 and Config.getArticleSettings().items_per_feed==nil)
local settings=stores[root.."/readrss/settings.lua"]
settings.article_settings={max_cache_age_days=10,items_per_feed=20,article_images_enabled=false}
local prefs=Config.getArticleSettings()
assert(prefs.max_cache_age_days==15 and prefs.items_per_feed==nil and prefs.article_images_enabled==false)
prefs.max_cache_age_days=10;Config.saveArticleSettings(prefs)
assert(Config.getArticleSettings().max_cache_age_days==10)
prefs.max_cache_age_days=15;Config.saveArticleSettings(prefs)
print("PASS: default 15 days, legacy 10/unlimited migration, no count cap, explicit day choice persists and other settings preserved")
local Images=require("readrss/data/images")
local n=0
local png="\137PNG\13\10\26\10"..string.char(0,0,0,13).."IHDR"..string.char(0,0,1,0,0,0,0,128)
stub("readrss/data/network",{get=function(url,opts)
    n=n+1
    assert(opts.limit==6*1024*1024 and opts.total==16)
    if url:find("broken",1,true) then return nil,"timeout" end
    return png
end})
local a="https://cdn.example/a.png"
local b="https://cdn.example/b.png"
local c="https://cdn.example/c.png"
local html='<p>正文</p><img src="data:image/gif,abc" data-src="//cdn.example/a.png"><img src="'..b..'"><img src='..c..'>'
local urls=Images.urls(html,"https://site.example/article")
assert(#urls==3 and urls[1]==a and urls[2]==b and urls[3]==c)
assert(Images.urls("<img src=https://cdn.example/a.png>")[1]==a)
local fa,fb,fc=assert(Images.downloadImage(a)),assert(Images.downloadImage(b)),assert(Images.downloadImage(c))
assert(n==3)
assert(Images.downloadImage(a)==fa and Images.getCachedImage(a)==fa and n==3)
local rendered=Images.localizeImages(html,true,"https://site.example/article")
assert(rendered:find(fa,1,true) and rendered:find(fb,1,true) and rendered:find(fc,1,true) and n==3)
assert(not rendered:find("data:image",1,true))
-- A corrupt disk cache is repaired, healthy cached content is never refetched.
local f=assert(io.open(Images.IMAGE_DIR.."/"..fa,"wb"));f:write("bad");f:close()
assert(Images.downloadImage(a)==fa and n==4)
print("PASS: lazy/protocol-relative/unquoted image sources, shared disk cache, zero-request offline rendering, invalid file repair")

local Cache=require("readrss/data/cache")
local Merge=require("readrss/data/merge")
local now=os.time()
local function art(name,age,url,saved,rawdate)
    return {title=name,link="https://site.example/"..name,source=name,content='<p>正文</p><img src="'..url..'">',full_text="正文",
        date=rawdate,fetched_at=now-age*86400,saved=saved,read=true}
end
local fresh=art("fresh",14,a)
local expired=art("expired",16,b)
local favorite=art("favorite",30,c,true)
local oldpub=art("oldpub",0,b,false,os.date("!%Y-%m-%dT%H:%M:%SZ",now-16*86400))
local rows={fresh,expired,favorite,oldpub}
assert(Cache.saveArticles(rows))
local expired_ref=expired._body_ref
-- Expired unique images on disk older than the worker grace period.
assert(lfs.touch(Images.IMAGE_DIR.."/"..fb,now-1000,now-1000))
local loaded=Cache.loadArticles(15)
assert(#loaded==2 and loaded[1].title=="fresh" and loaded[2].saved)
assert(not lfs.attributes(root.."/readrss/bodies/"..expired_ref))
assert(not lfs.attributes(Images.IMAGE_DIR.."/"..fb))
assert(lfs.attributes(Images.IMAGE_DIR.."/"..fa) and lfs.attributes(Images.IMAGE_DIR.."/"..fc))
assert(Cache.hydrate(loaded[1]) and loaded[1].content:find(a,1,true))
assert(Images.localizeImages(loaded[1].content,true,loaded[1].link):find(fa,1,true) and n==4)
Cache.releaseBody(loaded[1])
assert(#Cache.loadArticles(15)==2)
local saved=Cache.clearCache();assert(#saved==1 and saved[1].saved)
assert(lfs.attributes(Images.IMAGE_DIR.."/"..fc) and not lfs.attributes(Images.IMAGE_DIR.."/"..fa))
print("PASS: rolling 15-day publication/fetch expiry really removes index, bodies and unreferenced images; favorite and offline reuse preserved")
-- No per-feed truncation or per-source retention on global age.
local many={}
for i=1,90 do many[i]={title=tostring(i),source="A",fetched_at=now} end
many[#many+1]={source="failed",fetched_at=now-16*86400}
assert(Merge.expire(many,15,now)==1 and #many==90)
local pending=art("pending",20,b)
assert(Cache.saveArticles({pending}))
local path=root.."/readrss/cache.lua"
local oldopen=io.open
io.open=function(p,mode)
    if p==path..".tmp" and mode=="wb" then return nil,"disk full" end
    return oldopen(p,mode)
end
assert(#Cache.loadArticles(15)==1)
assert(Cache.cleanOrphanedImages({},true)==false)
assert(lfs.attributes(root.."/readrss/bodies/"..pending._body_ref))
io.open=oldopen
assert(#dofile(path).articles==1)
assert(#Cache.loadArticles(15)==0)
print("PASS: 90 same-source articles retained, failed source also expires, real failed index write cannot delete old body files")
os.execute("rm -rf "..root)

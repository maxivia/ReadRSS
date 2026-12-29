-- QuickRSS: Article Cache
-- Persists the last-fetched article list to disk so the plugin opens
-- instantly without a network round-trip.
--
-- Public API:
--   Cache.loadArticles(max_age_days)    → articles table (empty if stale or missing)
--   Cache.saveArticles(articles)        persists articles + last_fetched_at timestamp
--   Cache.clearCache()                  wipes articles, timestamp, and all images
--   Cache.cleanOrphanedImages(articles) deletes cached images not in article list

local DataStorage = require("datastorage")
local Images      = require("readrss/data/images")
local lfs         = require("libs/libkoreader-lfs")
local Atomic = require("readrss/data/atomic_file")
local logger      = require("logger")
local Content = require("readrss/data/content")
local Memory = require("readrss/data/memory")
local Merge = require("readrss/data/merge")

local CACHE_FILE = DataStorage:getDataDir() .. "/readrss/cache.lua"
local IMAGE_DIR  = Images.IMAGE_DIR
local BODY_DIR = DataStorage:getDataDir() .. "/readrss/bodies"
lfs.mkdir(DataStorage:getDataDir().."/readrss")
lfs.mkdir(BODY_DIR)

-- Keep the existing file format. Unlike LuaSettings:open(), fail closed
-- when a present index and its recovery copy cannot be read.
local _settings
local _can_prune=false
local function readIndex(path)
    local mode,_,code=lfs.attributes(path,"mode")
    if not mode then
        -- ENOENT means first run; permission errors must not become empty data.
        return nil,code==2
    end
    if mode~="file" then return nil,false end
    local ok,value=pcall(dofile,path)
    if ok and type(value)=="table" and (value.articles==nil or type(value.articles)=="table") then
        local count=0
        for k,row in pairs(value.articles or {}) do
            if type(k)~="number" or k%1~=0 or k<1 or type(row)~="table" then return nil,false end
            count=count+1
        end
        if count~=#(value.articles or {}) then return nil,false end
        return value,false
    end
    return nil,false
end
local function settings()
    if not _settings then
        local primary,missing=readIndex(CACHE_FILE)
        if primary then _settings=primary
        else
            local backup,backup_missing=readIndex(CACHE_FILE..".old")
            if backup then _settings=backup
            elseif missing and backup_missing then _settings={}
            else error("ReadRSS: unreadable article index; refusing to overwrite") end
        end
    end
    return _settings
end
local function commit(articles,dismissed)
    _can_prune=false
    local data={}
    for k,v in pairs(settings()) do data[k]=v end
    data.articles=articles
    data.dismissed=dismissed
    local ok,err=Atomic.writeTable(CACHE_FILE,data)
    if not ok then logger.warn("ReadRSS: article index save failed",err);return false end
    _settings=data
    _can_prune=true
    return true
end

local Cache = {}
local seq=0
local function validRef(ref)
    return type(ref)=="string" and ref:match("^%d+%-%d+%.body$")
end
local function newRef()
    local ref
    repeat
        seq=seq+1
        ref=("%d-%d.body"):format(os.time(),seq)
    until not lfs.attributes(BODY_DIR.."/"..ref,"mode")
    return ref
end
local function writeBody(art)
    local data=type(art.content)=="string" and art.content or ""
    local plain=type(art.full_text)=="string" and art.full_text or ""
    -- Copy-on-write: the previous index must keep referencing the old body
    -- until its replacement has been committed.
    local ref=newRef()
    local path=BODY_DIR.."/"..ref
    if not Atomic.write(path,function(f)
        return f:write(tostring(#data),"\n",tostring(#plain),"\n",data,plain)
    end) then return false end
    art._body_size=#data
    art._body_readable=Content.readable(art)
    local images={}
    for name in data:gmatch('[Ss][Rr][Cc]%s*=%s*"(%x+%.%a+)"') do images[name]=true end
    for name in data:gmatch("[Ss][Rr][Cc]%s*=%s*'(%x+%.%a+)'") do images[name]=true end
    for _,url in ipairs(Images.urls(data,art.link,art.image_url)) do
        for name in pairs(Images.cacheNames(url)) do images[name]=true end
    end
    art._images_indexed=true
    art._body_images=images
    art._body_ref=ref
    art._body_dirty=nil
    return true
end

-- Load exactly one full article when reading it. Never read an arbitrary path
-- from a copied index, and leave the stored index/flags intact on failure.
function Cache.hydrate(art)
    if type(art)~="table" then return false end
    art._body_pin=true
    if art.content~=nil or art.full_text~=nil then return true end
    if not validRef(art._body_ref) then return false end
    local f=io.open(BODY_DIR.."/"..art._body_ref,"rb")
    if not f then return false end
    local n,m=tonumber(f:read("*l")),tonumber(f:read("*l"))
    if not n or not m or n<0 or m<0 or n%1~=0 or m%1~=0 then f:close();return false end
    local pos=f:seek()
    local total=f:seek("end")
    if not pos or not total or n+m~=total-pos then f:close();return false end
    local available=Memory.available()
    if available and (n+m)>math.max(1024*1024,math.floor(available/8)) then f:close();return false end
    f:seek("set",pos)
    local a=n==0 and "" or f:read(n)
    local b=m==0 and "" or f:read(m)
    f:close()
    if not a or not b or #a~=n or #b~=m then return false end
    art.content,art.full_text=a,b
    art._images_indexed=true
    art._body_images=art._body_images or {}
    for name in a:gmatch('[Ss][Rr][Cc]%s*=%s*"(%x+%.%a+)"') do art._body_images[name]=true end
    for name in a:gmatch("[Ss][Rr][Cc]%s*=%s*'(%x+%.%a+)'") do art._body_images[name]=true end
    for _,url in ipairs(Images.urls(a,art.link,art.image_url)) do
        for name in pairs(Images.cacheNames(url)) do art._body_images[name]=true end
    end
    return true
end
function Cache.releaseBody(art)
    if type(art)~="table" then return end
    art._body_pin=nil
    if validRef(art._body_ref) and not art._body_dirty then
        art.content=nil;art.full_text=nil
    end
end

function Cache.saveArticles(articles,clear_dismissed)
    _can_prune=false
    local current=settings()
    local now=os.time()
    -- Persist the small list index rather than serializing every HTML document
    -- at every feed completion. Body revisions use atomic write/rename.
    local index={}
    for _,art in ipairs(articles or {}) do
        if type(art)=="table" then
            art.fetched_at=art.fetched_at or now
            if (art.content~=nil or art.full_text~=nil) and
                (not validRef(art._body_ref) or art._body_dirty) then
                art._body_dirty=true
                if not writeBody(art) then logger.warn("ReadRSS: body save failed; retaining inline article") end
            end
            local row={}
            local offloaded=validRef(art._body_ref) and not art._body_dirty
            for k,v in pairs(art) do
                if k~="_display_source" and k~="_body_pin" and k~="_body_dirty" and k~="_sort_ts" and k~="_sort_idx"
                    and not (offloaded and (k=="content" or k=="full_text")) then row[k]=v end
            end
            -- If disk is full, preserve the original inline body in the index.
            if art._body_dirty then row._body_dirty=true end
            index[#index+1]=row
            if offloaded and not art._body_pin then Cache.releaseBody(art) end
        end
    end
    local dismissed=current.dismissed
    if clear_dismissed then dismissed=nil end
    return commit(index,dismissed)
end

-- Copying the legacy quickrss folder to readrss is a manual operation. A copied
-- old cache may contain absolute image paths: map only a simple local filename
-- into the new data folder, never read/write the original quickrss directory.
local function fixImage(art)
    art.image_url=Images.normalizeURL(art.image_url,art.link) or art.image_url
    if type(art.image_path)~="string" then art.image_path=nil;return end
    local name=art.image_path:match("([^/]+)$")
    if name and name:match("^%x+%.%a+$") and lfs.attributes(IMAGE_DIR.."/"..name,"mode")=="file" then
        art.image_path=IMAGE_DIR.."/"..name
    else art.image_path=nil end
end
function Cache.loadArticles(max_age_days)
    local all=settings().articles or {}
    if type(all)~="table" then error("Invalid article cache") end
    local legacy=false
    local now=os.time()
    for _,art in ipairs(all) do
        if type(art)=="table" then
            fixImage(art)
            if not tonumber(art.fetched_at) then art.fetched_at=now;legacy=true end
            if art.content~=nil or art.full_text~=nil then legacy=true end
        end
    end
    -- One-time conversion of a manually copied cache; the original directory
    -- remains untouched. Do not discard any old saved articles.
    max_age_days=tonumber(max_age_days)
    local fresh={}
    for _,art in ipairs(all) do
        if type(art)=="table" and Merge.fresh(art,max_age_days,now) then fresh[#fresh+1]=art end
    end
    if #fresh~=#all or legacy then
        local ok,result=pcall(Cache.saveArticles,fresh)
        -- Do not remove body/image files until the index has been persisted.
        if ok and result==true and Cache.cleanOrphanedImages then
            local cleaned,err=pcall(Cache.cleanOrphanedImages,fresh,false)
            if not cleaned then logger.warn("ReadRSS: retention media cleanup failed",err) end
        end
        if not ok or result~=true then return all end
    end
    return fresh
end

-- Wipes the article cache and all cached images, preserving saved articles.
-- After this call loadArticles() returns only saved articles until the next fetch.
function Cache.clearCache()
    local all = settings().articles or {}
    local saved = {}
    for _, art in ipairs(all) do
        if art.saved then
            table.insert(saved, art)
        end
    end

    local result=Cache.saveArticles(saved,true)
    if result==false then return nil,"缓存保存失败" end
    local ok,err=pcall(Cache.cleanOrphanedImages,saved,true)
    if not ok then logger.warn("ReadRSS: media cleanup failed",err) end
    _settings=nil
    return saved
end

-- Returns the set of dismissed article links (articles the user deleted after
-- reading).  These are excluded from future fetches so they don't reappear.
function Cache.loadDismissed()
    return settings().dismissed or {}
end

-- Persists the dismissed link set.
function Cache.saveDismissed(dismissed)
    return commit(settings().articles or {},dismissed)
end

-- Deletes image files in IMAGE_DIR that are not referenced by any article.
-- Called after every fetch so the image cache doesn't grow unboundedly.
local function pruneOrphanedBodies(articles,immediate)
    local keep={}
    for _,art in ipairs(articles or {}) do
        if validRef(art._body_ref) then keep[art._body_ref]=true end
    end
    if lfs.attributes(BODY_DIR,"mode")~="directory" then return end
    for name in lfs.dir(BODY_DIR) do
        if validRef(name) and not keep[name] then
            local age=lfs.attributes(BODY_DIR.."/"..name,"modification")
            -- Non-immediate callers may preserve recent orphans for rollback.
            if immediate or type(age)=="number" and os.time()-age>7*86400 then
                os.remove(BODY_DIR.."/"..name)
            end
        end
    end
end
function Cache.cleanOrphanedImages(articles,immediate)
    if immediate==nil then immediate=true end
    if not _can_prune then return false end
    local disk=readIndex(CACHE_FILE)
    if not disk then return false end
    local legacy,_,code=lfs.attributes(CACHE_FILE..".old","mode")
    -- Retire only a superseded legacy recovery index after the current one
    -- was safely committed. If removal is denied, do not collect its media.
    if (legacy or code~=2) and not os.remove(CACHE_FILE..".old") then return false end
    local retained={}
    for _,art in ipairs(articles or {}) do retained[#retained+1]=art end
    for _,art in ipairs(disk.articles or {}) do retained[#retained+1]=art end
    articles=retained
    pruneOrphanedBodies(articles,true)
    -- Build a set of filenames still in use (thumbnails + inline images)
    local live = {}
    local complete=true
    for _, art in ipairs(articles) do
        -- Legacy index may have raw remote sources but no image references.
        -- Index once without keeping the article hydrated.
        if not art._images_indexed and validRef(art._body_ref) and not art._body_pin then
            local was_inline=art.content~=nil or art.full_text~=nil
            if Cache.hydrate(art) then art._images_indexed=true else complete=false end
            art._body_pin=nil
            if not was_inline then Cache.releaseBody(art) end
        end
        for name in pairs(art._body_images or {}) do live[name]=true end
        for name in pairs(Images.cacheNames(art.image_url)) do live[name]=true end
        if art.image_path then
            local fname = art.image_path:match("([^/]+)$")
            if fname then live[fname] = true end
        end
        -- Inline images already localized into content HTML
        if art.content then
            for _,url in ipairs(Images.urls(art.content,art.link,art.image_url)) do
                for name in pairs(Images.cacheNames(url)) do live[name]=true end
            end
            for fname in art.content:gmatch('[Ss][Rr][Cc]%s*=%s*"([^"/]+)"') do
                live[fname] = true
            end
            for fname in art.content:gmatch("[Ss][Rr][Cc]%s*=%s*'([^'/]+)'") do
                live[fname] = true
            end
        end
    end

    if not complete then return end
    -- Walk IMAGE_DIR and remove anything not in the live set
    local ok = lfs.attributes(IMAGE_DIR, "mode") == "directory"
    if not ok then return end

    for fname in lfs.dir(IMAGE_DIR) do
        local path=IMAGE_DIR.."/"..fname
        local age=lfs.attributes(path,"modification")
        local abandoned=fname:match("^%x+%.%a+%.[%w%.]+%.tmp$") and type(age)=="number" and os.time()-age>600
        if abandoned or fname:match("^%x+%.%a+$") and not live[fname] and (immediate or type(age)=="number" and os.time()-age>600) then
            local path = IMAGE_DIR .. "/" .. fname
            local removed, err = os.remove(path)
            if removed then
                logger.dbg("QuickRSS: removed orphan image:", fname)
            else
                logger.warn("QuickRSS: could not remove orphan image:", path, err)
            end
        end
    end
end

return Cache

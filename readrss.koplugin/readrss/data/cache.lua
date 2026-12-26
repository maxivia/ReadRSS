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
local LuaSettings = require("luasettings")
local logger      = require("logger")
local Content = require("readrss/data/content")
local Memory = require("readrss/data/memory")

local CACHE_FILE = DataStorage:getDataDir() .. "/readrss/cache.lua"
local IMAGE_DIR  = Images.IMAGE_DIR
local BODY_DIR = DataStorage:getDataDir() .. "/readrss/bodies"
lfs.mkdir(DataStorage:getDataDir().."/readrss")
lfs.mkdir(BODY_DIR)

local _settings
local function settings()
    if not _settings then
        _settings = LuaSettings:open(CACHE_FILE)
    end
    return _settings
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
    local ref=validRef(art._body_ref) and art._body_ref or newRef()
    local path=BODY_DIR.."/"..ref
    local f=io.open(path..".tmp","wb")
    if not f then return false end
    local ok=f:write(tostring(#data),"\n",tostring(#plain),"\n",data,plain)
    local closed=f:close()
    if not ok or not closed or not os.rename(path..".tmp",path) then
        os.remove(path..".tmp");return false
    end
    art._body_size=#data
    art._body_readable=Content.readable(art)
    local images={}
    for name in data:gmatch('[Ss][Rr][Cc]%s*=%s*"(%x+%.%a+)"') do images[name]=true end
    for name in data:gmatch("[Ss][Rr][Cc]%s*=%s*'(%x+%.%a+)'") do images[name]=true end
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
    return true
end
function Cache.releaseBody(art)
    if type(art)~="table" then return end
    art._body_pin=nil
    if validRef(art._body_ref) and not art._body_dirty then
        art.content=nil;art.full_text=nil
    end
end

function Cache.saveArticles(articles)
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
    return settings():saveSetting("articles",index):flush()
end

-- Copying the legacy quickrss folder to readrss is a manual operation. A copied
-- old cache may contain absolute image paths: map only a simple local filename
-- into the new data folder, never read/write the original quickrss directory.
local function fixImage(art)
    if type(art.image_path)~="string" then art.image_path=nil;return end
    local name=art.image_path:match("([^/]+)$")
    if name and name:match("^%x+%.%a+$") and lfs.attributes(IMAGE_DIR.."/"..name,"mode")=="file" then
        art.image_path=IMAGE_DIR.."/"..name
    else art.image_path=nil end
end
function Cache.loadArticles(max_age_days)
    local all=settings():readSetting("articles") or {}
    if type(all)~="table" then error("Invalid article cache") end
    local legacy=false
    for _,art in ipairs(all) do
        if type(art)=="table" then
            fixImage(art)
            if art.content~=nil or art.full_text~=nil then legacy=true end
        end
    end
    -- One-time conversion of a manually copied cache; the original directory
    -- remains untouched. Do not discard any old saved articles.
    if legacy then Cache.saveArticles(all) end
    max_age_days=tonumber(max_age_days)
    local cutoff=max_age_days and max_age_days>0 and os.time()-max_age_days*86400 or nil
    local fresh={}
    for _,art in ipairs(all) do
        if type(art)=="table" and (not cutoff or art.saved or (tonumber(art.fetched_at) or 0)>=cutoff) then fresh[#fresh+1]=art end
    end
    return fresh
end

-- Wipes the article cache and all cached images, preserving saved articles.
-- After this call loadArticles() returns only saved articles until the next fetch.
function Cache.clearCache()
    local all = settings():readSetting("articles") or {}
    local saved = {}
    for _, art in ipairs(all) do
        if art.saved then
            table.insert(saved, art)
        end
    end

    settings()
        :saveSetting("articles", #saved > 0 and saved or nil)
        :saveSetting("dismissed", nil)
        :flush()
    local keep_bodies={}
    for _,art in ipairs(saved) do if validRef(art._body_ref) then keep_bodies[art._body_ref]=true end end
    if lfs.attributes(BODY_DIR,"mode")=="directory" then
        for name in lfs.dir(BODY_DIR) do
            if validRef(name) and not keep_bodies[name] then os.remove(BODY_DIR.."/"..name) end
        end
    end
    -- Reset the in-memory handle so next load re-reads from disk cleanly
    _settings = nil

    -- Build set of image files still needed by saved articles
    local keep = {}
    for _, art in ipairs(saved) do
        for name in pairs(art._body_images or {}) do keep[name]=true end
        if art.image_path then
            local fname = art.image_path:match("([^/]+)$")
            if fname then keep[fname] = true end
        end
        if art.content then
            for fname in art.content:gmatch('[Ss][Rr][Cc]%s*=%s*"([^"/]+)"') do
                keep[fname] = true
            end
            for fname in art.content:gmatch("[Ss][Rr][Cc]%s*=%s*'([^'/]+)'") do
                keep[fname] = true
            end
        end
    end

    local ok = lfs.attributes(IMAGE_DIR, "mode") == "directory"
    if not ok then return saved end
    for fname in lfs.dir(IMAGE_DIR) do
        if fname ~= "." and fname ~= ".." and not keep[fname] then
            local path = IMAGE_DIR .. "/" .. fname
            local removed, err = os.remove(path)
            if not removed then
                logger.warn("QuickRSS: could not remove cached image:", path, err)
            end
        end
    end
    return saved
end

-- Returns the set of dismissed article links (articles the user deleted after
-- reading).  These are excluded from future fetches so they don't reappear.
function Cache.loadDismissed()
    return settings():readSetting("dismissed") or {}
end

-- Persists the dismissed link set.
function Cache.saveDismissed(dismissed)
    settings()
        :saveSetting("dismissed", dismissed)
        :flush()
end

-- Deletes image files in IMAGE_DIR that are not referenced by any article.
-- Called after every fetch so the image cache doesn't grow unboundedly.
function Cache.pruneOrphanedBodies(articles,immediate)
    local keep={}
    for _,art in ipairs(articles or {}) do
        if validRef(art._body_ref) then keep[art._body_ref]=true end
    end
    if lfs.attributes(BODY_DIR,"mode")~="directory" then return end
    for name in lfs.dir(BODY_DIR) do
        if validRef(name) and not keep[name] then
            local age=lfs.attributes(BODY_DIR.."/"..name,"modification")
            -- Keep recent orphans for rollback after ordinary retention; an
            -- explicit delete removes unreferenced bodies immediately.
            if immediate or type(age)=="number" and os.time()-age>7*86400 then
                os.remove(BODY_DIR.."/"..name)
            end
        end
    end
end
function Cache.cleanOrphanedImages(articles)
    Cache.pruneOrphanedBodies(articles,true)
    -- Build a set of filenames still in use (thumbnails + inline images)
    local live = {}
    for _, art in ipairs(articles) do
        for name in pairs(art._body_images or {}) do live[name]=true end
        if art.image_path then
            local fname = art.image_path:match("([^/]+)$")
            if fname then live[fname] = true end
        end
        -- Inline images already localized into content HTML
        if art.content then
            for fname in art.content:gmatch('[Ss][Rr][Cc]%s*=%s*"([^"/]+)"') do
                live[fname] = true
            end
            for fname in art.content:gmatch("[Ss][Rr][Cc]%s*=%s*'([^'/]+)'") do
                live[fname] = true
            end
        end
    end

    -- Walk IMAGE_DIR and remove anything not in the live set
    local ok = lfs.attributes(IMAGE_DIR, "mode") == "directory"
    if not ok then return end

    for fname in lfs.dir(IMAGE_DIR) do
        if fname ~= "." and fname ~= ".." and not live[fname] then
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

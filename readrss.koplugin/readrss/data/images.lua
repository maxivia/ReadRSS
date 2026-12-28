-- QuickRSS: Image Cache Utilities
-- Downloads and caches remote images to disk. Provides helper functions to
-- rewrite remote <img src> URLs in HTML to local filenames, and to strip
-- publisher-injected width/height/style attributes so CSS can control layout.
--
-- Public API:
--   Images.IMAGE_DIR                    path to the image cache directory
--   Images.downloadImage(url)           → local filename (relative to IMAGE_DIR) or nil
--   Images.localizeImages(html)         → html with remote src rewritten to local filenames
--   Images.constrainImages(html)        → html with width/height/style stripped from <img>

local DataStorage = require("datastorage")
local lfs         = require("libs/libkoreader-lfs")
local logger      = require("logger")
local Info = require("readrss/data/image_info")
local Memory = require("readrss/data/memory")

local IMAGE_DIR = DataStorage:getDataDir() .. "/readrss/images"
lfs.mkdir(DataStorage:getDataDir().."/readrss")
lfs.mkdir(IMAGE_DIR)  -- no-op if already exists

-- Non-cryptographic hash → stable 8-char hex filename prefix.
local function urlHash(url)
    local h = 5381
    for i = 1, #url do
        h = ((h * 33) + url:byte(i)) % 0x100000000
    end
    return string.format("%08x", h)
end

-- Decode HTML entities in a URL extracted from an src attribute.
local function decodeUrl(url)
    return url:gsub("&amp;", "&"):gsub("&lt;", "<"):gsub("&gt;", ">")
              :gsub("&quot;", '"'):gsub("&apos;", "'")
end

-- ── Download backend ────────────────────────────────────────────────────────
-- Inspect bytes rather than trusting extensions or server Content-Type.
local function imageExt(bytes)
    if bytes:sub(1,3)=="\255\216\255" then return "jpg" end
    if bytes:sub(1,8)=="\137PNG\13\10\26\10" then return "png" end
    if bytes:sub(1,6)=="GIF87a" or bytes:sub(1,6)=="GIF89a" then return "gif" end
    if bytes:sub(1,4)=="RIFF" and bytes:sub(9,12)=="WEBP" then return "webp" end
    return nil
end

local function safeFile(path,limit)
    if type(path)~="string" then return end
    local f=io.open(path,"rb")
    if not f then return end
    local size=f:seek("end")
    if not size or size>6*1024*1024 then f:close();return end
    f:seek("set",0)
    -- JPEG metadata can be large; 128KiB bounds the header read. GIF is
    -- accepted only if complete and static, to avoid decoding many frames.
    local header=f:read(math.min(size,128*1024)) or ""
    f:close()
    return Info.safe(header,limit or Memory.imagePixelLimit())
end
local extensions={"jpg","jpeg","png","gif","webp"}
-- The same canonical URL is used for list covers, inline images and retention.
local function normalizeURL(url,base)
    if type(url)~="string" then return end
    url=decodeUrl(url):match("^%s*(.-)%s*$")
    if url:match("^//") then url=(type(base)=="string" and base:match("^(https?):") or "https")..":"..url end
    if not url:match("^https?://") and type(base)=="string" and base:match("^https?://") and not url:match("^%a[%w+.-]*:") and not url:match("^#") then
        if url:match("^%x%x%x%x%x%x%x%x%.%a+$") then return end -- legacy cached filename
        local ok,result=pcall(function()return require("socket.url").absolute(base,url)end)
        if ok then url=result end
    end
    if type(url)=="string" and url:match([[^https?://[^%s<>"']+$]]) then return url end
end
local function source(tag,base)
    local attrs={}
    local pos=5
    while pos<#tag do
        local first,last,key=tag:find("([%w_:-]+)%s*=%s*",pos)
        if not first then break end
        local quote=tag:sub(last+1,last+1)
        local value
        if quote=="'" or quote=='"' then
            local closing=tag:find(quote,last+2,true)
            if not closing then break end
            value=tag:sub(last+2,closing-1);pos=closing+1
        else
            value=tag:match("^([^%s>]+)",last+1)
            pos=last+1+#(value or "")
        end
        if value then attrs[key:lower()]=value end
    end
    -- Lazy image URLs replace transparent placeholders, not the other way round.
    for _,key in ipairs({"data-src","data-original","data-lazy-src","data-url","src"}) do
        local v=normalizeURL(attrs[key],base)
        if v then return v end
    end
    local set=attrs["data-srcset"] or attrs.srcset
    if set then return normalizeURL(set:match("^%s*([^%s,]+)"),base) end
end
local function urls(html,base,cover)
    local out,seen={},{}
    local function add(url)
        if url and not seen[url] then seen[url]=true;out[#out+1]=url end
    end
    add(normalizeURL(cover,base))
    for tag in (html or ""):gmatch("<[Ii][Mm][Gg]%s[^>]*>") do add(source(tag,base)) end
    return out
end
local function names(url)
    local out={}
    local normalized=normalizeURL(url)
    if normalized then
        local hash=urlHash(normalized)
        for _,ext in ipairs(extensions) do out[hash.."."..ext]=true end
    end
    return out
end
local function locateCached(url)
    url=normalizeURL(url)
    if not url then return end
    local hash=urlHash(url)
    for _,ext in ipairs(extensions) do
        local filename=hash.."."..ext
        local f=io.open(IMAGE_DIR.."/"..filename,"rb")
        if f then f:close();return filename end
    end
end
local function getCachedImage(url)
    local filename=locateCached(url)
    if filename and safeFile(IMAGE_DIR.."/"..filename) then return filename end
end

local function downloadImage(url,article_url)
    if type(url)~="string" or not url:match("^https?://") then return nil end
    url=normalizeURL(url)
    if not url then return nil end
    local cached=locateCached(url)
    if cached then
        if safeFile(IMAGE_DIR.."/"..cached) then return cached end
        -- A valid image rejected under current RAM pressure is still useful
        -- later. Replace only a corrupt/invalid cache entry.
        if safeFile(IMAGE_DIR.."/"..cached,4000000) then return nil end
        os.remove(IMAGE_DIR.."/"..cached)
    end
    local bytes = require("readrss/data/network").get(url,{
        block=8,total=16,limit=6*1024*1024,accept="image/webp,image/png,image/jpeg,image/gif;q=0.8,*/*;q=0.1",
        image_referer=type(article_url)=="string" and article_url:match("^(https?://[^/?#]+)") or nil,
    })
    if not bytes then return nil end
    local ext=imageExt(bytes)
    if not ext or not Info.safe(bytes,Memory.imagePixelLimit()) then return nil end
    if ext=="gif" and #bytes>128*1024 then return nil end
    local fname=urlHash(url).."."..ext
    local path=IMAGE_DIR.."/"..fname
    local pid=""
    pcall(function()
        local ffi=require("ffi")
        pcall(ffi.cdef,"int getpid(void);")
        pid=tostring(ffi.C.getpid())
    end)
    local tmp=path.."."..pid.."."..tostring({}):gsub("[^%w]","")..".tmp"
    local f=io.open(tmp,"wb")
    if not f then return nil end
    local written=f:write(bytes)
    local closed=f:close()
    if written and closed and os.rename(tmp,path) then return fname end
    os.remove(tmp)
    return nil
end

-- Strip width/height/style attributes from <img> tags so CSS max-width can
-- take effect.  Publishers often embed explicit pixel dimensions that make
-- images overflow the viewport regardless of what the stylesheet says.
local function constrainImages(html)
    return html:gsub("(<[Ii][Mm][Gg]%s)([^>]*)(>)", function(open, attrs, close)
        attrs = attrs:gsub('%s*width%s*=%s*"[^"]*"', "")
        attrs = attrs:gsub("%s*width%s*=%s*'[^']*'", "")
        attrs = attrs:gsub('%s*height%s*=%s*"[^"]*"', "")
        attrs = attrs:gsub("%s*height%s*=%s*'[^']*'", "")
        attrs = attrs:gsub('%s*style%s*=%s*"[^"]*"', "")
        attrs = attrs:gsub("%s*style%s*=%s*'[^']*'", "")
        return open .. attrs .. close
    end)
end

-- Rewrite every remote <img src="https?://..."> in html to a local filename
-- relative to IMAGE_DIR.  Handles both double- and single-quoted src values.
local function localizeImages(html,cached_only,base)
    return html:gsub("(<[Ii][Mm][Gg]%s[^>]*>)",function(tag)
        local url=source(tag,base)
        if not url then return tag end
        local fname=cached_only and getCachedImage(url) or (not cached_only and downloadImage(url,base))
        -- Render only the selected src; never keep a lazy placeholder or
        -- srcset that could override it. Raw article HTML stays unchanged.
        local value=fname or url:gsub("&","&amp;"):gsub('"',"&quot;")
        return '<img src="'..value..'">'
    end)
end

return {
    IMAGE_DIR       = IMAGE_DIR,
    normalizeURL=normalizeURL,
    urls=urls,
    cacheNames=names,
    safeFile        = safeFile,
    downloadImage   = downloadImage,
    getCachedImage  = getCachedImage,
    localizeImages  = localizeImages,
    constrainImages = constrainImages,
}

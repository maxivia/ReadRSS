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

local IMAGE_DIR = DataStorage:getDataDir() .. "/quickrss/images"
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

local function getCachedImage(url)
    if type(url)~="string" then return nil end
    url=decodeUrl(url)
    local hash=urlHash(url)
    for _, ext in ipairs({"jpg","jpeg","png","gif","webp"}) do
        local filename=hash.."."..ext
        local f=io.open(IMAGE_DIR.."/"..filename,"rb")
        if f then
            local header=f:read(16) or ""
            f:close()
            if imageExt(header) then return filename end
        end
    end
end

local function downloadImage(url)
    if type(url)~="string" or not url:match("^https?://") then return nil end
    url=decodeUrl(url)
    local cached=getCachedImage(url)
    if cached then return cached end
    local bytes = require("modules/data/network").get(url,{
        block=4,total=8,limit=6*1024*1024,accept="image/*, */*;q=0.1",
    })
    if not bytes then return nil end
    local ext=imageExt(bytes)
    if not ext then return nil end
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
    f:close()
    if written and os.rename(tmp,path) then return fname end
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
local function localizeImages(html, cached_only)
    return html:gsub("(<[Ii][Mm][Gg]%s[^>]*>)",function(tag)
        local function resolve(eq,url,quote)
            local fname
            if cached_only then fname=getCachedImage(url) else fname=downloadImage(url) end
            return eq..quote..(fname or url)..quote
        end
        tag=tag:gsub('(%s[Ss][Rr][Cc]%s*=%s*)"(https?://[^"]+)"',function(eq,url)
            return resolve(eq,url,'"')
        end)
        tag=tag:gsub("(%s[Ss][Rr][Cc]%s*=%s*)'(https?://[^']+)'",function(eq,url)
            return resolve(eq,url,"'")
        end)
        return tag
    end)
end

return {
    IMAGE_DIR       = IMAGE_DIR,
    downloadImage   = downloadImage,
    getCachedImage  = getCachedImage,
    localizeImages  = localizeImages,
    constrainImages = constrainImages,
}

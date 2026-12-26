-- RSSHub official route registry (metadata only; never execute remote code).
local Catalog={}
local DataStorage=require("datastorage")
local Network=require("readrss/data/network")
local Worker=require("readrss/data/worker")
local Config=require("readrss/data/config")
local JSON=require("rapidjson")
local logger=require("logger")
local SOURCE="https://docs.rsshub.app/routes.json"
local BASE=DataStorage:getDataDir().."/readrss"
local CACHE=BASE.."/rsshub_catalog.json"
local SOURCE_PATH=debug.getinfo(1,"S").source:gsub("^@","")
local SNAPSHOT=(SOURCE_PATH:match("^(.*[/])") or "").."catalog_snapshot.json"
Catalog.SOURCE=SOURCE
local function safeStr(s,n)
    if type(s)~="string" then return "" end
    -- Cut only at a UTF-8 boundary.
    if #s<=n then return s end
    while n>0 and s:byte(n+1) and s:byte(n+1)>=128 and s:byte(n+1)<192 do n=n-1 end
    return s:sub(1,n)
end
local function read(path)
    local f=io.open(path,"rb")
    if not f then return nil end
    local data=f:read(12*1024*1024+1);f:close()
    if not data or #data>12*1024*1024 then return nil end
    local ok,res=pcall(JSON.decode,data)
    if ok and type(res)=="table" and type(res.entries)=="table" and #res.entries>0
        and type(res.updated_at)=="number" then return res end
end
function Catalog.load()
    return read(CACHE) or read(SNAPSHOT) or {entries={},updated_at=0}
end
function Catalog.normalise(data,now)
    if type(data)~="table" then return nil,"官方目录格式不正确" end
    local entries={}
    for namespace,ns in pairs(data) do
        if type(namespace)=="string" and type(ns)=="table" and type(ns.routes)=="table" then
            for path,route in pairs(ns.routes) do
                if type(path)=="string" and type(route)=="table" and type(route.example)=="string"
                    and route.example:sub(1,1)=="/" and route.example:sub(1,2)~="//" then
                    local entry={namespace=safeStr(namespace,200),site=safeStr(ns.name or namespace,300),
                        name=safeStr(route.name or path,400),path=safeStr(path,800),
                        example=safeStr(route.example,1600),added=safeStr(route.addedAt,100),
                        desc=safeStr(route.description,2400),categories={},params={},
                        config=type(route.features)=="table" and route.features.requireConfig==true or false}
                    for _,cat in ipairs(type(route.categories)=="table" and route.categories or
                        type(ns.categories)=="table" and ns.categories or {"other"}) do
                        if type(cat)=="string" then entry.categories[#entry.categories+1]=cat end
                    end
                    if #entry.categories==0 then entry.categories[1]="other" end
                    for k,v in pairs(type(route.parameters)=="table" and route.parameters or {}) do
                        if type(k)=="string" then
                            local param={desc=safeStr(type(v)=="table" and v.description or v,1000)}
                            if type(v)=="table" and type(v.options)=="table" then
                                param.options={}
                                for i,opt in ipairs(v.options) do
                                    if i>40 then break end
                                    if type(opt)=="table" and (type(opt.value)=="string" or type(opt.value)=="number") then
                                        param.options[#param.options+1]={value=safeStr(tostring(opt.value),500),
                                            label=safeStr(type(opt.label)=="string" and opt.label or tostring(opt.value),500)}
                                    end
                                end
                            end
                            entry.params[k]=param
                        end
                    end
                    entries[#entries+1]=entry
                end
            end
        end
        if #entries>12000 then return nil,"官方目录异常过大" end
    end
    -- A truncated or changed response must not replace a good cached catalog.
    if #entries<100 then return nil,"官方目录返回不完整，保留原目录" end
    table.sort(entries,function(a,b)
        if a.site~=b.site then return a.site<b.site end
        if a.name~=b.name then return a.name<b.name end
        return a.path<b.path
    end)
    return {source=SOURCE,updated_at=now or os.time(),entries=entries}
end
local function save(catalog)
    local ok,bytes=pcall(JSON.encode,catalog)
    if not ok or type(bytes)~="string" or #bytes>12*1024*1024 then return nil,"目录序列化失败" end
    local f=io.open(CACHE..".tmp","wb")
    if not f then return nil,"目录缓存无法写入" end
    local wrote=f:write(bytes);local closed=f:close()
    if not wrote or not closed or not os.rename(CACHE..".tmp",CACHE) then
        os.remove(CACHE..".tmp");return nil,"目录缓存无法保存"
    end
    return true
end
function Catalog.refresh(owner,callback)
    local settings=Config.getArticleSettings()
    Worker:submit(owner,1,50,function()
        Network.applyCustomDNS(settings)
        local raw,err=Network.get(SOURCE,{block=8,total=35,limit=24*1024*1024,accept="application/json"})
        if not raw then return nil,err end
        local ok,parsed=pcall(JSON.decode,raw)
        if not ok then return nil,"官方目录 JSON 无法读取" end
        local compact;compact,err=Catalog.normalise(parsed)
        if not compact then return nil,err end
        if not save(compact) then return nil,"目录缓存无法保存" end
        -- Return a small status; parent reloads validated compact JSON.
        return {count=#compact.entries,updated_at=compact.updated_at}
    end,callback)
end
function Catalog.shouldRefresh(catalog,now)
    local today=os.date("%Y-%m-%d",now or os.time())
    return os.date("%Y-%m-%d",catalog.updated_at or 0)~=today
        and Config.getHubLastAttempt()~=today
end
function Catalog.categories(entries)
    local counts={}
    for _,r in ipairs(entries or {}) do
        for _,c in ipairs(r.categories or {"other"}) do counts[c]=(counts[c] or 0)+1 end
    end
    return counts
end
function Catalog.search(entries,query,category)
    local out={}
    local q=(query or ""):lower():match("^%s*(.-)%s*$")
    for _,r in ipairs(entries or {}) do
        local inside=not category
        for _,c in ipairs(r.categories or {}) do if c==category then inside=true;break end end
        if inside then
            local corpus=table.concat({r.site or "",r.name or "",r.namespace or "",r.path or "",r.example or ""}," "):lower()
            if q=="" or corpus:find(q,1,true) then out[#out+1]=r end
        end
    end
    return out
end
function Catalog.normaliseBase(base)
    if type(base)~="string" then return nil end
    base=base:match("^%s*(.-)%s*$"):gsub("/+$","")
    local authority=base:match("^https?://([^/]+)")
    if not authority or authority:find("@",1,true) or base:find("[%s%?#%c]") then return nil end
    return base
end
function Catalog.buildURL(base,path)
    base=Catalog.normaliseBase(base)
    if not base or type(path)~="string" then return nil,"实例或订阅路径不正确" end
    path=path:match("^%s*(.-)%s*$")
    if path:sub(1,1)~="/" or path:sub(1,2)=="//" or path:find("[%c#]") or path:find("[<>]") then
        return nil,"请填写 /站点/路由 形式的 RSSHub 路径"
    end
    -- Accept Chinese path parameters without double encoding existing percent escapes.
    path=path:gsub("[^%w%-%._~!$&'()*+,;=:@/%%?]",function(c)return string.format("%%%02X",c:byte())end)
    return base..path
end
function Catalog.addFeed(name,url)
    local feeds=Config.getFeeds()
    for _,f in ipairs(feeds) do if f.url==url then return nil,"该订阅源已存在" end end
    feeds[#feeds+1]={name=name,url=url}
    if not Config.saveFeeds(feeds) then return nil,"订阅文件写入失败" end
    return true
end
return Catalog

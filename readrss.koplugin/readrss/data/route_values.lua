-- Local, bounded history of explicitly used non-secret path parameters.
-- Never store arbitrary server configuration, credentials, URLs or queries.
local M={MAX_KEYS=100,MAX_VALUES=5}
local shared={uid=true,userid=true,username=true,mediaid=true,bvid=true,roomid=true,comicid=true,topicid=true,questionid=true}
local scoped={id=true,sid=true,tid=true,fid=true,listid=true,sectionid=true,channelid=true,categoryid=true,category=true,channel=true,topic=true,kw=true,keyword=true,tag=true}
local function segments(path)
    if type(path)~="string" or path:sub(1,1)~="/" or path:find("//",1,true) then return nil end
    local parts={}
    for s in path:gmatch("[^/]+") do parts[#parts+1]=s end
    return parts
end
local function spec(route)
    if type(route)~="table" or type(route.namespace)~="string" or not route.namespace:match("^[%w_-]+$") then return end
    local path=route.path
    if type(path)~="string" or #path>512 then return end
    local low=path:lower()
    for _,word in ipairs({"token","secret","password","apikey","api_key","access_key","cookie","/auth","/login","/private","/message","/watchlater"}) do
        if low:find(word,1,true) then return end
    end
    local parts=segments(path)
    if not parts or parts[1]~=route.namespace then return end
    local slots={}
    for i,part in ipairs(parts) do
        if part:sub(1,1)==":" then
            local name,optional=part:match("^:([%w_]+)(%??)$")
            if not name then return end -- complex patterns aren't guessed
            local k=name:lower():gsub("_","")
            if shared[k] or scoped[k] then
                local scope=shared[k] and (route.namespace.."/"..k) or (path.."/"..k)
                if route.namespace=="zhihu" and k=="id" and (low:match("^/zhihu/people/activities/") or low:match("^/zhihu/people/answers/") or low:match("^/zhihu/people/pins/")) then
                    scope="zhihu/people/id"
                end
                slots[#slots+1]={name=name,key=scope,index=i,optional=optional=="?",kind=k}
            end
        elseif part:find("[?*:%(%)%[%]]") then return end
    end
    return parts,slots
end
local function valueOK(v)
    if type(v)~="string" or #v==0 or #v>120 then return false end
    if v:find("[%c/%?%#%&%=@%%:<>]") or v=="." or v==".." then return false end
    -- ASCII identifiers/keywords and UTF-8 text only.
    for i=1,#v do
        if v:byte(i)<128 and not v:sub(i,i):match("[%w_%.%- ]") then return false end
    end
    return true
end
local function parse(route,actual)
    local pattern,slots=spec(route)
    if not pattern or type(actual)~="string" then return end
    local p,q=actual:match("^([^?]+)%??(.*)$")
    if not p then return end
    -- Only ordinary numeric feed controls; no secret-bearing query storage.
    if q~="" then
        for part in q:gmatch("[^&]+") do
            local key,val=part:match("^([^=]+)=(%d+)$")
            if not val or (key~="limit" and key~="filter_time") then return end
        end
    end
    local parts=segments(p)
    if not parts or #parts>#pattern then return end
    for i,part in ipairs(pattern) do
        if part:sub(1,1)==":" then
            if not parts[i] and part:sub(-1)~="?" then return end
        elseif parts[i]~=part then return end
    end
    return parts,slots,q
end
function M.extract(route,actual)
    local parts,slots=parse(route,actual)
    local out={}
    if not parts then return out end
    for _,slot in ipairs(slots) do
        local value=parts[slot.index]
        if valueOK(value) then out[#out+1]={key=slot.key,value=value} end
    end
    return out
end
function M.clean(old)
    local out,seen={},{}
    for _,row in ipairs(type(old)=="table" and old or {}) do
        if #out>=M.MAX_KEYS then break end
        if type(row)=="table" and type(row.key)=="string" and #row.key<=650 and not seen[row.key] then
            local values,unique={},{}
            for _,v in ipairs(type(row.values)=="table" and row.values or {}) do
                if #values>=M.MAX_VALUES then break end
                if valueOK(v) and not unique[v] then unique[v]=true;values[#values+1]=v end
            end
            if #values>0 then out[#out+1]={key=row.key,values=values};seen[row.key]=true end
        end
    end
    return out
end
local function put(entries,key,value)
    local values={value}
    for i,row in ipairs(entries) do
        if row.key==key then
            for _,v in ipairs(row.values) do
                if v~=value and #values<M.MAX_VALUES then values[#values+1]=v end
            end
            table.remove(entries,i);break
        end
    end
    table.insert(entries,1,{key=key,values=values})
    while #entries>M.MAX_KEYS do table.remove(entries) end
end
function M.remember(old,route,actual)
    local entries=M.clean(old)
    local extracted=M.extract(route,actual)
    if #extracted==0 then return nil end
    for _,item in ipairs(extracted) do put(entries,item.key,item.value) end
    return entries
end
function M.fields(old,route)
    local parts,slots=parse(route,route.example)
    if not parts then return {} end
    local lookup={}
    for _,row in ipairs(M.clean(old)) do lookup[row.key]=row.values end
    local out={}
    for _,slot in ipairs(slots) do
        if slot.index<=#parts+1 then
            out[#out+1]={name=slot.name,key=slot.key,value=(lookup[slot.key] or {})[1],example=parts[slot.index]}
        end
    end
    return out
end
function M.rememberValue(old,route,key,value)
    if type(value)=="string" then value=value:match("^%s*(.-)%s*$") end
    if not valueOK(value) then return nil,"请输入有效的 ID 或关键词" end
    for _,field in ipairs(M.fields(old,route)) do
        if field.key==key then
            local entries=M.clean(old)
            put(entries,key,value)
            return entries
        end
    end
    return nil,"不支持保存此参数"
end
function M.choices(old,route)
    local parts,slots,q=parse(route,route.example)
    local out={}
    if not parts then return out end
    local lookup={}
    for _,row in ipairs(M.clean(old)) do lookup[row.key]=row.values end
    for _,slot in ipairs(slots) do
        -- An omitted optional parameter can only be appended if no earlier
        -- optional segment is missing, otherwise its position is ambiguous.
        if slot.index<=#parts+1 then
            for _,v in ipairs(lookup[slot.key] or {}) do
                local path={}
                for i,p in ipairs(parts) do path[i]=p end
                path[slot.index]=v
                out[#out+1]={name=slot.name,value=v,key=slot.key,path="/"..table.concat(path,"/")..(q~="" and "?"..q or "")}
            end
        end
    end
    return out
end
function M.clearFor(old,route)
    local _,slots=spec(route)
    local keys={}
    for _,slot in ipairs(slots or {}) do keys[slot.key]=true end
    local out={}
    for _,r in ipairs(M.clean(old)) do if not keys[r.key] then out[#out+1]=r end end
    return out
end
return M

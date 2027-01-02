-- Local-only instance settings. Never infer RSSHub from an arbitrary RSS host.
local M={}
function M.normalise(base)
    if type(base)~="string" or #base>512 then return nil end
    base=base:match("^%s*(.-)%s*$"):gsub("/+$","")
    local scheme,authority,path=base:match("^(https?)://([^/]+)(.*)$")
    if not scheme or base:find("[%s%?#%c]") or authority:find("@",1,true) or
        path:find("..",1,true) or not path:match("^[/A-Za-z0-9_%.%-~]*$") then return nil end
    local host,port=authority:match("^([%w%.%-]+):(%d+)$")
    if not host then host=authority:match("^([%w%.%-]+)$") end
    if not host then
        host,port=authority:match("^(%[[%x:%.]+%]):(%d+)$")
        if not host then host=authority:match("^(%[[%x:%.]+%])$") end
    end
    if not host or (port and (tonumber(port)<1 or tonumber(port)>65535)) or host:find("..",1,true) then return nil end
    return scheme.."://"..host:lower()..(port and ":"..port or "")..path
end
-- The optional secret is a single URL path segment, not a query string.
function M.compose(address,key)
    local base=M.normalise(address)
    if not base then return nil,"请输入有效的 HTTP 或 HTTPS 实例地址" end
    key=type(key)=="string" and key:match("^%s*(.-)%s*$"):gsub("^/+",""):gsub("/+$","") or ""
    if key=="" then return base,nil,false end
    if not key:match("^[%w_%-~]+$") or #key>256 then
        return nil,"访问密钥应为单个路径段（字母、数字、短横线或下划线）"
    end
    local full=M.normalise(base.."/"..key)
    if not full then return nil,"实例地址或密钥过长" end
    return full,nil,true
end
-- Migrate existing random hex path keys without treating ordinary path
-- prefixes (such as /rsshub) as secrets. Other keys are explicitly marked.
function M.split(base,marked)
    base=M.normalise(base)
    if not base then return nil,"" end
    local address,key=base:match("^(.*)/([%w_%-~]+)$")
    if address and M.normalise(address) and (marked==true or
        (marked~=false and #key>=32 and key:match("^%x+$"))) then return address,key end
    return base,""
end
-- Native RSSHub authentication stores the global key separately from the
-- address. Never put it into the saved subscription or the instance ID.
function M.authMode(p)
    if p and (p.auth_mode=="key" or p.auth_mode=="code") then return p.auth_mode end
    local _,key=M.split(p and p.base,p and p.key_is_path)
    return key~="" and "path" or "none"
end
function M.authLabel(mode)
    return ({none="无密钥",path="路径密钥（旧版）",key="官方 Key",code="官方 Code（推荐）"})[mode]
end
function M.validNativeKey(key)
    return type(key)=="string" and #key>0 and #key<=256 and not key:find("[%c%s]")
end
function M.makeProfile(address,key,mode)
    if mode=="code" or mode=="key" then
        local base=M.normalise(address)
        if not base then return nil,"请输入有效的 HTTP 或 HTTPS 实例地址" end
        if not M.validNativeKey(key) then return nil,"请输入有效的 RSSHub 访问密钥" end
        return {base=base,key_is_path=false,auth_mode=mode,auth_key=key}
    end
    local base,err,path=M.compose(address,mode=="none" and "" or key)
    if not base then return nil,err end
    return {base=base,key_is_path=path==true,auth_mode=path and "path" or "none"}
end
function M.profileFor(base,profiles)
    for _,p in ipairs(profiles or {}) do if p.base==base then return p end end
end
function M.hasURLCredentials(url)
    -- Auth parameters are only recognized as whole query names.
    if type(url)~="string" then return false end
    local query=url:match("%?(.*)") or ""
    for item in query:gmatch("[^&]+") do
        local k=(item:match("^([^=]+)") or ""):gsub("%%(%x%x)",function(h)return string.char(tonumber(h,16))end):lower()
        if k=="key" or k=="code" then return true end
    end
    return false
end
local function encode(value)
    return (value:gsub("[^%w%-_%.~]",function(c)return string.format("%%%02X",c:byte())end))
end
function M.requestURL(base,route,profiles)
    if type(base)~="string" or type(route)~="string" then return nil,"RSSHub 实例或路径无效" end
    local url=base..route
    local p=M.profileFor(base,profiles)
    local mode=M.authMode(p)
    if mode~="key" and mode~="code" then return url end
    if not M.validNativeKey(p.auth_key) then return nil,"RSSHub 访问密钥无效" end
    local path=route:match("^([^?]+)")
    if not path or path:sub(1,1)~="/" or path:sub(1,2)=="//" or path:find("..",1,true) or path:lower():find("%%2e") or path:find("\\",1,true) or route:find("[#%c%s]") or M.hasURLCredentials(route) then
        return nil,"RSSHub 路径或验证参数不正确"
    end
    -- RSSHub hashes its upstream route pathname (not the reverse-proxy
    -- prefix and not the query options), followed by the global access key.
    local value=mode=="code" and require("readrss/data/md5").hex(path..p.auth_key) or encode(p.auth_key)
    return url..(route:find("?",1,true) and "&" or "?")..mode.."="..value
end
-- Authenticated private subscriptions remain pinned to their own configured
-- instance. A previous exact base may be retained on an explicit profile edit.
function M.privateRoute(url,profiles)
    if type(url)~="string" then return nil end
    local best,bestbase
    for _,p in ipairs(profiles or {}) do
        local mode=M.authMode(p)
        if mode=="code" or mode=="key" then
            local bases={p.base}
            for _,base in ipairs(p.legacy_bases or {}) do bases[#bases+1]=base end
            for _,base in ipairs(bases) do
                if url:sub(1,#base+1)==base.."/" and (not bestbase or #base>#bestbase) then best,bestbase=p,base end
            end
        end
    end
    if not best then return nil end
    return best,url:sub(#bestbase+1),bestbase
end
function M.redact(value,profiles)
    if type(value)~="string" then return value end
    -- Match literal configured bases, not Lua patterns with unsafe punctuation.
    for _,p in ipairs(profiles or {}) do
        local address,key=M.split(p.base,p.key_is_path)
        if address and key~="" then
            local pattern=p.base:gsub("([^%w])","%%%1")
            value=value:gsub(pattern,function()return address.."/<密钥已隐藏>" end)
        end
    end
    -- Mask both global key and individual route access codes before any
    -- diagnostics are shown or stored, including URL-encoded keys.
    for _,p in ipairs(profiles or {}) do
        if M.validNativeKey(p.auth_key) then
            for _,secret in ipairs({p.auth_key,encode(p.auth_key)}) do
                local pattern=secret:gsub("([^%w])","%%%1")
                value=value:gsub(pattern,function()return "<密钥已隐藏>" end)
            end
        end
        for _,old in ipairs(p.legacy_bases or {}) do
            local addr,k=M.split(old)
            if addr and k~="" then value=value:gsub(old:gsub("([^%w])","%%%1"),function()return addr.."/<密钥已隐藏>" end) end
        end
    end
    value=value:gsub("([?&])([%w_%-]+)=([^&%s]+)",function(sep,k,v)
        if k:lower()=="key" or k:lower()=="code" then return sep..k.."=<密钥已隐藏>" end
        return sep..k.."="..v
    end)
    -- Old 32+ hex keys may appear in refresh records after an instance edit.
    return (value:gsub("/(%x+)",function(segment)
        return #segment>=32 and "/<密钥已隐藏>" or "/"..segment
    end))
end
function M.display(base,profiles)
    for _,p in ipairs(profiles or {}) do
        if p.base==base then return p.address or M.split(base,p.key_is_path) end
    end
    return M.split(base) or base
end
-- No SSID permissions, names, or platform-dependent Wi-Fi detection.
-- Only an explicitly enabled reachability rule may override the default.
function M.resolve(default,profiles)
    for _,p in ipairs(profiles or {}) do
        if p.reachable==true and p.base~=default then return default,p.base,"default" end
    end
    return default,nil,"default"
end
function M.reasonLabel(reason)
    return ({default="使用已选实例",original="原订阅地址模式",wifi="旧版网络规则匹配",
        ssid_unavailable="旧版网络规则未匹配，使用默认实例",
        local_reachable="本地实例可达",local_unreachable="本地检测失败，使用默认实例",
        explicit_retry="手动选择实例并重试"})[reason]
end
return M

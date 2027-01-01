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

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

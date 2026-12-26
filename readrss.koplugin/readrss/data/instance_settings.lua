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
function M.ssid(name)
    if type(name)~="string" or #name>128 or name:find("[%c]") then return nil end
    name=name:gsub('^"(.*)"$','%1')
    if name=="" or name:lower()=="<unknown ssid>" or name:lower()=="unknown ssid" or name=="0x" then return nil end
    return name
end
function M.currentSSID()
    local ok,net=pcall(require,"ui/network/manager")
    if ok and type(net.getCurrentNetwork)=="function" then
        local got,nw=pcall(net.getCurrentNetwork,net)
        if got and type(nw)=="table" then return M.ssid(nw.ssid) end
    end
    -- Stock Android launcher exposes connection type, not SSID. Do not use
    -- hidden Android APIs, shell dumps, IP subnet guesses or permissions hacks.
end
function M.resolve(default,profiles,ssid)
    local reachable
    for _,p in ipairs(profiles or {}) do
        if p.ssid and p.ssid==ssid then return p.base,nil,"wifi" end
        if p.reachable and not p.ssid then reachable=p.base end
    end
    if reachable and reachable~=default then return default,reachable,"default" end
    return default,nil,"default"
end
return M

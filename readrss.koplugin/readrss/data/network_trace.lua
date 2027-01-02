-- Test-build, local-only telemetry. Never log URLs, request headers, bodies,
-- raw exceptions, credentials, DNS names or query strings.
local T={MAX_BYTES=6144}
local unpack_values=table.unpack or unpack
local function pack(...) return {n=select("#",...),...} end
local function now()
    local s=package.loaded.socket
    return s and s.gettime and s.gettime() or os.time()
end
function T.begin(path)
    T.path=path;T.bytes=0;T.started=now()
end
function T.finish() T.path=nil end
function T.mark(message)
    if not T.path then return end
    pcall(function()
        local line=string.format("+%.0fms %s\n",math.max(0,(now()-T.started)*1000),message)
        if T.bytes+#line>T.MAX_BYTES then return end
        local f=io.open(T.path,"ab")
        if f then f:write(line);f:close();T.bytes=T.bytes+#line end
    end)
end
function T.kind(err)
    local e=tostring(err or ""):lower()
    if e:find("connection reset",1,true) then return "reset"
    elseif e:find("broken pipe",1,true) then return "broken_pipe"
    elseif e:find("wantread",1,true) then return "wantread"
    elseif e:find("wantwrite",1,true) then return "wantwrite"
    elseif e:find("timeout",1,true) or e:find("timed out",1,true) then return "timeout"
    elseif e:find("certificate",1,true) then return "certificate"
    elseif e:find("handshake",1,true) then return "handshake"
    elseif e:find("resolve",1,true) or e:find("host not found",1,true) or e:find("getaddrinfo",1,true) then return "dns"
    elseif e:find("refused",1,true) then return "refused"
    elseif e:find("closed",1,true) then return "closed"
    elseif e:find("unreachable",1,true) then return "unreachable"
    elseif e:find("too large",1,true) then return "oversize"
    elseif e:find("proxy",1,true) then return "proxy"
    end
    return "other"
end
-- Wrap real methods, not socket objects: LuaSec requires the real userdata
-- and fetches methods through its metatable. All changes remain inside the
-- one background process and are restored before fallback/retry.
function T.instrument(protocol)
    local undo={}
    local function restore()
        for i=#undo,1,-1 do pcall(undo[i]) end
    end
    if not T.path then return restore end
    local function swap(obj,key,make)
        if type(obj)~="table" or type(obj[key])~="function" then return false end
        local original=obj[key]
        local direct=rawget(obj,key)
        local wrapped=make(original)
        obj[key]=wrapped
        undo[#undo+1]=function() if obj[key]==wrapped then obj[key]=direct end end
        return true
    end
    local installed=setmetatable({},{__mode="k"})
    local function methods(sock,phase,keys)
        if not sock then return end
        local mt=getmetatable(sock)
        local idx=type(mt)=="table" and mt.__index
        if type(idx)~="table" then T.mark(phase.." hooks_unavailable");return end
        installed[idx]=installed[idx] or {}
        for _,key in ipairs(keys) do
            if not installed[idx][key] then
                local first=true
                local label=phase.."."..key
                local ok=swap(idx,key,function(original)
                    return function(self,...)
                        -- Log first call and every failure, never the data.
                        local initial=first or key=="connect" or key=="dohandshake"
                        first=false
                        if initial then T.mark(label.." begin") end
                        local result=pack(original(self,...))
                        if initial or not result[1] then
                            T.mark(label..(result[1] and " ok" or " fail="..T.kind(result[2])))
                        end
                        if key=="connect" and result[1] then
                            pcall(function()
                                local ip=self:getpeername()
                                if type(ip)=="string" and #ip<=64 and ip:match("^[%x%.:]+$") then T.mark("tcp.peer="..ip) end
                            end)
                        end
                        return unpack_values(result,1,result.n)
                    end
                end)
                installed[idx][key]=ok
            end
        end
    end
    local hooked=pcall(function()
        local socket=require("socket")
        swap(socket,"tcp",function(original)
            return function(...)
                T.mark("tcp.create begin")
                local result=pack(original(...))
                T.mark(result[1] and "tcp.create ok" or "tcp.create fail="..T.kind(result[2]))
                pcall(methods,result[1],"tcp",protocol=="https" and {"connect"} or {"connect","send","receive"})
                return unpack_values(result,1,result.n)
            end
        end)
        local dns=package.loaded["readrss/lib/dns"]
        if dns then swap(dns,"resolve",function(original)
            return function(...)
                T.mark("dns.custom begin")
                local result=pack(original(...))
                T.mark(result[1] and "dns.custom ok" or "dns.custom fallback")
                return unpack_values(result,1,result.n)
            end
        end) end
        if protocol=="https" then
            local ssl=require("ssl")
            swap(ssl,"wrap",function(original)
                return function(...)
                    T.mark("tls.wrap begin")
                    local result=pack(original(...))
                    T.mark(result[1] and "tls.wrap ok" or "tls.wrap fail="..T.kind(result[2]))
                    pcall(methods,result[1],"tls",{"dohandshake","send","receive"})
                    return unpack_values(result,1,result.n)
                end
            end)
        end
    end)
    if not hooked then T.mark("instrumentation partial/unavailable") end
    return restore
end
return T

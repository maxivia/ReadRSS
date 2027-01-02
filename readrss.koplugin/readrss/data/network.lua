-- One bounded HTTP/HTTPS client for feeds and images. No HTTP downgrade or
-- retry of rejected requests; explicit cross-protocol redirects.
local Trace=require("readrss/data/network_trace")
local N={FEED_BLOCK=12,FEED_TOTAL=25,FEED_WORKER=32}
function N.feedOptions()
    return {block=N.FEED_BLOCK,total=N.FEED_TOTAL,limit=8*1024*1024}
end
-- Only called from a subprocess. Every explicit test and refresh uses
-- the same DNS preference; never install a resolver in the UI process.
function N.applyCustomDNS(settings)
    N._custom_dns=false
    if settings and settings.custom_dns then
        N._custom_dns=pcall(function()
            -- KOReader owns its TCP timeout wrapper; load it before DNS
            -- interception so uninstall restores the actual original.
            require("socketutil")
            require("readrss/lib/dns").install()
        end)
    end
end
local function scheme(url) return type(url)=="string" and url:match("^(https?)://") end
local redirects={[301]=true,[302]=true,[303]=true,[307]=true,[308]=true}
function N.host(url)
    local authority=type(url)=="string" and url:match("^https?://([^/?#]+)")
    return authority and authority:lower() or nil
end
function N.get(url, opts)
    opts=opts or {}
    local current,seen=url,{}
    -- KOReader's socket timeouts reset between polls. Bound the whole body
    -- and redirect chain as well; the worker remains the hard deadline.
    local started=os.time()
    local retried_tls=false
    local budget=opts.total or 12
    for _=1,5 do
        local protocol=scheme(current)
        if not protocol then return nil,"不支持的网络地址" end
        if seen[current] then return nil,"重定向循环" end
        seen[current]=true
        local http=require(protocol=="https" and "ssl.https" or "socket.http")
        local socketutil=require("socketutil")
        local function perform(tls12)
            local chunks,size={},0
            local first_body=true
            local remaining=budget-(os.time()-started)
            if remaining<=0 then return false,"Request timed out" end
            socketutil:set_timeout(math.min(opts.block or 5,remaining),remaining)
            Trace.mark("request "..protocol.." tls="..(tls12 and "1.2" or "auto").." dns="..((N._custom_dns and not tls12) and "custom" or "system").." budget="..remaining.."s")
            local restore=Trace.instrument(protocol)
            local ok,result,code,headers,status=pcall(http.request,{
                url=current, method="GET",redirect=false,
                -- LuaSec's normal negotiation and SNI are retained. Only
                -- after a transport reset try a TLS 1.2 connection; never
                -- downgrade to HTTP or suppress certificate validation.
                protocol=tls12 and "tlsv1_2" or nil,
                headers={["user-agent"]="ReadRSS/1.0.6 (KOReader)",
                    accept=opts.accept or "application/rss+xml, application/atom+xml, application/xml, text/xml, */*;q=0.5",
                    ["accept-encoding"]="identity",connection="close"},
                sink=function(chunk,err)
                    if err then return nil,err end
                    if os.time()-started>=budget then return nil,"sink timeout" end
                    if chunk then
                        if first_body then Trace.mark("http.body_first");first_body=false end
                        size=size+#chunk
                        if size>(opts.limit or 8*1024*1024) then return nil,"Response too large" end
                        chunks[#chunks+1]=chunk
                    end
                    return 1
                end,
            })
            restore()
            socketutil:reset_timeout()
            if not ok or not result then Trace.mark("http.request fail="..Trace.kind(ok and code or result).." bytes="..size)
            else
                Trace.mark("http.status="..(tonumber(code) or 0).." bytes="..size)
                local ray=headers and (headers["cf-ray"] or headers["CF-Ray"])
                if type(ray)=="string" and #ray<64 and ray:match("^[%x]+%-[%a]+$") then Trace.mark("cf-ray="..ray) end
            end
            if not ok then return false,tostring(result) end
            if not result then return false,tostring(code) end
            return true,code,headers,status,table.concat(chunks)
        end
        local ok,code,headers,status,body=perform(false)
        if not ok and protocol=="https" and not retried_tls and
            N.connectionReset(code) and budget-(os.time()-started)>1 then
            retried_tls=true
            Trace.mark("retry tls1.2")
            -- Custom DNS can choose a different Cloudflare edge than the
            -- device browser. One bounded system-DNS retry is useful only
            -- after a reset. Restore the worker's configured DNS afterwards.
            local dns=package.loaded["readrss/lib/dns"]
            local reset_dns=N._custom_dns and dns and pcall(dns.uninstall)
            ok,code,headers,status,body=perform(true)
            if reset_dns then pcall(dns.install) end
            if not ok and opts.compat_https and N.connectionReset(code) then
                local left=budget-(os.time()-started)
                if left>=2 then
                    Trace.mark("compat.turbo begin budget="..left.."s")
                    local C=require("readrss/data/https_compat")
                    local compat_ok,compat_code,compat_body,compat_headers=pcall(C.get,current,{total=left,block=opts.block,limit=opts.limit,accept=opts.accept})
                    if compat_ok and compat_code then
                        Trace.mark("compat.http.status="..compat_code.." bytes="..#compat_body)
                        ok,code,body,headers,status=true,compat_code,compat_body,compat_headers,nil
                    else Trace.mark("compat.turbo fail="..(compat_ok and tostring(compat_body) or "internal")) end
                end
            end
            if not ok then return nil,"TLS 1.2 重连失败 · "..tostring(code) end
        end
        if not ok then return nil,code end
        code=tonumber(code)
        if code==200 then return body,nil,headers end
        if redirects[code] then
            if opts.no_redirect then return nil,"检测端点发生重定向" end
            local location=headers and (headers.location or headers.Location)
            if type(location)~="string" or location=="" then return nil,"重定向地址缺失" end
            if not scheme(location) then
                local good,resolved=pcall(function()return require("socket.url").absolute(current,location)end)
                if not good then return nil,"重定向地址无效" end
                location=resolved
            end
            if not scheme(location) then return nil,"不支持的重定向地址" end
            if protocol=="https" and scheme(location)=="http" then return nil,"拒绝不安全的 HTTPS 降级" end
            current=location
        else
            local reason=code==429 and "请求过多，请稍后再试" or code==403 and "服务器拒绝访问"
                or code==404 and "订阅地址不存在" or code==503 and "服务器暂不可用"
                or code==502 and "上游服务异常" or code==504 and "上游请求超时" or tostring(status or "")
            return nil,"HTTP "..tostring(code).." · "..reason,headers
        end
    end
    return nil,"重定向次数过多"
end
function N.connectionReset(err)
    if type(err)~="string" then return false end
    local e=err:lower()
    return e:find("connection reset",1,true)~=nil or e:find("broken pipe",1,true)~=nil or e=="closed"
end
-- LuaSec may report wantread/wantwrite when a TLS socket cannot make
-- progress within its read/write window. This is not an invalid RSS route.
function N.describeError(err)
    local detail=tostring(err or "未知网络错误")
    local low=detail:lower()
    if low:find("wantread",1,true) or low:find("wantwrite",1,true) then
        return "TLS 读取/写入等待未完成 · "..detail,"timeout"
    elseif low:find("timeout",1,true) or low:find("timed out",1,true) then
        return "网络超时 · "..detail,"timeout"
    elseif low:find("host not found",1,true) or low:find("name resolution",1,true)
        or low:find("getaddrinfo",1,true) then
        return "域名解析失败 · "..detail,"dns"
    elseif N.connectionReset(detail) then
        return "连接被重置（HTTP 请求未完成） · "..detail,"reset"
    elseif low:find("certificate",1,true) or low:find("handshake",1,true) then
        return "TLS 连接失败 · "..detail,"tls"
    elseif low:match("^http 429") then return detail,"rate_limit"
    elseif low:match("^http 403") then return detail,"blocked"
    elseif low:match("^http 404") then return detail,"missing"
    elseif low:match("^http 5%d%d") then return detail,"upstream"
    elseif low:find("unrecognised feed format",1,true) then return "不是有效的 RSS/Atom 内容","invalid_feed"
    elseif low:find("response too large",1,true) then return "响应超过安全体积限制","oversize"
    end
    return detail,"other"
end
function N.retryable(err)
    if type(err)~="string" then return false end
    if err:match("^HTTP ") or err:find("TLS 1.2 重连失败",1,true) then return false end
    local e=err:lower()
    -- Short transient socket failures only. Timeouts and server errors are
    -- left to manual retry to avoid doubling large subscription refreshes.
    return e:find("connection reset",1,true)~=nil or e:find("broken pipe",1,true)~=nil
        or e:find("closed",1,true)~=nil or e:find("temporarily unavailable",1,true)~=nil
end
return N

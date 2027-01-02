-- Experimental second HTTP client in KOReader's background worker.
-- Turbo is optional, and on BOOX uses LuaSec too. Explicitly enforce
-- TLS 1.2+, CA verification and hostname validation before sending HTTP.
-- Do not use Turbo's stock unverified defaults or its redirect handling.
local M={}
local Trace=require("readrss/data/network_trace")
local function getCA(ssl)
    if type(ssl.get_system_ca)=="function" then
        local ca=ssl.get_system_ca()
        if type(ca)=="string" and ca~="" then return ca end
    end
    local f=io.open("data/ca-bundle.crt","rb")
    if f then f:close();return "data/ca-bundle.crt" end
end
function M.get(url,opts)
    opts=opts or {}
    local remaining=tonumber(opts.total) or 0
    if remaining<2 then return nil,"budget" end
    local ok,parsed=pcall(function()return require("socket.url").parse(url)end)
    if not ok or not parsed or parsed.scheme~="https" or not parsed.host or parsed.user or parsed.password then return nil,"unsupported_url" end
    -- Turbo does not honor LuaSocket's explicit application proxy; never
    -- silently bypass a configured proxy. OS-level VPN still applies.
    local h_ok,http=pcall(require,"socket.http")
    if not h_ok or http.PROXY then return nil,"proxy_or_unavailable" end
    local ssl_ok,ssl=pcall(require,"ssl")
    if not ssl_ok or type(ssl.newcontext)~="function" then return nil,"ssl_unavailable" end
    local ca=getCA(ssl)
    if not ca then return nil,"ca_unavailable" end
    _G.TURBO_SSL=true
    _G.__TURBO_USE_LUASOCKET__=true
    local turbo_ok,turbo=pcall(require,"turbo")
    if not turbo_ok then return nil,"turbo_unavailable" end
    local crypto_ok,crypto=pcall(require,"turbo.crypto_luasec")
    if not crypto_ok or package.loaded["turbo.crypto"]~=crypto then return nil,"backend_unavailable" end
    if type(crypto.ssl_create_client_context)~="function" or type(crypto.ssl_new)~="function"
        or type(crypto.ssl_do_handshake)~="function" or not turbo.async or not turbo.ioloop then return nil,"backend_unavailable" end
    local original_context,original_new,original_handshake=crypto.ssl_create_client_context,crypto.ssl_new,crypto.ssl_do_handshake
    local categories=turbo.log and turbo.log.categories
    if type(categories)~="table" then return nil,"logging_guard_unavailable" end
    local old_categories={}
    if categories then
        for k,v in pairs(categories) do old_categories[k]=v;categories[k]=false end
    end
    local seen=setmetatable({},{__mode="k"})
    local verified=false
    local security_error
    crypto.ssl_create_client_context=function()
        local context=ssl.newcontext{mode="client",protocol="any",cafile=ca,verify={"peer"},
            options={"all","no_sslv2","no_sslv3","no_tlsv1","no_tlsv1_1"},alpn={"http/1.1"}}
        if not context then security_error="context_failed";return -1,"secure TLS context unavailable" end
        return 0,context
    end
    crypto.ssl_new=function(ctx,sock,client)
        local tls=original_new(ctx,sock,client)
        if not tls or type(tls.sni)~="function" or type(tls.checkhostname)~="function" then
            security_error="hostname_verification_unavailable"
            if tls then pcall(tls.close,tls) end
            error("secure TLS methods unavailable")
        end
        tls:sni(parsed.host)
        return tls
    end
    crypto.ssl_do_handshake=function(stream)
        local tls=stream._ssl
        if not seen[tls] then seen[tls]=true;Trace.mark("compat.tls.handshake begin") end
        local good,err=original_handshake(stream)
        if good then
            -- Enforce intended hostname before Turbo can send the path/key.
            local checked,matched=pcall(tls.checkhostname,tls,parsed.host)
            if not checked or not matched then
                security_error="hostname_mismatch"
                Trace.mark("compat.tls.hostname fail")
                return nil,"hostname mismatch"
            end
            verified=true;Trace.mark("compat.tls.handshake verified")
        elseif err~="wantread" and err~="wantwrite" then
            Trace.mark("compat.tls.handshake fail="..Trace.kind(err))
        end
        return good,err
    end
    local result,loop,client,oversize
    local limit=opts.limit or 8*1024*1024
    local good=pcall(function()
        loop=turbo.ioloop.IOLoop()
        client=turbo.async.HTTPClient({verify_ca=true,ca_path=ca},loop,limit+65536)
        -- Turbo's per-socket buffer limit does not cover accumulated chunks.
        -- Bound these as well, and refuse this backend if hook not available.
        if type(client._chunked_data)~="function" then error("body cap unavailable") end
        local original_chunk=client._chunked_data
        local received=0
        client._chunked_data=function(self,data)
            received=received+math.max(0,(data and #data or 0)-2)
            if received>limit then oversize=true;loop:close();return end
            return original_chunk(self,data)
        end
        loop:add_callback(function()
            result=coroutine.yield(client:fetch(url,{
                method="GET",user_agent="ReadRSS/1.0.7 (KOReader)",http_version="HTTP/1.1",
                connect_timeout=math.max(1,math.min(opts.block or 12,remaining)),request_timeout=remaining,
                allow_redirects=false,max_redirects=0,keep_alive=false,use_gzip=false,
                on_headers=function(headers)
                    headers:add("Accept",opts.accept or "application/rss+xml, application/atom+xml, application/xml, text/xml, */*;q=0.5")
                    headers:add("Accept-Encoding","identity")
                    headers:add("Connection","close")
                end,
            }))
            loop:close()
        end)
        loop:wait(remaining)
    end)
    -- Restore even if construction, handshake, or I/O loop fails.
    if client and client.iostream then pcall(function()client.iostream:close()end) end
    crypto.ssl_create_client_context,crypto.ssl_new,crypto.ssl_do_handshake=original_context,original_new,original_handshake
    if categories then for k,v in pairs(old_categories) do categories[k]=v end end
    if security_error then return nil,security_error end
    if oversize then return nil,"oversize" end
    if not good or not result then return nil,"timeout_or_transport" end
    if result.error then return nil,Trace.kind(result.error.message) end
    if not verified then return nil,"unverified" end
    local code=tonumber(result.code)
    if not code then return nil,"invalid_status" end
    local body=result.body or ""
    if type(body)~="string" or #body>limit then return nil,"oversize" end
    local headers={}
    if result.headers and type(result.headers.get)=="function" then
        for _,name in ipairs({"Content-Type","RSSHub-Cache-Status","CF-Ray"}) do
            local pass,value=pcall(result.headers.get,result.headers,name,true)
            if pass and type(value)=="string" then headers[name:lower()]=value end
        end
    end
    -- No redirects from this compatibility path. The access key stays on its
    -- original HTTPS host, regardless of the server's Location header.
    if code>=300 and code<400 then return nil,"redirect_refused" end
    return code,body,headers
end
return M

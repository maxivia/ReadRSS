-- Optional Android HTTP/3 bridge; JNI is used only by the unforked parent.
local H = {}
local ffi = require("ffi")
local logger = require("logger")
local Trace = require("readrss/data/network_trace")
local AUTHORITY = "com.maxivia.readrss.h3"
local function hostFor(url)
    local authority=type(url)=="string" and url:match("^https://([^/?#]+)")
    if not authority then return nil end
    local host=authority:lower():gsub(":443$","")
    if not host:match("^[a-z0-9][a-z0-9%.%-]*[a-z0-9]$") or not host:find(".",1,true) or host:find("..",1,true) then return nil end
    return host
end
local function prepare(host)
    local android = require("android")
    if not android or not android.jni or not android.app or not android.app.activity then return nil end
    return android.jni:context(android.app.activity.vm, function(jni)
        local env, e = jni.env, jni.env[0]
        local refs = {}
        local function checked(o)
            if e.ExceptionCheck(env) ~= 0 then e.ExceptionClear(env); error("JNI bridge unavailable") end
            if o == nil or o == ffi.NULL then error("JNI empty result") end
            refs[#refs + 1] = o
            return o
        end
        local function str(s) return checked(e.NewStringUTF(env, s)) end
        local ok, result = pcall(function()
            local resolver = checked(jni:callObjectMethod(android.app.activity.clazz, "getContentResolver", "()Landroid/content/ContentResolver;"))
            local authority, method = str(AUTHORITY), str("session")
            local bundle = checked(jni:callObjectMethod(resolver, "call",
                "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Landroid/os/Bundle;)Landroid/os/Bundle;",
                authority, method, str(host), ffi.cast("jobject", nil)))
            local port = tonumber(jni:callIntMethod(bundle, "getInt", "(Ljava/lang/String;)I", str("port")))
            if e.ExceptionCheck(env) ~= 0 then e.ExceptionClear(env); error("JNI port unavailable") end
            local token = jni:to_string(checked(jni:callObjectMethod(bundle, "getString", "(Ljava/lang/String;)Ljava/lang/String;", str("token"))))
            if not port or port < 1024 or port > 65535 or type(token) ~= "string" or #token ~= 64 or not token:match("^[0-9a-f]+$") then return nil end
            return { port = port, token = token, host = host }
        end)
        if e.ExceptionCheck(env) ~= 0 then e.ExceptionClear(env) end
        for i = #refs, 1, -1 do e.DeleteLocalRef(env, refs[i]) end
        return ok and result or nil
    end)
end
function H.prepare(base)
    local host=hostFor(base)
    if not host then H.session=nil;return false end
    local ok, session = pcall(prepare,host)
    H.session = ok and session or nil
    -- No tokens or URLs are logged.
    local state=H.session and "ready" or "unavailable"
    if H.last_state~=state then logger.info("ReadRSS H3 bridge:",state);H.last_state=state end
    return H.session ~= nil
end
function H.get(url, opts)
    if not H.session or hostFor(url)~=H.session.host then return nil end
    local http = require("socket.http")
    local socketutil = require("socketutil")
    local ltn12 = require("ltn12")
    local chunks, size = {}, 0
    local old_proxy = http.PROXY
    http.PROXY = nil
    local timeout=math.min(20,tonumber(opts.total) or 18)
    socketutil:set_timeout(timeout,timeout)
    local ok, result, code, headers = pcall(http.request, {
        url = "http://127.0.0.1:" .. H.session.port .. "/fetch",
        method = "POST", redirect = false,
        headers = {
            ["authorization"] = "Bearer " .. H.session.token,
            ["content-length"] = tostring(#url),
            ["content-type"] = "application/octet-stream",
            ["connection"] = "close",
        },
        source = ltn12.source.string(url),
        sink = function(chunk, err)
            if err then return nil, err end
            if chunk then
                size = size + #chunk
                if size > (opts.limit or 8 * 1024 * 1024) then return nil, "Response too large" end
                chunks[#chunks + 1] = chunk
            end
            return 1
        end,
    })
    socketutil:reset_timeout()
    http.PROXY = old_proxy
    if not ok or not result or not tonumber(code) or not headers or headers["x-readrss-transport"] ~= "h3" or headers["x-readrss-result"] ~= "upstream" then
        Trace.mark("h3 bridge unavailable status=" .. tostring(tonumber(code) or 0))
        return nil
    end
    Trace.mark("h3 response status=" .. tonumber(code) .. " bytes=" .. size)
    return tonumber(code), table.concat(chunks), headers
end
return H

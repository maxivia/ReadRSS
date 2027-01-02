package.path="readrss.koplugin/?.lua;"..package.path
local path=os.tmpname()
os.remove(path)
local T=require("readrss/data/network_trace")
local now=123
local tcp_index={connect=function(self,host,port) return 1 end,
    getpeername=function() return "1.2.3.4",443 end}
local tls_index={dohandshake=function() return true end,
    send=function(self,body) return #body end,
    receive=function(self,pattern) return nil,"Connection reset by peer https://test/VERY_SECRET" end}
local tcp_mt={__index=tcp_index}
local tls_mt={__index=tls_index}
local tcp=function() return setmetatable({},tcp_mt) end
local wrap=function(sock,params) return setmetatable({},tls_mt) end
local handshake=tls_index.dohandshake
local receive=tls_index.receive
package.loaded.socket={tcp=tcp,gettime=function()now=now+0.001;return now end}
package.loaded.ssl={wrap=wrap}
package.loaded.socketutil={set_timeout=function()end,reset_timeout=function()end}
package.loaded["ssl.https"]={request=function(req)
    local s=package.loaded.socket.tcp()
    assert(s:connect("private.example",443))
    local x=package.loaded.ssl.wrap(s,req)
    assert(x:dohandshake())
    assert(x:send("GET /VERY_SECRET"))
    return x:receive("*l")
end}
T.begin(path)
local N=require("readrss/data/network")
local raw,err=N.get("https://private.example/VERY_SECRET?token=VERY_SECRET",N.feedOptions())
T.finish()
assert(not raw and err:find("TLS 1.2 重连失败",1,true))
local f=assert(io.open(path,"rb"));local trace=f:read("*a");f:close();os.remove(path)
for _,x in ipairs({"tcp.connect begin","tcp.connect ok","tcp.peer=1.2.3.4","tls.wrap ok","tls.dohandshake ok","tls.send ok","tls.receive fail=reset","http.request fail=reset","retry tls1.2","tls=1.2"}) do assert(trace:find(x,1,true),x) end
assert(not trace:find("VERY_SECRET",1,true) and not trace:find("private.example",1,true))
assert(package.loaded.socket.tcp==tcp and package.loaded.ssl.wrap==wrap and tls_index.dohandshake==handshake and tls_index.receive==receive)
local H=require("readrss/data/refresh_history")
local R=require("readrss/data/diagnostic_report")
local state={done=1,failed=1,total=1,feed_details={{name="Example",requested="原订阅地址",error="reset",network_trace=trace}}}
local snap=H.snapshot(state)
assert(snap.feed_details[1].network_trace==trace)
local report=R.format(snap,"test")
assert(report:find("tls.receive fail=reset",1,true))
assert(not report:find("VERY_SECRET",1,true))
print("PASS: phase hooks identify TCP/TLS/HTTP reset, retry, redaction, restore methods, preserve report")

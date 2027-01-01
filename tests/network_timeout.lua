package.path="readrss.koplugin/?.lua;"..package.path
local now=100
os.time=function()return now end
local timeouts,reset,mode={},0,"slow"
package.loaded.socketutil={set_timeout=function(_,b,t)timeouts[#timeouts+1]={b,t}end,reset_timeout=function()reset=reset+1 end}
local function request(req)
    if mode=="slow" then
        now=now+9
        assert(req.sink("<rss>"))
        now=now+4
        assert(req.sink("</rss>"))
        return 1,200,{}
    elseif mode=="drip" then
        for _=1,6 do
            now=now+5
            local ok,err=req.sink("chunk")
            if not ok then return nil,err end
        end
        error("slow transfer was not stopped")
    elseif mode=="redirect" then
        now=now+10
        return 1,302,{location="https://test/next"..now}
    end
    return nil,"wantread"
end
package.loaded["ssl.https"]={request=request}
local N=require("readrss/data/network")
assert(N.FEED_WORKER>N.FEED_TOTAL and N.FEED_BLOCK>5)
assert(N.get("https://test/feed",N.feedOptions())=="<rss></rss>")
assert(timeouts[1][1]==12 and timeouts[1][2]==25)
mode="drip";local raw,err=N.get("https://test/feed",N.feedOptions())
assert(not raw and err=="sink timeout")
mode="redirect";raw,err=N.get("https://test/feed",N.feedOptions())
assert(not raw and err=="Request timed out")
assert(timeouts[#timeouts][1]==5 and timeouts[#timeouts][2]==5)
mode="fail";raw,err=N.get("https://test/feed",N.feedOptions())
assert(not raw and err=="wantread" and reset==#timeouts)
assert(not N.retryable(err))
print("PASS: slow feed gets 12s wait, 25s body and redirect budget, restored timeouts, no timeout retry storm")

local requests={}
package.loaded["ssl.https"].request=function(req)
    requests[#requests+1]=req
    if #requests==1 then return nil,"Connection reset by peer" end
    assert(req.protocol=="tlsv1_2" and req.url=="https://test/secret/healthz")
    req.sink("OK");return 1,200,{}
end
assert(N.get("https://test/secret/healthz",N.feedOptions())=="OK")
assert(#requests==2 and requests[1].protocol==nil)
assert(N.describeError("Connection reset by peer"):find("连接被重置",1,true))
requests={}
package.loaded["ssl.https"].request=function(req)requests[#requests+1]=req;return 1,404,{} end
local raw,err=N.get("https://test/wrong/healthz",N.feedOptions())
assert(not raw and err:match("^HTTP 404") and #requests==1)
requests={}
local installed,removed=0,0
package.loaded["readrss/lib/dns"]={install=function()installed=installed+1 end,uninstall=function()removed=removed+1 end}
N.applyCustomDNS({custom_dns=true})
package.loaded["ssl.https"].request=function(req)
    requests[#requests+1]=req
    if #requests==1 then return nil,"Connection reset by peer" end
    assert(removed==1);req.sink("OK");return 1,200,{}
end
assert(N.get("https://test/secret/healthz",N.feedOptions())=="OK")
assert(installed==2 and removed==1)
print("PASS: one bounded TLS 1.2 fallback, system DNS fallback if enabled, no retry of 404, timeout retained")
requests={}
N._custom_dns=false
package.loaded["ssl.https"].request=function(req)requests[#requests+1]=req;return nil,"Connection reset by peer" end
raw,err=N.get("https://test/unreachable",N.feedOptions())
assert(not raw and #requests==2 and err:find("TLS 1.2 重连失败",1,true))
assert(not N.retryable(err))
print("PASS: repeated TLS reset does not trigger a second retry storm")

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

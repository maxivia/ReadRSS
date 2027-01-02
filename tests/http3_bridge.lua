package.path="readrss.koplugin/?.lua;"..package.path
local tcp,h3=0,0
local mode="success"
package.loaded["readrss/data/network_trace"]={mark=function()end,instrument=function()return function()end end}
package.loaded.socketutil={set_timeout=function()end,reset_timeout=function()end}
local function normal(req) tcp=tcp+1;req.sink("<rss>tcp</rss>");return 1,200,{} end
package.loaded["ssl.https"]={request=normal}
package.loaded["socket.http"]={request=normal}
package.loaded["readrss/data/h3_bridge"]={get=function(url,opts)
    h3=h3+1;assert(opts.total<=18)
    if mode=="success" then return 200,"<rss>h3</rss>",{["rsshub-cache-status"]="HIT"} end
    if mode=="notfound" then return 404,"",{} end
    if mode=="redirect" then return 302,"",{location="https://different.example/feed"} end
    if mode=="same" and not url:find("/next",1,true) then return 302,"",{location="/next"} end
    if mode=="same" then return 200,"<rss>next</rss>",{} end
    if mode=="error" then error("unavailable") end
end}
local N=require("readrss/data/network")
local function opts()local o=N.feedOptions();o.h3=true;return o end
local raw,err,headers=N.get("https://test.example/feed",opts())
assert(raw=="<rss>h3</rss>" and headers["rsshub-cache-status"]=="HIT" and tcp==0 and h3==1)
mode="notfound";raw,err=N.get("https://test.example/feed",opts());assert(not raw and err:match("^HTTP 404") and tcp==0)
mode="missing";assert(N.get("https://test.example/feed",opts())=="<rss>tcp</rss>" and tcp==1)
mode="error";assert(N.get("https://test.example/feed",opts())=="<rss>tcp</rss>" and tcp==2)
local n=h3;assert(N.get("http://192.0.2.1/feed",opts())=="<rss>tcp</rss>" and h3==n)
assert(N.get("https://test.example/feed",N.feedOptions())=="<rss>tcp</rss>" and h3==n)
mode="redirect";raw,err=N.get("https://test.example/feed",opts());assert(not raw and err:find("跨域",1,true))
mode="same";assert(N.get("https://test.example/feed",opts())=="<rss>next</rss>")
print("PASS: H3 success/headers, upstream HTTP status, absent/error fallback, HTTP/non-H3 unaffected, same-host redirect and cross-host rejection")

package.path="readrss.koplugin/?.lua;"..package.path
local root=os.tmpname()
os.remove(root)
assert(os.execute("mkdir -p "..root.."/readrss"))
package.loaded.datastorage={getDataDir=function()return root end}
package.loaded["libs/libkoreader-lfs"]={mkdir=function()end}
package.loaded.logger={dbg=function()end,warn=function()end}
local settings={readSetting=function()end}
package.loaded.luasettings={open=function()return settings end}
package.loaded["readrss/data/hub_failover"]={
    context=function()return {} end,
    match=function(_,url)
        for _,base in ipairs({"https://rsshub.app","https://rsshub.umzzz.com"}) do
            local route=url:sub(#base+1)
            if url:sub(1,#base)==base and route:sub(1,1)=="/" and not route:find("token=",1,true) then return base,route end
        end
    end,
}
local C=require("readrss/data/config")
local O=require("readrss/data/opml")
local I=require("readrss/data/subscription_index")
local M=require("readrss/data/merge")
local H=require("readrss/data/refresh_history")
assert(C.saveFeeds({}))
assert(#C.getFeeds()==0,"empty OPML must not restore defaults")
local a={name="同名",url="https://a.example/rss"}
local b={name="同名",url="https://b.example/rss"}
local c={name="独立",url="https://rsshub.app/ithome/iphone"}
assert(C.mergeFeeds({a,b,c,c})==3)
assert(C.mergeFeeds({{name="别名",url="https://rsshub.umzzz.com/ithome/iphone"}})==0)
assert(C.mergeFeeds({{name="私有",url="https://rsshub.umzzz.com/ithome/iphone?token=private"}})==1)
local ix=C.subscriptionIndex()
assert(#ix.rows==4 and ix.labels[a.url]~=ix.labels[b.url])
local unknown={source="同名",saved=true}
assert(I.bindLegacy(unknown,ix) and not I.active(unknown,ix))
local legacy={source="独立",read=true}
assert(I.bindLegacy(legacy,ix) and I.active(legacy,ix,c.url))
local shared={source=a.name,link="https://article.example/1",saved=true,read=true,content="正文"}
I.attach(shared,a)
local list={shared}
local incoming={source=b.name,link=shared.link,content="正文"}
I.attach(incoming,b)
M.feed(list,{incoming},{},100)
assert(#list==1 and list[1]==shared and shared.saved and shared.read)
assert(I.active(shared,ix,a.url) and I.active(shared,ix,b.url))
assert(C.removeFeed(a.url))
ix=C.subscriptionIndex()
assert(not I.active(shared,ix,a.url) and I.active(shared,ix,b.url))
assert(#H.currentFailures({failed_feeds={a,b}},C.getFeeds())==1)
local two={source=b.name,title="same",date="same"};I.attach(two,b)
local three={source=a.name,title="same",date="same"};I.attach(three,a)
assert(M.key(two)~=M.key(three))
local unprotected={link="https://article.example/2",fetched_at=1}
I.attach(unprotected,a);unprotected.feed_urls[b.url]=true
local cache={unprotected};M.prune(cache,0,1,100000,{[a.url]=true})
assert(#cache==1 and not unprotected.feed_urls[a.url] and unprotected.feed_urls[b.url])
local oldsave=O.write;O.write=function()return false end
assert(C.removeFeed(b.url)==nil and C.subscriptionIndex().by_url[b.url])
O.write=oldsave
assert(C.removeFeed(b.url))
ix=C.subscriptionIndex()
assert(not I.active(shared,ix) and shared.saved and shared.read)
assert(not I.bindLegacy(unknown,ix),"ambiguous legacy source must not rebind after unsubscribe")
assert(O.read()[1].url==c.url)
assert(C.saveFeeds({}))
package.loaded["readrss/data/config"]=nil
assert(#require("readrss/data/config").getFeeds()==0,"empty subscription list survives restart")
os.execute("rm -rf "..root)
print("PASS: actual OPML persistence, common mutation APIs, same-name URLs, safe public aliases, failures, cache membership and restart")

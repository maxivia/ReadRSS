package.path="readrss.koplugin/?.lua;"..package.path
local R=require("readrss/data/route_values")
local video={namespace="bilibili",path="/bilibili/user/video/:uid/:embed?",example="/bilibili/user/video/2267573"}
local article={namespace="bilibili",path="/bilibili/user/article/:uid",example="/bilibili/user/article/334958638"}
local bangumi={namespace="bilibili",path="/bilibili/bangumi/media/:mediaid/:embed?",example="/bilibili/bangumi/media/9192"}
local other={namespace="other",path="/other/user/:uid",example="/other/user/1"}
local h=assert(R.remember({},video,"/bilibili/user/video/12345?filter_time=86400"))
assert(#R.choices(h,article)==1 and R.choices(h,article)[1].path=="/bilibili/user/article/12345")
assert(#R.choices(h,bangumi)==0 and #R.choices(h,other)==0)
h=assert(R.remember(h,bangumi,"/bilibili/bangumi/media/6789"))
assert(R.choices(h,bangumi)[1].path=="/bilibili/bangumi/media/6789")
assert(not R.remember(h,video,"/bilibili/user/video/12345?token=secret"))
assert(not R.remember(h,video,"/bilibili/user/video/12345?access_key=12345"))
assert(not R.remember(h,video,"/bilibili/user/video/https%3A%2F%2Fprivate"))
assert(not R.remember(h,video,"/bilibili/other/video/12345"))
local private={namespace="bilibili",path="/bilibili/message/at/:uid",example="/bilibili/message/at/123"}
assert(not R.remember(h,private,private.example))
local generic={namespace="bilibili",path="/bilibili/audio/:id",example="/bilibili/audio/1"}
h=assert(R.remember(h,generic,"/bilibili/audio/456"))
assert(#R.choices(h,{namespace="bilibili",path="/bilibili/mall/ip/:id",example="/bilibili/mall/ip/1"})==0)
local keyword={namespace="bilibili",path="/bilibili/vsearch/:kw/:order?",example="/bilibili/vsearch/RSSHub"}
h=assert(R.remember(h,keyword,"/bilibili/vsearch/人工智能"))
assert(R.choices(h,keyword)[1].path=="/bilibili/vsearch/人工智能")
for i=1,10 do h=assert(R.remember(h,video,"/bilibili/user/video/"..i)) end
assert(#R.choices(h,article)==R.MAX_VALUES and R.choices(h,article)[1].value=="10")
h=assert(R.remember(h,video,"/bilibili/user/video/9"))
assert(R.choices(h,article)[1].value=="9" and #R.choices(h,article)==5)
h=R.clearFor(h,article);assert(#R.choices(h,video)==0 and #R.choices(h,bangumi)==1)
print("PASS: local parameter reuse across matching platform and type, distinct IDs, safe query exclusion, bounded deduplicated history, per-parameter clearing")

package.path="readrss.koplugin/?.lua;"..package.path
local M=require("readrss/ui/menu_labels")
local Icons=require("readrss/ui/icons")
local calls,freed=0,0
-- Measurement doubles: UTF-8 glyph count; real TextWidget compatibility is
-- exercised separately through text_measure.lua.
local function width(str)
    local n=0
    for _ in str:gmatch("[^\128-\191]") do n=n+1 end
    return n*10
end
local TW={getTextWidth=width}
local function footer(s,t,u,v,w)
    return M.footer(s,t,u,v,w or 250,6,TW,{})
end
assert(footer("IT之家",false,true,false)==Icons.FILTER.."  IT之家 · 未读")
assert(footer("量子位",true,false,true)==Icons.FILTER.."  量子位 · 收藏")
assert(footer(nil,true,true,false)==Icons.FILTER.."  今日 · 未读")
assert(footer(nil,false,false,false)==Icons.FILTER.."  全部")
local long=footer(string.rep("新闻",40),false,true,true,220)
assert(long:find("… · 未读 · 收藏",1,true) and width(long)<=206)
assert(not long:find("单个订阅源",1,true) and not long:find("(",1,true))
-- Legacy instance API; ensure temporary widgets are freed after measurement.
TW.getTextWidth=nil
TW.new=function(_,args)
    calls=calls+1
    return {getSize=function()return {w=width(args.text)}end,free=function()freed=freed+1 end}
end
assert(footer("很长的订阅源名称测试",false,true,false,180):find("… · 未读",1,true))
assert(calls>0 and calls==freed)
local entry=M.item(Icons.CALENDAR,"今日新闻",function() calls=calls+1 end,true)
assert(entry.text:sub(1,#Icons.CALENDAR)==Icons.CALENDAR and entry.checked_func() and entry.align=="left")
local old=calls;entry.callback();assert(calls==old+1)
assert(not M.item(Icons.NEWS,"全部新闻",function()end,false).checked_func())
assert(M.FOOTER_SIZE==20 and M.FOOTER_BOLD==true)
local heading=M.section("刷新与诊断")[1]
assert(heading.enabled==false and heading.font_bold and heading.text=="刷新与诊断")
local n=0
local btn={enabled=true,callback=function()n=n+1 end,
    _doFeedbackHighlight=function()error("unexpected flash")end,
    _undoFeedbackHighlight=function()error("unexpected flash")end}
assert(M.tapWithoutFlash(btn) and n==1)
btn.enabled=false;assert(M.tapWithoutFlash(btn) and n==1)
btn.enabled=true;btn.readonly=true;assert(M.tapWithoutFlash(btn)==nil and n==2)
print("PASS: grouped headers, original font and one-tap no-inversion callback")
print("PASS: source names, dot statuses, long UTF-8 labels, legacy measurement cleanup and checked icon entries")

-- A freshly subscribed source must be offered before any news is cached.
local configured={{name="新订阅"},{name="IT之家"},{name="IT之家"},{name=""}}
local cached={{source="旧缓存"},{source="IT之家"},{source="旧缓存"},{source=false}}
local names=M.feedNames(configured,cached,"当前源")
local seen={}
for _,name in ipairs(names) do assert(not seen[name]);seen[name]=true end
assert(#names==4 and seen["新订阅"] and seen["IT之家"] and seen["旧缓存"] and seen["当前源"])
assert(#M.feedNames(configured,{},nil)==2)
assert(#M.feedNames({}, {}, nil)==0)
print("PASS: live subscriptions appear before refresh; cached and selected names retained, duplicates removed")

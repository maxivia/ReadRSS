-- Geometry harness for the actual subscription popup; emulate the native
-- KOReader layout and three-width scrollbar reservation (v2025.04).
package.path="readrss.koplugin/?.lua;"..package.path
local screen={w=800,h=1200,scale=1}
function screen:getWidth() return self.w end
function screen:getHeight() return self.h end
function screen:scaleBySize(n) return math.floor(n*self.scale+0.5) end
local function stub(name,mod) package.loaded[name]=mod end
stub("gettext",function(s)return s end)
stub("device",{screen=screen})
stub("ffi/blitbuffer",{COLOR_WHITE=255,COLOR_LIGHT_GRAY=200})
stub("ui/font",{getFace=function() return {} end})
stub("ui/geometry",{new=function(_,a)return a end})
stub("ui/gesturerange",{new=function(_,a)return a end})
stub("ui/size",{border={button=1,window=1},line={thin=1}})
stub("ui/uimanager",{setDirty=function()end})
stub("ui/widget/multiinputdialog",{})
local function class(size)
    return {new=function(_,a)
        a.getSize=function(self) return size(self) end
        return a
    end}
end
local fixed=class(function(a)return a.dimen or {w=a.width or 20,h=a.height or 20} end)
local input={new=fixed.new,extend=function(_,a)return a end}
stub("ui/widget/container/inputcontainer",input)
stub("ui/widget/container/centercontainer",fixed)
stub("ui/widget/button",fixed)
stub("ui/widget/textwidget",fixed)
stub("ui/widget/textboxwidget",fixed)
stub("ui/widget/titlebar",fixed)
stub("ui/widget/linewidget",fixed)
stub("ui/widget/verticalspan",class(function(a)return {w=0,h=a.width}end))
stub("ui/widget/container/framecontainer",class(function(a)
    local s=a[1]:getSize();local p=(a.padding or 0)+(a.bordersize or 0)
    return {w=s.w+2*p,h=s.h+2*p}
end))
local function group(horizontal)
    return {new=function(_,a)
        a.getSize=function(self)
            local w,h=0,0
            for _,child in ipairs(self) do
                local s=child:getSize()
                if horizontal then w=w+s.w;h=math.max(h,s.h)
                else w=math.max(w,s.w);h=h+s.h end
            end
            return {w=w,h=h}
        end
        a.clear=function(self) for i=#self,1,-1 do self[i]=nil end end
        a.resetLayout=function() end
        return a
    end}
end
stub("ui/widget/horizontalgroup",group(true))
stub("ui/widget/verticalgroup",group(false))
local legacy=false
stub("ui/widget/container/scrollablecontainer",{new=function(_,a)
    a.scroll_bar_width=screen:scaleBySize(6)
    if not legacy then a.getScrollbarWidth=function(self)return 3*self.scroll_bar_width end end
    a.getScrolledOffset=function(self)return self.offset or {x=0,y=0} end
    a.setScrolledOffset=function(self,p)self.offset=p end
    a.reset=function(self)self.offset={x=0,y=0} end
    a.getSize=function(self)return self.dimen end
    return a
end})
local feeds={}
stub("readrss/data/config",{getFeeds=function()return feeds end})
local function new(w,h,scale,old)
    screen.w,screen.h,screen.scale=w,h,scale;legacy=old
    package.loaded["readrss/ui/feed_list"]=nil
    local FeedList=require("readrss/ui/feed_list")
    local f=setmetatable({}, {__index=FeedList});f:init()
    return f
end
local function check(f)
    local sc=f.scroll_container;local s=f.feed_list:getSize()
    local vertical=s.h>sc.dimen.h
    local usable=sc.dimen.w-(vertical and 3*sc.scroll_bar_width or 0)
    assert(s.w<=usable,"horizontal overflow: width "..s.w.." > "..usable)
    assert(sc.offset.x==0)
    return vertical
end
for i=1,63 do feeds[i]={name=string.rep("测试订阅",20),url="https://rsshub.example/"..string.rep("long-path/",60)..i} end
for _,d in ipairs({{600,800,1,false},{800,1200,1,true},{1080,1440,1.5,false},{1440,1920,2,false}})do
    local f=new((table.unpack or unpack)(d))
    assert(check(f),"vertical scrolling should remain enabled")
    -- Remove many feeds while scrolled: the new viewport must not retain stale bars/offsets.
    f.scroll_container.offset={x=5,y=50000}
    f.scroll_container._h_scroll_bar={};f.scroll_container._v_scroll_bar={}
    local all=feeds;feeds={all[1]}
    f:_populateFeeds()
    assert(not check(f) and f.scroll_container.offset.y==0)
    assert(not f.scroll_container._h_scroll_bar and not f.scroll_container._v_scroll_bar)
    feeds={};f:_populateFeeds();assert(not check(f))
    feeds=all
end
print("PASS: 63 feeds and long URLs fit the vertical viewport across four screen scales; legacy API and reload offsets verified")

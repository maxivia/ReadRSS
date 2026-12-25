package.path="readrss.koplugin/?.lua;"..package.path
local P=require("readrss/ui/pagination")
local s={htmlbox_widget={page_number=1,page_count=3}}
function s:onScrollDown() self.htmlbox_widget.page_number=self.htmlbox_widget.page_number+1;return true end
function s:onScrollUp() self.htmlbox_widget.page_number=self.htmlbox_widget.page_number-1;return true end
function s:scrollToRatio(r) self.htmlbox_widget.page_number=math.min(self.htmlbox_widget.page_count,1+math.floor(self.htmlbox_widget.page_count*r)) end
assert(P.turn(s,-1)=="boundary")
assert(P.turn(s,1)=="page" and s.htmlbox_widget.page_number==2)
assert(P.ratio(s)==1/3)
assert(P.turn(s,1)=="page" and s.htmlbox_widget.page_number==3)
assert(P.turn(s,1)=="boundary" and s.htmlbox_widget.page_number==3)
assert(P.turn(s,-1)=="page" and s.htmlbox_widget.page_number==2)
assert(P.turn(s,-1)=="page" and s.htmlbox_widget.page_number==1)
assert(P.turn(s,-1)=="boundary")
assert(P.toEnd(s) and s.htmlbox_widget.page_number==3)
s.htmlbox_widget.page_count=1;s.htmlbox_widget.page_number=1
assert(P.turn(s,1)=="boundary" and P.turn(s,-1)=="boundary")
s.htmlbox_widget.page_count=3
s.onScrollDown=nil
s.scrollText=function(self,d)self.htmlbox_widget.page_number=self.htmlbox_widget.page_number+d end
assert(P.turn(s,1)=="page" and s.htmlbox_widget.page_number==2)
s.onScrollDown=function() return false end
assert(P.turn(s,1)=="unknown" and s.htmlbox_widget.page_number==2)
s.onScrollDown=function() error("render error") end
local r,e=P.turn(s,1);assert(r=="unknown" and e:find("render error"))
assert(P.turn({},1)=="unknown" and P.turn(nil,1)=="unknown")
print("PASS pagination: three-page, one-page, both directions, native fallback, error and boundary protection")

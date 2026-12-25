package.path="readrss.koplugin/?.lua;"..package.path
local M=require("readrss/ui/text_measure")
local freed=0
local old={new=function(_,args)
    return {getSize=function()return {w=#args.text*4}end,free=function()freed=freed+1 end}
end}
assert(M.width(old,"中文",{},false)==24 and freed==1)
local modern={getTextWidth=function()return 100 end,new=function()error("unneeded")end}
assert(M.width(modern,"测试",{},false)==100)
old.getTextWidth=function()error("unsupported")end
assert(M.width(old,"中文",{},false)==24 and freed==2)
local broken={new=function()return {getSize=function()error("shape failure")end,free=function()freed=freed+1 end}end}
assert(M.width(broken,"测试",{},false)==math.huge and freed==3)
assert(M.width({},"测试",{},false)==math.huge)
print("PASS: modern static, old instance, failed static, invalid measurement; all temporary widgets freed")

-- Explicit user-initiated Android share sheet. Never send automatically or
-- hard-code any recipient in the publicly distributed plugin.
local Report=require("readrss/data/diagnostic_report")
local Device=require("device")
local UIManager=require("ui/uimanager")
local ButtonDialog=require("ui/widget/buttondialog")
local Notification=require("ui/widget/notification")
local DataStorage=require("datastorage")
local M={}
local function toast(text)UIManager:show(Notification:new{text=text})end
function M.open(record,skip_native)
    local text=Report.format(record,"1.0.7-test.5")
    local can=false
    if not skip_native and type(Device.canShareText)=="function" and type(Device.doShareText)=="function" then
        local ok,supported=pcall(Device.canShareText,Device)
        can=ok and supported
    end
    local dialog
    local function save()
        local path=DataStorage:getDataDir().."/readrss/readrss-diagnostics.txt"
        local f=io.open(path..".tmp","wb")
        if not f then toast("无法保存诊断报告");return end
        local wrote=f:write(text);local closed=f:close()
        if not wrote or not closed or not os.rename(path..".tmp",path) then
            os.remove(path..".tmp");toast("无法保存诊断报告");return
        end
        UIManager:close(dialog);toast("已保存："..path)
    end
    local function copy()
        local clipboard=Device.input and Device.input.setClipboardText
        if type(clipboard)~="function" then toast("设备不支持复制，请保存报告");return end
        local ok,result=pcall(clipboard,text)
        if not ok or result==false then toast("复制失败，请保存报告");return end
        UIManager:close(dialog);toast("诊断报告已复制")
    end
    local buttons={}
    if can then
        buttons[#buttons+1]={{text="系统分享",callback=function()
            UIManager:close(dialog)
            local ok,result=pcall(Device.doShareText,Device,text,"ReadRSS 诊断报告")
            if not ok or result==false then toast("系统分享不可用，请复制或保存");M.open(record,true) end
        end}}
    end
    buttons[#buttons+1]={{text="复制报告",callback=copy},{text="保存报告",callback=save}}
    buttons[#buttons+1]={{text="取消",callback=function()UIManager:close(dialog)end}}
    dialog=ButtonDialog:new{title="分享诊断报告\n包含更新结果及脱敏网络阶段；不记录密钥，请自行选择接收人。",buttons=buttons}
    UIManager:show(dialog)
end
return M

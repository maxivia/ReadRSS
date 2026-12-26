-- Single subscriptions entrance: manual URLs, official catalog, OPML and
-- paginated list. Never overwrite existing subscriptions on import.
local Config=require("readrss/data/config")
local Hub=require("readrss/data/hub_failover")
local OPML=require("readrss/data/opml")
local Nav=require("readrss/ui/nav_menu")
local UIManager=require("ui/uimanager")
local InputDialog=require("ui/widget/inputdialog")
local MultiInputDialog=require("ui/widget/multiinputdialog")
local ConfirmBox=require("ui/widget/confirmbox")
local TextViewer=require("ui/widget/textviewer")
local M={}
local function trim(s)return type(s)=="string" and s:match("^%s*(.-)%s*$") or "" end
local function validURL(url)
    if url=="" or #url>8192 or url:find("[%s%c]") then return false end
    if url:match("^https?://[^/]+") then return true end
    return not url:find("://",1,true) and url:match("^[%w%-%.]+%.[%w%-%.]+")~=nil
end
function M.open(view,on_close)
    local root,details,transfer
    local function notify(s)view:_notify(s)end
    local function changed()
        view:_stopRefresh();view:_cancelThumbs();view:_loadFromCache()
    end
    local function save(feeds)
        if Config.saveFeeds(feeds) then changed();return true end
        notify("保存订阅失败");return false
    end
    local function add()
        local d
        d=MultiInputDialog:new{title="添加订阅",fields={{description="订阅名称",hint="名称"},
            {description="RSS 地址",hint="https://…"}},buttons={{{text="取消",callback=function()UIManager:close(d);root()end},
            {text="添加",is_enter_default=true,callback=function()
                local fields=d:getFields()
                local name,url=trim(fields[1]),trim(fields[2])
                if name=="" or not validURL(url) then notify("请输入名称和有效的 RSS 地址");return end
                local feeds=Config.getFeeds()
                for _,f in ipairs(feeds) do if f.url==url then notify("该订阅已存在");return end end
                feeds[#feeds+1]={name=name,url=url}
                if save(feeds) then UIManager:close(d);root()end
            end}}}}
        UIManager:show(d)
    end
    local function pathDialog(importing)
        local d
        local folder=OPML.OPML_FILE:match("^(.*)/") or "."
        d=InputDialog:new{title=importing and "导入 OPML（合并订阅）" or "导出 OPML",
            input=importing and "" or folder.."/readrss-export.opml",input_hint="/storage/emulated/0/Download/feeds.opml",
            buttons={{{text="取消",callback=function()UIManager:close(d);transfer()end},
            {text=importing and "导入" or "导出",is_enter_default=true,callback=function()
                local path=trim(d:getInputText())
                if path=="" or path:find("[%c]") then notify("请输入文件路径");return end
                if importing then
                    local imported=OPML.read(path)
                    if not imported or #imported==0 then notify("文件不可读或没有有效订阅");return end
                    local feeds,seen=Config.getFeeds(),{}
                    for _,f in ipairs(feeds) do seen[f.url]=true end
                    local count=0
                    for _,f in ipairs(imported) do
                        if not seen[f.url] and validURL(f.url) and trim(f.name)~="" then
                            if #feeds>=2000 then notify("订阅数量超过 2000，未导入");return end
                            feeds[#feeds+1]=f;seen[f.url]=true;count=count+1
                        end
                    end
                    if count==0 then notify("没有新的订阅");return end
                    if save(feeds) then UIManager:close(d);root();notify("已合并 "..count.." 个订阅")end
                else
                    if path==OPML.OPML_FILE then notify("这是正在使用的订阅文件，请另选导出位置");return end
                    local function export()
                        if OPML.write(path,Config.getFeeds()) then
                            UIManager:close(d);transfer();notify("已导出 OPML")
                        else notify("导出失败，请检查目录权限")end
                    end
                    local existing=io.open(path,"rb")
                    if existing then
                        existing:close()
                        UIManager:show(ConfirmBox:new{text="文件已存在，覆盖导出文件？",ok_text="覆盖",ok_callback=export})
                    else export() end
                end
            end}}}}
        UIManager:show(d);d:onShowKeyboard()
    end
    transfer=function()
        Nav.show("导入 / 导出",{
            Nav.row("导入 OPML", "合并",function()pathDialog(true)end),
            Nav.row("导出 OPML",nil,function()pathDialog(false)end),
        },root)
    end
    details=function(feed)
        local detailMenu
        local rows={
            Nav.row("订阅名称",feed.name),
            Nav.row("查看订阅地址",nil,function()
                details(feed);UIManager:show(TextViewer:new{title="订阅地址",text=feed.url})
            end),
            Nav.row("删除订阅",nil,function()
                detailMenu=details(feed)
                UIManager:show(ConfirmBox:new{text="删除订阅「"..feed.name.."」？",ok_text="删除",ok_callback=function()
                    local feeds=Config.getFeeds()
                    for i,f in ipairs(feeds) do if f.url==feed.url then table.remove(feeds,i);break end end
                    if save(feeds) then UIManager:close(detailMenu);root();notify("已删除订阅") end
                end})
            end),
        }
        return Nav.show("订阅详情",rows,root)
    end
    root=function()
        local feeds=Config.getFeeds()
        local ctx=Hub.context(Config)
        local rows={Nav.row("添加订阅","＋",add),
            Nav.row("RSSHub 官方目录",nil,function()
                require("readrss/ui/catalog_ui").open(changed,nil,nil,{on_close=root})
            end),
            Nav.row("导入 / 导出","OPML",transfer),Nav.section("我的订阅 · "..#feeds)}
        for _,f in ipairs(feeds) do
            local feed=f
            rows[#rows+1]=Nav.row(feed.name,Hub.match(ctx,feed.url) and "RSSHub" or
                (Hub.actualOrigin(ctx,feed.url) and "RSSHub · 原址" or "普通 RSS"),function()details(feed)end)
        end
        Nav.show("订阅管理",rows,on_close)
    end
    root()
end
return M

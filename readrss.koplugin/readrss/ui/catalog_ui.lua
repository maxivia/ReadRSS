-- A lightweight paginated browser for official RSSHub metadata.
local Catalog=require("readrss/data/catalog")
local Config=require("readrss/data/config")
local Parser=require("readrss/data/parser")
local Worker=require("readrss/data/worker")
local UIManager=require("ui/uimanager")
local Menu=require("ui/widget/menu")
local InputDialog=require("ui/widget/inputdialog")
local MultiInputDialog=require("ui/widget/multiinputdialog")
local ButtonDialog=require("ui/widget/buttondialog")
local TextViewer=require("ui/widget/textviewer")
local Notification=require("ui/widget/notification")
local NetworkMgr=require("ui/network/manager")

local names={
 ["traditional-media"]="新闻媒体",["new-media"]="新媒体",["programming"]="编程与 AI",
 ["popular"]="热门",["finance"]="财经",["social-media"]="社交媒体",["program-update"]="软件更新",
 ["government"]="政务",["design"]="设计",["reading"]="阅读",["game"]="游戏",["blog"]="博客",
 ["study"]="学习",["university"]="高校",["journal"]="学术期刊",["anime"]="动漫",["picture"]="图片",
 ["multimedia"]="多媒体",["live"]="直播",["bbs"]="论坛",["shopping"]="购物",["travel"]="旅行",
 ["sport"]="体育",["forecast"]="预报",["other"]="其他",
}
local prioritized={"traditional-media","new-media","programming","finance","program-update","reading","game","design"}
local Controller={}
Controller.__index=Controller
local function toast(text) UIManager:show(Notification:new{text=text}) end
local function nameOf(r) return r.site.." · "..r.name end
function Controller:_close()
    self.closed=true
    Worker:cancel(self)
    if self.changed and self.on_change then self.on_change() end
end
function Controller:_menu(title,items,back,kind)
    if self.closed then return end
    local menu
    menu=Menu:new{
        title=title,item_table=items,covers_fullscreen=true,is_borderless=true,is_popout=false,
        title_bar_fm_style=true,
        onMenuSelect=function(m,item)
            if not item.callback then return end
            self.menu=nil
            UIManager:close(m)
            item.callback()
        end,
        close_callback=function()
            self.menu=nil
            if back then back() else self:_close() end
        end,
    }
    self.menu=menu;self.kind=kind
    UIManager:show(menu)
end
function Controller:_rootItems()
    local count=#self.data.entries
    local updated=self.data.updated_at>0 and os.date("%Y-%m-%d",self.data.updated_at) or "未更新"
    local rows={
        {text="搜索订阅源",mandatory=tostring(count),callback=function() self:_searchDialog() end},
        {text="RSSHub 实例",mandatory=Config.getHubInstance(),callback=function() self:_instance() end},
        {text=self.updating and "正在自动更新目录…" or "更新官方目录",mandatory=updated,
            callback=function() self:_root();self:_refresh(true) end},
    }
    local counts=Catalog.categories(self.data.entries)
    local seen={}
    local function add(c)
        if counts[c] then
            seen[c]=true
            rows[#rows+1]={text=names[c] or c,mandatory=tostring(counts[c]),callback=function() self:_list(c,nil) end}
        end
    end
    for _,c in ipairs(prioritized) do add(c) end
    local rest={}
    for c in pairs(counts) do if not seen[c] then rest[#rest+1]=c end end
    table.sort(rest)
    for _,c in ipairs(rest) do add(c) end
    return rows
end
function Controller:_root()
    local title="RSSHub 订阅中心"
    self:_menu(title,self:_rootItems(),nil,"root")
end
function Controller:_refresh(force)
    if self.closed or self.updating then return end
    if not force and not Catalog.shouldRefresh(self.data) then return end
    if not NetworkMgr:isConnected() then
        if force then toast("未连接 Wi-Fi，继续使用本地目录") end
        return
    end
    Config.saveHubLastAttempt(os.date("%Y-%m-%d"))
    self.updating=true
    if self.kind=="root" and self.menu and self.menu.switchItemTable then
        self.menu:switchItemTable("RSSHub 订阅中心",self:_rootItems())
    end
    Catalog.refresh(self,function(result,err)
        if self.closed then return end
        self.updating=false
        if result then self.data=Catalog.load()
            toast("官方目录已更新 · "..#self.data.entries.." 个路由")
        elseif force then toast("更新失败，已保留本地目录："..tostring(err)) end
        if self.kind=="root" and self.menu and self.menu.switchItemTable then
            self.menu:switchItemTable("RSSHub 订阅中心",self:_rootItems())
        end
    end)
end
function Controller:_instance()
    local dialog
    dialog=InputDialog:new{
        title="RSSHub 实例地址",input=Config.getHubInstance(),input_hint="https://rsshub.app",
        buttons={{
            {text="取消",id="close",callback=function() UIManager:close(dialog);self:_root() end},
            {text="保存",is_enter_default=true,callback=function()
                local base=Catalog.normaliseBase(dialog:getInputText())
                if not base then toast("请输入有效的 HTTP 或 HTTPS 实例地址");return end
                Config.saveHubInstance(base);UIManager:close(dialog);self:_root()
                toast("仅对今后添加的订阅生效，旧订阅不变")
            end},
        }},
    }
    UIManager:show(dialog);dialog:onShowKeyboard()
end
function Controller:_searchDialog()
    local dialog
    dialog=InputDialog:new{title="搜索官方 RSSHub 路由",input_hint="例如：IT之家、掘金、央视、juejin",
        buttons={{
            {text="取消",id="close",callback=function() UIManager:close(dialog);self:_root() end},
            {text="搜索",is_enter_default=true,callback=function()
                local q=dialog:getInputText() or ""
                UIManager:close(dialog);self:_list(nil,q)
            end},
        }},
    }
    UIManager:show(dialog);dialog:onShowKeyboard()
end
function Controller:_list(category,query)
    local entries=Catalog.search(self.data.entries,query,category)
    local rows={{text="返回订阅中心",callback=function() self:_root() end}}
    if #entries==0 then rows[#rows+1]={text="没有匹配的订阅源"} end
    local back=function() self:_list(category,query) end
    for _,r in ipairs(entries) do
        local route=r
        rows[#rows+1]={text=nameOf(route),mandatory=route.config and "需配置" or nil,
            callback=function() self:_route(route,back) end}
    end
    local title=(category and (names[category] or category) or "搜索结果").." · "..#entries
    self:_menu(title,rows,function()self:_root()end,"list")
end
function Controller:_route(r,back)
    local rows={{
        text="使用示例路径，测试并添加",callback=function() self:_form(r,back) end,
    },{
        text="参数与官方说明",callback=function()
            local lines={"官方路径："..r.path,"示例："..r.example}
            if r.config then lines[#lines+1]="此路由可能需要 RSSHub 服务器额外配置。" end
            for key,param in pairs(r.params or {}) do
                lines[#lines+1]=key.."： "..(param.desc or "")
                for _,opt in ipairs(param.options or {}) do
                    lines[#lines+1]="  "..opt.value.." · "..opt.label
                end
            end
            if r.desc and r.desc~="" then lines[#lines+1]=r.desc end
            local viewer=TextViewer:new{title="官方参数说明",text=table.concat(lines,"\n")}
            -- Keep the route menu under the viewer if this KOReader build
            -- doesn't invoke TextViewer close_callback.
            self:_route(r,back)
            UIManager:show(viewer)
        end,
    },{
        text="返回列表",callback=back,
    }}
    self:_menu(nameOf(r),rows,back,"route")
end
function Controller:_form(r,back)
    local form
    local again=function() self:_route(r,back) end
    form=MultiInputDialog:new{
        title="测试订阅 · 可修改示例中的参数",
        fields={{description="订阅名称",hint="订阅名称",text=nameOf(r)},{description="RSSHub 路径（可编辑参数）",hint="/站点/路由",text=r.example}},
        buttons={{
            {text="取消",id="close",callback=function() UIManager:close(form);again()end},
            {text="测试订阅",is_enter_default=true,callback=function()
                local fields=form:getFields()
                local name=(fields[1] or ""):match("^%s*(.-)%s*$")
                local url,err=Catalog.buildURL(Config.getHubInstance(),fields[2])
                if name=="" or not url then toast(err or "请填写名称");return end
                for _,f in ipairs(Config.getFeeds()) do
                    if f.url==url then toast("这个订阅源已存在");return end
                end
                UIManager:close(form);self:_test(name,url,again)
            end},
        }},
    }
    UIManager:show(form)
end
function Controller:_test(name,url,back)
    if not NetworkMgr:isConnected() then toast("请先连接 Wi-Fi，再测试");back();return end
    local owner={}
    local dialog
    dialog=ButtonDialog:new{title="正在测试订阅源…",dismissable=false,buttons={{{text="取消",callback=function()
        Worker:cancel(owner);UIManager:close(dialog);back()
    end}}}}
    UIManager:show(dialog)
    Worker:submit(owner,3,20,function()
        local a,err=Parser.fetchFeed({name=name,url=url},1000)
        if not a then return nil,err end
        return #a
    end,function(count,err)
        if self.closed then return end
        UIManager:close(dialog)
        if count==nil then toast("测试失败："..tostring(err));back();return end
        local confirm
        confirm=ButtonDialog:new{dismissable=false,title=count>0 and ("测试成功 · "..count.." 篇可读文章") or "订阅有效，暂时没有可读文章",
            buttons={{{text="取消",callback=function()UIManager:close(confirm);back()end},
                      {text="添加订阅",callback=function()
                        UIManager:close(confirm)
                        local ok,e=Catalog.addFeed(name,url)
                        if ok then self.changed=true;toast("已添加订阅，刷新新闻后可阅读") else toast(e) end
                        back()
                      end}}}}
        UIManager:show(confirm)
    end)
end
local UI={}
function UI.open(on_change)
    local c=setmetatable({data=Catalog.load(),on_change=on_change},Controller)
    c:_root();c:_refresh(false)
    return c
end
return UI

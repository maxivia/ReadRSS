-- A lightweight paginated browser for official RSSHub metadata.
local Network=require("readrss/data/network")
local Catalog=require("readrss/data/catalog")
local RouteValues=require("readrss/data/route_values")
local Config=require("readrss/data/config")
local Parser=require("readrss/data/parser")
local Worker=require("readrss/data/worker")
local SourceScan=require("readrss/data/source_scan")
local Hub=require("readrss/data/hub_failover")
local Public=require("readrss/data/public_instances")
local Instances=require("readrss/data/instance_settings")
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
local function selection()
    local selected=(Config.getHubSelection and Config.getHubSelection()) or Config.getHubInstance()
    return selected=="auto" and "https://rsshub.app" or selected
end
local function profiles() return Config.getHubProfiles and Config.getHubProfiles() or {} end
local function shortBase(base)
    if base=="original" then return "原订阅地址" end
    return (Instances.display(base,profiles()):gsub("^https?://",""))
end
local function section(text)
    -- Native Menu supports text background and bold; keep sections visually
    -- distinct without implementing another scrolling/layout system.
    local ok,blit=pcall(require,"ffi/blitbuffer")
    return {text=text,bold=true,dim=not ok,text_bgcolor=ok and blit.COLOR_LIGHT_GRAY or nil}
end
local function currentFailures(failed)
    return require("readrss/data/refresh_history").currentFailures({failed_feeds=failed},Config.getFeeds())
end
function Controller:_close()
    if self.closed then return end
    self.closed=true
    Worker:cancel(self)
    if self.test_owner then Worker:cancel(self.test_owner);self.test_owner=nil end
    if self.scan_owner then Worker:cancel(self.scan_owner);self.scan_owner=nil end
    self:_stopInstanceScan()
    if self.changed and self.on_change then self.on_change() end
    if self.on_close then self.on_close() end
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
    local selected=selection()
    local rows={
        section("功能设置"),
        {text="搜索订阅源",mandatory=tostring(count),bold=true,callback=function() self:_searchDialog() end},
        {text=self.updating and "正在自动更新目录…" or "更新官方目录",mandatory=updated,bold=true,
            callback=function() self:_root();self:_refresh(true) end},
        section("订阅分类"),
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
    local title="RSSHub 官方目录"
    self:_menu(title,self:_rootItems(),nil,"root")
end
function Controller:_scan(feeds,alternate_only)
    if alternate_only then feeds=Hub.eligible(feeds) end
    if #feeds==0 then self:_root();toast("没有需要检测的订阅源");return end
    if not NetworkMgr:isConnected() then self:_root();toast("当前网络未连接");return end
    local owner={}
    self.scan_owner=owner
    local function cancel()
        if self.scan_owner==owner then self.scan_owner=nil;Worker:cancel(owner) end
        self:_root()
    end
    local function progress(state)
        return {
            {text="已检测 "..state.done.." / "..state.total},
            {text="可用 "..state.available.." · 失败 "..state.failed.." · 暂未检测 "..state.untested},
            {text="仅检测 RSS 内容，不加载正文或图片"},
            {text="停止检测",callback=cancel},
        }
    end
    local title=alternate_only and "检查 RSSHub 备用路径" or "当前网络检测"
    self:_menu(title,progress({done=0,total=#feeds,available=0,failed=0,untested=0}),cancel,"scan")
    SourceScan.start(owner,feeds,Config.getArticleSettings(),function(state)
        if self.closed or self.scan_owner~=owner then return end
        if state.done==state.total then
            self.scan_owner=nil
            self.scan_result=state
            if self.menu then UIManager:close(self.menu);self.menu=nil end
            self:_scanResults(state)
        elseif state.done%3==0 and self.menu and self.menu.switchItemTable then
            self.menu:switchItemTable(title,progress(state))
        end
    end,Config,Config.getFeeds(),alternate_only)
end
function Controller:_scanResults(state)
    local rows={
        {text="可用 "..state.available.." · 失败 "..state.failed.." · 暂未检测 "..state.untested},
        {text="检测时间",mandatory=os.date("%H:%M",state.checked_at or os.time())},
    }
    state.checked_at=state.checked_at or os.time()
    local switched=0
    for _,r in ipairs(state.results) do if r.switched then switched=switched+1 end end
    if switched>0 then rows[#rows+1]={text=state.alternate_only and "确认可切换 RSSHub 实例" or "使用选定 RSSHub 实例",mandatory=tostring(switched)} end
    local retry={}
    for _,r in ipairs(state.results) do
        if r.status~="available" then retry[#retry+1]=r.feed end
    end
    if #retry>0 then
        rows[#rows+1]={text="重新检测未通过的源",callback=function() self:_scan(currentFailures(retry),state.alternate_only) end}
    end
    rows[#rows+1]={text="返回订阅中心",callback=function() self:_root() end}
    for _,status in ipairs({"failed","untested","available"}) do
        for _,r in ipairs(state.results) do
            if r.status==status then
                local row=r
                rows[#rows+1]={text=row.feed.name,mandatory=status=="available" and (row.switched and (state.alternate_only and "可切换" or "可用") or "可用") or (status=="failed" and "失败" or "未测"),
                    callback=function()
                        self:_scanResults(state)
                        local lines={row.detail,"原订阅："..row.feed.url}
                        if row.switched and row.alternate_url then lines[#lines+1]="可用路径："..row.alternate_url end
                        for _,a in ipairs(row.attempts or {}) do lines[#lines+1]=a.base.."："..a.detail end
                        lines[#lines+1]="此结果仅反映当前网络，不会修改订阅。"
                        UIManager:show(TextViewer:new{title=row.feed.name,text=Instances.redact(table.concat(lines,"\n\n"),profiles())})
                    end}
            end
        end
    end
    self:_menu(state.alternate_only and "备用路径检测结果" or "网络检测结果",rows,function() self:_root() end,"scan_results")
end
function Controller:_refresh(force)
    if self.closed or self.updating then return end
    if not force and not Catalog.shouldRefresh(self.data) then return end
    if not NetworkMgr:isConnected() then
        if force then toast("未连接 Wi-Fi，继续使用本地目录") end
        return
    end
    self.updating=true
    if self.kind=="root" and self.menu and self.menu.switchItemTable then
        self.menu:switchItemTable("RSSHub 官方目录",self:_rootItems())
    end
    Catalog.refresh(self,function(result,err)
        if self.closed then return end
        Config.saveHubLastAttempt(os.date("%Y-%m-%d"))
        self.updating=false
        if result then self.data=Catalog.load()
            toast("官方目录已更新 · "..#self.data.entries.." 个路由")
        elseif force then toast("更新失败，已保留本地目录："..tostring(err)) end
        if self.kind=="root" and self.menu and self.menu.switchItemTable then
            self.menu:switchItemTable("RSSHub 官方目录",self:_rootItems())
        end
    end)
end
function Controller:_stopInstanceScan()
    if self.instance_list_owner then Worker:cancel(self.instance_list_owner);self.instance_list_owner=nil end
    if self.instance_owner then
        Worker:cancel(self.instance_owner);self.instance_owner=nil
    end
end
function Controller:_chooseInstance(base)
    self:_stopInstanceScan()
    if self.on_choose then
        -- Exact one-time choice; do not change default or local profile.
        local choose=self.on_choose
        self.on_close=nil
        self:_close()
        choose(base)
        return
    end
    local ok,err=Config.saveHubSelection(base)
    if not ok then toast(err or "保存失败");self:_instance(false);return end
    self:_instance(false)
    toast("已选择 "..shortBase(base))
end
function Controller:_instanceRows(state)
    local selected=self.retry_selected or selection()
    if selected=="原订阅地址" then selected="original" end
    local checked={}
    for _,r in pairs(state and state.results or {}) do checked[r.base]=r end
    local bases=Public.list()
    local custom=profiles()
    local rows={}
    if not self.on_choose then
        local count=0
        for _,p in ipairs(custom) do if p.reachable then count=count+1 end end
        rows[#rows+1]={text="添加自定义实例（HTTP / HTTPS）",callback=function() self:_stopInstanceScan();self:_customForm() end}
        rows[#rows+1]={text="本地实例可达时使用",mandatory=count==0 and "关闭" or (selected=="original" and "原地址模式暂停" or "已配置"),
            callback=function()self:_stopInstanceScan();self:_bindingMenu()end}
    end
    rows[#rows+1]={text=(selected=="original" and "✓  " or "").."原订阅地址",bold=selected=="original",
        mandatory="不替换",callback=function()self:_chooseInstance("original")end}
    if #custom>0 then rows[#rows+1]=section("自定义实例") end
    for _,profile in ipairs(profiles()) do
        local address=profile.base
        rows[#rows+1]={text=(selected==address and "✓  " or "")..Instances.display(address,custom),bold=selected==address,
            mandatory=profile.reachable and "本地可达优先" or (Instances.authMode(profile)~="none" and Instances.authLabel(Instances.authMode(profile)) or nil),
            callback=function()
                if self.on_choose then self:_chooseInstance(address)
                else self:_stopInstanceScan();self:_bindingActions(address,profile,false) end
            end}
    end
    rows[#rows+1]=section("公共实例")
    rows[#rows+1]={text=self.instance_owner and "正在测速…" or "刷新实例测速",
        mandatory=state and (state.available.."/"..state.total.." 响应"..(state.checked_at and " · 上次 "..os.date("%H:%M",state.checked_at) or "")) or nil,
        callback=not self.instance_owner and function() self:_instance(true) end or nil}
    -- Keep a previously chosen public endpoint visible when the registry
    -- changes; users can still select a different endpoint explicitly.
    local listed={}
    for _,base in ipairs(bases) do listed[base]=true end
    local known=Public.known()
    if selected~="original" and known[selected] and not listed[selected] then bases[#bases+1]=selected end
    table.sort(bases,function(a,b)
        local x,y=checked[a],checked[b]
        local function rank(r) return not r and 1 or (r.ok and 0 or 2) end
        local rx,ry=rank(x),rank(y)
        if rx~=ry then return rx<ry end
        if rx==0 and x.ms~=y.ms then return x.ms<y.ms end
        return a<b
    end)
    for _,base in ipairs(bases) do
        local address=base
        local r=checked[base]
        local status=r and (r.ok and (tostring(r.ms).." ms") or "无响应") or "未测速"
        local chosen=selected==address
        rows[#rows+1]={text=(chosen and "✓  " or "")..shortBase(address),bold=chosen,
            mandatory=status,mandatory_dim=r and not r.ok or false,
            callback=function() self:_chooseInstance(address) end}
    end
    if state and state.update_err then
        rows[#rows+1]={text="实例名单更新失败，保留现有名单",dim=true}
    end
    rows[#rows+1]={text="测速仅表示实例响应，不代表订阅可用",dim=true}
    return rows
end
function Controller:_instance(force,scan)
    if not self.public_result and Public.lastScan then self.public_result=Public.lastScan() end
    local title=self.on_choose and "切换实例并重试" or "RSSHub 实例"
    self:_stopInstanceScan()
    local online=(force or scan) and NetworkMgr:isConnected()
    if online then self.public_result=nil end
    if (force or scan) and not online then toast("当前网络未连接，保留上次测速") end
    local owner={}
    if online then self.instance_owner=owner end
    local function back()self:_stopInstanceScan();if self.picker_only then self:_close() else self:_root() end end
    self:_menu(title,self:_instanceRows(self.public_result),back,"instance_picker")
    if not online then
        -- Update the directory only when entering settings, never on a news refresh.
        if not force and not scan and NetworkMgr:isConnected() then
            local current_menu=self.menu
            self.instance_list_owner=owner
            Public.refresh(owner,false,function()
                if self.instance_list_owner~=owner then return end
                self.instance_list_owner=nil
                if not self.closed and self.kind=="instance_picker" and self.menu==current_menu and self.menu.switchItemTable then
                    self.menu:switchItemTable(title,self:_instanceRows(self.public_result))
                end
            end)
        end
        return
    end
    local function repaint(state)
        if self.closed or self.instance_owner~=owner or self.kind~="instance_picker" then return end
        self.public_result=state
        if self.menu and self.menu.switchItemTable then
            local rows=self:_instanceRows(state)
            local first=math.min(#rows,((self.menu.page or 1)-1)*(self.menu.perpage or 14)+1)
            self.menu:switchItemTable(title,rows,first)
        end
    end
    Public.scan(owner,function(state)
        if self.closed or self.instance_owner~=owner then return end
        self.public_result=state;self.instance_owner=nil
        if self.kind=="instance_picker" and self.menu then
            if self.menu.switchItemTable then
                local rows=self:_instanceRows(state)
                local first=math.min(#rows,((self.menu.page or 1)-1)*(self.menu.perpage or 14)+1)
                self.menu:switchItemTable(title,rows,first)
            else
                UIManager:close(self.menu);self.menu=nil
                self:_menu(title,self:_instanceRows(state),back,"instance_picker")
            end
        end
    end,function(state)
        if state.done%3==0 and state.done<state.total then repaint(state) end
    end,force==true)
end
function Controller:_publicScan(force)
    self:_instance(force,true)
end
function Controller:_customForm(profile,back,mode)
    back=back or function()self:_instance(false)end
    local oldmode=Instances.authMode(profile)
    if not mode then
        local picker
        local rows={}
        for _,choice in ipairs({"code","key","path","none"}) do
            local selected_mode=choice
            rows[#rows+1]={{text=Instances.authLabel(choice)..(profile and oldmode==choice and " · 当前" or ""),callback=function()
                UIManager:close(picker);self:_customForm(profile,back,selected_mode)
            end}}
        end
        rows[#rows+1]={{text="取消",id="close",callback=function()UIManager:close(picker);back()end}}
        picker=ButtonDialog:new{title="选择 RSSHub 密钥验证方式",buttons=rows,dismissable=false}
        UIManager:show(picker);return
    end
    local address,key="", ""
    if profile then
        address=profile.address or Instances.split(profile.base,profile.key_is_path)
        if oldmode==mode then key=profile.auth_key or profile.path_key or "" end
    end
    local dialog
    local fields={{description="实例地址（HTTP / HTTPS）",text=address,hint="https://example.org/rsshub"}}
    if mode~="none" then
        fields[2]={description="访问密钥 · "..Instances.authLabel(mode),text=key,hint="填写此实例的密钥",text_type="password"}
    end
    dialog=MultiInputDialog:new{title=profile and "编辑自定义实例" or "添加自定义 RSSHub 实例",
        fields=fields,
        buttons={{{text="返回",id="close",callback=function() UIManager:close(dialog);self:_customForm(profile,back) end},
                  {text="保存",is_enter_default=true,callback=function()
            local values=dialog:getFields()
            if mode~="none" and (values[2] or "")=="" then toast("请输入访问密钥");return end
            local ok,e=Config.editHubProfile(values[1],values[2],profile and profile.base,mode)
            if not ok then toast(e or "保存失败");return end
            UIManager:close(dialog);back();toast(profile and "已修改实例" or "已添加，点选实例设为默认")
        end}}}}
    UIManager:show(dialog);dialog:onShowKeyboard()
end
function Controller:_bindingMenu()
    local rows={}
    for _,p in ipairs(profiles()) do
        local base=p.base
        local rule=p.reachable and "已启用" or "关闭"
        rows[#rows+1]={text=Instances.display(base,profiles()),mandatory=rule,callback=function() self:_bindingActions(base,p,true) end}
    end
    if #rows==0 then rows[#rows+1]={text="请先添加自定义实例",dim=true} end
    self:_menu("本地实例可达时使用",rows,function()self:_instance(false)end,"bindings")
end
function Controller:_bindingActions(base,profile,from_binding)
    local function back()if from_binding then self:_bindingMenu() else self:_instance(false) end end
    local function save(reachable)
        local ok,err=Config.saveHubProfile(base,reachable)
        if not ok then toast(err) end
        back()
    end
    local rows={{text=Instances.display(base,profiles()),bold=true,mandatory=Instances.authLabel(Instances.authMode(profile))}}
    if not from_binding then
        rows[#rows+1]={text="设为默认实例",mandatory=selection()==base and "当前" or nil,callback=function()self:_chooseInstance(base)end}
    end
    rows[#rows+1]={text="编辑实例",callback=function()self:_customForm(profile,back)end}
    rows[#rows+1]={text="测试连接",callback=function()
        if not NetworkMgr:isConnected() then toast("当前网络未连接");back();return end
        local owner={};self.test_owner=owner
        local dlg
        dlg=ButtonDialog:new{title="正在测试实例…",dismissable=false,buttons={{{text="取消",callback=function()
            if self.test_owner==owner then self.test_owner=nil;Worker:cancel(owner);UIManager:close(dlg);back() end
        end}}}}
        UIManager:show(dlg)
        Worker:submit(owner,1,Network.FEED_WORKER,function()
            Network.applyCustomDNS(Config.getArticleSettings())
            local url,auth_err=Instances.requestURL(base,"/healthz",{profile})
            if not url then return nil,auth_err end
            local body,err=Network.get(url,{block=12,total=25,limit=2048,accept="text/plain",no_redirect=true})
            if type(body)=="string" and body:match("^%s*(.-)%s*$"):lower()=="ok" then return true end
            return nil,err or "RSSHub /healthz 响应不符"
        end,function(ok,err)
            if self.closed or self.test_owner~=owner then return end
            self.test_owner=nil;UIManager:close(dlg);back()
            toast(ok and "连接成功" or ("连接失败："..Instances.redact(Network.describeError(err),profiles())))
        end)
    end}
    if profile.reachable then
        rows[#rows+1]={text="关闭自动切换",callback=function()save(false)end}
    else
        rows[#rows+1]={text="启用自动切换",callback=function()
            local confirm
            confirm=ButtonDialog:new{title="刷新时仅检查此实例。可达就使用，不可达就用默认实例。",buttons={{{text="取消",callback=function()UIManager:close(confirm);self:_bindingActions(base,profile,from_binding)end},{text="启用",callback=function()UIManager:close(confirm);save(true)end}}}}
            UIManager:show(confirm)
        end}
    end
    rows[#rows+1]={text="删除自定义实例",callback=function()
        Config.removeHubProfile(base);back()
    end}
    self:_menu("自定义实例",rows,back,"binding_actions")
end
function Controller:_diagnostics()
    local rows={
        {text="检测当前网络可用源",mandatory="已订阅",callback=function() self:_scan(Config.getFeeds()) end},
    }
    local failed=currentFailures(self.failed_feeds)
    if #failed>0 then
        rows[#rows+1]={text="检测上次失败源",mandatory=tostring(#failed),callback=function() self:_scan(failed) end}
    end
    local eligible=Hub.eligible(failed)
    if #eligible>0 then
        rows[#rows+1]={text="检查失败 RSSHub 的备用路径",mandatory=tostring(#eligible),
            callback=function() self:_scan(eligible,true) end}
    end
    if self.scan_result then
        rows[#rows+1]={text="最近检测结果",mandatory=self.scan_result.available.."/"..self.scan_result.total,
            callback=function() self:_scanResults(self.scan_result) end}
    end
    rows[#rows+1]={text="返回实例设置",callback=function() self:_instance(false) end}
    self:_menu("订阅源检测",rows,function()self:_instance(false)end,"diagnostics")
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
        rows[#rows+1]={text=nameOf(route),mandatory=Catalog.configLabel(route),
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
            if Catalog.configLabel(r) then lines[#lines+1]="此路由另有 RSSHub 服务端配置，见「服务端配置说明」。" end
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
    if next(r.params or {}) or r.path:find(":",1,true) then
        table.insert(rows,2,{text="参数配置",callback=function()self:_parameterChoices(r,back)end})
    end
    local configLabel=Catalog.configLabel(r)
    if configLabel then
        table.insert(rows,#rows,{text="服务端配置说明",mandatory=configLabel,callback=function()
            self:_route(r,back)
            UIManager:show(TextViewer:new{title="RSSHub 服务端配置",text=Catalog.configText(r)})
        end})
    end
    self:_menu(nameOf(r),rows,back,"route")
end
function Controller:_parameterChoices(r,back)
    local history=Config.getHubParamHistory and Config.getHubParamHistory() or {}
    local choices=RouteValues.choices(history,r)
    local rows={{text="编辑路径并测试",callback=function()self:_form(r,back)end}}
    for _,field in ipairs(RouteValues.fields(history,r)) do
        local entry=field
        rows[#rows+1]={text="设置 "..entry.name,mandatory=entry.value or "未设置",callback=function()
            local d
            d=InputDialog:new{title="本地常用参数 · "..entry.name,input=entry.value or "",input_hint=entry.example or "输入参数",
                buttons={{{text="取消",callback=function()UIManager:close(d);self:_parameterChoices(r,back)end},
                          {text="保存",is_enter_default=true,callback=function()
                    local updated,err=RouteValues.rememberValue(Config.getHubParamHistory(),r,entry.key,d:getInputText())
                    if not updated then toast(err);return end
                    Config.saveHubParamHistory(updated)
                    UIManager:close(d);self:_parameterChoices(r,back)
                end}}}}
            self:_showParameterInput(d)
        end}
    end
    if #choices>0 then
        rows[#rows+1]=section("常用参数（点选应用）")
        for _,item in ipairs(choices) do
            local entry=item
            rows[#rows+1]={text=entry.name.." · "..entry.value,callback=function()self:_form(r,back,entry.path)end}
        end
        rows[#rows+1]={text="清除这些常用参数",callback=function()
            local prompt
            prompt=ButtonDialog:new{title="清除这些参数的本地记录？不会删除已添加的订阅。",buttons={{{text="取消",callback=function()
                UIManager:close(prompt);self:_parameterChoices(r,back)
            end},{text="清除",callback=function()
                UIManager:close(prompt)
                Config.saveHubParamHistory(RouteValues.clearFor(Config.getHubParamHistory(),r))
                self:_parameterChoices(r,back)
            end}}}}
            UIManager:show(prompt)
        end}
    end
    self:_menu("参数配置",rows,function()self:_route(r,back)end,"route_parameters")
end
function Controller:_showParameterInput(dialog)
    UIManager:show(dialog)
    if dialog.onShowKeyboard then dialog:onShowKeyboard() end
end
function Controller:_form(r,back,initialPath)
    local form
    local again=function() self:_route(r,back) end
    form=MultiInputDialog:new{
        title="测试订阅 · 可修改示例中的参数",
        fields={{description="订阅名称",hint="订阅名称",text=nameOf(r)},{description="RSSHub 路径（可编辑参数）",hint="/站点/路由",text=initialPath or r.example}},
        buttons={{
            {text="取消",id="close",callback=function() UIManager:close(form);again()end},
            {text="测试订阅",is_enter_default=true,callback=function()
                local fields=form:getFields()
                local name=(fields[1] or ""):match("^%s*(.-)%s*$")
                local url,err=Catalog.buildURL("https://rsshub.app",fields[2])
                local ctx=Hub.context(Config)
                if url and not Hub.match(ctx,url) and selection()~="original" then url,err=Catalog.buildURL(selection(),fields[2]) end
                if name=="" or not url then toast(err or "请填写名称");return end
                if Config.hasFeed(url) then toast("这个订阅源已存在");return end
                local actual=(fields[2] or ""):match("^%s*(.-)%s*$")
                UIManager:close(form);self:_test(name,url,again,function()
                    if Config.getHubParamHistory and Config.saveHubParamHistory then
                        local updated=RouteValues.remember(Config.getHubParamHistory(),r,actual)
                        if updated then Config.saveHubParamHistory(updated) end
                    end
                end)
            end},
        }},
    }
    UIManager:show(form)
end
function Controller:_test(name,url,back,on_added)
    if not NetworkMgr:isConnected() then toast("请先连接 Wi-Fi，再测试");back();return end
    local owner={}
    if self.test_owner then Worker:cancel(self.test_owner) end
    self.test_owner=owner
    local dialog
    dialog=ButtonDialog:new{title="正在测试订阅源…",dismissable=false,buttons={{{text="取消",callback=function()
        if self.test_owner~=owner then return end
        self.test_owner=nil
        Worker:cancel(owner);UIManager:close(dialog);back()
    end}}}}
    UIManager:show(dialog)
    local ctx=Hub.context(Config)
    local feed={name=name,url=url}
    local is_public=Hub.match(ctx,url)~=nil
    local settings=Config.getArticleSettings()
    local function submit()
    if self.closed or self.test_owner~=owner then return end
    Worker:submit(owner,3,Network.FEED_WORKER,function()
        Network.applyCustomDNS(settings)
        if is_public then
            local result=Hub.run(ctx,feed,function(candidate)
                return Parser.probeFeed(candidate)
            end)
            if not result.value then return nil,result.err end
            return {count=result.value.count,base=result.base}
        end
        local candidate, auth_err=Hub.directFeed(ctx,feed)
        if not candidate then return nil,auth_err end
        local a,err=Parser.probeFeed(candidate)
        if not a then return nil,err end
        return {count=a.count}
    end,function(result,err)
        local count=result and result.count
        if self.closed or self.test_owner~=owner then return end
        self.test_owner=nil
        UIManager:close(dialog)
        if count==nil then toast("测试失败："..Instances.redact(tostring(err),profiles()));back();return end
        local confirm
        local detail=count>0 and ("测试成功 · "..count.." 篇文章") or "订阅有效，暂时没有可读文章"
        if result.base then detail=detail.."\n使用 "..Instances.display(result.base,profiles()) end
        confirm=ButtonDialog:new{dismissable=false,title=detail,
            buttons={{{text="取消",callback=function()UIManager:close(confirm);back()end},
                      {text="添加订阅",callback=function()
                        UIManager:close(confirm)
                        local ok,e=Catalog.addFeed(name,url)
                        if ok then
                            self.changed=true
                            -- Persistence of optional history must never invalidate a saved feed.
                            if on_added then pcall(on_added) end
                            toast("已添加订阅，刷新新闻后可阅读")
                        else toast(e) end
                        back()
                      end}}}}
        UIManager:show(confirm)
    end)
    end
    if is_public then Hub.resolve(owner,ctx,submit) else submit() end
end
local UI={}
function UI.open(on_change,failed_feeds,scan_failed,options)
    options=options or {}
    local picker=scan_failed=="picker"
    local c=setmetatable({data=picker and {entries={},updated_at=0} or Catalog.load(),on_change=on_change,
        failed_feeds=failed_feeds,picker_only=picker,on_close=options.on_close,on_choose=options.on_choose,
        retry_selected=options.selected},Controller)
    if picker then c:_instance(false)
    elseif scan_failed=="instances" then c:_publicScan(false)
    elseif scan_failed=="alternatives" then c:_scan(currentFailures(failed_feeds),true)
    elseif scan_failed then c:_scan(currentFailures(failed_feeds)) else c:_root();c:_refresh(false) end
    return c
end
return UI

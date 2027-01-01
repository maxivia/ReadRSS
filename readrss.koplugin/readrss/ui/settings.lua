-- Four categories; every saved preference is owned by exactly one screen.
local Config=require("readrss/data/config")
local Nav=require("readrss/ui/nav_menu")
local UIManager=require("ui/uimanager")
local SpinWidget=require("ui/widget/spinwidget")
local InputDialog=require("ui/widget/inputdialog")
local M={}
local DEFAULT_FT_URL="https://ftr.fivefilters.net/makefulltextfeed.php"
local function status(v)return v and "开启" or "关闭" end
local function set(key,value)
    local current=Config.getArticleSettings()
    current[key]=value
    Config.saveArticleSettings(current)
end
function M.open(view,on_close)
    local root,display,network,cache,cacheRows,cacheMenu
    local function changed()
        if view._cancelThumbs then view:_cancelThumbs() end
        if view._populateItems and view.articles and #view.articles>0 then view:_populateItems() end
    end
    local function toggle(key,back)
        set(key,not Config.getArticleSettings()[key])
        changed();back()
    end
    local function number(label,key,min,max,step,default,back)
        back()
        UIManager:show(SpinWidget:new{title_text=label,value=Config.getArticleSettings()[key],
            value_min=min,value_max=max,value_step=step,default_value=default,
            callback=function(spin)set(key,spin.value);if key=="max_cache_age_days" and view._applyRetention then view:_applyRetention() end;changed(); if cacheMenu and cacheMenu.switchItemTable then cacheMenu:switchItemTable("缓存管理",cacheRows()) end end})
    end
    local function fulltextURL()
        local d
        d=InputDialog:new{title="全文服务地址",input=Config.getArticleSettings().fulltext_url,
            input_hint=DEFAULT_FT_URL,buttons={{{text="取消",callback=function()UIManager:close(d);network()end},
            {text="恢复默认",callback=function()set("fulltext_url",DEFAULT_FT_URL);UIManager:close(d);network()end},
            {text="保存",is_enter_default=true,callback=function()
                local value=(d:getInputText() or ""):match("^%s*(.-)%s*$")
                if not value:match("^https?://[^%s]+$") then view:_notify("请输入有效的 HTTP 或 HTTPS 地址");return end
                set("fulltext_url",value);UIManager:close(d);network()
            end}}}}
        UIManager:show(d);d:onShowKeyboard()
    end
    root=function()
        Nav.show("设置",{
            Nav.row("阅读排版",nil,function()
                local Reader=require("readrss/ui/reader_settings")
                UIManager:show(Reader:new{on_change=changed,on_close=root})
            end),
            Nav.row("显示",nil,display),Nav.row("网络与实例",nil,network),Nav.row("缓存管理",nil,cache),
        },on_close)
    end
    display=function()
        local s=Config.getArticleSettings()
        Nav.show("显示",{
            Nav.row("新闻封面",status(s.thumbnails_enabled),function()
                view.safe_thumbnails=false;toggle("thumbnails_enabled",display)
            end),
            Nav.row("正文图片（按需）",status(s.article_images_enabled),function()toggle("article_images_enabled",display)end),
        },root)
    end
    network=function()
        local s=Config.getArticleSettings()
        local base=Config.getHubSelection()
        local rows={Nav.row("RSSHub 实例",base=="original" and "原订阅地址" or require("readrss/data/instance_settings").display(base,Config.getHubProfiles()):gsub("^https?://",""),function()
            require("readrss/ui/catalog_ui").open(nil,nil,"picker",{on_close=network})
        end),Nav.row("自动全文提取（按需）",status(s.fulltext_enabled),function()toggle("fulltext_enabled",network)end)}
        -- Manual full-text retrieval still uses this address when automatic extraction is off.
        rows[#rows+1]=Nav.row("全文服务地址",s.fulltext_url==DEFAULT_FT_URL and "默认" or "自定义",fulltextURL)
        rows[#rows+1]=Nav.row("自定义 DNS",status(s.custom_dns),function()toggle("custom_dns",network)end)
        Nav.show("网络与实例",rows,root)
    end
    cacheRows=function()
        local s=Config.getArticleSettings()
        return {
            Nav.row("缓存保留天数",tostring(s.max_cache_age_days).." 天",
                function()number("缓存保留天数","max_cache_age_days",1,365,1,15,cache)end),
            Nav.section("清理"),
            Nav.row("清理已读",nil,function()cache();view:_clearReadArticles()end),
            Nav.row("清空缓存",nil,function()cache();view:_clearCache()end),
            Nav.row("删除收藏",nil,function()cache();view:_deleteSavedArticles()end),
        }
    end
    cache=function()cacheMenu=Nav.show("缓存管理",cacheRows(),root)end
    root()
end
return M

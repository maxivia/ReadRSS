-- QuickRSS: Config Module
-- Persists the user's feed list and article-limit settings to a dedicated
-- settings file.
--
-- Feed list is stored as a standard OPML file (feeds.opml) so it
-- can be edited on a computer or imported from another RSS reader.
-- All other settings (article limits, reader prefs) live in settings.lua.
--
-- All data lives under <koreader data dir>/readrss/
--
-- Public API:
--   Config.getFeeds()                    → { { name, url }, … }
--   Config.saveFeeds(feeds)              saves and flushes to disk
--   Config.getArticleSettings()          → { max_cache_age_days, ... }
--   Config.saveArticleSettings(s)        saves and flushes to disk
--   Config.getReaderSettings()           → { font_face, font_size, line_spacing }
--   Config.saveReaderSettings(s)         saves and flushes to disk

local DataStorage = require("datastorage")
local lfs         = require("libs/libkoreader-lfs")
local LuaSettings = require("luasettings")
local OPML        = require("readrss/data/opml")

local BASE_DIR      = DataStorage:getDataDir() .. "/readrss"
lfs.mkdir(BASE_DIR)  -- no-op if already exists
local SETTINGS_FILE = BASE_DIR .. "/settings.lua"

-- Shown the first time the plugin is opened before the user adds their own feeds
local DEFAULT_FEEDS = {
    { name = "Ars Technica", url = "feeds.arstechnica.com/arstechnica/index" },
}

local DEFAULT_ARTICLE_SETTINGS = {
    max_cache_age_days     = 15,    -- rolling retention of ordinary articles
    thumbnails_enabled     = true,  -- download and display feed-list thumbnails
    article_images_enabled = true,  -- download and display images inside articles
    card_font_size         = 14,    -- base font size for article cards in feed list
    fulltext_enabled       = true,  -- fetch full article text for truncated feeds
    fulltext_url           = "https://ftr.fivefilters.net/makefulltextfeed.php",
    custom_dns             = false, -- use custom DNS resolver to bypass system DNS bugs
}

-- Lazily opened so require("readrss/config") doesn't touch the filesystem
local _settings
local function settings()
    if not _settings then
        _settings = LuaSettings:open(SETTINGS_FILE)
    end
    return _settings
end

local Config = {}
local Index = require("readrss/data/subscription_index")
local function unique(feeds)
    local out,seen={},{}
    for _,f in ipairs(feeds or {}) do
        if type(f.url)=="string" and f.url~="" and not seen[f.url] then
            out[#out+1]={name=(type(f.name)=="string" and f.name~="" and f.name or f.url),url=f.url}
            seen[f.url]=true
        end
    end
    return out
end
function Config.subscriptionIndex()
    return Index.index(Config.getFeeds())
end

function Config.getFeeds()
    -- Primary source: OPML file (editable on the computer)
    local feeds = OPML.read()
    if feeds then return unique(feeds) end

    -- One-time migration: if the old quickrss.lua has feeds, move them to OPML
    -- and remove from the Lua settings so this path is never taken again.
    local old = settings():readSetting("feeds")
    if old and #old > 0 then
        old=unique(old)
        if OPML.write(nil, old) then settings():saveSetting("feeds", nil):flush() end
        return old
    end

    -- First-run defaults
    local copy = {}
    for _, f in ipairs(DEFAULT_FEEDS) do
        table.insert(copy, { name = f.name, url = f.url })
    end
    return copy
end

function Config.saveFeeds(feeds)
    return OPML.write(nil, unique(feeds))
end

-- Every add/import/delete uses the same read-modify-write path. Preserve
-- exact original URLs; only known portable public RSSHub routes count as
-- equivalent for new additions, not arbitrary/private URLs.
function Config.feedKey(url,ctx)
    local _,route,private=require("readrss/data/hub_failover").match(ctx,url)
    return route and not private and ("rsshub:"..route) or ("url:"..url)
end
function Config.hasFeed(url)
    local ctx=require("readrss/data/hub_failover").context(Config)
    local key=Config.feedKey(url,ctx)
    for _,f in ipairs(Config.getFeeds()) do
        if Config.feedKey(f.url,ctx)==key then return true end
    end
    return false
end
function Config.mergeFeeds(incoming)
    local feeds=Config.getFeeds()
    local ctx=require("readrss/data/hub_failover").context(Config)
    local seen={}
    for _,f in ipairs(feeds) do seen[Config.feedKey(f.url,ctx)]=true end
    local count=0
    for _,f in ipairs(incoming or {}) do
        if type(f)~="table" or type(f.url)~="string" or f.url=="" or type(f.name)~="string" or f.name=="" then return nil,"订阅名称或地址无效" end
        local key=Config.feedKey(f.url,ctx)
        if not seen[key] then
            if #feeds>=2000 then return nil,"订阅数量超过 2000，未导入" end
            feeds[#feeds+1]=f;seen[key]=true;count=count+1
        end
    end
    if count>0 and not Config.saveFeeds(feeds) then return nil,"订阅文件写入失败" end
    return count
end
function Config.addFeed(name,url)
    local count,err=Config.mergeFeeds({{name=name,url=url}})
    if not count then return nil,err end
    if count==0 then return nil,"该订阅源已存在" end
    return true
end
function Config.removeFeed(url)
    local remaining,removed={},false
    for _,f in ipairs(Config.getFeeds()) do
        if f.url==url then removed=true else remaining[#remaining+1]=f end
    end
    if not removed then return false,"该订阅已退订" end
    if not Config.saveFeeds(remaining) then return nil,"退订失败，原订阅未更改" end
    return true
end

function Config.getArticleSettings()
    local saved = settings():readSetting("article_settings")
    -- Merge with defaults so new keys always have a value even after upgrades.
    -- Booleans need explicit nil-check: `false or default` would use the default.
    local thumb = DEFAULT_ARTICLE_SETTINGS.thumbnails_enabled
    if saved and saved.thumbnails_enabled ~= nil then
        thumb = saved.thumbnails_enabled
    end
    local art_img = DEFAULT_ARTICLE_SETTINGS.article_images_enabled
    if saved and saved.article_images_enabled ~= nil then
        art_img = saved.article_images_enabled
    end
    local ft = DEFAULT_ARTICLE_SETTINGS.fulltext_enabled
    if saved and saved.fulltext_enabled ~= nil then
        ft = saved.fulltext_enabled
    end
    local cdns = DEFAULT_ARTICLE_SETTINGS.custom_dns
    if saved and saved.custom_dns ~= nil then
        cdns = saved.custom_dns
    end
    -- Preserve user preferences before validating the retention window.
    local function num(key)
        if saved and saved[key] ~= nil then return saved[key] end
        return DEFAULT_ARTICLE_SETTINGS[key]
    end
    local days=tonumber(num("max_cache_age_days"))
    -- Migrate the old shipped default and unlimited value; keep other explicit
    -- positive choices. After saving, 10 days is again a valid explicit choice.
    if not (saved and saved.retention_v2) and (days==10 or days==0) then days=15 end
    days=math.max(1,math.min(365,math.floor(days or 15)))
    return {
        max_cache_age_days     = days,
        thumbnails_enabled     = thumb,
        article_images_enabled = art_img,
        card_font_size         = num("card_font_size"),
        fulltext_enabled       = ft,
        fulltext_url           = (saved and saved.fulltext_url)       or DEFAULT_ARTICLE_SETTINGS.fulltext_url,
        custom_dns             = cdns,
    }
end

function Config.saveArticleSettings(s)
    s.retention_v2=true
    settings():saveSetting("article_settings", s):flush()
end

local DEFAULT_READER_SETTINGS = {
    font_file    = "",   -- "" = let MuPDF use its default serif
    font_size    = 21.0, -- pt (matches KOReader's default)
    title_font_size = 26.0, -- pt, independent article headline size
    line_spacing = 15,   -- x10 (15 → 1.5)
}

function Config.getReaderSettings()
    local saved = settings():readSetting("reader_settings")
    local function val(key)
        if saved and saved[key] ~= nil then return saved[key] end
        return DEFAULT_READER_SETTINGS[key]
    end
    return {
        font_file    = val("font_file"),
        font_size    = val("font_size"),
        title_font_size = math.max(12, math.min(255, tonumber(val("title_font_size")) or DEFAULT_READER_SETTINGS.title_font_size)),
        line_spacing = val("line_spacing"),
    }
end

function Config.saveReaderSettings(s)
    settings():saveSetting("reader_settings", s):flush()
end

function Config.getLegacyHubInstance()
    local saved=settings():readSetting("hub_instance")
    if type(saved)=="string" and saved~="" then return saved end
    local list=require("readrss/data/public_instances").list()
    for _,f in ipairs(Config.getFeeds()) do
        for _,base in ipairs(list) do
            if f.url:sub(1,#base+1)==base.."/" then return base end
        end
        local base=f.url:match("^(https?://[^/]+)")
        if base and base:find(":1200",1,true) then return base end
    end
    return "https://rsshub.app"
end
local Instances=require("readrss/data/instance_settings")
function Config.getHubProfiles()
    local saved=settings():readSetting("hub_profiles")
    local result,seen={},{}
    local enabled=false
    for _,row in ipairs(type(saved)=="table" and saved or {}) do
        if type(row)=="table" then
            local base=Instances.normalise(row.base)
            if base and not seen[base] and #result<16 then
                seen[base]=true
                -- Keep the saved address, not the removed Wi-Fi-name rule.
                -- Never broaden a name-only binding into an automatic probe.
                local reachable=row.reachable==true and not row.ssid and not enabled
                if reachable then enabled=true end
                local native=(row.auth_mode=="key" or row.auth_mode=="code")
                local address,key=Instances.split(base,native and false or row.key_is_path)
                if native then address,key=base,"" end
                local aliases={}
                for _,old in ipairs(type(row.legacy_bases)=="table" and row.legacy_bases or {}) do
                    if #aliases<8 and Instances.normalise(old)==old and old:sub(1,#base+1)==base.."/" then aliases[#aliases+1]=old end
                end
                result[#result+1]={base=base,address=address,path_key=key,
                    key_is_path=key~="",auth_mode=native and row.auth_mode or (key~="" and "path" or "none"),
                    auth_key=native and Instances.validNativeKey(row.auth_key) and row.auth_key or nil,legacy_bases=aliases,reachable=reachable==true}
            end
        end
    end
    return result
end
local function persistProfiles(profiles)
    local saved={}
    for _,p in ipairs(profiles) do
        saved[#saved+1]={base=p.base,reachable=p.reachable==true,key_is_path=p.key_is_path==true,
            auth_mode=p.auth_mode,auth_key=p.auth_key,legacy_bases=p.legacy_bases}
    end
    return settings():saveSetting("hub_profiles",saved)
end
function Config.saveHubProfile(base,reachable)
    base=Instances.normalise(base)
    if not base then return nil,"请输入有效的 HTTP 或 HTTPS 实例地址" end
    local profiles=Config.getHubProfiles()
    local found
    for _,p in ipairs(profiles) do
        if p.base==base then found=p
        elseif reachable==true then p.reachable=false end
    end
    if not found then
        if #profiles>=16 then return nil,"最多保存 16 个自定义实例" end
        local _,key=Instances.split(base)
        found={base=base,key_is_path=key~=""};profiles[#profiles+1]=found
    end
    found.reachable=reachable==true
    persistProfiles(profiles):flush()
    return true
end
-- Update the profile and default selection in one settings flush. Never
-- rewrite manually saved private feed URLs or remove old cached articles.
function Config.editHubProfile(address,key,old,mode)
    local profile,err=Instances.makeProfile(address,key,mode)
    if not profile then return nil,err end
    local base=profile.base
    local profiles=Config.getHubProfiles()
    local found
    for _,p in ipairs(profiles) do
        if p.base==old then found=p
        elseif p.base==base then return nil,"实例已经存在" end
    end
    if old and not found then return nil,"实例已不存在" end
    if not found then
        if #profiles>=16 then return nil,"最多保存 16 个自定义实例" end
        found={reachable=false};profiles[#profiles+1]=found
    end
    -- Keep legacy source identities on a same-address authentication migration.
    -- Do not move any direct private feed to a different server automatically.
    local aliases={}
    local previous_address=found.address or (old and Instances.split(old,found.key_is_path))
    if (profile.auth_mode=="key" or profile.auth_mode=="code") and previous_address==base then
        for _,v in ipairs(found.legacy_bases or {}) do if v~=base and #aliases<7 then aliases[#aliases+1]=v end end
        if old and old~=base then aliases[#aliases+1]=old end
    end
    found.base=base;found.key_is_path=profile.key_is_path;found.auth_mode=profile.auth_mode
    found.auth_key=profile.auth_key;found.legacy_bases=aliases
    local st=persistProfiles(profiles)
    if old and st:readSetting("hub_selection")==old then st:saveSetting("hub_selection",base) end
    st:flush()
    return true,base
end
function Config.removeHubProfile(base)
    local out={}
    for _,p in ipairs(Config.getHubProfiles()) do if p.base~=base then out[#out+1]=p end end
    local st=persistProfiles(out)
    if st:readSetting("hub_selection")==base then st:saveSetting("hub_selection","https://rsshub.app") end
    st:flush()
end
function Config.getHubSelection()
    local saved=settings():readSetting("hub_selection")
    if saved=="original" then return saved end
    local choice=Instances.normalise(saved)
    if choice then
        -- Retain an explicitly selected instance even if its official listing
        -- later changes; never silently choose a different public host.
        return choice
    end
    return "https://rsshub.app"
end
function Config.saveHubSelection(choice)
    if choice=="original" then
        settings():saveSetting("hub_selection",choice):flush()
        return true
    end
    choice=Instances.normalise(choice)
    if not choice then return nil,"实例地址无效" end
    local valid=require("readrss/data/public_instances").known()[choice]
    for _,p in ipairs(Config.getHubProfiles()) do if p.base==choice then valid=true end end
    if not valid then return nil,"请先添加自定义实例" end
    settings():saveSetting("hub_selection",choice):flush()
    return true
end
function Config.getHubInstance()
    return Config.getHubSelection()
end
function Config.getHubLastAttempt()
    return settings():readSetting("hub_catalog_attempt")
end
function Config.saveHubLastAttempt(day)
    settings():saveSetting("hub_catalog_attempt",day):flush()
end
function Config.saveHubInstance(base)
    settings():saveSetting("hub_instance",base):flush()
end
-- Only used by RSSHub catalog UI; stored in the existing local settings file.
function Config.getHubParamHistory()
    return require("readrss/data/route_values").clean(settings():readSetting("hub_param_history"))
end
function Config.saveHubParamHistory(values)
    settings():saveSetting("hub_param_history",require("readrss/data/route_values").clean(values)):flush()
end
return Config

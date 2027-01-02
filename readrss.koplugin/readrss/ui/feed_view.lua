-- QuickRSS: UI Module
-- Fullscreen article-list overlay. Fetches all configured feeds on open and
-- merges their articles into a single paginated list.
-- Tapping the settings icon (top-left) opens the feed management popup.

local Button          = require("ui/widget/button")
local ButtonDialog    = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local InfoMessage     = require("ui/widget/infomessage")
local Config          = require("readrss/data/config")
local Icons           = require("readrss/ui/icons")
local Device          = require("device")
local Font            = require("ui/font")
local FrameContainer  = require("ui/widget/container/framecontainer")
local Geom            = require("ui/geometry")
local GestureRange    = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan  = require("ui/widget/horizontalspan")
local InputContainer  = require("ui/widget/container/inputcontainer")
local LineWidget      = require("ui/widget/linewidget")
local Cache           = require("readrss/data/cache")
local lfs             = require("libs/libkoreader-lfs")
local Parser          = require("readrss/data/parser")
local Worker          = require("readrss/data/worker")
local Merge           = require("readrss/data/merge")
local Content         = require("readrss/data/content")
local Images          = require("readrss/data/images")
local Size            = require("ui/size")
local T               = require("ffi/util").template
local TextBoxWidget   = require("ui/widget/textboxwidget")
local TextWidget      = require("ui/widget/textwidget")
local SubscriptionIndex = require("readrss/data/subscription_index")
local MenuLabels      = require("readrss/ui/menu_labels")
local PullRefresh     = require("readrss/ui/pull_refresh")
local TitleBar        = require("ui/widget/titlebar")
local UIManager       = require("ui/uimanager")
local VerticalGroup   = require("ui/widget/verticalgroup")
local VerticalSpan    = require("ui/widget/verticalspan")
local _               = require("readrss/ui/zh")

-- ── Date-based sort helper ──────────────────────────────────────────────────
local Diagnostic = require("readrss/data/diagnostic")
local Memory = require("readrss/data/memory")
local Date = require("readrss/data/date")
local Network = require("readrss/data/network")
local Hub = require("readrss/data/hub_failover")
local History = require("readrss/data/refresh_history")
local parseDate = Date.parse

-- Sort articles newest-first by parsed date.  Articles without a parseable
-- date keep their original (fetch) order, placed after all dated articles.
local function sortByDate(articles)
    -- Tag each article with its original index so dateless articles stay stable.
    for i, art in ipairs(articles) do
        art._sort_idx = i
        art._sort_ts  = parseDate(art.date)
    end
    table.sort(articles, function(a, b)
        if a._sort_ts and b._sort_ts then return a._sort_ts == b._sort_ts and a._sort_idx < b._sort_idx or a._sort_ts > b._sort_ts end
        if a._sort_ts and not b._sort_ts then return true end
        if not a._sort_ts and b._sort_ts then return false end
        return a._sort_idx < b._sort_idx
    end)
    -- Clean up temporary keys
    for _, art in ipairs(articles) do
        art._sort_idx = nil
        art._sort_ts  = nil
    end
end

-- Pull in the card widget and the geometry constants it computed
local ArticleItemModule = require("readrss/ui/article_item")
local ArticleItem       = ArticleItemModule.ArticleItem
local ITEM_HEIGHT       = ArticleItemModule.ITEM_HEIGHT
local PAD               = ArticleItemModule.PAD

local Screen = Device.screen

-- ─────────────────────────────────────────────────────────────────────────────
-- QuickRSSUI: fullscreen overlay.
--
-- Structure (top → bottom):
--   TitleBar  ("QuickRSS" + hamburger menu (left) + close button (right))
--   article_list  ← VerticalGroup rebuilt on every page turn
--   list_spacer   ← absorbs leftover pixels so footer stays at screen bottom
--   footer        (prev chevron | "Page N of M" | next chevron)
-- ─────────────────────────────────────────────────────────────────────────────
local QuickRSSUI = InputContainer:extend{
    name           = "quickrss_ui",
    show_page      = 1,
    articles       = {},     -- all articles (unfiltered)
    filtered       = nil,    -- filtered subset, or nil when showing all
    filter_feed    = nil,    -- original URL of the active feed filter, or nil for all
    filter_unread  = false,  -- when true, show only unread articles
    filter_saved   = false,  -- when true, show only saved articles
    filter_today   = false, -- separate local-calendar-day view
}

function QuickRSSUI:init()
    self.articles={}
    self._thumb_pending={}
    self._thumb_failed={}
    self.filter_today = self.start_today == true
    self._view_pages = {all=1,today=1}
    local screen_w = Screen:getWidth()
    local screen_h = Screen:getHeight()

    -- Hardware buttons: Back closes, page-turn keys navigate pages.
    -- Each key must be its own sequence entry — Key:match() requires ALL
    -- keys in a single sequence to be pressed simultaneously.
    self.key_events = {
        Close    = { { "Back" }, doc = "close QuickRSS" },
        NextPage = { { "RPgFwd" }, { "LPgFwd" }, doc = "next page" },
        PrevPage = { { "RPgBack" }, { "LPgBack" }, doc = "prev page" },
    }

    -- Gesture lifecycle: slow pan gives live title feedback; release or
    -- fast swipe commits it. Register the full screen so a drag can end
    -- outside the list, but the helper verifies its original starting point.
    local function range(ges)
        return GestureRange:new{
            ges=ges,range=Geom:new{x=0,y=0,w=screen_w,h=screen_h},
        }
    end
    self.ges_events.Swipe={range("swipe")}
    self.ges_events.PullPan={range("pan")}
    self.ges_events.PullRelease={range("pan_release")}
    self.ges_events.PullReset={range("touch"),range("multiswipe"),range("two_finger_pan"),range("two_finger_pan_release"),range("pinch"),range("spread"),range("two_finger_swipe")}
    self._pull_threshold=Screen:scaleBySize(64)

    -- ── Title bar ─────────────────────────────────────────────────────────────
    self.title_bar = TitleBar:new{
        width                  = screen_w,
        title                  = self:_title(),
        with_bottom_line       = true,
        left_icon              = "appbar.menu",
        left_icon_tap_callback = function() self:_openMenu() end,
        close_callback         = function() self:onClose() end,
        show_parent            = self,
    }
    local title_h = self.title_bar:getSize().h

    -- ── Pagination footer ────────────────────────────────────────────────────
    self.prev_button = Button:new{
        icon      = "chevron.left",
        callback  = function() self:prevPage() end,
        bordersize = 0,
    }
    self.next_button = Button:new{
        icon      = "chevron.right",
        callback  = function() self:nextPage() end,
        bordersize = 0,
    }
    self.page_label = TextWidget:new{
        text = _("Page – of –"),
        face = Font:getFace("cfont", 16),
    }

    local btn_h = self.prev_button:getSize().h
    local footer_h = btn_h + PAD * 2

    -- Fixed-width center area so the label stays centred regardless of text length.
    local max_label = TextWidget:new{
        text = T(_("Page %1 of %2"), 999, 999),
        face = Font:getFace("cfont", 16),
    }
    local label_area_w = max_label:getSize().w + PAD * 3
    max_label:free()

    self.page_nav = HorizontalGroup:new{
        align = "center",
        self.prev_button,
        CenterContainer:new{
            dimen = Geom:new{ w = label_area_w, h = btn_h },
            self.page_label,
        },
        self.next_button,
    }

    -- Reserve the page controls first. A long feed name cannot squeeze the
    -- arrows or wrap the footer; only the feed name is ellipsized.
    local nav_w = self.page_nav:getSize().w
    self.filter_width = math.max(1, screen_w - nav_w - PAD * 2)
    self.filter_button = Button:new{
        text = self:_filterLabel(),
        callback = function() self:_openFilterDialog() end,
        bordersize = 0, margin = 0,
        width = self.filter_width, align = "left",
        text_font_face = "cfont", text_font_size = MenuLabels.FOOTER_SIZE,
        text_font_bold = MenuLabels.FOOTER_BOLD, avoid_text_truncation = false,
        onTapSelectButton = MenuLabels.tapWithoutFlash,
    }
    self.footer_group = HorizontalGroup:new{
        align = "center",
        HorizontalSpan:new{ width = PAD },
        self.filter_button,
        self.page_nav,
        HorizontalSpan:new{ width = PAD },
    }
    local footer = CenterContainer:new{
        dimen = Geom:new{ w = screen_w, h = footer_h },
        self.footer_group,
    }

    -- ── Article list area ────────────────────────────────────────────────────
    self.list_top       = title_h
    self.list_h         = screen_h - title_h - footer_h
    self.items_per_page = math.max(1, math.floor((self.list_h+Size.line.thin) / (ITEM_HEIGHT+Size.line.thin)))
    self.item_width     = screen_w

    -- Spacer height is recalculated on every page turn in _populateItems() so
    -- the footer is always flush with the screen bottom regardless of how many
    -- items appear on the current page (the last page is often a partial page).
    -- Initialise to a full-page height; _populateItems() will correct it.
    self.list_spacer = VerticalSpan:new{ width = 0 }

    -- Populated and cleared by _populateItems() on every page turn
    self.article_list = VerticalGroup:new{ align = "left" }

    -- ── Outer frame: white canvas covering the whole screen ──────────────────
    self.outer_group = VerticalGroup:new{
        align = "left",
        self.title_bar,
        self.article_list,
        self.list_spacer,
        footer,
    }
    self[1] = FrameContainer:new{
        width     = screen_w,
        height    = screen_h,
        padding   = 0,
        margin    = 0,
        bordersize = 0,
        background = require("ffi/blitbuffer").COLOR_WHITE,
        self.outer_group,
    }

    -- Load from cache immediately (non-blocking).  If the cache is empty the
    -- user will see a prompt to tap the refresh button.
    Diagnostic.stage("layout constructed; loading cache")
    self:_loadFromCache()
    Diagnostic.stage("cache and list ready")
end

-- Treat preparation, routing (when needed), finished feed jobs, and saving
-- as one work stream. Render its fraction on the subscription-count scale.
-- Waiting time contributes only to the bounded preparation stage; no timer
-- can claim a completed feed or a completed refresh.
local function refreshLabel(st)
    local total=math.max(0,tonumber(st.total) or 0)
    local network=st.network_ready and 1 or 0
    local routing=st.hub_ready and 1 or 0
    local now=os.time()
    if network==0 and st.wait_network_at then
        network=math.min(0.9,math.max(0,now-st.wait_network_at)/30)
    end
    if st.needs_hub and routing==0 and st.wait_hub_at then
        routing=math.min(0.9,math.max(0,now-st.wait_hub_at)/4)
    end
    local units=total+2+(st.needs_hub and 1 or 0)
    local done=math.max(0,tonumber(st.done) or 0)+network+routing+(st.finalized and 1 or 0)
    local value=total>0 and math.floor(done*total/units+0.5) or 0
    if not st.finalized and total>0 then value=math.min(total-1,value) end
    if st.finalized then value=total end
    -- A system-clock adjustment during Wi-Fi wait must not move the label backwards.
    value=math.max(tonumber(st.progress_display) or 0,value)
    st.progress_display=math.max(0,math.min(total,value))
    return st.progress_display.."/"..total
end

function QuickRSSUI:_refreshProgressLabel()
    return self._refresh and refreshLabel(self._refresh) or nil
end

function QuickRSSUI:_title()
    local progress=self:_refreshProgressLabel()
    if progress then
        return Icons.FEEDS.." 更新中 "..progress
    end
    local prompt=PullRefresh.title(self._pull_stage,self:_selectedFeedName())
    if prompt then return prompt end
    return Icons.FEEDS .. (self.filter_today and " 今日新闻" or " ReadRSS")
end

function QuickRSSUI:_updateTitle()
    if self.title_bar and self.title_bar.setTitle then
        local title=self:_title()
        -- TitleBar handles a small partial refresh. Never repaint for each
        -- pan event, only when the message changes (or progress changes).
        if title~=self._last_title then
            self._last_title=title
            self.title_bar:setTitle(title)
        end
    end
end

function QuickRSSUI:_setPull(stage)
    if self._pull_stage~=stage then
        self._pull_stage=stage
        self:_updateTitle()
    end
end

function QuickRSSUI:_clearPull(silent)
    self._pull_origin=nil
    if silent then self._pull_stage=nil else self:_setPull(nil) end
end

function QuickRSSUI:onPullReset()
    self:_clearPull()
    return false -- don't consume taps, system or multi-finger gestures
end

function QuickRSSUI:onPullPan(_,ges)
    if self._closed or self._reading or self._refresh then
        self:_clearPull()
        return false
    end
    local origin=PullRefresh.origin(ges)
    if not PullRefresh.inList(origin,self.list_top,self.list_h) then
        self:_clearPull()
        return false
    end
    self._pull_origin=origin
    local stage=PullRefresh.stage(origin,ges.pos,self._pull_threshold or 64)
    self:_setPull(stage)
    return stage~=nil
end

function QuickRSSUI:_finishPull(armed)
    self:_clearPull(true)
    if armed then self:_refreshCurrent() end
    -- Restore normal title if canceled or the requested source no longer
    -- exists. When refreshing, the progress title already takes precedence.
    self:_updateTitle()
    return armed==true
end

function QuickRSSUI:onPullRelease(_,ges)
    if self._closed or self._reading then self:_clearPull();return false end
    local origin=self._pull_origin
    if not origin then return false end
    local armed=PullRefresh.stage(origin,ges.pos,self._pull_threshold or 64)=="armed"
    return self:_finishPull(armed)
end

function QuickRSSUI:_switchView(today)
    self._view_pages=self._view_pages or {all=1,today=1}
    self._view_pages[self.filter_today and "today" or "all"]=self.show_page or 1
    self.filter_today=today
    self.show_page=self._view_pages[today and "today" or "all"] or 1
    self:_updateTitle()
    self:_updateFilterButton()
    self:_applyFilter(true)
end

-- All subscription-changing entry points call the same reconciliation.
-- Do not delete cached articles/read marks/favorites on unsubscribe.
function QuickRSSUI:_syncSubscriptions()
    local ix=Config.subscriptionIndex()
    self._subscription_index=ix
    local migrated=false
    for _,art in ipairs(self.articles or {}) do
        if SubscriptionIndex.bindLegacy(art,ix) then migrated=true end
    end
    if self.filter_feed and not ix.by_url[self.filter_feed] then
        self.filter_feed=nil
        self.show_page=1
    end
    return ix,migrated
end
function QuickRSSUI:_selectedFeedName()
    local ix=self._subscription_index
    return self.filter_feed and ix and ix.labels[self.filter_feed] or nil
end
function QuickRSSUI:_subscriptionsChanged()
    self:_stopRefresh()
    self:_cancelThumbs()
    local _,migrated=self:_syncSubscriptions()
    if migrated then Cache.saveArticles(self.articles) end
    self:_updateFilterButton()
    self:_updateTitle()
    self:_applyFilter()
end

-- Load articles from the on-disk cache and display them immediately.
-- Shows a prompt if the cache is empty.
function QuickRSSUI:_loadFromCache()
    Diagnostic.stage("reading article cache")
    local max_age = Config.getArticleSettings().max_cache_age_days
    local articles = Cache.loadArticles(max_age)
    Memory.collect()
    self.articles=articles
    Diagnostic.stage("cache loaded: "..#articles.." entries")
    self.filtered=nil
    local _,migrated=self:_syncSubscriptions()
    if migrated then Cache.saveArticles(self.articles) end
    sortByDate(articles)
    self:_updateFilterButton()
    self:_applyFilter()
end

-- A failed UI redraw or disk write must not strand a background refresh.
-- Diagnostics record the stage, not the article or URL.
local function protectedStep(label,fn)
    local ok,result=pcall(fn)
    if not ok then Diagnostic.stage("refresh step failed: "..label) end
    return ok,result
end
function QuickRSSUI:_saveRefreshCache(state)
    local ok,result=protectedStep("save cache",function()return Cache.saveArticles(self.articles)end)
    if not ok or result==false then state.cache_save_failed=true;return false end
    state.cache_save_failed=false
    return true
end
function QuickRSSUI:_applyRetention()
    if self._reading then return end
    if self._refresh then self:_stopRefresh() end
    local removed=Merge.expire(self.articles,Config.getArticleSettings().max_cache_age_days,os.time())
    if removed>0 then
        self:_cancelThumbs()
        local ok,result=pcall(Cache.saveArticles,self.articles)
        if ok and result~=false and Cache.cleanOrphanedImages then Cache.cleanOrphanedImages(self.articles,false) end
        self:_applyFilter(true)
    end
end
function QuickRSSUI:_pruneSuccessful(state,settings)
    local scope=state.updated_sources or {}
    if self._reading then
        self._deferred_prune=self._deferred_prune or {}
        for source in pairs(scope) do self._deferred_prune[source]=true end
        return
    end
    local pending=self._deferred_prune
    self._deferred_prune=nil
    for source in pairs(pending or {}) do scope[source]=true end
    Merge.expire(self.articles,settings.max_cache_age_days,os.time())
    if settings.items_per_feed then Merge.prune(self.articles,settings.items_per_feed,nil,os.time(),scope) end
end

-- Background refresh. Keep the old list visible, never block the UI on HTTP.
function QuickRSSUI:_stopRefresh()
    if self._refresh then
        local state=self._refresh
        Worker:cancel(state)
        self._refresh=nil
        state.stopped=true;state.completed_at=os.time()
        self._last_refresh=state
        self:_saveRefreshCache(state)
        local ok,saved=protectedStep("save stopped history",function()return History.append(state)end)
        state.history_saved=ok and saved or false
        if not self._closed then self:_updateTitle() end
    end
end

function QuickRSSUI:_notify(message)
    if self._closed then return end
    local Notification=require("ui/widget/notification")
    UIManager:show(Notification:new{text=message})
end

function QuickRSSUI:_refreshCurrent()
    if self._closed then return end
    if self._refresh then
        self:_notify("正在刷新，请稍候")
        return
    end
    self:_fetch(false,self.filter_feed)
end

function QuickRSSUI:_fetch(retry_only, source, record, instance_override)
    if self._closed or self._refresh then return end
    local feeds
    if retry_only then
        local last=record or self._last_refresh or History.load()[1]
        feeds=History.currentFailures(last,Config.getFeeds())
        if instance_override then feeds=Hub.eligible(feeds) end
        -- A retry already has an exact URL scope; do not discard renamed
        -- or reclassified subscriptions based on a stale display name.
        source=nil
        if last and last.source and #feeds>0 then
            source=#feeds==1 and feeds[1].url or nil
        end
    else
        feeds=Config.getFeeds()
    end
    if source and not retry_only then
        local selected={}
        for _,feed in ipairs(feeds) do
            if feed.url==source then selected[#selected+1]=feed end
        end
        feeds=selected
    end
    local settings=Config.getArticleSettings()
    if #feeds==0 then
        self:_notify(source and "该订阅源已不在当前订阅列表中" or "没有订阅源")
        return
    end
    -- Resolve legacy cached memberships against the current OPML before merge.
    local ix=self:_syncSubscriptions()
    local state={done=0, failed=0, total=#feeds, dirty=0, errors={},failed_feeds={},limited_hosts={},
        source=source and ix.labels[source] or nil,source_url=source}
    state.hub=Hub.context(Config)
    state.hub.override=instance_override
    state.hub_instances={}
    state.updated_sources={}
    state.new_count=0;state.received_count=0;state.readable_count=0;state.feed_details={}
    for _,feed in ipairs(feeds) do
        if Hub.match(state.hub,feed.url) then state.needs_hub=true;break end
    end
    state.switched={}
    state.started_at=os.time()
    self:_clearPull(true)
    self._refresh=state
    protectedStep("initial progress",function()self:_updateTitle()end)
    self._thumb_failed={}
    if #self.articles==0 or (source and self.filter_feed==source and self.filtered and #self.filtered==0) then
        protectedStep("initial status",function()self:_showStatus("正在更新…")end)
    end
    -- Only while actually waiting on preparation, update the small title
    -- at most once per second. Identical rounded text causes no repaint.
    local function watchPreparation()
        if self._closed or self._refresh~=state then return end
        if not state.wait_network_at and not state.wait_hub_at then return end
        if not self._reading then protectedStep("preparation progress",function()self:_updateTitle()end) end
        UIManager:scheduleIn(1,watchPreparation)
    end
    local function launch()
        if self._closed or self._refresh~=state or state.launched then return end
        state.launched=true
        state.wait_network_at=nil
        state.network_ready=true
        if not self._reading then protectedStep("network ready",function()self:_updateTitle()end) end
        local hub_jobs={}
        for _, entry in ipairs(feeds) do
            local feed={name=entry.name,url=entry.url}
            local origin=Hub.actualOrigin(state.hub,feed.url)
            local host=Network.host(feed.url:match("^https?://") and feed.url or ("https://"..feed.url))
            local attempt=0
            local traces={}
            local is_hub=Hub.match(state.hub,feed.url)~=nil
            local function submit()
            attempt=attempt+1
            Worker:submit(state, 1, Network.FEED_WORKER, function()
                if not is_hub and host and state.limited_hosts[host] then return nil,"HTTP 429 · 同一服务器已限流，本轮跳过" end
                Network.applyCustomDNS(settings)
                if is_hub then
                    return Hub.run(state.hub,feed,function(candidate)
                        local options
                        if state.h3_base then options=Network.feedOptions();options.h3=true end
                        return Parser.fetchFeed(candidate,settings.items_per_feed,options)
                    end)
                end
                local candidate,auth_err=Hub.directFeed(state.hub,feed)
                if not candidate then return nil,auth_err end
                return Parser.fetchFeed(candidate,settings.items_per_feed)
            end,function(articles,err,trace)
                if trace and #traces<2 then traces[#traces+1]=trace end
                if self._closed or self._refresh~=state then return end
                local effective
                -- A killed worker has no outcome, but its planned address is
                -- known. Don't misreport the original public subscription.
                if is_hub then
                    local plan=Hub.plan(state.hub,feed)
                    if plan and plan[1] then
                        effective=plan[1].url
                        state.hub_instances[plan[1].base]=true
                    end
                end
                if not is_hub and origin then state.hub_instances[origin]=true end
                if is_hub and articles then
                    local result=articles
                    for _,a in ipairs(result.attempts or {}) do state.hub_instances[a.base]=true end
                    if result.base then state.hub_instances[result.base]=true end
                    effective=result.url or (result.attempts[1] and result.attempts[1].url) or effective
                    Hub.apply(state.hub,result)
                    if result.base and result.base~=result.origin then
                        state.switched[#state.switched+1]=feed.name.." → "..result.base
                    end
                    articles,err=result.value,result.err
                    if not articles and state.network_limit and Network.connectionReset(err) then
                        -- Private tunnels can reset concurrent TLS requests.
                        -- Reduce only this refresh's concurrency, never skip
                        -- other sources or permanently penalize the host.
                        state.network_limit=1
                    end
                    if not articles and attempt==1 and not result.deferred and Network.retryable(err) then
                        submit()
                        return
                    end
                    if not articles and #result.attempts>0 then
                        local details={}
                        for _,a in ipairs(result.attempts) do details[#details+1]=a.base.."："..a.detail end
                        err=table.concat(details,"；")
                    end
                end
                if not is_hub and not articles and type(err)=="string" and err:match("^HTTP 429") and host then state.limited_hosts[host]=true end
                if not is_hub and not articles and attempt==1 and Network.retryable(err) then
                    submit()
                    return
                end
                local stats=articles and articles._rss_stats
                local added=0
                if articles then
                    local merged=protectedStep("merge feed",function()
                        -- Stamp the original subscription, not the switched RSSHub host.
                        for _,art in ipairs(articles) do SubscriptionIndex.attach(art,feed) end
                        Merge.expire(articles,settings.max_cache_age_days,os.time())
                        local _,count=Merge.feed(self.articles,articles,Cache.loadDismissed(),os.time())
                        added=count or 0
                    end)
                    if merged then
                        state.updated_sources[feed.url]=true
                        state.dirty=state.dirty+1
                        state.new_count=state.new_count+added
                        state.received_count=state.received_count+(stats and stats.received or #articles)
                        state.readable_count=state.readable_count+(stats and stats.readable or #articles)
                    else articles=nil;err="本地合并发生错误" end
                end
                if not articles then
                    state.failed=state.failed+1
                    local detail=require("readrss/data/instance_settings").redact(Network.describeError(err),state.hub.profiles)
                    state.errors[#state.errors+1]=feed.name..": "..detail
                    state.failed_feeds[#state.failed_feeds+1]=feed
                end
                if #state.feed_details<500 then
                    local detail={name=feed.name,ok=articles~=nil,requested=require("readrss/data/instance_settings").redact(effective or Hub.diagnosticURL(state.hub,feed.url),state.hub.profiles),network_trace=table.concat(traces,"\n-- worker retry --\n")}
                    if articles then
                        detail.received=stats and stats.received or #articles
                        detail.readable=stats and stats.readable or #articles
                        detail.added=added
                        detail.cache_status=stats and stats.cache_status
                    else detail.error=require("readrss/data/instance_settings").redact(Network.describeError(err),state.hub.profiles) end
                    state.feed_details[#state.feed_details+1]=detail
                end
                state.done=state.done+1
                local finished=state.done==state.total
                if state.dirty>0 and (state.dirty>=3 or finished or not state.first) then
                    protectedStep("sort",function()sortByDate(self.articles)end)
                    self:_saveRefreshCache(state)
                    state.dirty=0
                    state.first=true
                    if not self._reading then protectedStep("render list",function()self:_applyFilter(true)end) end
                end
                if not self._reading then protectedStep("refresh title",function()self:_updateTitle()end) end
                if finished then
                    protectedStep("prune successful feeds",function()self:_pruneSuccessful(state,settings)end)
                    self._last_refresh=state
                    state.completed_at=os.time()
                    self:_saveRefreshCache(state)
                    local ok,saved=protectedStep("save history",function()return History.append(state)end)
                    state.history_saved=ok and saved or false
                    if Cache.cleanOrphanedImages and not state.cache_save_failed and not self._reading then
                        protectedStep("prune media",function()Cache.cleanOrphanedImages(self.articles,false)end)
                    end
                    state.finalized=true
                    if not self._reading then protectedStep("final progress",function()self:_updateTitle()end) end
                    -- Clear the live state before repainting so a failed widget
                    -- constructor cannot leave the update permanently running.
                    self._refresh=nil
                    protectedStep("restore title",function()self:_updateTitle()end)
                    if not self._reading then
                        protectedStep("render final list",function()
                            if #self.articles==0 and not self.filter_feed then
                                self:_showStatus("暂无文章，请检查订阅源。\n下拉刷新。")
                            else self:_applyFilter(true) end
                        end)
                    end
                    self:_notify(state.cache_save_failed and "更新结束，但缓存保存失败，请查看存储空间。"
                        or (state.failed==0 and ("更新完成 · 新增 "..state.new_count.." 篇")
                        or (state.failed==state.total and "更新失败，请查看刷新结果。"
                        or "更新结束，部分订阅未更新。请查看刷新结果。")))
                end
            end,true)
            end
            if is_hub then hub_jobs[#hub_jobs+1]=submit else submit() end
        end
        if #hub_jobs>0 then
            state.wait_hub_at=os.time()
            Hub.resolve(state,state.hub,function()
                if self._closed or self._refresh~=state then return end
                state.wait_hub_at=nil
                state.hub_ready=true
                local active=state.hub.active
                if active and active~="original" and not state.hub.known[active] and active:match("^https://") then
                    state.network_limit=2
                    state.h3_base=active
                end
                state.hub_instance=state.hub.active=="original" and "原订阅地址" or state.hub.active
                state.hub_selection_reason=state.hub.selection_reason
                state.hub_local_probe=state.hub.local_probe
                state.hub_local_probe_error=state.hub.local_probe_error
                if not self._reading then protectedStep("instance ready",function()self:_updateTitle()end) end
                for _,submit in ipairs(hub_jobs) do submit() end
            end)
            if not state.network_watching and state.wait_hub_at then watchPreparation() end
        end
    end
    local NetworkMgr=require("ui/network/manager")
    if NetworkMgr:isConnected() then launch()
    else
        state.wait_network_at=os.time()
        state.network_watching=true
        watchPreparation()
        NetworkMgr:runWhenOnline(launch)
        UIManager:scheduleIn(30,function()
            if self._refresh==state and not state.launched and not self._closed then
                self:_stopRefresh()
                self:_applyFilter(true)
                self:_notify("网络未连接，已保留缓存。连接 Wi-Fi 后可重新刷新。")
            end
        end)
    end
end

function QuickRSSUI:_cancelThumbs()
    if self._thumb_owner then Worker:cancel(self._thumb_owner) end
    self._thumb_owner=nil
    self._thumb_repaint=nil
    self._thumb_pending={}
    self._thumb_signature=nil
end

function QuickRSSUI:_queueThumbnails(articles, first, last, settings)
    if self._closed or self._reading then return end
    if not settings.thumbnails_enabled then self:_cancelThumbs(); return end
    local ids={}
    for i=first,last do ids[#ids+1]=Merge.key(articles[i]) end
    local signature=table.concat(ids,"\n")
    if self._thumb_signature~=signature then
        self:_cancelThumbs()
        self._thumb_signature=signature
        self._thumb_failed={}
    end
    self._thumb_owner=self._thumb_owner or {}
    self._thumb_pending=self._thumb_pending or {}
    self._thumb_failed=self._thumb_failed or {}
    for i=first,last do
        local a=articles[i]
        local url=a.image_url
        if url and not a.image_path and not self._thumb_pending[url] and not self._thumb_failed[url] then
            local owner=self._thumb_owner
            self._thumb_pending[url]=true
            Worker:submit(owner, 2, 22, function()
                Network.applyCustomDNS(settings)
                return Images.downloadImage(url,a.link)
            end,function(fname)
                if self._closed or self._thumb_owner~=owner then return end
                self._thumb_pending[url]=nil
                if not fname then self._thumb_failed[url]=true end
                for _, art in ipairs(self.articles) do
                    if fname and art.image_url==url then art.image_path=Images.IMAGE_DIR.."/"..fname end
                end
                -- Combine several thumbnail results into a single screen update.
                if not self._thumb_repaint then
                    self._thumb_repaint=owner
                    UIManager:scheduleIn(0.6,function()
                        if self._thumb_repaint~=owner then return end
                        self._thumb_repaint=nil
                        if not self._closed and not self._reading and self._thumb_owner==owner then
                            Cache.saveArticles(self.articles)
                            self:_populateItems()
                        end
                    end)
                end
            end)
        end
    end
end

-- Show a centred status message (used for "Loading…" and error states).
-- Also disables the footer buttons since there are no pages to navigate.
function QuickRSSUI:_showStatus(message)
    self.pages=1
    self.article_list:clear()
    self.article_list:resetLayout()

    -- Use the full list area height so the placeholder is centred in the
    -- available space and the footer remains at the bottom of the screen.
    self.list_spacer.width = 0
    table.insert(self.article_list, CenterContainer:new{
        dimen = Geom:new{
            w = self.item_width,
            h = self.list_h,
        },
        TextBoxWidget:new{
            text      = message,
            face      = Font:getFace("cfont", 18),
            width     = self.item_width - Size.padding.large * 2,
            alignment = "center",
        },
    })

    self.page_label:setText("–")
    self.footer_group:resetLayout()
    self.prev_button:enableDisable(false)
    self.next_button:enableDisable(false)

    self.outer_group:resetLayout()

    UIManager:setDirty(self, function()
        return "ui", self.dimen
    end)
end

-- Fixed fullscreen main menu stays in the native UI stack below children.
function QuickRSSUI:_closeMainMenu()
    local dialog=self._main_menu
    self._main_menu=nil
    if dialog then UIManager:close(dialog) end
end

function QuickRSSUI:_openMenu()
    if self._closed or self._main_menu then return end
    local NativeMenu=require("ui/widget/menu")
    local Nav=require("readrss/ui/nav_menu")
    local dialog,rows
    local function refreshText()
        local refreshing=self._refresh
        return (refreshing and Icons.STOP or Icons.FETCH).."  "..
            (refreshing and ("停止更新 "..refreshLabel(refreshing)) or "刷新新闻")
    end
    local function updateParent()
        if self._main_menu~=dialog or self._closed then return end
        local label=refreshText()
        if rows[1].text~=label then
            rows[1].text=label
            if dialog.switchItemTable then dialog:switchItemTable("ReadRSS",rows) end
        end
    end
    local function refresh()
        if self._refresh then
            self:_closeMainMenu()
            self:_stopRefresh();self:_applyFilter(true);self:_notify("已停止，已加载文章保留")
        elseif self.filter_feed then
            Nav.show("刷新新闻",{
                Nav.row("当前订阅",nil,function()self:_closeMainMenu();UIManager:nextTick(function()self:_refreshCurrent()end)end),
                Nav.row("全部订阅",nil,function()self:_closeMainMenu();UIManager:nextTick(function()self:_fetch()end)end),
            },updateParent)
        else
            self:_closeMainMenu()
            UIManager:nextTick(function()self:_refreshCurrent()end)
        end
    end
    rows={
        Nav.row(refreshText(),nil,refresh),
        Nav.row(Icons.RESULTS.."  刷新结果",nil,function()require("readrss/ui/refresh_history_ui").open(self,updateParent)end),
        Nav.row(Icons.FEEDS.."  订阅管理",nil,function()self:_openFeedList(updateParent)end),
        Nav.row(Icons.SETTINGS.."  设置",nil,function()self:_openSettings(updateParent)end),
        Nav.row(Icons.INFO.."  关于",nil,function()self:_openAbout()end),
    }
    dialog=NativeMenu:new{title="ReadRSS",item_table=rows,covers_fullscreen=true,is_borderless=true,is_popout=false,
        title_bar_fm_style=true,
        onMenuSelect=function(_,item)
            if item.callback then item.callback() end
            return true
        end,
        onCloseWidget=function(widget)
            if self._main_menu==widget then self._main_menu=nil end
            if NativeMenu.onCloseWidget then NativeMenu.onCloseWidget(widget) end
        end}
    self._main_menu=dialog
    UIManager:show(dialog)
end

-- Ask for confirmation, then wipe the article cache and images.
function QuickRSSUI:_clearCache()
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = _("Clear all cached articles and images?"),
        ok_text = _("Clear"),
        ok_callback = function()
            self:_stopRefresh()
            self:_cancelThumbs()
            local ok,saved = pcall(Cache.clearCache)
            if not ok or not saved then self:_notify("清理失败，原缓存已保留。");return end
            self.articles      = saved
            self.filtered      = nil
            self.filter_feed   = nil
            self.filter_unread = false
            self.filter_saved  = false
            self.show_page     = 1
            self:_updateFilterButton()
            if #saved > 0 then
                self:_applyFilter()
            else
                self:_showStatus(_("Cache cleared.\nOpen the menu to fetch."))
            end
        end,
    })
end

-- Remove all read articles from the cache and remember their links so
-- they don't reappear on future fetches.
function QuickRSSUI:_clearReadArticles()
    local read_count = 0
    for _, art in ipairs(self.articles) do
        if art.read and not art.saved then read_count = read_count + 1 end
    end
    if read_count == 0 then
        UIManager:show(InfoMessage:new{
            text = _("No read articles to clear."),
        })
        return
    end

    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = T(_("Clear %1 read article(s)?\nThey won't reappear on future fetches."), read_count),
        ok_text = _("Clear"),
        ok_callback = function()
            -- Add read article links to the dismissed set (skip saved articles)
            self:_stopRefresh()
            self:_cancelThumbs()
            local dismissed = Cache.loadDismissed()
            local kept = {}
            for _, art in ipairs(self.articles) do
                if art.read and not art.saved then
                    dismissed[Merge.key(art)] = true
                else
                    table.insert(kept, art)
                end
            end
            Cache.saveDismissed(dismissed)
            self.articles = kept
            local saved=Cache.saveArticles(self.articles)
            if saved~=false then Cache.cleanOrphanedImages(self.articles) end
            self:_applyFilter()
        end,
    })
end

-- Remove all saved articles from the cache.
function QuickRSSUI:_deleteSavedArticles()
    local saved_count = 0
    for _, art in ipairs(self.articles) do
        if art.saved then saved_count = saved_count + 1 end
    end
    if saved_count == 0 then
        UIManager:show(InfoMessage:new{
            text = _("No saved articles to delete."),
        })
        return
    end

    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = T(_("Delete %1 saved article(s)?"), saved_count),
        ok_text = _("Delete"),
        ok_callback = function()
            self:_stopRefresh()
            self:_cancelThumbs()
            local kept = {}
            for _, art in ipairs(self.articles) do
                if art.saved then
                else
                    table.insert(kept, art)
                end
            end
            self.articles = kept
            local saved=Cache.saveArticles(self.articles)
            if saved~=false then Cache.cleanOrphanedImages(self.articles) end
            self.filter_saved = false
            self:_updateFilterButton()
            self:_applyFilter()
        end,
    })
end

-- Open the settings popup.  When it closes, re-render the feed list so
-- toggling images takes effect immediately without a re-fetch.
function QuickRSSUI:_openSettings(on_close)
    require("readrss/ui/settings").open(self,on_close)
end

function QuickRSSUI:_retryRecord(record,instance_override)
    if self._refresh then self:_notify("当前正在刷新");return end
    if #History.currentFailures(record,Config.getFeeds())==0 then self:_notify("没有需要重新刷新的订阅源");return end
    self:_closeMainMenu()
    UIManager:nextTick(function() self:_fetch(true,nil,record,instance_override) end)
end

function QuickRSSUI:_openCatalog(scan_failed,record)
    if scan_failed and self._refresh then self:_notify("当前正在刷新");return end
    local CatalogUI=require("readrss/ui/catalog_ui")
    local last=record or self._last_refresh or History.load()[1]
    local failed=History.currentFailures(last,Config.getFeeds())
    CatalogUI.open(function() self:_subscriptionsChanged() end,failed,scan_failed)
end

-- Open the feed management popup.
function QuickRSSUI:_openFeedList(on_close)
    require("readrss/ui/subscriptions").open(self,on_close)
end

function QuickRSSUI:_chooseRetryInstance(record,back)
    if self._refresh then self:_notify("当前正在刷新");if back then back()end;return end
    local eligible=Hub.eligible(History.currentFailures(record,Config.getFeeds()))
    if #eligible==0 then self:_notify("没有可切换实例的失败订阅");if back then back()end;return end
    require("readrss/ui/catalog_ui").open(nil,nil,"picker",{
        on_close=back,on_choose=function(base) self:_retryRecord(record,base) end,
        selected=record.hub_instance,
    })
end

-- Show a brief about dialog.
function QuickRSSUI:_openAbout()
    UIManager:show(InfoMessage:new{
        text = "ReadRSS v1.0.7\n"
            .. "by qewer33 · 奔奔优化版\n\n"
            .. "今日新闻、音量键阅读、RSSHub 官方订阅中心。\n"
            .. "订阅文件：koreader/readrss/feeds.opml。\n"
            .. "独立数据目录与内存保护。\n"..Memory.describe(),
    })
end

-- Apply the current feed + unread filters and rebuild the displayed list.
function QuickRSSUI:_applyFilter(keep_page)
    local ix=self:_syncSubscriptions()
    local list = {}
    for _,art in ipairs(self.articles) do
        local active=SubscriptionIndex.active(art,ix,self.filter_feed)
        if Content.readable(art) and (active or (self.filter_saved and not self.filter_feed and art.saved)) then
            art._display_source=SubscriptionIndex.displaySource(art,ix,self.filter_feed)
            list[#list+1]=art
        end
    end
    self:_updateFilterButton()
    if #list==#self.articles then list=self.articles end
    if self.filter_today then
        local today,now={},os.time()
        self._today_day=os.date("%Y-%m-%d",now)
        for _,art in ipairs(list) do
            if Date.isToday(art.date,now) then today[#today+1]=art end
        end
        list=today
    end
    if self.filter_unread then
        local unread = {}
        for _, art in ipairs(list) do
            if not art.read then
                table.insert(unread, art)
            end
        end
        list = unread
    end
    if self.filter_saved then
        local saved = {}
        for _, art in ipairs(list) do
            if art.saved then
                table.insert(saved, art)
            end
        end
        list = saved
    end
    self.filtered = (list ~= self.articles) and list or nil
    if not keep_page then
        self.show_page = 1
    end
    self:_populateItems()
end

-- Open a dialog to pick feed filter and unread toggle.
function QuickRSSUI:_openFilterDialog()
    -- Read the live OPML on every opening, independent of cached news.
    local ix=self:_syncSubscriptions()
    local feed_rows = MenuLabels.feedRows(ix)
    local item=MenuLabels.item
    local dialog
    local function selectFeed(url)
        UIManager:close(dialog)
        self.filter_feed=url
        self:_updateFilterButton()
        self:_applyFilter()
    end
    local buttons = {
        {
            item(Icons.CALENDAR,"今日新闻",function() UIManager:close(dialog);self:_switchView(true) end,self.filter_today),
            item(Icons.NEWS,"全部新闻",function() UIManager:close(dialog);self:_switchView(false) end,not self.filter_today),
        },
        {
            item(Icons.BOOK,"只看未读",function()
                UIManager:close(dialog)
                self.filter_unread=not self.filter_unread
                self:_updateFilterButton()
                self:_applyFilter()
            end,self.filter_unread),
            item(Icons.SAVE,"只看收藏",function()
                UIManager:close(dialog)
                self.filter_saved=not self.filter_saved
                self:_updateFilterButton()
                self:_applyFilter()
            end,self.filter_saved),
        },
        {item(Icons.LIST,"全部订阅源",function() selectFeed(nil) end,self.filter_feed==nil)},
    }
    for _,feed in ipairs(feed_rows) do
        local url=feed.url
        buttons[#buttons+1]={item(Icons.FEEDS,ix.labels[url],function() selectFeed(url) end,self.filter_feed==url)}
    end
    dialog=ButtonDialog:new{
        title=Icons.FILTER.."  筛选新闻",
        title_align="center",width_factor=0.94,
        buttons=buttons,
    }
    UIManager:show(dialog)
end

function QuickRSSUI:_filterLabel()
    return MenuLabels.footer(self:_selectedFeedName(),self.filter_today,self.filter_unread,self.filter_saved,
        self.filter_width or Screen:getWidth(),(Size.padding and Size.padding.button) or PAD,
        TextWidget,Font:getFace("cfont",MenuLabels.FOOTER_SIZE))
end

function QuickRSSUI:_updateFilterButton()
    if not self.filter_button then return end
    local label=self:_filterLabel()
    if label==self._last_filter_label then return end
    self._last_filter_label=label
    self.filter_button:setText(label,self.filter_width)
    -- Same reserved width: keep existing controls alive and only reset layout.
    if self.footer_group then self.footer_group:resetLayout() end
    if self.outer_group then self.outer_group:resetLayout() end
end

-- Long-press context menu for a single article.
function QuickRSSUI:_showArticleMenu(article)
    local ArticleMenu = require("readrss/ui/article_menu")
    ArticleMenu.show(article, self.articles, function()
        self:_applyFilter(true)
    end)
end

-- Rebuild article_list for the current page and request a display refresh.
function QuickRSSUI:_populateItems()
    if self.filter_today and self._today_day~=os.date("%Y-%m-%d") then
        self:_applyFilter()
        return
    end
    local articles = self.filtered or self.articles
    local total    = #articles

    self.pages     = math.max(1, math.ceil(total / self.items_per_page))
    self.show_page = math.min(self.show_page, self.pages)
    if total == 0 then
        self:_cancelThumbs()
        local message=self.filter_today and "今日暂无符合条件的新闻。" or "暂无符合条件的新闻。"
        if self._refresh then
            message="正在更新…"
        elseif self.filter_feed then
            message=message.."\n下拉刷新当前订阅源"
        else
            message=message.."\n下拉刷新新闻"
        end
        self:_showStatus(message)
        return
    end

    -- Clear stale widgets and invalidate the cached layout size
    self.article_list:clear()
    self.article_list:resetLayout()
    if self._page_turn_count and self._page_turn_count%5==0 or Memory.concurrency()==1 then Memory.collect() end

    local start_idx   = (self.show_page - 1) * self.items_per_page + 1
    local end_idx     = math.min(start_idx + self.items_per_page - 1, total)
    local page_count  = end_idx - start_idx + 1
    local sep_h       = Size.line.thin
    local content_h   = page_count * ITEM_HEIGHT
                      + math.max(0, page_count - 1) * sep_h
    local full_h = self.items_per_page*ITEM_HEIGHT + math.max(0,self.items_per_page-1)*sep_h
    local gap = self.items_per_page>1 and math.floor(math.max(0,self.list_h-full_h)/(self.items_per_page-1)) or 0
    local extra_px = math.max(0,self.list_h-content_h-gap*math.max(0,page_count-1))
    self.list_spacer.width = extra_px

    local art_settings = require("readrss/data/config").getArticleSettings()
    if self.safe_thumbnails then
        -- Copy, never mutate/save the user's existing thumbnail preference.
        local copy={}
        for k,v in pairs(art_settings) do copy[k]=v end
        copy.thumbnails_enabled=false
        art_settings=copy
    end
    Diagnostic.stage("rendering list page "..tostring(self.show_page))
    for i = start_idx, end_idx do
        local art=articles[i]
        if not self.safe_thumbnails and art.image_path and (lfs.attributes(art.image_path,"mode")~="file" or not Images.safeFile(art.image_path,4000000)) then art.image_path=nil end
        if art_settings.thumbnails_enabled and art.image_url then
            local cached=Images.getCachedImage(art.image_url)
            if cached then art.image_path=Images.IMAGE_DIR.."/"..cached end
        end
        local item = ArticleItem:new{
            width        = self.item_width,
            height       = ITEM_HEIGHT,
            article      = articles[i],
            art_settings = art_settings,
            thumb_pending = art_settings.thumbnails_enabled and art.image_url and not art.image_path and not self._thumb_failed[art.image_url],
            -- Tap opens the article in the HTML reader.
            callback = function(article)
                if self._reading then return end
                self._reading=true
                self:_cancelThumbs()
                local snapshot={}
                for j, a in ipairs(articles) do snapshot[j]=a end
                article.read=true
                Diagnostic.stage("article tapped; "..Memory.describe())
                Cache.saveArticles(self.articles)
                Diagnostic.stage("article read state saved")
                UIManager:nextTick(function()
                    if self._closed then return end
                    local ok, err=xpcall(function()
                        Diagnostic.stage("reader module loading")
                        local ArticleReader=require("readrss/ui/article_reader")
                        Diagnostic.stage("reader module loaded")
                        local reader=ArticleReader:new{
                            article=article, articles=snapshot, article_index=i,
                            all_articles=self.articles,
                            on_close=function()
                                self._reading=false
                                if self._closed then return end
                                local needs_cleanup=self._deferred_prune~=nil
                                if self._deferred_prune then
                                    self:_pruneSuccessful({updated_sources={}},Config.getArticleSettings())
                                end
                                local saved=Cache.saveArticles(self.articles)
                                if needs_cleanup and saved~=false and Cache.cleanOrphanedImages then Cache.cleanOrphanedImages(self.articles,false) end
                                self:_updateTitle()
                                self:_applyFilter(true)
                            end,
                        }
                        Diagnostic.stage("reader UI show begin")
                        UIManager:show(reader)
                        Diagnostic.stage("reader UI show returned; "..Memory.describe())
                    end,Diagnostic.trace)
                    if not ok then
                        self._reading=false
                        Cache.releaseBody(article)
                        Diagnostic.stage("reader Lua error: "..tostring(err):sub(1,3000))
                        Memory.collect()
                        self:_notify("正文打开失败，已保留缓存。请查看 readrss-startup.log。")
                    end
                end)
            end,
            hold_callback = function(article)
                self:_showArticleMenu(article)
            end,
        }
        table.insert(self.article_list, item)

        -- Dynamic-height separator between rows (omitted after the last item)
        if i < end_idx then
            local pad_top    = math.floor(gap / 2)
            local pad_bottom = gap - pad_top
            if pad_top > 0 then
                table.insert(self.article_list, VerticalSpan:new{ width = pad_top })
            end
            table.insert(self.article_list, LineWidget:new{
                background = require("ffi/blitbuffer").COLOR_LIGHT_GRAY,
                dimen      = Geom:new{ w = self.item_width, h = sep_h },
                style      = "solid",
            })
            if pad_bottom > 0 then
                table.insert(self.article_list, VerticalSpan:new{ width = pad_bottom })
            end
        end
    end

    self:_queueThumbnails(articles,start_idx,end_idx,art_settings)
    Diagnostic.stage("list constructed")

    -- Update footer controls
    self.page_label:setText(T(_("Page %1 of %2"), self.show_page, self.pages))
    self.footer_group:resetLayout()
    self.prev_button:enableDisable(self.show_page > 1)
    self.next_button:enableDisable(self.show_page < self.pages)

    self.outer_group:resetLayout()

    -- Full e-ink flash every 3 page turns to clear ghosting; fast partial
    -- update ("ui") on the others for snappy navigation.
    self._page_turn_count = (self._page_turn_count or 0) + 1
    local refresh_mode = (not self._refresh and self._page_turn_count % 3 == 0) and "full" or "ui"
    UIManager:setDirty(self, function()
        return refresh_mode, self.dimen
    end)
end

function QuickRSSUI:nextPage()
    if self.show_page < self.pages then
        self.show_page = self.show_page + 1
        self:_populateItems()
    end
end

function QuickRSSUI:prevPage()
    if self.show_page > 1 then
        self.show_page = self.show_page - 1
        self:_populateItems()
    end
end

function QuickRSSUI:onSwipe(_, ges_ev)
    if ges_ev.direction == "south" then
        if self._closed or self._reading then self:_clearPull();return false end
        local armed=PullRefresh.swipeArmed(ges_ev,self.list_top,self.list_h,
            self._pull_threshold or 64,self._pull_stage)
        return self:_finishPull(armed)
    end
    self:_clearPull()
    if ges_ev.direction == "west" then
        self:nextPage()
        return true
    elseif ges_ev.direction == "east" then
        self:prevPage()
        return true
    elseif ges_ev.direction == "northeast"
        or ges_ev.direction == "northwest"
        or ges_ev.direction == "southeast"
        or ges_ev.direction == "southwest" then
        UIManager:setDirty(nil, "full", nil, true)
        return false
    end
end

function QuickRSSUI:onNextPage()
    self:nextPage()
    return true
end

function QuickRSSUI:onPrevPage()
    self:prevPage()
    return true
end

function QuickRSSUI:onClose()
    if self._closed then return end
    self._closed = true
    self:_closeMainMenu()
    self:_stopRefresh()
    self:_cancelThumbs()
    protectedStep("close cache",function()
        Merge.expire(self.articles,Config.getArticleSettings().max_cache_age_days,os.time())
        local saved=Cache.saveArticles(self.articles)
        if saved~=false and Cache.cleanOrphanedImages then Cache.cleanOrphanedImages(self.articles,false) end
    end)
    UIManager:close(self)
    if self.free then self:free() end
    self.articles=nil;self.filtered=nil
    if self.on_closed then self.on_closed();self.on_closed=nil end
    Memory.collect()
end

return QuickRSSUI

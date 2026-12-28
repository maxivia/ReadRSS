-- QuickRSS: Article Reader
-- Full-screen HTML article viewer.  Uses ScrollHtmlWidget (KOReader's
-- built-in HTML/CSS engine) so paragraphs, bold, lists, and inline images
-- all render correctly.
--
-- Images referenced by remote URLs are downloaded on first open and cached
-- locally so they persist across sessions.  The resource directory is passed
-- to ScrollHtmlWidget so the engine resolves the local filenames correctly.
--
-- Constructor fields:
--   article  table  { title, content, full_text, … } from Parser

local Blitbuffer       = require("ffi/blitbuffer")
local Button           = require("ui/widget/button")
local Config           = require("readrss/data/config")
local Device           = require("device")
local Event            = require("ui/event")
local FrameContainer   = require("ui/widget/container/framecontainer")
local Geom             = require("ui/geometry")
local GestureRange     = require("ui/gesturerange")
local HorizontalGroup  = require("ui/widget/horizontalgroup")
local HorizontalSpan   = require("ui/widget/horizontalspan")
local Images           = require("readrss/data/images")
local ImageViewer      = require("ui/widget/imageviewer")
local InputContainer   = require("ui/widget/container/inputcontainer")
local LineWidget       = require("ui/widget/linewidget")
local ButtonDialog     = require("ui/widget/buttondialog")
local Font             = require("ui/font")
local Icons            = require("readrss/ui/icons")
local Notification     = require("ui/widget/notification")
local QRMessage        = require("ui/widget/qrmessage")
local ScrollHtmlWidget = require("ui/widget/scrollhtmlwidget")
local Size             = require("ui/size")
local TitleBar         = require("ui/widget/titlebar")
local TextWidget       = require("ui/widget/textwidget")
local TextMeasure      = require("readrss/ui/text_measure")
local Pagination       = require("readrss/ui/pagination")
local Typeset          = require("readrss/ui/typeset")
local TableLayout      = require("readrss/ui/table_layout")
local ImageStatus      = require("readrss/ui/image_status")
local Content          = require("readrss/data/content")
local Translator       = require("ui/translator")
local UIManager        = require("ui/uimanager")
local VerticalGroup    = require("ui/widget/verticalgroup")
local _                = require("readrss/ui/zh")

local Screen    = Device.screen
local IMAGE_DIR = Images.IMAGE_DIR

-- Escape the five XML/HTML special characters.
local function escapeHtml(s)
    local r = (s or "")
        :gsub("&",  "&amp;")
        :gsub("<",  "&lt;")
        :gsub(">",  "&gt;")
        :gsub('"',  "&quot;")
        :gsub("'",  "&#39;")
    return r
end

-- Extract a human-readable date from a raw RSS pubDate or Atom ISO-8601 string.
local function formatDate(raw)
    if not raw or raw == "" then return nil end
    local timestamp = require("readrss/data/date").parse(raw)
    return timestamp and os.date("%Y-%m-%d",timestamp) or raw
end

-- Estimate reading time from plain text (~200 wpm).  Returns "~N min read"
-- or nil when the text is too short to be worth displaying.
local function readingTime(text)
    if not text or text == "" then return nil end
    local words = 0
    for _ in text:gmatch("%S+") do words = words + 1 end
    local mins = math.max(1, math.ceil(words / 200))
    return "约 " .. mins .. " 分钟"
end

-- Remove the first <h1/h2/h3> from html whose plain text matches title.
-- Feeds often include the article title as the first heading in the body,
-- which is redundant now that we inject our own <h1>.
local function stripLeadingTitle(html, title)
    if not title or title == "" then return html end
    local function norm(s)
        return s
            :gsub("<[^>]+>", "")
            :gsub("&amp;", "&"):gsub("&lt;", "<"):gsub("&gt;", ">")
            :gsub("&quot;", '"'):gsub("&#39;", "'"):gsub("&[^;]+;", "")
            :gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    end
    local title_norm = norm(title):lower()
    local result = html:gsub("<[hH][123][^>]*>([%s%S]-)</[hH][123]>",
        function(inner)
            if norm(inner):lower() == title_norm then return "" end
        end, 1)
    return result
end

-- ── CSS ───────────────────────────────────────────────────────────────────────
-- MuPDF does not DPI-scale CSS pt values, so we must scale font-size ourselves
-- via Screen:scaleBySize() to match KOReader's native font sizing.
-- line_spacing is stored as an integer x10 (15 = 1.5).
-- When the user picks a font file we load it via @font-face so MuPDF uses the
-- exact file rather than trying to match a family name.
local function makeCSS(prefs)
    local font_face_rule = ""
    local font_family    = "serif"
    if prefs.font_file and prefs.font_file ~= "" then
        font_face_rule = string.format(
            '@font-face { font-family: "UserFont"; src: url("%s"); }\n',
            prefs.font_file)
        font_family = '"UserFont", serif'
    end
    local scaled_size = Screen:scaleBySize(prefs.font_size)
    local title_size = Screen:scaleBySize(prefs.title_font_size or 26)
    return font_face_rule .. string.format([[
@page { margin: 0; }
body {
    margin: 0;
    font-family: %s;
    font-size: %.1fpt;
    line-height: %.1f;
    text-align: justify;
}
.content             { margin: 0 1em 0 1.5em; padding-top: 0.5em; }
p                    { margin: 0.6em 0; }
.rr-cjk-gap          { font-size: 0.1pt; }
.rr-fixed-gap        { white-space: pre; }
.rr-table, .rr-table-row, .rr-table-field, .rr-table-caption { text-align: left; }
.rr-table            { margin: 0.8em 0; }
.rr-table-row        { border-bottom: 1px solid #999999; margin: 0.4em 0; padding: 0.35em 0; }
.rr-table-field      { margin: 0.16em 0; }
.rr-table-caption, .rr-table-heading { font-weight: bold; }
h1.article-title     { font-size: %.1fpt; line-height: 1.25; }
h1, h2, h3, h4, h5  { font-weight: bold; margin: 0.8em 0 0.3em; }
img                  { min-width: 40%% !important; max-width: 100%% !important; height: auto !important; display: block !important; margin: 0.5em auto !important; }
ol, ul               { margin: 0.5em 0; padding: 0 1.7em; }
li                   { margin: 0.2em 0; }
blockquote           { margin: 0.5em 1em; }
a                    { text-decoration: underline; }
.img-link             { display: block !important; text-align: center !important; text-decoration: none !important; }
.meta                { font-size: 0.85em; margin: 0 0 0.8em; }
hr                   { border: none; border-top: 1px solid #999999; margin: 0.8em 0 1em; }
figure               { text-align: center; margin: 0.5em 0; }
]], font_family, scaled_size, prefs.line_spacing / 10, title_size)
end

-- ─────────────────────────────────────────────────────────────────────────────
local Cache = require("readrss/data/cache")
local Network=require("readrss/data/network")
local Memory = require("readrss/data/memory")
local Diagnostic = require("readrss/data/diagnostic")
local Worker = require("readrss/data/worker")
local Parser = require("readrss/data/parser")
local ArticleReader = InputContainer:extend{
    article       = nil,   -- populated by caller
    articles      = nil,   -- optional: full list for prev/next navigation
    article_index = 0,     -- position of `article` within `articles`
    on_close      = nil,   -- callback when user exits the reader (not on navigate)
}

local function stage(label)
    Diagnostic.stage("reader: "..label.."; "..Memory.describe())
end

function ArticleReader:init()
    stage("constructor begin")
    if Cache.hydrate then self._body_unavailable=not Cache.hydrate(self.article) and self.article._body_ref~=nil end
    stage("body hydrated: html="..#(self.article.content or "").." text="..#(self.article.full_text or "").." unavailable="..tostring(self._body_unavailable))
    local screen_w = Screen:getWidth()
    local screen_h = Screen:getHeight()

    self.key_events = {
        Close = { { "Back" }, doc = "close article reader" },
    }

    -- Swipe left/right to navigate between articles
    local full_range = Geom:new{ x = 0, y = 0, w = screen_w, h = screen_h }
    self.ges_events.Swipe = {
        GestureRange:new{ ges = "swipe", range = full_range },
    }

    -- Text selection gestures (propagated to HtmlBoxWidget)
    self.ges_events.HoldStartText = {
        GestureRange:new{ ges = "hold", range = full_range },
    }
    self.ges_events.HoldPanText = {
        GestureRange:new{ ges = "hold_pan", range = full_range },
    }
    self.ges_events.HoldReleaseText = {
        GestureRange:new{ ges = "hold_release", range = full_range },
        args = function(text)
            self:_showTextMenu(text)
        end,
    }

    self.prefs = Config.getReaderSettings()
    stage("reader preferences loaded; custom font="..tostring(self.prefs.font_file~="" and self.prefs.font_file~=nil))

    local title_bar = TitleBar:new{
        width                  = screen_w,
        title                  = "",
        with_bottom_line       = true,
        bottom_v_padding       = 0,
        left_icon              = "appbar.settings",
        left_icon_tap_callback = function() self:_openReaderSettings() end,
        close_callback         = function() self:onClose() end,
        show_parent            = self,
    }
    local title_h = title_bar:getSize().h
    stage("header ready")

    -- Keep the blank title-bar center tappable to show article actions.
    -- The complete title appears only in the article body.
    -- Icon buttons (~44px each side) consume their own taps, so we only
    -- need to handle taps in the middle region of the title bar.
    local icon_w = Screen:scaleBySize(44)
    self.ges_events.TapTitle = {
        GestureRange:new{
            ges   = "tap",
            range = Geom:new{ x = icon_w, y = 0, w = screen_w - icon_w * 2, h = title_h },
        },
    }

    -- ── Prev / Next navigation footer ─────────────────────────────────────────
    local nav_footer_widget = nil
    local footer_h          = 0

    local prev_art = (self.articles and self.article_index > 1)
        and self.articles[self.article_index - 1] or nil
    local next_art = (self.articles and self.article_index < #self.articles)
        and self.articles[self.article_index + 1] or nil

    -- Always use a fixed-height, one-line two-button footer, with arrows
    -- kept visible even when a Chinese title is much longer than the width.
    local half_w = math.floor(screen_w / 2)
    local face = Font:getFace("smallinfofont", 14)
    local pad = Screen:scaleBySize(6)
    local function fitTitle(title, left, width)
        title=(title or ""):gsub("%s+"," ")
        local prefix,suffix=left and "◀  " or "", left and "" or "  ▶"
        local measure=function(text,face,bold) return TextMeasure.width(TextWidget,text,face,bold) end
        local margin=pad*2+Size.border.button*2+Screen:scaleBySize(4)
        if measure(prefix..title..suffix,face,false)<=width-margin then return prefix..title..suffix end
        local chars,pos={},1
        while pos<=#title do
            local b=title:byte(pos)
            pos=pos+(b<128 and 1 or b<224 and 2 or b<240 and 3 or 4)
            chars[#chars+1]=pos-1
        end
        local lo,hi,best=0,#chars,0
        while lo<=hi do
            local mid=math.floor((lo+hi)/2)
            local candidate=prefix..title:sub(1,chars[mid] or 0).."…"..suffix
            if measure(candidate,face,false)<=width-margin then best=mid;lo=mid+1 else hi=mid-1 end
        end
        return prefix..title:sub(1,chars[best] or 0).."…"..suffix
    end
    local function navButton(art,left,width,idx)
        return Button:new{
            text=art and fitTitle(art.title,left,width) or (left and "◀  上一篇" or "下一篇  ▶"),
            width=width,
            height=Screen:scaleBySize(30),
            padding_h=pad,padding_v=0,margin=0,
            text_font_face="smallinfofont",text_font_size=14,text_font_bold=false,
            avoid_text_truncation=false,enabled=art~=nil,
            callback=function() self:_navigateTo(idx) end,
        }
    end
    nav_footer_widget=VerticalGroup:new{
        align="left",
        LineWidget:new{dimen=Geom:new{w=screen_w,h=Size.line.thin}},
        HorizontalGroup:new{align="center",
            navButton(prev_art,true,half_w,self.article_index-1),
            navButton(next_art,false,screen_w-half_w,self.article_index+1)},
    }
    footer_h=nav_footer_widget:getSize().h
    stage("footer ready")

    stage("HTML generation begin")
    self._image_state="pending"
    self:_buildHtml()
    stage("HTML generated: bytes="..#self.html)
    self.scroll_w = screen_w
    self.scroll_h = screen_h - title_h - footer_h

    -- Build layout: title_bar → scroll → (optional footer).
    -- nav_footer_widget is optional; track scroll_idx so that _applyPrefs can
    -- replace the scroll widget regardless of what precedes it.
    self.layout_group = VerticalGroup:new{ align = "left", title_bar }
    self.scroll_idx = #self.layout_group + 1
    stage("native HTML widget begin")
    table.insert(self.layout_group, ScrollHtmlWidget:new{
        html_body               = self.html,
        css                     = makeCSS(self.prefs),
        width                   = self.scroll_w,
        height                  = self.scroll_h,
        dialog                  = self,
        html_resource_directory = IMAGE_DIR,
        highlight_text_selection = true,
        html_link_tapped_callback = function(link)
            self:_onLinkTapped(link)
        end,
    })
    stage("native HTML widget ready")
    if nav_footer_widget then
        table.insert(self.layout_group, nav_footer_widget)
    end

    self[1] = FrameContainer:new{
        width      = screen_w,
        height     = screen_h,
        padding    = 0,
        margin     = 0,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        self.layout_group,
    }
    stage("constructor ready")
end

function ArticleReader:_buildHtml()
    local article_images_enabled = Config.getArticleSettings().article_images_enabled
    local content_parts = {}
    local remaining_pixels=Memory.articlePixelBudget()
    self._unloaded_images=0
    self._remote_image_links={}
    local banner_name
    local function admit(name)
        local w,h=Images.safeFile(IMAGE_DIR.."/"..name)
        if w and h and w*h<=remaining_pixels then remaining_pixels=remaining_pixels-w*h;return true end
        return false
    end

    -- Banner image rendered inside the HTML content
    if article_images_enabled and self.article.image_url then
        local cover_url=Images.normalizeURL(self.article.image_url,self.article.link)
        local fname = Images.getCachedImage(cover_url)
        if fname and admit(fname) then
            banner_name=fname
            table.insert(content_parts,
                '<a class="img-link" href="readrss-img:' .. fname .. '">'
                .. '<img src="' .. fname .. '" style="width:100%">'
                .. '</a>')
        elseif cover_url then
            local in_body=false
            for _,url in ipairs(Images.urls(self.article.content,self.article.link)) do
                if url==cover_url then in_body=true;break end
            end
            if not in_body then
                self._unloaded_images=self._unloaded_images+1
                self._remote_image_links[self._unloaded_images]=cover_url
                table.insert(content_parts,'<p><a href="readrss-load-img:'..self._unloaded_images..'">'..ImageStatus.label(self._image_state)..'</a></p>')
            end
        end
    end

    -- Title as H1
    table.insert(content_parts,
        '<h1 class="article-title">' .. escapeHtml(self.article.title) .. '</h1>')

    -- Meta line: "Source · Date · reading time" (omit empty parts)
    local meta_parts = {}
    if (self.article._display_source or self.article.source) and (self.article._display_source or self.article.source) ~= "" then
        table.insert(meta_parts, escapeHtml((self.article._display_source or self.article.source)))
    end
    local fmt_date = formatDate(self.article.date)
    if fmt_date then
        table.insert(meta_parts, escapeHtml(fmt_date))
    end
    local rt = readingTime(self.article.full_text)
    if rt then
        table.insert(meta_parts, rt)
    end
    if #meta_parts > 0 then
        table.insert(content_parts,
            '<p class="meta">' .. table.concat(meta_parts, " &middot; ") .. '</p>')
    end

    table.insert(content_parts, '<hr>')

    -- ── Body content ──────────────────────────────────────────────────────────
    -- Use raw HTML content; fall back to wrapping full_text if content is empty.
    local body = self.article.content or ""
    if body == "" then
        if self._body_unavailable then
            body="<p>当前内存不足或正文缓存不可读；原缓存未删除，可稍后重试。</p><p>"..escapeHtml(self.article.snippet or "").."</p>"
        else
            body = "<p>" .. (self.article.full_text or _("No content available.")) .. "</p>"
        end
    end

    -- Remove any leading heading that duplicates the article title (we already
    -- render it as <h1> in the header above).
    body = stripLeadingTitle(body, self.article.title)
    body = Content.cleanHtml(body)

    -- Helper: escape Lua pattern special chars (used for URL/filename matching).
    local function escPat(s)
        return s:gsub("([%(%)%.%%%+%-%*%?%[%^%$])", "%%%1")
    end
    -- Helper: remove <img> tags whose src starts with base_url.
    -- Always uses prefix matching so query strings / variant suffixes are accepted.
    -- max: maximum replacements (nil = unlimited).
    local function stripImgByBase(html, base_url, max)
        local ep = escPat(base_url)
        local r, n = html:gsub('<[Ii][Mm][Gg][^>]*[Ss][Rr][Cc]%s*=%s*"' .. ep .. '[^"]*"[^>]*/?>', "", max)
        if n > 0 then return r end
        r = html:gsub("<[Ii][Mm][Gg][^>]*[Ss][Rr][Cc]%s*=%s*'" .. ep .. "[^']*'[^>]*/?>", "", max)
        return r
    end

    if article_images_enabled then
        -- Pass 1 (pre-localization): remove all size variants of the banner image.
        -- Derives a URL stem by stripping the CDN dimension suffix ("-NNNxNNN") and
        -- file extension so variants like "squeak3-640x427.jpg" and
        -- "squeak3-1152x648.jpg" are both caught by the same prefix.
        if self.article.image_url and banner_name then
            local base = self.article.image_url:match("^([^?#]+)") or self.article.image_url
            -- Try stripping "-NNNxNNN.ext" (e.g. Ars Technica CDN) first;
            -- fall back to just stripping ".ext" (e.g. Hackaday "?w=800" style).
            local stem = base:match("^(.-)%-%d+x%d+%.[^./]+$")
                         or base:match("^(.+)%.[^./]+$")
            if stem and stem ~= "" then base = stem end
            body = stripImgByBase(body, base)  -- no limit: removes all size variants
        end

        -- Strip explicit width/height/style attrs so CSS max-width takes effect,
        -- then download remote images and rewrite src to local filenames.
        body = Images.localizeImages(Images.constrainImages(body), true,self.article.link)
        -- Remove the already-rendered banner before charging its duplicate
        -- to the inline pixel budget (otherwise a deferred placeholder could
        -- also survive the old after-admission duplicate check).
        if banner_name then body=stripImgByBase(body,banner_name,1) end
        -- Only cache-local image filenames reach the rendering engine.
        body=body:gsub("<[Ii][Mm][Gg]%s[^>]*>",function(tag)
            local src=tag:match('%s[Ss][Rr][Cc]%s*=%s*"([^"]+)"')
                or tag:match("%s[Ss][Rr][Cc]%s*=%s*'([^']+)'")
            if src and src:match("^%x+%.%a+$") then
                if admit(src) then return tag end
                if Images.safeFile(IMAGE_DIR.."/"..src) then
                    return '<p><a href="readrss-img:'..src..'">'..ImageStatus.label("cached")..'</a></p>'
                end
                if self.article.image_url and Images.cacheNames(self.article.image_url)[src] then
                    self._unloaded_images=self._unloaded_images+1
                    self._remote_image_links[self._unloaded_images]=self.article.image_url
                    return '<p><a href="readrss-load-img:'..self._unloaded_images..'">'..ImageStatus.label(self._image_state)..'</a></p>'
                end
                return '<p>图片缓存缺失、过大或格式不支持。</p>' 
            end
            if src and src:match("^https?://") then
                self._unloaded_images=self._unloaded_images+1
                self._remote_image_links[self._unloaded_images]=Images.normalizeURL(src,self.article.link) or src
                return '<p><a href="readrss-load-img:'..self._unloaded_images..'">'..ImageStatus.label(self._image_state)..'</a></p>'
            end
            return ""
        end)

        -- Wrap <img> tags in tappable links for full-screen preview.
        body = body:gsub('(<img[^>]*src%s*=%s*")([^"]+)("[^>]*/?>)',
            function(pre, src, post)
                return '<a class="img-link" href="readrss-img:' .. src .. '">'
                    .. pre .. src .. post .. '</a>'
            end)
    else
        -- Images disabled: strip all <img> tags (and stray </img> closers)
        -- so they don't show as broken placeholders.
        body = body:gsub("<[Ii][Mm][Gg][^>]*/?>", "")
        body = body:gsub("</[Ii][Mm][Gg]%s*>", "")
    end

    body=Content.cleanHtml(body)
    body=Typeset.justify(body)
    body=TableLayout.reflow(body)
    self.html = '<div class="content">\n'
        .. table.concat(content_parts, "\n") .. "\n"
        .. body
        .. "\n</div>"
end

function ArticleReader:_openReaderSettings()
    local ReaderSettingsUI = require("readrss/ui/reader_settings")
    UIManager:show(ReaderSettingsUI:new{
        on_change = function(prefs)
            self:_applyPrefs(prefs)
        end,
    })
end

function ArticleReader:onTapTitle()
    local ArticleMenu = require("readrss/ui/article_menu")
    ArticleMenu.show(self.article, self.all_articles or self.articles, function()
        -- If the article was deleted, close the reader
        local found = false
        if self.all_articles or self.articles then
            for _, a in ipairs(self.all_articles or self.articles) do
                if a == self.article then found = true; break end
            end
        end
        if not found then
            self:onClose()
        end
    end,function() self:_loadAssets(true) end)
    return true
end

function ArticleReader:_applyPrefs(prefs)
    if self._reader_closed or not self.layout_group then return end
    stage("reflow begin")
    self.prefs = prefs
    local old=self.layout_group[self.scroll_idx]
    local ratio=Pagination.ratio(old)
    -- Release the previous MuPDF document/BlitBuffers before allocating a
    -- replacement. Do not have two complete HTML readers alive at once.
    if old and old.free then old:free() end
    self.layout_group[self.scroll_idx]=nil
    Memory.collect()
    stage("old HTML widget released")
    local function create(html)
        return ScrollHtmlWidget:new{
        html_body               = html,
        css                     = makeCSS(prefs),
        width                   = self.scroll_w,
        height                  = self.scroll_h,
        dialog                  = self,
        html_resource_directory = IMAGE_DIR,
        highlight_text_selection = true,
        html_link_tapped_callback = function(link)
            self:_onLinkTapped(link)
        end,
        }
    end
    local ok,replacement=xpcall(function() return create(self.html) end,Diagnostic.trace)
    if not ok then
        Diagnostic.stage("reader reflow error: "..tostring(replacement):sub(1,3000))
        Memory.collect()
        ok,replacement=xpcall(function()return create(self.html:gsub("<[Ii][Mm][Gg][^>]*>",""))end,Diagnostic.trace)
        if not ok then
            Diagnostic.stage("reader fallback reflow failed")
            self:onClose()
            UIManager:show(Notification:new{text="正文重新排版失败，已返回列表；原正文保留。"})
            return
        end
    end
    stage("reflow native widget ready")
    self.layout_group[self.scroll_idx]=replacement
    self.layout_group:resetLayout()
    local current=self.layout_group[self.scroll_idx]
    if ratio>0 and current.scrollToRatio then pcall(current.scrollToRatio,current,ratio) end
    UIManager:setDirty(self, function() return "full", self.dimen end)
end

function ArticleReader:_onLinkTapped(link)
    if not link or not link.uri then return end
    local remote_id=link.uri:match("^readrss%-load%-img:(%d+)$")
    if remote_id and self._remote_image_links and self._remote_image_links[tonumber(remote_id)] then
        local settings=Config.getArticleSettings()
        if not settings.article_images_enabled then return end
        if self._image_state=="loading" or self._image_state=="pending" then
            UIManager:show(Notification:new{text="加载图片中…"})
        else
            self:_loadAssets(false,true,self._remote_image_links[tonumber(remote_id)])
        end
        return
    end

    local img_file = link.uri:match("^readrss%-img:(.+)$")
    if img_file and img_file:match("^%x+%.%a+$") then
        local path = IMAGE_DIR .. "/" .. img_file
        if not Images.safeFile(path) then
            UIManager:show(Notification:new{text="图片过大或当前可用内存不足，暂不打开。"})
            return
        end
        Memory.collect()
        UIManager:show(ImageViewer:new{
            file           = path,
            fullscreen     = true,
            with_title_bar = false,
        })
        return
    end

    if link.uri:match("^https?://") then
        self:_showLinkMenu(link.uri)
    end
end

function ArticleReader:_showLinkMenu(url)
    local dialog
    dialog = ButtonDialog:new{
        title = url,
        title_face = Font:getFace("cfont", 14),
        buttons = {
            {{ text = Icons.COPY .. "  " .. _("Copy Link"), callback = function()
                UIManager:close(dialog)
                Device.input.setClipboardText(url)
                UIManager:show(Notification:new{
                    text = _("Link copied to clipboard"),
                })
            end }},
            {{ text = Icons.INFO .. "  " .. _("Show QR Code"), callback = function()
                UIManager:close(dialog)
                UIManager:show(QRMessage:new{
                    text   = url,
                    width  = Screen:getWidth(),
                    height = Screen:getHeight(),
                })
            end }},
        },
    }
    UIManager:show(dialog)
end

function ArticleReader:_showTextMenu(text)
    if not text or text == "" then return end
    local dialog
    -- Truncate display title to keep the dialog tidy
    local display = text
    if #display > 80 then
        display = display:sub(1, 77) .. "…"
    end
    dialog = ButtonDialog:new{
        title = display,
        title_face = Font:getFace("cfont", 14),
        buttons = {
            {
                { text = Icons.COPY .. "  " .. _("Copy"), callback = function()
                    UIManager:close(dialog)
                    Device.input.setClipboardText(text)
                    UIManager:show(Notification:new{
                        text = _("Copied to clipboard"),
                    })
                end },
                { text = Icons.DICT .. "  " .. _("Dictionary"), callback = function()
                    UIManager:close(dialog)
                    self:_lookupText(text)
                end },
            },
            {
                { text = Icons.TRANSLATE .. "  " .. _("Translate"), callback = function()
                    UIManager:close(dialog)
                    Translator:showTranslation(text)
                end },
                { text = Icons.QRCODE .. "  " .. _("QR Code"), callback = function()
                    UIManager:close(dialog)
                    UIManager:show(QRMessage:new{
                        text   = text,
                        width  = Screen:getWidth(),
                        height = Screen:getHeight(),
                    })
                end },
            },
        },
    }
    UIManager:show(dialog)
end

-- Dispatch dictionary lookup to the active FileManager or ReaderUI instance.
function ArticleReader:_lookupText(text)
    local FileManager = require("apps/filemanager/filemanager")
    local ReaderUI = require("apps/reader/readerui")
    local ui = ReaderUI.instance or FileManager.instance
    if ui then
        ui:handleEvent(Event:new("LookupWord", text))
    else
        UIManager:show(Notification:new{
            text = _("No dictionary available"),
        })
    end
end

function ArticleReader:onClose()
    if self._reader_closed then return end
    self._reader_closed=true
    self._asset_generation=(self._asset_generation or 0)+1
    self._asset_busy=nil
    Worker:cancel(self)
    UIManager:close(self)
    if self.free then self:free() end
    self.html=nil
    if Cache.releaseBody then Cache.releaseBody(self.article) end
    Memory.collect()
    -- Full e-ink flash so the feed list underneath redraws without ghosting.
    UIManager:setDirty(nil, "full")
    if not self._navigating and self.on_close then
        self.on_close()
    end
end

-- Trigger a full e-ink flash on first display to clear ghosting.
function ArticleReader:onShow()
    if self._reader_closed then return end
    stage("onShow begin")
    UIManager:setDirty(self,function() return "full",self.dimen end)
    if self._load_started then return end
    self._load_started=true
    self:_loadAssets(false)
    stage("onShow complete")
end

function ArticleReader:_updateImageState(state,force_reflow)
    local prior=self._image_state
    self._image_state=state
    if force_reflow or (self._unloaded_images or 0)>0 and ImageStatus.label(prior)~=ImageStatus.label(state) then
        if self.layout_group and not self._reader_closed then
            stage("asset reflow begin")
            self:_buildHtml()
            self:_applyPrefs(self.prefs)
            stage("asset reflow complete")
        end
    end
end

function ArticleReader:_loadAssets(force,images_only,target_url)
    if self._reader_closed then return end
    if self._asset_busy and (not force or self._asset_busy=="manual") then
        if force or images_only then UIManager:show(Notification:new{text="正在加载，请稍候"}) end
        return
    end
    if self._body_unavailable then
        self._image_state="failed"
        if force or images_only then UIManager:show(Notification:new{text="请退出并在内存充足时重新打开，避免覆盖未读取的原正文。"}) end
        return
    end
    local settings=Config.getArticleSettings()
    if images_only then
        -- Copy preferences so the image retry cannot alter saved settings
        -- or unexpectedly trigger a full-text extraction.
        local copy={}
        for k,v in pairs(settings) do copy[k]=v end
        settings=copy;settings.fulltext_enabled=false
    end
    stage("assets requested; images="..tostring(settings.article_images_enabled).." fulltext="..tostring(settings.fulltext_enabled))
    if not force and not settings.fulltext_enabled and not settings.article_images_enabled then return end
    local NetworkMgr=require("ui/network/manager")
    if not NetworkMgr:isConnected() then
        self:_updateImageState("offline")
        if force or images_only then UIManager:show(Notification:new{text="请连接 Wi-Fi 后再加载"}) end
        return
    end
    if force then Worker:cancel(self); UIManager:show(Notification:new{text="后台尝试获取全文…"}) end
    self._asset_generation=(self._asset_generation or 0)+1
    local generation=self._asset_generation
    self._asset_busy=force and "manual" or (images_only and "images" or "auto")
    if settings.article_images_enabled then self:_updateImageState("loading") end
    if self._reader_closed then return end
    local article=self.article
    local input={}
    for k,v in pairs(article) do input[k]=v end
    local original_content,original_text,original_image=article.content,article.full_text,article.image_url
    local function active()
        return not self._reader_closed and self._asset_generation==generation
    end
    local function persist()
        local ok,saved=pcall(Cache.saveArticles,self.all_articles or self.articles or {article})
        if not ok or saved==false then Diagnostic.stage("asset cache save failed") end
    end
    -- Full-text and each image are independent network tasks. A slow or
    -- failing image cannot discard other downloads or the enriched body.
    local function loadImages()
        if not active() then return end
        if not settings.article_images_enabled then
            self._asset_busy=nil;self:_updateImageState("finished");return
        end
        local urls=target_url and {target_url} or Images.urls(article.content,article.link,article.image_url)
        local missing={}
        for _,url in ipairs(urls) do
            local cached=Images.getCachedImage(url)
            if not cached then missing[#missing+1]=url
            elseif Images.normalizeURL(article.image_url,article.link)==url then article.image_path=IMAGE_DIR.."/"..cached end
        end
        local i,changed,failed=1,0,false
        local function nextImage()
            if not active() then return end
            local url=missing[i]
            if not url then
                self._asset_busy=nil
                self:_updateImageState(failed and "failed" or "finished",changed>0)
                if changed>0 then persist() end
                return
            end
            Worker:submit(self,3,22,function()
                Network.applyCustomDNS(settings)
                return Images.downloadImage(url,article.link)
            end,function(fname,err)
                if not active() then return end
                if fname then
                    if Images.normalizeURL(article.image_url,article.link)==url then article.image_path=IMAGE_DIR.."/"..fname end
                    changed=changed+1
                    -- Coalesce native HTML rebuilds: first successful image,
                    -- then every three, and at the end.
                    if i<#missing and (changed==1 or changed%3==0) then self:_updateImageState("loading",true) end
                elseif err then failed=true end
                i=i+1
                nextImage()
            end)
        end
        nextImage()
    end
    if not force and not settings.fulltext_enabled then loadImages();return end
    stage("asset worker queued")
    Worker:submit(self,3,45,function()
        Network.applyCustomDNS(settings)
        return Parser.enrichArticle(input,settings,force)
    end,function(a)
        if not active() then return end
        stage("asset worker returned; result="..tostring(a~=nil))
        if force then UIManager:show(Notification:new{text=a and a._qr_enriched and "已获取更完整的正文" or "未获取到更完整的正文，保留原内容"}) end
        if a then
            local same_body=article.content==original_content and article.full_text==original_text
            local body_changed=same_body and (a.content~=article.content or a.full_text~=article.full_text)
            local same_image=article.image_url==original_image
            if body_changed then article._body_dirty=true;self._body_unavailable=false end
            for _,field in ipairs({"content","full_text","snippet","image_url","_qr_enriched"}) do
                local body=field~="image_url"
                if a[field]~=nil and (body and same_body or not body and same_image) then article[field]=a[field] end
            end
            article.image_url=Images.normalizeURL(article.image_url,article.link) or Images.urls(article.content,article.link)[1]
            if body_changed then persist();self:_updateImageState("loading",true) end
        end
        loadImages()
    end)
end

-- KOReader's Android key map translates volume up/down to LPgBack/LPgFwd.
-- Scroll the current article first; switch articles only at a confirmed
-- page boundary. Consume the event so the child cannot also turn a page.
function ArticleReader:_turnPage(direction)
    if self._reader_closed then return end
    local scroll=self.layout_group and self.layout_group[self.scroll_idx]
    local result,err=Pagination.turn(scroll,direction)
    if result=="boundary" then
        self:_navigateTo(self.article_index+direction,direction<0)
    elseif err then
        Diagnostic.stage("reader page turn error: "..tostring(err):sub(1,500))
    end
end
function ArticleReader:handleEvent(event)
    if event and event.handler=="onKeyPress" and event.args then
        local key=event.args[1]
        if key and key.match then
            if key:match({"LPgBack"}) or key:match({"RPgBack"}) then
                self:_turnPage(-1);return true
            elseif key:match({"LPgFwd"}) or key:match({"RPgFwd"}) then
                self:_turnPage(1);return true
            end
        end
    end
    return InputContainer.handleEvent(self,event)
end

function ArticleReader:onSwipe(_, ges_ev)
    if ges_ev.direction == "west" then
        self:_navigateTo(self.article_index + 1)
        return true
    elseif ges_ev.direction == "east" then
        self:_navigateTo(self.article_index - 1)
        return true
    elseif ges_ev.direction == "northeast"
        or ges_ev.direction == "northwest"
        or ges_ev.direction == "southeast"
        or ges_ev.direction == "southwest" then
        UIManager:setDirty(nil, "full", nil, true)
        return false
    end
end

-- Close the current reader and open the article at new_idx in the list.
function ArticleReader:_navigateTo(new_idx, start_at_end)
    if self._reader_closed or not self.articles
    or new_idx < 1 or new_idx > #self.articles then
        return
    end
    local target = self.articles[new_idx]
    target.read = true
    Cache.saveArticles(self.all_articles or self.articles)
    self._navigating = true  -- suppress on_close callback
    self._reader_closed=true
    Worker:cancel(self)
    UIManager:close(self)
    if self.free then self:free() end
    self.html=nil
    if Cache.releaseBody then Cache.releaseBody(self.article) end
    Memory.collect()
    local ok,reader=xpcall(function()
        local next_reader=ArticleReader:new{
            article       = target,
            articles      = self.articles,
            article_index = new_idx,
            on_close      = self.on_close,
            all_articles  = self.all_articles,
        }
        UIManager:show(next_reader)
        return next_reader
    end,Diagnostic.trace)
    if not ok then
        Diagnostic.stage("reader navigation construction failed")
        if Cache.releaseBody then Cache.releaseBody(target) end
        Memory.collect()
        if self.on_close then self.on_close() end
        UIManager:show(Notification:new{text="切换正文失败，已返回列表；原正文保留。"})
        return
    end
    if start_at_end then
        local scroll=reader.layout_group and reader.layout_group[reader.scroll_idx]
        local ok,err=Pagination.toEnd(scroll)
        if not ok and err then Diagnostic.stage("reader previous end error: "..tostring(err):sub(1,500)) end
    end
end

return ArticleReader

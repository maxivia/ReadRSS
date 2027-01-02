-- QuickRSS: RSS/Atom parser and background-only network helpers.
-- fetchFeed() fetches one subscription; enrichArticle() requests full text
-- only for an opened article. All network calls belong to worker.lua.
local logger     = require("logger")
local util       = require("util")

local Parser = {}
local Content = require("readrss/data/content")

-- ── _fetchRaw ─────────────────────────────────────────────────────────────────
-- Synchronous HTTP or HTTPS GET. Returns (body_string, nil) on success or
-- (nil, error_string) on failure.  Must be called from within a
-- NetworkMgr:runWhenOnline() closure.

local Network = require("readrss/data/network")
local function _fetchRaw(url)
    return Network.get(url)
end

local function snippetText(plain)
    local s=(plain or ""):gsub("\n+", " ")
    local pos, chars=1,0
    while pos<=#s and chars<300 do
        local b=s:byte(pos)
        if b<128 then pos=pos+1
        elseif b<224 then pos=pos+2
        elseif b<240 then pos=pos+3
        else pos=pos+4 end
        chars=chars+1
    end
    return s:sub(1,pos-1)
end
-- ── Full-text helpers ─────────────────────────────────────────────────────────

-- Strip HTML tags and return the length of the remaining plain text.
local function _plainLength(html)
    if not html or html == "" then return 0 end
    local plain = html:gsub("<[^>]+>", ""):gsub("%s+", " ")
    return #(plain:match("^%s*(.-)%s*$") or "")
end

-- Return true when the HTML looks like a truncated summary – i.e. it ends with
-- a "Read full article / Read more / Continue reading" style link, which
-- publishers like Ars Technica inject to drive traffic back to their site.
local TRUNCATION_PATTERNS = {
    "read full article",
    "read the full article",
    "read more",
    "continue reading",
    "full story",
    "see full article",
}
local function _isTruncated(html)
    if not html or html == "" then return false end
    local lower = html:lower()
    for _, pat in ipairs(TRUNCATION_PATTERNS) do
        if lower:find(pat, 1, true) then return true end
    end
    return false
end

-- Extract a tag's inner content from an XML/HTML block.
-- Handles both CDATA-wrapped and plain text values.
-- Uses [%s%S] so the lazy match crosses newlines.
local function _extractXmlTag(block, tag)
    local value = block:match("<" .. tag .. "[^>]*>([%s%S]-)</" .. tag .. ">")
    if not value then return nil end
    value = value:match("^%s*(.-)%s*$")
    local cdata = value:match("^<!%[CDATA%[([%s%S]*)%]%]>$")
    return cdata or value
end

-- Remove unsafe HTML: block-level dangerous tags (script, iframe, …) and
-- inline event handlers / javascript: URLs.
local function _sanitizeHtml(html)
    if type(html) ~= "string" or html == "" then return html end
    for _, tag in ipairs({"script", "style", "iframe", "object", "embed", "noscript"}) do
        -- [%s%S]- crosses newlines inside block-tag content
        html = html:gsub("<" .. tag .. "[^>]*>[%s%S]-</" .. tag .. ">", "")
        html = html:gsub("<" .. tag .. "[^>]*/>", "")
    end
    -- Event handler attributes (onclick=, onload=, …)
    html = html:gsub("%s+on[%w_%-]+%s*=%s*\"[^\"]*\"", "")
    html = html:gsub("%s+on[%w_%-]+%s*=%s*'[^']*'", "")
    -- Neutralise javascript: href/src values
    html = html:gsub("(href%s*=%s*\")javascript:[^\"]*\"", "%1\"")
    html = html:gsub("(href%s*=%s*')javascript:[^']*'",    "%1'")
    html = html:gsub("(src%s*=%s*\")javascript:[^\"]*\"",  "%1\"")
    html = html:gsub("(src%s*=%s*')javascript:[^']*'",     "%1'")
    return html
end

-- ── Text helpers ─────────────────────────────────────────────────────────────

-- Encode a Unicode code point as a UTF-8 string.
local function utf8char(cp)
    if cp < 0x80 then
        return string.char(cp)
    elseif cp < 0x800 then
        return string.char(
            0xC0 + math.floor(cp / 0x40),
            0x80 + cp % 0x40)
    elseif cp < 0x10000 then
        return string.char(
            0xE0 + math.floor(cp / 0x1000),
            0x80 + math.floor(cp / 0x40) % 0x40,
            0x80 + cp % 0x40)
    elseif cp < 0x110000 then
        return string.char(
            0xF0 + math.floor(cp / 0x40000),
            0x80 + math.floor(cp / 0x1000) % 0x40,
            0x80 + math.floor(cp / 0x40) % 0x40,
            0x80 + cp % 0x40)
    end
    return ""
end

-- Decode HTML/XML numeric and named character entities.
local function decodeEntities(s)
    if not s or s == "" then return s end
    s = s:gsub("&#(%d+);", function(n)
        local cp = tonumber(n)
        return cp and cp >= 32 and utf8char(cp) or ""
    end)
    s = s:gsub("&#[xX](%x+);", function(h)
        local cp = tonumber(h, 16)
        return cp and cp >= 32 and utf8char(cp) or ""
    end)
    s = s:gsub("&nbsp;",  " ")
    s = s:gsub("&lt;",    "<")
    s = s:gsub("&gt;",    ">")
    s = s:gsub("&quot;",  '"')
    s = s:gsub("&apos;",  "'")
    s = s:gsub("&amp;",   "&")  -- must be last to avoid double-decoding
    return s
end

-- Convert HTML to plain text while preserving paragraph structure.
-- Block-level elements become blank lines; <br> becomes a single newline;
-- <li> items get a bullet prefix.  All remaining tags are stripped and
-- common HTML entities are decoded.
local function htmlToText(s)
    if not s or s == "" then return "" end
    -- Block-level elements → paragraph breaks
    s = s:gsub("<[hH][1-6][^>]*>",    "\n\n")   -- heading open
    s = s:gsub("</[hH][1-6]>",        "\n\n")   -- heading close
    s = s:gsub("<[pP][^>]*>",         "\n\n")   -- <p>
    s = s:gsub("</[pP]>",             "\n\n")   -- </p>
    s = s:gsub("<[dD][iI][vV][^>]*>", "\n\n")   -- <div>
    s = s:gsub("<[bB][rR]%s*/?>",     "\n")     -- <br> / <br/>
    s = s:gsub("<[lL][iI][^>]*>",     "\n\x95 ") -- <li>  (\x95 = bullet)
    -- Strip all remaining tags
    s = s:gsub("<[^>]+>", "")
    -- Decode HTML entities (numeric, hex, and named)
    s = decodeEntities(s)
    -- Normalise whitespace while preserving paragraph breaks
    s = s:gsub("[ \t\r]+", " ")    -- collapse horizontal whitespace
    s = s:gsub(" *\n *",    "\n")  -- trim spaces around newlines
    s = s:gsub("\n\n\n+",   "\n\n") -- at most one blank line between paragraphs
    s = s:match("^%s*(.-)%s*$")    -- trim leading/trailing whitespace
    return s
end

-- Fetch the full-text HTML for a single article URL via the FiveFilters API.
-- FiveFilters returns a minimal RSS feed; we extract the first <item>'s
-- <description> as the full-text HTML.
-- Returns sanitized HTML, or nil on any failure (keeps original content).
local function _fetchFullText(article_url, base_url)
    if not article_url or article_url == "" then return nil end
    local encoded = util.urlEncode(article_url)
    if not encoded or encoded == "" then return nil end

    local ff_url = (base_url or "https://ftr.fivefilters.net/makefulltextfeed.php")
        .. "?step=3&fulltext=1&url=" .. encoded
        .. "&max=3&links=preserve&exc=1&submit=Create+Feed"

    local body, err = _fetchRaw(ff_url)
    if not body then
        logger.warn("QuickRSS FiveFilters fetch failed:", err)
        return nil
    end
    if body:find("URL blocked", 1, true) then
        logger.warn("QuickRSS FiveFilters URL blocked:", article_url)
        return nil
    end

    local item_block = body:match("<item[^>]*>([%s%S]-)</item>")
    if not item_block then return nil end

    local desc = _extractXmlTag(item_block, "description")
    if not desc or desc == "" then return nil end

    -- XML-entity-decode the HTML payload when it isn't CDATA-wrapped
    desc = desc:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&amp;", "&")

    -- FiveFilters' own "unable to retrieve" placeholder
    if desc:lower():find("[unable to retrieve full-text content]", 1, true) then
        return nil
    end

    -- Remove the FiveFilters adblock-test footer paragraph
    desc = desc:gsub(
        "%s*<p>%s*<strong>%s*<a%s+href=\"https://blockads%.fivefilters%.org\">Adblock%s+test</a>"
        .. "%s*</strong>%s*<a%s+href=\"https://blockads%.fivefilters%.org/acceptable%.html\">"
        .. "%(Why%?%)</a>%s*</p>%s*",
        ""
    )

    desc = _sanitizeHtml(desc)
    if _plainLength(desc) < 100 then return nil end
    return desc
end

-- These functions do network work only in the background worker.
local function authenticatedOptions(feed,url,options)
    local opts=options or Network.feedOptions()
    if not feed.authenticated then return opts end
    -- Do not follow a redirect with a secret-bearing request, even to the
    -- same host: a route-specific code cannot safely sign another path.
    local out={}
    for k,v in pairs(opts) do out[k]=v end
    out.no_redirect=true
    return out
end
function Parser.fetchFeed(feed, limit, options)
    local url=feed.url:match("^https?://") and feed.url or ("https://"..feed.url)
    local raw, err, headers
    raw,err,headers=Network.get(url,authenticatedOptions(feed,url,options))
    if not raw then return nil,err end
    local result, parse_err=Parser.parse(raw)
    if not result then return nil,parse_err end
    local articles=result.articles
    local readable=#articles
    while limit and #articles>limit do table.remove(articles) end
    local cache_status
    for k,v in pairs(headers or {}) do
        if type(k)=="string" and k:lower()=="rsshub-cache-status" and type(v)=="string" then
            local status=v:upper()
            if status=="HIT" or status=="MISS" then cache_status=status end
        end
    end
    -- Compact diagnostics only; ipairs/# still refer solely to articles.
    articles._rss_stats={received=result.raw_count or readable,readable=readable,retained=#articles,cache_status=cache_status}
    for _, a in ipairs(articles) do a.source=feed.name end
    return articles
end

-- Probe only feed structure and item count in a bounded subprocess. No
-- article normalization, images, full-text retrieval, or cache mutation.
function Parser.probeFeed(feed, options)
    local url=feed.url:match("^https?://") and feed.url or ("https://"..feed.url)
    local raw,err=Network.get(url,authenticatedOptions(feed,url,options))
    if not raw then return nil,err end
    return Parser.parse(raw,true)
end

function Parser.enrichArticle(art, settings, force)
    if (force or settings.fulltext_enabled) and not art._qr_enriched and art.link and art.link~=""
        and (force or _plainLength(art.content)<2000 or _isTruncated(art.content)) then
        local html=_fetchFullText(art.link, settings.fulltext_url)
        if html and Content.readable({title=art.title,content=html})
            and #Content.plain(html)>#Content.plain(art.content or art.full_text) then
            art.content=html
            art.full_text=htmlToText(html)
            art.snippet=snippetText(art.full_text)
            art.image_url=art.image_url or require("readrss/data/images").urls(html,art.link)[1]
            art._qr_enriched=true
        end
    end
    return art
end

-- ── parse helpers ─────────────────────────────────────────────────────────────

-- Extract the src URL of the first <img> element found in an HTML string.
local function firstImageUrl(html)
    if not html then return nil end
    return html:match('<img[^>]+src%s*=%s*"(https?://[^"]+)"')
        or html:match("<img[^>]+src%s*=%s*'(https?://[^']+)'")
end

-- Extract the best thumbnail URL for an item, preferring explicit media
-- namespace / enclosure declarations over scraping the HTML body.
local function extractThumbnailUrl(raw, content)
    -- <media:thumbnail url="..."/>
    local mt = raw["media:thumbnail"]
    if type(mt) == "table" and mt._attr and mt._attr.url then
        return mt._attr.url
    end
    -- <media:content url="..." medium="image"> or type="image/..."
    local mc = raw["media:content"]
    if type(mc) == "table" and mc._attr and mc._attr.url then
        local med  = mc._attr.medium or ""
        local mime = mc._attr.type   or ""
        if med == "image" or mime:match("^image/") then
            return mc._attr.url
        end
    end
    -- <enclosure url="..." type="image/..."/>  (RSS 2.0)
    local enc = raw.enclosure
    if type(enc) == "table" and enc._attr and enc._attr.url then
        if (enc._attr.type or ""):match("^image/") then
            return enc._attr.url
        end
    end
    -- Fall back to first remote <img> found in the HTML body
    return nil -- caller uses the same lazy/relative-source extractor as the reader
end

-- Safely coerce a value that may be a string or a single-element table to a
-- string.  simpleTreeHandler sometimes wraps plain text in a 1-element table.
local function toStr(v)
    if type(v) == "string" then return v end
    if type(v) == "table"  then return toStr(v[1]) end
    return ""
end

-- Ensure a value that may be a table of items OR a single item is always
-- returned as an array.  simpleTreeHandler reduces 1-element vectors.
local function toArray(v)
    if type(v) ~= "table" then return {} end
    -- A vector has integer keys 1..n; a single reduced item has string keys.
    if v[1] ~= nil then return v end
    return { v }  -- wrap the single item so callers can always ipairs()
end

-- ── parse ─────────────────────────────────────────────────────────────────────
-- Convert a raw RSS 2.0 or Atom XML string into a normalised result table.
-- Returns (result_table, nil) on success, (nil, error_string) on failure.
function Parser.parse(raw_xml, probe_only)
    local xmlParser     = require("readrss/lib/xml").xmlParser
    local treeHandler   = require("readrss/lib/handler").simpleTreeHandler

    -- Strip the UTF-8 BOM that some feeds prepend (xml.lua doesn't handle it)
    raw_xml = raw_xml:gsub("^\xef\xbb\xbf", "", 1)

    local handler = treeHandler()
    local ok, err = pcall(function()
        xmlParser(handler):parse(raw_xml)
    end)
    if not ok then
        logger.warn("QuickRSS XML parse error:", err)
        return nil, tostring(err)
    end

    local tree = handler.root
    local feed_title, raw_items, is_atom

    -- ── Detect feed format ──────────────────────────────────────────────────
    if tree.rss and tree.rss.channel then
        local ch  = tree.rss.channel
        feed_title = toStr(ch.title)
        raw_items  = toArray(ch.item)
    elseif tree.feed then
        is_atom    = true
        feed_title = toStr(tree.feed.title)
        raw_items  = toArray(tree.feed.entry)
    else
        return nil, "Unrecognised feed format"
    end

    if probe_only then return {count=#raw_items} end
    logger.info("QuickRSS parsed feed:", feed_title, "items:", #raw_items)

    -- ── Normalise each item/entry ───────────────────────────────────────────
    local articles = {}
    for _, raw in ipairs(raw_items) do
        local title, link, content

        if is_atom then
            title   = toStr(raw.title)
            -- Atom <link> may be a single {_attr={href=…}} or an array of them
            -- when the entry has multiple <link> elements (e.g. alternate + self).
            if type(raw.link) == "table" then
                if raw.link._attr then
                    -- Single <link>
                    link = raw.link._attr.href or ""
                elseif raw.link[1] then
                    -- Multiple <link> elements: prefer rel="alternate"
                    link = ""
                    for _, l in ipairs(raw.link) do
                        if type(l) == "table" and l._attr then
                            if l._attr.rel == "alternate" or not l._attr.rel then
                                link = l._attr.href or ""
                                break
                            end
                        end
                    end
                    -- Fall back to first link if no alternate found
                    if link == "" and type(raw.link[1]) == "table"
                                  and raw.link[1]._attr then
                        link = raw.link[1]._attr.href or ""
                    end
                else
                    link = ""
                end
            else
                link = toStr(raw.link)
            end
            -- Atom full text may be in <content> or <summary>
            content = toStr(raw.content)
            if Content.plain(content)=="" then content=toStr(raw.summary) end
        else
            title   = toStr(raw.title)
            link    = toStr(raw.link)
            -- RSS full text is in <content:encoded>; fall back to <description>
            content = toStr(raw["content:encoded"])
            if Content.plain(content)=="" then content=toStr(raw.description) end
        end

        -- Publication date: pubDate (RSS) or published/updated (Atom)
        local date = is_atom
            and toStr(raw.published or raw.updated or "")
            or  toStr(raw.pubDate or "")

        -- Decode HTML entities in the title (e.g. &#8217; → ')
        title = decodeEntities(title)
        -- Cap title length to prevent memory issues with malformed feeds.
        if #title > 500 then title = title:sub(1, 499) .. "…" end

        local plain = htmlToText(content)
        local entry = {
            title     = title,
            link      = link,
            date      = date,
            -- Snippet is flattened (newlines → spaces) for single-block card display
            snippet   = snippetText(plain),
            full_text = plain,    -- paragraph-aware plain text (fallback)
            content   = content,  -- raw HTML for the article reader
            image_url = require("readrss/data/images").normalizeURL(extractThumbnailUrl(raw, content),link)
                or require("readrss/data/images").urls(content,link)[1],
        }
        if Content.readable(entry) then articles[#articles+1]=entry end
    end

    return { feed_title = feed_title, articles = articles, raw_count=#raw_items }, nil
end

return Parser

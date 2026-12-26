-- feeds.opml is the only authority for current subscriptions. Cache metadata
-- records membership, never creates subscriptions. Original URL is the ID;
-- RSSHub's effective request URL is transport only.
local M={}
function M.index(feeds)
    local ix={by_url={},by_name={},rows={}}
    for _,f in ipairs(feeds or {}) do
        if type(f.url)=="string" and f.url~="" and not ix.by_url[f.url] then
            ix.by_url[f.url]=f
            ix.rows[#ix.rows+1]=f
            local name=f.name or ""
            local n=ix.by_name[name]
            ix.by_name[name]=n==nil and f.url or false
        end
    end
    table.sort(ix.rows,function(a,b)
        if a.name==b.name then return a.url<b.url end
        return a.name<b.name
    end)
    ix.labels={}
    ix.order={}
    local counts={}
    for i,f in ipairs(ix.rows) do
        ix.order[f.url]=i
        if ix.by_name[f.name]==false then
            counts[f.name]=(counts[f.name] or 0)+1
            ix.labels[f.url]=f.name.." · "..counts[f.name]
        else ix.labels[f.url]=f.name end
    end
    return ix
end
-- One-time migration of legacy name-only entries. Ambiguous/missing names
-- are never guessed. Preserve their original cache and favorites; they may
-- regain membership only when the matching article is fetched again.
function M.bindLegacy(art,ix)
    if type(art.feed_urls)=="table" then return false end
    art.feed_urls={}
    local url=ix.by_name[art.source or ""]
    if url then art.feed_urls[url]=true;art.identity_url=url end
    return true
end
function M.attach(art,feed)
    art.feed_urls={[feed.url]=true}
    art.identity_url=feed.url
    art.source=feed.name
end
function M.active(art,ix,selected)
    if selected then return ix.by_url[selected]~=nil and art.feed_urls and art.feed_urls[selected]==true end
    for url in pairs(art.feed_urls or {}) do
        if ix.by_url[url] then return true end
    end
    return false
end
function M.displaySource(art,ix,selected)
    if selected and M.active(art,ix,selected) then return ix.by_url[selected].name end
    local best
    for url in pairs(art.feed_urls or {}) do
        if ix.order[url] and (not best or ix.order[url]<ix.order[best]) then best=url end
    end
    return best and ix.by_url[best].name or art.source
end
return M

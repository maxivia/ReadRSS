-- Preserve references held by the reader, read/saved flags, and cached media.
local Merge = {}
local Date=require("readrss/data/date")
-- Publication date governs the rolling window. Fall back to the first fetch
-- for undated/invalid/future-dated articles, which must not live forever.
function Merge.fresh(a,days,now)
    if a.saved or not days or days<=0 then return true end
    local fetched=tonumber(a.fetched_at) or now
    local published=Date.parse(a.date)
    local stamp=published and published<=now and published or math.min(fetched,now)
    return stamp>=now-days*86400
end
function Merge.expire(list,days,now)
    local n=1
    for _,a in ipairs(list) do
        if Merge.fresh(a,days,now) or a._body_pin then list[n]=a;n=n+1 end
    end
    local count=#list-n+1
    for i=#list,n,-1 do list[i]=nil end
    return count
end
local function key(a)
    if a.link and a.link ~= "" then return a.link end
    return (a.identity_url or a.source or "") .. "|" .. (a.title or "") .. "|" .. (a.date or "")
end
Merge.key = key
function Merge.feed(list, incoming, dismissed, now)
    local added=0
    local lookup = {}
    for _, a in ipairs(list) do lookup[key(a)] = a end
    for _, art in ipairs(incoming) do
        local k = key(art)
        local old = lookup[k]
        -- Legacy dismissal records used names for linkless entries. Keep
        -- those decisions, while new entries have URL-scoped keys.
        local legacy=not (art.link and art.link~="") and ((art.source or "").."|"..(art.title or "").."|"..(art.date or ""))
        if (not dismissed[k] and not (legacy and dismissed[legacy])) or (old and old.saved) then
            if old then
                -- Keep original article object alive for open reader/context menu.
                for _, field in ipairs({"title","date","source","link"}) do
                    if art[field] and art[field] ~= "" and (field~="source" or not old.source) then old[field]=art[field] end
                end
                if type(art.feed_urls)=="table" then
                    old.feed_urls=old.feed_urls or {}
                    for url in pairs(art.feed_urls) do old.feed_urls[url]=true end
                end
                if not old.image_url then old.image_url=art.image_url end
                if not old._body_pin and not old._qr_enriched and #(art.content or "") > math.max(#(old.content or ""), tonumber(old._body_size) or 0) then
                    old.content, old.full_text, old.snippet = art.content, art.full_text, art.snippet
                    old._body_dirty=true
                end
            else
                art.fetched_at = now
                list[#list+1]=art
                lookup[k]=art
                added=added+1
            end
        end
    end
    return list,added
end
-- Input is newest-first. Only respect the existing user-selected retention
-- settings; saved articles are never dropped. Old entries from failed sources
-- survive network errors until normal retention expires.
function Merge.prune(list, limit, age, now, source_filter)
    local counts={}
    local write=1
    for _, a in ipairs(list) do
        local memberships=a.feed_urls
        local keep=false
        if type(memberships)=="table" then
            -- Each subscription's retention is independent. Shared articles
            -- remain in other subscriptions until those refresh successfully.
            local had=next(memberships)~=nil
            for url in pairs(memberships) do
                local n=counts[url] or 0
                local outside=type(source_filter)=="table" and not source_filter[url] or (type(source_filter)=="string" and url~=source_filter)
                if outside or a.saved or ((not age or age<=0 or (a.fetched_at or now)>=now-age*86400)
                    and (not limit or n<limit)) then
                    keep=true
                    if not a.saved then counts[url]=n+1 end
                else memberships[url]=nil end
            end
            -- Unmapped legacy data and archives are retained until ordinary cache expiry.
            keep=keep or a.saved or not had
        else
            local source=a.source or ""
            local n=counts[source] or 0
            local outside=type(source_filter)=="table" and not source_filter[source] or (type(source_filter)=="string" and source~=source_filter)
            keep=outside or a.saved or ((not age or age<=0 or (a.fetched_at or now)>=now-age*86400)
                and (not limit or n<limit))
            if keep and not a.saved then counts[source]=n+1 end
        end
        if keep then
            list[write]=a
            write=write+1
        end
    end
    for i=#list,write,-1 do list[i]=nil end
end
return Merge

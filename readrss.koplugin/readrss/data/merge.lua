-- Preserve references held by the reader, read/saved flags, and cached media.
local Merge = {}
local function key(a)
    if a.link and a.link ~= "" then return a.link end
    return (a.source or "") .. "|" .. (a.title or "") .. "|" .. (a.date or "")
end
Merge.key = key
function Merge.feed(list, incoming, dismissed, now)
    local added=0
    local lookup = {}
    for _, a in ipairs(list) do lookup[key(a)] = a end
    for _, art in ipairs(incoming) do
        local k = key(art)
        local old = lookup[k]
        if not dismissed[k] or (old and old.saved) then
            if old then
                -- Keep original article object alive for open reader/context menu.
                for _, field in ipairs({"title","date","source","link"}) do
                    if art[field] and art[field] ~= "" and (field~="source" or not old.source) then old[field]=art[field] end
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
        local source=a.source or ""
        local n=counts[source] or 0
        local outside=type(source_filter)=="table" and not source_filter[source] or (type(source_filter)=="string" and source~=source_filter)
        if outside or a.saved or ((not age or age<=0 or (a.fetched_at or now)>=now-age*86400)
            and (not limit or n<limit)) then
            if not a.saved then counts[source]=n+1 end
            list[write]=a
            write=write+1
        end
    end
    for i=#list,write,-1 do list[i]=nil end
end
return Merge

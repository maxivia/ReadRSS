local Icons=require("readrss/ui/icons")
local TextMeasure=require("readrss/ui/text_measure")
local M={FOOTER_SIZE=20,FOOTER_BOLD=true}

-- Native ButtonTable draws checked_func's checkmark at the end and keeps
-- the actual icon at the start. Short, consistent labels remain easy to tap.
function M.item(icon,label,callback,selected)
    local entry={text=icon.."  "..label,callback=callback,align="left",
        font_size=16,font_bold=false,avoid_text_truncation=true}
    if selected~=nil then entry.checked_func=function() return selected==true end end
    return entry
end

-- A non-interactive full-width group heading in the native ButtonDialog.
-- Smaller, bold gray text distinguishes headings from actual icon actions.
function M.section(label)
    return {{text=label,align="left",enabled=false,font_bold=true,font_size=14,
        avoid_text_truncation=false,callback=function() end}}
end

-- KOReader always inverts a normal Button on tap when flash_ui is enabled.
-- Override only the footer filter's tap method (not the global setting):
-- invoke its callback directly, exactly once, and consume the tap.
function M.tapWithoutFlash(button)
    if (button.enabled or button.allow_tap_when_disabled) and button.callback then
        button.callback()
    end
    if button.readonly~=true then return true end
end

-- Current subscriptions are the primary source of filter choices. Retain
-- names from cached articles as well so offline/older content is still
-- reachable. Empty feeds (including newly added RSSHub routes) are selectable.
function M.feedNames(feeds, articles, selected)
    local names,seen={},{}
    local function add(name)
        if type(name)=="string" and name~="" and not seen[name] then
            seen[name]=true
            names[#names+1]=name
        end
    end
    for _,feed in ipairs(feeds or {}) do add(feed.name) end
    for _,art in ipairs(articles or {}) do add(art.source) end
    add(selected)
    table.sort(names)
    return names
end

function M.footer(source,today,unread,saved,width,pad,TextWidget,face)
    local name=(type(source)=="string" and source~="") and source or (today and "今日" or "全部")
    name=name:gsub("%s+"," "):match("^%s*(.-)%s*$") or name
    if name=="" then name=today and "今日" or "全部" end
    local prefix=Icons.FILTER.."  "
    local suffix=(unread and " · 未读" or "")..(saved and " · 收藏" or "")
    -- Footer's reserved button size includes its horizontal padding.
    local available=math.max(0,width-2*pad-2)
    local function fits(s)
        return TextMeasure.width(TextWidget,s,face,M.FOOTER_BOLD)<=available
    end
    local full=prefix..name..suffix
    if fits(full) then return full end
    -- Keep the active state readable: truncate only the source, never the
    -- '· 未读' or '· 收藏' text. Cut on UTF-8 boundaries, not raw bytes.
    local ends={}
    local pos=1
    while pos<=#name do
        local byte=name:byte(pos)
        pos=pos+(byte<128 and 1 or byte<224 and 2 or byte<240 and 3 or 4)
        ends[#ends+1]=math.min(#name,pos-1)
    end
    local lo,hi,best=0,#ends,0
    while lo<=hi do
        local n=math.floor((lo+hi)/2)
        local candidate=prefix..name:sub(1,ends[n] or 0).."…"..suffix
        if fits(candidate) then best=n;lo=n+1 else hi=n-1 end
    end
    return prefix..name:sub(1,ends[best] or 0).."…"..suffix
end
return M

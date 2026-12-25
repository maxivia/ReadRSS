local Icons=require("readrss/ui/icons")
local TextMeasure=require("readrss/ui/text_measure")
local M={FOOTER_SIZE=16}

-- Native ButtonTable draws checked_func's checkmark at the end and keeps
-- the actual icon at the start. Short, consistent labels remain easy to tap.
function M.item(icon,label,callback,selected)
    local entry={text=icon.."  "..label,callback=callback,align="left",
        font_size=16,font_bold=false,avoid_text_truncation=true}
    if selected~=nil then entry.checked_func=function() return selected==true end end
    return entry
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
        return TextMeasure.width(TextWidget,s,face,false)<=available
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

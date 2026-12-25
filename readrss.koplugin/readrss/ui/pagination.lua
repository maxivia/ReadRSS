-- KOReader ScrollHtmlWidget compatibility (v2025.04 and current):
-- onScrollUp/onScrollDown scroll exactly one page and return true when moved.
-- The underlying HtmlBoxWidget exposes the 1-based page_number/page_count.
-- Use that state to distinguish a confirmed boundary from a failed/unknown
-- scroll; never skip an article just because a scroll could not be performed.
local Pagination = {}

local function position(scroll)
    local box = scroll and scroll.htmlbox_widget
    local page = box and tonumber(box.page_number)
    local count = box and tonumber(box.page_count)
    if not page or not count or count < 1 or page < 1 or page > count then return end
    return page,count
end

function Pagination.turn(scroll,direction)
    if not scroll or (direction ~= 1 and direction ~= -1) then return "unknown" end
    local page,count = position(scroll)
    if page and ((direction == 1 and page == count) or (direction == -1 and page == 1)) then
        return "boundary"
    end
    local method
    if direction == 1 then method=scroll.onScrollDown else method=scroll.onScrollUp end
    if type(method) == "function" then
        local ok,moved = pcall(method,scroll)
        if not ok then return "unknown",moved end
        local after = position(scroll)
        if moved or (page and after and after ~= page) then return "page" end
    elseif page and type(scroll.scrollText) == "function" then
        local ok,err = pcall(scroll.scrollText,scroll,direction)
        if not ok then return "unknown",err end
        local after = position(scroll)
        if after and after ~= page then return "page" end
    end
    return "unknown"
end

function Pagination.ratio(scroll)
    if not scroll then return 0 end
    if type(scroll.getCurrentRatio) == "function" then
        local ok,ratio = pcall(scroll.getCurrentRatio,scroll)
        if ok and type(ratio) == "number" and ratio >= 0 and ratio <= 1 then return ratio end
    end
    local page,count = position(scroll)
    return page and (page-1)/count or 0
end

function Pagination.toEnd(scroll)
    if scroll and type(scroll.scrollToRatio) == "function" then
        return pcall(scroll.scrollToRatio,scroll,1)
    end
    return false
end

return Pagination

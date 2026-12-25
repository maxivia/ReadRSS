-- KOReader compatibility: older TextWidget versions only expose instance
-- getSize()/getWidth(), not the newer static getTextWidth().
-- Dispose of temporary text widgets after measurement.
local M={}
local function valid(w)
    return type(w)=="number" and w>=0 and w<math.huge
end
function M.width(TextWidget,text,face,bold)
    if type(TextWidget.getTextWidth)=="function" then
        local ok,w=pcall(TextWidget.getTextWidth,text,face,bold)
        if ok and valid(w) then return w end
    end
    local widget
    local ok,w=pcall(function()
        widget=TextWidget:new{text=text,face=face,bold=bold or false,padding=0}
        if type(widget.getSize)=="function" then
            local size=widget:getSize()
            if size and valid(size.w) then return size.w end
        end
        if type(widget.getWidth)=="function" then return widget:getWidth() end
    end)
    if widget and type(widget.free)=="function" then pcall(widget.free,widget) end
    if ok and valid(w) then return w end
    -- If neither API is usable, fitTitle falls back to the shortest label
    -- (arrow + ellipsis) rather than crashing or overflowing the footer.
    return math.huge
end
return M

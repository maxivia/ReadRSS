-- Shared native, paginated menu. All settings read current Config state.
local Menu=require("ui/widget/menu")
local UIManager=require("ui/uimanager")
local M={}
function M.show(title,rows,back)
    local menu
    menu=Menu:new{title=title,item_table=rows,covers_fullscreen=true,is_borderless=true,is_popout=false,
        title_bar_fm_style=true,
        onMenuSelect=function(widget,item)
            if not item.callback then return end
            UIManager:close(widget);item.callback()
        end,
        close_callback=back or function()end}
    UIManager:show(menu)
    return menu
end
function M.row(text,value,callback)
    return {text=text,mandatory=value,callback=callback}
end
function M.section(text)
    local ok,b=pcall(require,"ffi/blitbuffer")
    return {text=text,bold=true,text_bgcolor=ok and b.COLOR_LIGHT_GRAY or nil}
end
return M

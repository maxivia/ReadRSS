-- Placeholder text reflects real image state, not merely a user preference.
local M={}
function M.label(state)
    if state=="pending" or state=="loading" then return "加载图片中…" end
    if state=="offline" then return "图片待联网 · 点击加载" end
    if state=="cached" then return "点击查看图片" end
    return "图片未加载 · 点击重试"
end
return M

-- Gesture data follows KOReader Contact:handlePan/handleSwipe/handlePanRelease.
-- Pan carries current coordinates + start-relative displacement. A swipe
-- carries its starting position and final position; pan_release carries only
-- its final position. No periodic animation or network work while dragging.
local M={}

local function number(n)
    return type(n)=="number" and n==n and n~=math.huge and n~=-math.huge
end

function M.inList(pos,top,height)
    return pos and number(pos.y) and number(top) and number(height)
        and pos.y>=top and pos.y<top+height
end

function M.origin(ges)
    if ges.start_pos and number(ges.start_pos.x) and number(ges.start_pos.y) then
        return {x=ges.start_pos.x,y=ges.start_pos.y}
    end
    if ges.pos and ges.relative and number(ges.pos.x) and number(ges.pos.y)
        and number(ges.relative.x) and number(ges.relative.y) then
        return {x=ges.pos.x-ges.relative.x,y=ges.pos.y-ges.relative.y}
    end
end

function M.stage(start,finish,threshold)
    if not start or not finish or not number(start.x) or not number(start.y)
        or not number(finish.x) or not number(finish.y) then return nil end
    local dx,dy=finish.x-start.x,finish.y-start.y
    if dy<=0 or dy<math.abs(dx)*1.5 then return nil end
    if dy>=threshold then return "armed" end
    if dy>=threshold*0.25 then return "pull" end
end

function M.swipeArmed(ges,top,height,threshold,previous)
    if ges.direction~="south" or not M.inList(ges.pos,top,height) then return false end
    if ges.end_pos and number(ges.pos.x) and number(ges.end_pos.x) then
        return M.stage(ges.pos,ges.end_pos,threshold)=="armed"
    end
    if number(ges.distance) then return ges.distance>=threshold end
    return previous=="armed"
end

function M.title(stage,source)
    if stage=="pull" then return "↓ 下拉更新 · "..(source or "全部") end
    if stage=="armed" then return "↑ 松手更新 · "..(source or "全部") end
end
return M

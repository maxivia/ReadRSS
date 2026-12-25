-- Display-quality checks shared by parser, list, and reader.
-- Do not fabricate a missing article. Preserve cached/saved rows on disk;
-- only display rows with real readable text.
local C={}
local function trim(s)
    return (s or ""):gsub("&nbsp;"," "):gsub("&#160;"," "):gsub("&#[xX][aA]0;"," "):gsub("\194\160"," "):gsub("\226\128\139",""):gsub("　"," "):match("^%s*(.-)%s*$") or ""
end
function C.plain(s)
    if type(s)~="string" then return "" end
    s=s:gsub("<[Ss][Cc][Rr][Ii][Pp][Tt][^>]*>[%s%S]-</[Ss][Cc][Rr][Ii][Pp][Tt]>","")
       :gsub("<[Ss][Tt][Yy][Ll][Ee][^>]*>[%s%S]-</[Ss][Tt][Yy][Ll][Ee]>","")
       :gsub("<[Vv][Ii][Dd][Ee][Oo][^>]*>[%s%S]-</[Vv][Ii][Dd][Ee][Oo]>","")
       :gsub("<[Ii][Ff][Rr][Aa][Mm][Ee][^>]*>[%s%S]-</[Ii][Ff][Rr][Aa][Mm][Ee]>","")
       :gsub("</[Pp]>","\n"):gsub("</[Dd][Ii][Vv]>","\n"):gsub("<[Bb][Rr][^>]*>","\n")
       :gsub("<[^>]+>",""):gsub("&amp;","&"):gsub("&lt;","<"):gsub("&gt;",">")
    local out={}
    for line in (s.."\n"):gmatch("(.-)\n") do
        line=trim(line)
        local lower=line:lower()
        -- Whole-line boilerplate only: don't discard a genuine short article.
        if line~="" and line~="无描述" and line~="暂无正文" and line~="暂无正文。"
            and line~="暂无内容" and lower~="no content available." and lower~="no description"
            and not line:match("^责任编辑%s*[:：]") and not line:match("^【责任编辑[：:]")
            and not line:match("^编辑%s*[:：]") and not line:match("^【编辑[：:]")
            and not line:match("^https?://%S+$")
            and not lower:find("[unable to retrieve full-text content]",1,true) then
            out[#out+1]=line
        end
    end
    return table.concat(out,"\n")
end
function C.readable(a)
    if type(a)~="table" or C.plain(a.title)=="" then return false end
    if a._body_ref and a._body_readable and not a._body_dirty then return true end
    local title=C.plain(a.title)
    -- Check the short snippet first to avoid processing full HTML on each list paint.
    for _,key in ipairs({"snippet","content","full_text"}) do
        local p=C.plain(a[key])
        if p~="" and p~=title then return true end
    end
    return false
end
-- Drop only empty block containers and excessive <br> sequences. Existing
-- meaningful paragraphs, images, lists and tables stay untouched.
function C.cleanHtml(html)
    if type(html)~="string" then return "" end
    for _,tag in ipairs({"video","audio","iframe","script","object"}) do
        local pattern=tag:gsub(".",function(c)return "["..c:lower()..c:upper().."]"end)
        html=html:gsub("<"..pattern.."[^>]*>[%s%S]-</"..pattern.."%s*>","")
        html=html:gsub("<"..pattern.."[^>]*/>","")
    end
    for _=1,3 do
        html=html:gsub("<([Pp])[^>]*>([%s%S]-)</[Pp]>",function(tag,inside)
            if not inside:lower():find("<img",1,true) and not inside:lower():find("<table",1,true)
                and C.plain(inside)=="" then return "" end
        end)
        html=html:gsub("<([Dd][Ii][Vv])[^>]*>([%s%S]-)</[Dd][Ii][Vv]>",function(tag,inside)
            if not inside:find("<",1,true) and trim(inside)=="" then return "" end
        end)
        html=html:gsub("<[Bb][Rr]%s*/?>%s*<[Bb][Rr]%s*/?>%s*<[Bb][Rr]%s*/?>","<br><br>")
    end
    return trim(html)
end
return C

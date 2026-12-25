-- Readable table layouts for narrow e-ink displays.
-- MuPDF can allocate columns narrower than their contents: text then draws
-- into neighbouring cells. Use single-column, labelled records instead of
-- rendering a multi-column table. Only the HTML rendering copy is changed.
local T={}
local function esc(s)
    return (s or ""):gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;")
end
local function trim(s) return (s or ""):match("^%s*(.-)%s*$") or "" end

-- Return the next complete tag; respect quoted attributes and comments.
local function nextTag(html,pos)
    local a=html:find("<",pos,true)
    if not a then return end
    if html:sub(a,a+3)=="<!--" then
        local b=html:find("-->",a+4,true)
        if not b then return end
        return a,b+2,"",false
    end
    local quote
    for b=a+1,#html do
        local c=html:sub(b,b)
        if quote then
            if c==quote then quote=nil end
        elseif c=="'" or c=='"' then quote=c
        elseif c==">" then
            local tag=html:sub(a,b)
            local close,name=tag:match("^<%s*(/?)%s*([%w]+)")
            return a,b,name and name:lower() or "",close=="/",tag
        end
    end
end

local function attrSpan(tag,attr)
    local s=tag:lower():match("%s"..attr.."%s*=%s*['\"]?(%d+)")
    return tonumber(s) or 1
end

-- For unusual tables keep every cell and non-table HTML in its original
-- order, but remove the native multi-column layout. Spans are described in
-- text rather than silently assigning values to incorrect column labels.
local structural={table="rr-table",tr="rr-table-row",th="rr-table-field rr-table-heading",td="rr-table-field",caption="rr-table-caption"}
local structural_only={thead=true,tbody=true,tfoot=true,colgroup=true,col=true}
local function fallback(html)
    local out,pos={},1
    while true do
        local a,b,name,closing,tag=nextTag(html,pos)
        if not a then out[#out+1]=html:sub(pos);break end
        out[#out+1]=html:sub(pos,a-1)
        if structural[name] then
            if closing then out[#out+1]="</div>"
            else
                out[#out+1]='<div class="'..structural[name]..'">'
                if name=="th" or name=="td" then
                    local c,r=attrSpan(tag,"colspan"),attrSpan(tag,"rowspan")
                    if c>1 or r>1 then out[#out+1]='<strong>合并单元格（跨 '..r..' 行 / '..c..' 列）</strong><br>' end
                end
            end
        elseif not structural_only[name] then out[#out+1]=html:sub(a,b) end
        pos=b+1
    end
    return table.concat(out)
end

-- Parse normal table rows with exact inner HTML retained. Do not infer a
-- header mapping if the markup contains spans, nested tables or stray data.
local function normalRows(html)
    local rows,captions={},{}
    local pos,row,cell,caption,head=1,nil,nil,nil,false
    local function finishCell(stop)
        if cell then
            cell.body=html:sub(cell.start,stop)
            row.cells[#row.cells+1]=cell
            cell=nil
        end
    end
    local function finishRow(stop)
        if row then
            finishCell(stop)
            if #row.cells>0 then rows[#rows+1]=row end
            row=nil
        end
    end
    local seen_outer=false
    while true do
        local a,b,name,closing,tag=nextTag(html,pos)
        if not a then
            if not cell and not caption and trim(html:sub(pos))~="" then return end
            finishRow(#html);break
        end
        if not cell and not caption and trim(html:sub(pos,a-1))~="" then return end
        if name=="table" then
            if not seen_outer and not closing then seen_outer=true
            elseif closing then finishRow(a-1)
            else return end -- nested table: preserve via structural fallback
        elseif name=="caption" then
            if closing and caption then captions[#captions+1]=html:sub(caption,a-1);caption=nil
            elseif not closing and not caption then caption=b+1
            else return end
        elseif name=="thead" then head=not closing
        elseif name=="tr" then
            finishRow(a-1)
            if not closing then row={cells={},header=head} end
        elseif name=="td" or name=="th" then
            if not row then return end
            finishCell(a-1)
            if not closing then
                if attrSpan(tag,"colspan")~=1 or attrSpan(tag,"rowspan")~=1 then return end
                cell={start=b+1,header=name=="th"}
            end
        elseif not cell and not caption and not structural_only[name] and name~="" then
            return
        end
        pos=b+1
    end
    if #rows==0 then return end
    return rows,captions
end

local function label(c)
    -- Header is used as a reusable label only when genuinely plain. Don't
    -- duplicate linked/image/header markup or transform meaningful styling.
    if c.body:find("<",1,true) or c.body:find("&",1,true) then return end
    local s=trim(c.body):gsub("%s+"," ")
    if s=="" or #s>96 then return end
    return s
end

local function renderTable(html)
    local rows,captions=normalRows(html)
    if not rows then return fallback(html) end
    local header=rows[1]
    local labels={}
    local use_labels=#rows>1
    for i,c in ipairs(header.cells) do
        labels[i]=label(c)
        if (not header.header and not c.header) or not labels[i] then use_labels=false end
    end
    for i=2,#rows do
        if #rows[i].cells~=#header.cells then use_labels=false end
        for _,c in ipairs(rows[i].cells) do if c.header then use_labels=false end end
    end
    -- Bound repeated header bytes, not article content; huge tables fall back
    -- to generic numbered rows with their original header intact.
    local label_bytes=0
    if use_labels then
        for _,v in ipairs(labels) do label_bytes=label_bytes+#v end
        if label_bytes*(#rows-1)>65536 then use_labels=false end
    end
    local out={'<div class="rr-table">'}
    for _,cap in ipairs(captions) do out[#out+1]='<div class="rr-table-caption">'..cap..'</div>' end
    local first=use_labels and 2 or 1
    for i=first,#rows do
        local row=rows[i]
        out[#out+1]='<div class="rr-table-row">'
        if not use_labels then
            out[#out+1]='<div class="rr-table-caption">第 '..i..' 行</div>'
        end
        for j,c in ipairs(row.cells) do
            local key=use_labels and labels[j] or ("第 "..j.." 列")
            -- Block content can wrap naturally on the full reading width.
            out[#out+1]='<div class="rr-table-field"><strong>'..esc(key)..'：</strong> '..c.body..'</div>'
        end
        out[#out+1]='</div>'
    end
    out[#out+1]='</div>'
    return table.concat(out)
end

function T.reflow(html)
    if type(html)~="string" or html=="" or not html:lower():find("<table",1,true) then return html end
    local out,pos,last,depth,start={},1,1,0,nil
    while true do
        local a,b,name,closing=nextTag(html,pos)
        if not a then break end
        if name=="table" then
            if not closing then
                if depth==0 then start=a end
                depth=depth+1
            elseif depth>0 then
                depth=depth-1
                if depth==0 then
                    out[#out+1]=html:sub(last,start-1)
                    out[#out+1]=renderTable(html:sub(start,b))
                    last=b+1;start=nil
                end
            end
        end
        pos=b+1
    end
    if start then
        -- A truncated closing tag must not cut off content after the table.
        out[#out+1]=html:sub(last,start-1)
        out[#out+1]=fallback(html:sub(start))
    else out[#out+1]=html:sub(last) end
    return table.concat(out)
end
return T

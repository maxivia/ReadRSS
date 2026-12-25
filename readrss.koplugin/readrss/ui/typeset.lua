-- MuPDF justifies only expandable ASCII spaces, not CJK soft-break nodes.
-- Supply very narrow expansion points between adjacent Han characters; keep
-- real Chinese/Latin boundary spaces at their natural width. Work on a
-- render-only copy, never the cached article, avoid touching tags/attributes,
-- entities, code, links, and non-Han words. Bound added markup on long feeds.
local T={}
local GAP='<span class="rr-cjk-gap"> </span>'
local FIXED='<span class="rr-fixed-gap"> </span>'
local MAX_GAPS=4096

-- UTF-8 Han ideographs (including common extensions).
local function han(s,i)
    local a,b,c,d=s:byte(i,i+3)
    if not a then return 0 end
    local cp,len
    if a>=224 and a<=239 and b and c and b>=128 and b<=191 and c>=128 and c<=191 then
        cp=(a-224)*4096+(b-128)*64+c-128;len=3
    elseif a>=240 and a<=244 and b and c and d and b>=128 and b<=191 and c>=128 and c<=191 and d>=128 and d<=191 then
        cp=(a-240)*262144+(b-128)*4096+(c-128)*64+d-128;len=4
    else return 0 end
    if (cp>=0x3400 and cp<=0x4DBF) or (cp>=0x4E00 and cp<=0x9FFF)
        or (cp>=0xF900 and cp<=0xFAFF) or (cp>=0x20000 and cp<=0x323AF) then return len end
    return 0
end
local function latin(s,i)
    local b=s:byte(i)
    return b and ((b>=48 and b<=57) or (b>=65 and b<=90) or (b>=97 and b<=122))
end
local function space(b) return b==32 or b==9 or b==10 or b==13 end

local function textRun(s,budget)
    if not s:find("[\228-\244]") then return s,budget end
    local out,last,i,prev={},1,1,nil
    while i<=#s and budget>0 do
        local n=han(s,i)
        if n>0 then
            if prev=="han" then
                out[#out+1]=s:sub(last,i-1);out[#out+1]=GAP
                last=i;budget=budget-1
            end
            prev="han";i=i+n
        elseif space(s:byte(i)) then
            local j=i+1
            while space(s:byte(j)) do j=j+1 end
            if (prev=="han" and latin(s,j)) or (prev=="latin" and han(s,j)>0) then
                out[#out+1]=s:sub(last,i-1);out[#out+1]=FIXED
                last=j;budget=budget-1
            end
            prev=nil;i=j
        elseif s:byte(i)==38 then
            -- Leave HTML entities intact, instead of interpreting their names.
            local entity=s:match("^&[#%w]+;",i)
            if entity then i=i+#entity;prev=nil
            else i=i+1;prev=nil end
        else
            prev=latin(s,i) and "latin" or nil;i=i+1
        end
    end
    if #out==0 then return s,budget end
    out[#out+1]=s:sub(last)
    return table.concat(out),budget
end

local skip={table=true,pre=true,code=true,script=true,style=true,a=true,kbd=true,samp=true,textarea=true,svg=true,math=true}
local function tagEnd(s,i)
    if s:sub(i,i+3)=="<!--" then
        local j=s:find("-->",i+4,true);return j and j+2
    end
    local quote=nil
    for j=i+1,#s do
        local c=s:sub(j,j)
        if quote then if c==quote then quote=nil end
        elseif c=="'" or c=='"' then quote=c
        elseif c==">" then return j end
    end
end

function T.justify(html)
    if type(html)~="string" or html=="" then return html end
    local out,i,budget,blocked={},1,MAX_GAPS,{}
    local function appendText(s)
        if #blocked==0 and budget>0 then s,budget=textRun(s,budget) end
        out[#out+1]=s
    end
    while i<=#html do
        if budget<=0 then out[#out+1]=html:sub(i);break end
        local j=html:find("<",i,true)
        if not j then appendText(html:sub(i));break end
        if j>i then appendText(html:sub(i,j-1)) end
        local k=tagEnd(html,j)
        if not k then out[#out+1]=html:sub(j);break end
        local tag=html:sub(j,k)
        out[#out+1]=tag
        local closing,name=tag:match("^<%s*(/?)%s*([%w]+)")
        name=name and name:lower()
        if name and skip[name] then
            if closing=="/" then
                if blocked[#blocked]==name then blocked[#blocked]=nil end
            elseif not tag:match("/%s*>$") then blocked[#blocked+1]=name end
        end
        i=k+1
    end
    return table.concat(out)
end
return T

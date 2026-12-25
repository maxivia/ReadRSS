-- Parse bounded image headers before entering native decoders. The compressed
-- size alone does not predict pixel allocation. No image is decoded here.
local I={}
local function n(s,i,count,little)
    if i<1 or i+count-1>#s then return nil end
    local v=0
    for j=0,count-1 do
        v=v*256+s:byte(little and i+count-1-j or i+j)
    end
    return v
end
local function gifStatic(s)
    local packed=s:byte(11)
    if not packed or #s<13 then return false end
    local i=14
    if packed>=128 then i=i+3*2^(packed%8+1) end
    local frames=0
    local function blocks(pos)
        while pos<=#s do
            local len=s:byte(pos);pos=pos+1
            if len==0 then return pos end
            pos=pos+len
        end
    end
    while i<=#s do
        local b=s:byte(i)
        if b==0x3b then return frames==1 end
        if b==0x21 then
            i=blocks(i+2);if not i then return false end
        elseif b==0x2c then
            frames=frames+1;if frames>1 or i+9>#s then return false end
            local flags=s:byte(i+9)
            i=i+10
            if flags>=128 then i=i+3*2^(flags%8+1) end
            i=blocks(i+1);if not i then return false end
        else return false end
    end
    return false
end
function I.dimensions(s)
    if type(s)~="string" then return end
    if s:sub(1,8)=="\137PNG\13\10\26\10" and s:sub(13,16)=="IHDR" then
        return n(s,17,4),n(s,21,4)
    end
    if s:sub(1,6)=="GIF87a" or s:sub(1,6)=="GIF89a" then
        if gifStatic(s) then return n(s,7,2,true),n(s,9,2,true) end
        return
    end
    if s:sub(1,4)=="RIFF" and s:sub(9,12)=="WEBP" then
        local kind=s:sub(13,16)
        if kind=="VP8X" and #s>=30 then
            local flags=s:byte(21)
            if math.floor(flags/2)%2==1 then return end -- animated webp
            return n(s,25,3,true)+1,n(s,28,3,true)+1
        elseif kind=="VP8L" and #s>=25 and s:byte(21)==47 then
            local bits=n(s,22,4,true)
            return bits%16384+1,math.floor(bits/16384)%16384+1
        elseif kind=="VP8 " and #s>=30 and s:sub(24,26)=="\157\1\42" then
            return n(s,27,2,true)%16384,n(s,29,2,true)%16384
        end
        return
    end
    if s:sub(1,2)=="\255\216" then
        local i=3
        while i+3<=#s do
            if s:byte(i)~=255 then return end
            while s:byte(i)==255 do i=i+1 end
            local marker=s:byte(i);i=i+1
            if not marker or marker==0xDA or marker==0xD9 then return end
            if marker~=1 and not (marker>=0xD0 and marker<=0xD7) then
                local len=n(s,i,2)
                if not len or len<2 or i+len-1>#s then return end
                if (marker>=0xC0 and marker<=0xCF) and marker~=0xC4 and marker~=0xC8 and marker~=0xCC and len>=7 then
                    return n(s,i+5,2),n(s,i+3,2)
                end
                i=i+len
            end
        end
    end
end
function I.safe(s,limit)
    local w,h=I.dimensions(s)
    if w and h and w>0 and h>0 and w<=8192 and h<=8192 and w*h<=limit then return w,h end
end
return I

-- Date parsing independent of the BOOX timezone for offset-qualified dates.
local D={}
local months={Jan=1,Feb=2,Mar=3,Apr=4,May=5,Jun=6,Jul=7,Aug=8,Sep=9,Oct=10,Nov=11,Dec=12}
local zones={UT=0,UTC=0,GMT=0,Z=0,EST=-300,EDT=-240,CST=-360,CDT=-300,MST=-420,MDT=-360,PST=-480,PDT=-420}
local function offset(z)
    if not z or z=="" then return nil end
    if zones[z:upper()]~=nil then return zones[z:upper()] end
    local sign,h,m=z:match("^([+-])(%d%d):?(%d%d)$")
    if sign and tonumber(h)<=23 and tonumber(m)<=59 then
        return (sign=="-" and -1 or 1)*(tonumber(h)*60+tonumber(m))
    end
end
local function epoch(y,m,d,h,mi,s,z)
    y,m,d,h,mi,s=tonumber(y),tonumber(m),tonumber(d),tonumber(h),tonumber(mi),tonumber(s)
    if not y or not m or not d or not h or not mi or not s or y<1900 or y>9999
        or m<1 or m>12 or h>23 or mi>59 or s>60 then return nil end
    local leap=y%4==0 and (y%100~=0 or y%400==0)
    local days={31,leap and 29 or 28,31,30,31,30,31,31,30,31,30,31}
    if d<1 or d>days[m] then return nil end
    local off=offset(z)
    if off==nil then
        if z and z~="" then return nil end
        return os.time{year=y,month=m,day=d,hour=h,min=mi,sec=s}
    end
    local a=y-1
    local n=365*(y-1970)+math.floor(a/4)-math.floor(1969/4)
        -math.floor(a/100)+math.floor(1969/100)
        +math.floor(a/400)-math.floor(1969/400)+d-1
    for i=1,m-1 do n=n+days[i] end
    return n*86400+h*3600+mi*60+s-off*60
end
function D.parse(raw)
    if type(raw)~="string" then return nil end
    raw=raw:match("^%s*(.-)%s*$")
    local y,m,d,h,mi,s,z=raw:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)[Tt ](%d%d):(%d%d):(%d%d)(.*)$")
    if y then
        z=z:gsub("^%.%d+",""):match("^%s*(.-)%s*$")
        return epoch(y,m,d,h,mi,s,z)
    end
    d,m,y,h,mi,s,z=raw:match("(%d%d?)%s+(%a%a%a)%s+(%d%d%d%d)%s+(%d%d):(%d%d):(%d%d)%s*(%S*)")
    if d then return epoch(y,months[m:sub(1,1):upper()..m:sub(2):lower()],d,h,mi,s,z) end
    y,m,d=raw:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if y then return epoch(y,m,d,0,0,0,nil) end
end
function D.isToday(raw,now)
    local stamp=D.parse(raw)
    return stamp~=nil and os.date("%Y-%m-%d",stamp)==os.date("%Y-%m-%d",now or os.time())
end
return D

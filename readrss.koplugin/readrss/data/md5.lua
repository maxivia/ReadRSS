-- RFC 1321 MD5 for RSSHub route access codes (not password hashing).
-- LuaJIT bit operations on KOReader; portable fallback for plain Lua.
local M={}
local mod=4294967296
local ok,b=pcall(require,"bit")
if not ok then ok,b=pcall(require,"bit32") end
local function band(x,y)
    if ok then return b.band(x,y) end
    local out,p=0,1
    for _=1,32 do if x%2==1 and y%2==1 then out=out+p end;x=math.floor(x/2);y=math.floor(y/2);p=p*2 end
    return out
end
local function bxor(x,y)
    if ok then return b.bxor(x,y) end
    local out,p=0,1
    for _=1,32 do if x%2~=y%2 then out=out+p end;x=math.floor(x/2);y=math.floor(y/2);p=p*2 end
    return out
end
local function bor(x,y)
    if ok then return b.bor(x,y) end
    return bxor(bxor(x,y),band(x,y))
end
local function bnot(x) return ok and b.bnot(x) or (mod-1-x) end
local function rol(x,n)
    x=x%mod
    if ok then return (b.rol and b.rol(x,n) or b.lrotate(x,n))%mod end
    return (x%2^(32-n))*2^n+math.floor(x/2^(32-n))
end
local function le(x)
    x=x%mod
    return string.char(x%256,math.floor(x/256)%256,math.floor(x/65536)%256,math.floor(x/16777216)%256)
end
local K={}
for i=1,64 do K[i]=math.floor(math.abs(math.sin(i))*mod) end
local shifts={{7,12,17,22},{5,9,14,20},{4,11,16,23},{6,10,15,21}}
function M.hex(input)
    local len=#input
    input=input..string.char(128)..string.rep("\0",(55-len)%64)..le(len*8)..le(math.floor(len/536870912))
    local A,B,C,D=1732584193,4023233417,2562383102,271733878
    for offset=1,#input,64 do
        local x={}
        for j=0,15 do local a,c,d,e=input:byte(offset+j*4,offset+j*4+3);x[j]=a+c*256+d*65536+e*16777216 end
        local a,c,d,e=A,B,C,D
        for i=0,63 do
            local f,g,round
            if i<16 then f=bor(band(c,d),band(bnot(c),e));g=i;round=1
            elseif i<32 then f=bor(band(e,c),band(bnot(e),d));g=(5*i+1)%16;round=2
            elseif i<48 then f=bxor(bxor(c,d),e);g=(3*i+5)%16;round=3
            else f=bxor(d,bor(c,bnot(e)));g=(7*i)%16;round=4 end
            a,c,d,e=e,(c+rol((a+f+K[i+1]+x[g])%mod,shifts[round][i%4+1]))%mod,c,d
        end
        A,B,C,D=(A+a)%mod,(B+c)%mod,(C+d)%mod,(D+e)%mod
    end
    return ((le(A)..le(B)..le(C)..le(D)):gsub('.',function(c)return string.format('%02x',c:byte())end))
end
return M

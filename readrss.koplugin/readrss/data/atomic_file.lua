-- Checked, same-directory replacement. LuaSettings:flush() returns self even
-- on I/O failure, so it cannot authorize discarding files referenced by an index.
local Atomic={}
local ok,ffiutil=pcall(require,"ffi/util")
if not ok then ffiutil=nil end

function Atomic.write(path, writer)
    local tmp=path..".tmp"
    local f,err=io.open(tmp,"wb")
    if not f then return false,err end
    local wrote,result=pcall(function()
        if not writer(f) then return false end
        if not f:flush() then return false end
        if ffiutil and ffiutil.fsyncOpenedFile then
            return ffiutil.fsyncOpenedFile(f,true)==true
        end
        return true
    end)
    local closed=f:close()
    if not wrote or result~=true or not closed then
        os.remove(tmp)
        return false,"write or flush failed"
    end
    local renamed,why=os.rename(tmp,path)
    if not renamed then os.remove(tmp);return false,why end
    -- On filesystems that cannot sync the directory, do not authorize pruning.
    if ffiutil and ffiutil.fsyncDirectory then
        local synced,success=pcall(ffiutil.fsyncDirectory,path)
        if not synced or success~=true then return false,"directory sync failed" end
    end
    return true
end

-- Stream a plain Lua table in the existing KOReader cache.lua format without
-- concatenating a second copy of the entire index in memory.
function Atomic.writeTable(path,data)
    return Atomic.write(path,function(f)
        local seen={}
        local function out(s) if not f:write(s) then error("write failed") end end
        local function value(v)
            local t=type(v)
            if t=="string" then out(string.format("%q",v))
            elseif t=="number" then
                if v~=v or v==math.huge or v==-math.huge then error("non-finite number") end
                out(string.format("%.17g",v))
            elseif t=="boolean" or t=="nil" then out(tostring(v))
            elseif t=="table" then
                if seen[v] then error("cyclic table") end
                seen[v]=true;out("{")
                for k,x in pairs(v) do
                    if type(k)~="string" and type(k)~="number" and type(k)~="boolean" then error("unsupported key") end
                    out("[");value(k);out("]=");value(x);out(",\n")
                end
                out("}");seen[v]=nil
            else error("unsupported value") end
        end
        out("return ");value(data);out("\n")
        return true
    end)
end
return Atomic

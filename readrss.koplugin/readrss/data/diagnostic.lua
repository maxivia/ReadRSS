-- Diagnostics are local only. No network, feed URL, article text or credentials logged.
local D={}
function D.stage(message,reset)
    pcall(function()
        local ds=require("datastorage"):getDataDir()
        local lfs=require("libs/libkoreader-lfs")
        lfs.mkdir(ds.."/readrss")
        local path=ds.."/readrss/readrss-startup.log"
        if reset then
            local old=io.open(path,"rb")
            if old then
                local bytes=old:seek("end")
                if bytes and bytes>0 then
                    old:seek("set",math.max(0,bytes-131072))
                    local tail=old:read("*a")
                    old:close()
                    if tail and #tail>0 then
                        local previous=io.open(ds.."/readrss/readrss-previous.log","wb")
                        if previous then previous:write(tail);previous:close() end
                    end
                else old:close() end
            end
        end
        local f=io.open(path,reset and "w" or "a")
        if f then f:write(os.date("%Y-%m-%d %H:%M:%S")," ",tostring(message),"\n");f:close() end
    end)
end
function D.trace(err)
    return debug.traceback(tostring(err),2)
end
return D

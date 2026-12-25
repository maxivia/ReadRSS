-- Diagnostics are local only. No network, feed URL, article text or credentials logged.
local D={}
function D.stage(message,reset)
    pcall(function()
        local ds=require("datastorage"):getDataDir()
        local lfs=require("libs/libkoreader-lfs")
        lfs.mkdir(ds.."/readrss")
        local f=io.open(ds.."/readrss/readrss-startup.log",reset and "w" or "a")
        if f then f:write(os.date("%Y-%m-%d %H:%M:%S")," ",tostring(message),"\n");f:close() end
    end)
end
function D.trace(err)
    return debug.traceback(tostring(err),2)
end
return D

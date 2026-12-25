-- Read system-provided counters only; no privileged device access.
local M={}
local last_check,last_available
function M.available()
    local now=os.time()
    if last_check and now>=last_check and now-last_check<2 then return last_available end
    last_check=now
    local f=io.open("/proc/meminfo","r")
    if not f then return nil end
    local value
    for line in f:lines() do
        value=tonumber(line:match("^MemAvailable:%s*(%d+)"))
        if value then break end
    end
    f:close()
    last_available=value and value*1024
    return last_available
end
function M.rss()
    local f=io.open("/proc/self/status","r")
    if not f then return nil end
    local value
    for line in f:lines() do
        value=tonumber(line:match("^VmRSS:%s*(%d+)"))
        if value then break end
    end
    f:close()
    return value and value*1024
end
function M.collect()
    collectgarbage("collect")
end
function M.concurrency(available)
    available=available or M.available()
    if available and available<128*1024*1024 then return 1 end
    if available and available<256*1024*1024 then return 2 end
    return 3
end
function M.imagePixelLimit(available)
    available=available or M.available()
    if available and available<128*1024*1024 then return 1000000 end
    if available and available<256*1024*1024 then return 2000000 end
    return 4000000
end
function M.articlePixelBudget(available)
    available=available or M.available()
    if available and available<128*1024*1024 then return 1500000 end
    if available and available<256*1024*1024 then return 4000000 end
    return 12000000
end
function M.describe()
    local mem,rss=M.available(),M.rss()
    return string.format("可用RAM %s MB；进程RSS %s MB；Lua %d KB",
        mem and math.floor(mem/1048576) or "未知",rss and math.floor(rss/1048576) or "未知",math.floor(collectgarbage("count")))
end
return M

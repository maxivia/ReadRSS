-- Background queue for QuickRSS. Only the parent process touches the UI/cache.
-- Output is a bounded serialized file, not a pipe that can block the UI.
local ffiutil = require("ffi/util")
local UIManager = require("ui/uimanager")
local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local buffer = require("string.buffer")
local logger = require("logger")
local Trace = require("readrss/data/network_trace")
local Memory = require("readrss/data/memory")
local dir = DataStorage:getDataDir() .. "/readrss/workers"
lfs.mkdir(dir)
local Worker = { pending = {}, running = {}, seq = 0, max = 3 }
local session = tostring(os.time()) .. "-" .. tostring({}):gsub("[^%w]", "")
local function clean(job)
    os.remove(job.path)
    os.remove(job.path .. ".tmp")
    os.remove(job.path .. ".net")
end
local function result(job)
    local f = io.open(job.path, "rb")
    if not f then return nil, "Worker returned no result" end
    local data = f:read(16 * 1024 * 1024 + 1)
    f:close()
    if not data or #data > 16 * 1024 * 1024 then return nil, "Result too large" end
    local ok, out = pcall(buffer.decode, data)
    if not ok or type(out) ~= "table" then return nil, "Invalid worker result" end
    if out.ok then return out.value, out.err end
    return nil, out.err or "Worker failed"
end
local function notify(job, value, err, trace)
    if job.cancelled then return end
    local ok, why = pcall(job.callback, value, err, trace)
    if not ok then logger.warn("QuickRSS worker callback:", why) end
end
function Worker:_schedule()
    if self.scheduled or (#self.pending == 0 and #self.running == 0) then return end
    self.scheduled = true
    UIManager:scheduleIn(0.25, function()
        self.scheduled = false
        self:_poll()
    end)
end
function Worker:_start(job)
    clean(job)
    job.concurrent=#self.running+1
    job.cap=tonumber(type(job.owner)=="table" and job.owner.network_limit) or self.max
    -- Android Binder must run in the parent, never in a forked worker.
    if job.priority == 1 and type(job.owner) == "table" and job.owner.h3_base then
        pcall(function() require("readrss/data/h3_bridge").prepare(job.owner.h3_base) end)
    end
    local ok, pid = pcall(ffiutil.runInSubProcess, function()
        if job.trace then
            Trace.begin(job.path..".net")
            Trace.mark("worker begin UTC="..os.date("!%Y-%m-%dT%H:%M:%SZ").." running="..job.concurrent.." cap="..job.cap)
        end
        local good, value, err = pcall(job.task)
        if job.trace then
            Trace.mark(good and "worker return" or "worker exception="..Trace.kind(value))
            Trace.finish()
        end
        local out = good and {ok=true, value=value, err=err} or {ok=false, err=tostring(value)}
        local enc_ok, bytes = pcall(buffer.encode, out)
        if enc_ok and #bytes <= 16 * 1024 * 1024 then
            local f = io.open(job.path .. ".tmp", "wb")
            if f then
                local wrote = f:write(bytes)
                f:close()
                if wrote then os.rename(job.path .. ".tmp", job.path) end
            end
        end
    end)
    if not ok or not pid or pid <= 0 then
        clean(job)
        notify(job, nil, "Could not start background worker")
        return
    end
    job.pid = pid
    job.started = os.time()
    table.insert(self.running, job)
end
function Worker:_poll()
    for i = #self.running, 1, -1 do
        local job = self.running[i]
        if ffiutil.isSubProcessDone(job.pid) then
            table.remove(self.running, i)
            local value, err
            if job.timed_out then err = "Request timed out"
            elseif not job.cancelled then value, err = result(job) end
            local trace
            if job.trace then
                local f=io.open(job.path..".net","rb")
                if f then trace=f:read(Trace.MAX_BYTES);f:close() end
                trace=(trace or "")..(job.timed_out and "worker deadline reached\n" or "")
                if trace=="" then trace="worker trace unavailable" end
            end
            clean(job)
            notify(job, value, err, trace)
        elseif not job.cancelled and not job.timed_out and os.time() - job.started >= job.timeout then
            job.timed_out = true
            ffiutil.terminateSubProcess(job.pid)
        end
    end
    local max=math.min(self.max,Memory.concurrency())
    while #self.running < max and #self.pending > 0 do
        -- Heavy tasks (thumbnail/reader) are serialized; feeds still use
        -- all available slots when no image/reader job is running.
        local heavy=false
        for _,job in ipairs(self.running) do if job.priority>=2 then heavy=true;break end end
        local index
        for i,job in ipairs(self.pending) do
            local allowed=true
            local limit=type(job.owner)=="table" and tonumber(job.owner.network_limit)
            if job.priority==1 and limit and limit>=1 then
                local count=0
                for _,running in ipairs(self.running) do
                    if running.owner==job.owner and running.priority==1 then count=count+1 end
                end
                allowed=count<limit
            end
            if allowed and (not heavy or job.priority<2) and (not index or job.priority>self.pending[index].priority) then index=i end
        end
        if not index then break end
        self:_start(table.remove(self.pending,index))
    end
    if #self.pending == 0 and #self.running == 0 and self.awake then
        self.awake = false
        UIManager:allowStandby()
    end
    self:_schedule()
end
function Worker:submit(owner, priority, timeout, task, callback, trace)
    self.seq = self.seq + 1
    table.insert(self.pending, {
        owner=owner, priority=priority, timeout=timeout, task=task, callback=callback, trace=trace,
        path=dir .. "/" .. session .. "-" .. self.seq .. ".bin",
    })
    if not self.awake then
        self.awake = true
        UIManager:preventStandby()
    end
    self:_schedule()
end
function Worker:cancel(owner)
    for i = #self.pending, 1, -1 do
        if self.pending[i].owner == owner then table.remove(self.pending,i) end
    end
    for _, job in ipairs(self.running) do
        if job.owner == owner and not job.cancelled then
            job.cancelled = true
            ffiutil.terminateSubProcess(job.pid)
        end
    end
    self:_schedule()
end
return Worker

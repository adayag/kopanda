-- After a wake that ends a Kindle hibernation, repaints every window with a full refresh a few seconds on: the
-- Colorsoft keeps showing the sleep screen over the repaint KOReader makes at once
-- (frontend/device/kindle/device.lua:786-790). Reads Device.canDeepSleep and hibernationDelay (:654-657),
-- last_suspend_time (:845) and powerd's session tracker (:795-798).
local Device = require("device")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")

local WakeRefresh = {
    DELAY_S = 3,
    tracker = "/var/local/system/powerd/hibernate_session_tracker",
}

function WakeRefresh.redraw()
    UIManager:setDirty("all", "full")
end

-- Whether this wake ended a hibernation, as KOReader decides it (frontend/device/kindle/device.lua:794-798).
local function from_hibernation()
    if not (Device.canDeepSleep and Device.last_suspend_time > time.s(Device.hibernationDelay)) then
        return false
    end
    local mtime = lfs.attributes(WakeRefresh.tracker, "modification")
    return mtime ~= nil and math.abs(os.time() - mtime) <= 60
end

-- Called on every Resume; schedules at most one repaint, so a wake that reaches it twice repaints once.
function WakeRefresh.on_resume()
    local ok, err = pcall(function()
        if from_hibernation() then
            UIManager:unschedule(WakeRefresh.redraw)
            UIManager:scheduleIn(WakeRefresh.DELAY_S, WakeRefresh.redraw)
        end
    end)
    if not ok then
        logger.err("KoPanda: the wake refresh failed:", err)
    end
end

return WakeRefresh

-- A wake that ends a Kindle hibernation repaints every window with a full refresh WakeRefresh.DELAY_S later, as
-- KOReader decides a hibernation (frontend/device/kindle/device.lua:794-798): deep sleep supported, the last suspend
-- longer than the hibernation delay, and powerd's session tracker stamped within the last minute. Any other wake
-- schedules nothing. UIManager's scheduleIn and unschedule record their calls; os.time holds still.
describe("WakeRefresh", function()
    local harness = require("plugin_harness")
    local Device = require("device")
    local Event = require("ui/event")
    local UIManager = require("ui/uimanager")
    local lfs = require("libs/libkoreader-lfs")
    local logger = require("logger")
    local time = require("ui/time")
    local schedule_in, unschedule = UIManager.scheduleIn, UIManager.unschedule
    local saved = {
        canDeepSleep = Device.canDeepSleep,
        hibernationDelay = Device.hibernationDelay,
        last_suspend_time = Device.last_suspend_time,
    }
    local WakeRefresh, queue, now, clock
    local tracker = os.getenv("KO_HOME") .. "/hibernate_session_tracker"
    local HOUR = 3600

    -- Stamps the tracker age seconds ago.
    local function stamp(age)
        local f = assert(io.open(tracker, "w"))
        f:write("1\n")
        f:close()
        local at = now - age
        assert(lfs.touch(tracker, at, at))
    end

    local function wake(suspended_s)
        Device.last_suspend_time = time.s(suspended_s)
        UIManager:broadcastEvent(Event:new("Resume"))
    end

    before_each(function()
        harness.load()
        harness.show_fm()
        WakeRefresh = package.loaded["kopanda_wake_refresh"]
        WakeRefresh.tracker = tracker
        now = os.time()
        clock = stub(os, "time", function()
            return now
        end)
        Device.canDeepSleep, Device.hibernationDelay = true, HOUR
        stamp(5)
        queue = {}
        UIManager.scheduleIn = function(_, secs, fn)
            if fn == WakeRefresh.redraw then
                queue[#queue + 1] = { secs = secs, fn = fn }
            end
        end
        UIManager.unschedule = function(_, fn)
            for i = #queue, 1, -1 do
                if queue[i].fn == fn then
                    table.remove(queue, i)
                end
            end
        end
    end)

    after_each(function()
        clock:revert()
        UIManager.scheduleIn, UIManager.unschedule = schedule_in, unschedule
        for k, v in pairs(saved) do
            Device[k] = v
        end
        os.remove(tracker)
        harness.teardown()
    end)

    it("schedules one full repaint of every window DELAY_S after a hibernation wake", function()
        wake(HOUR + 1)
        assert.equals(1, #queue)
        assert.equals(WakeRefresh.DELAY_S, queue[1].secs)
        local dirty = {}
        local set_dirty = UIManager.setDirty
        UIManager.setDirty = function(_, widget, mode)
            dirty[#dirty + 1] = { widget, mode }
        end
        finally(function()
            UIManager.setDirty = set_dirty
        end)
        queue[1].fn()
        assert.same({ { "all", "full" } }, dirty)
    end)

    it("schedules nothing when the suspend lasted exactly the hibernation delay", function()
        wake(HOUR)
        assert.same({}, queue)
    end)

    it("schedules nothing when the tracker was stamped more than a minute ago, and does at a minute", function()
        stamp(61)
        wake(HOUR + 1)
        assert.same({}, queue)
        stamp(60)
        wake(HOUR + 1)
        assert.equals(1, #queue)
    end)

    it("schedules nothing without deep sleep or without a tracker", function()
        Device.canDeepSleep = false
        wake(HOUR + 1)
        assert.same({}, queue)
        Device.canDeepSleep = true
        os.remove(tracker)
        wake(HOUR + 1)
        assert.same({}, queue)
    end)

    it("keeps one repaint pending when the wake reaches it twice", function()
        wake(HOUR + 1)
        wake(HOUR + 1)
        assert.equals(1, #queue)
    end)

    it("logs a failing check and lets the wake go on", function()
        Device.hibernationDelay = nil
        local err = spy.on(logger, "err")
        finally(function()
            err:revert()
        end)
        assert.has_no.errors(function()
            wake(HOUR + 1)
        end)
        assert.same({}, queue)
        assert.spy(err).was_called(1)
        assert.equals("KoPanda: the wake refresh failed:", err.calls[1].vals[1])
    end)
end)

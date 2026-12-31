-- Keyboard resizing and suppression of duplicate window-moved notifications.
--
-- Programmatic frame changes (e.g. quick throw) fire the same windowMoved
-- events as a manual drag, which would make the tile-resize module drag
-- neighbours along. Before such a change, the mover calls suspend(winId); the
-- tile module checks isSuspended(winId) and skips coupling for that window.
--
-- It is time-based because the windowMoved events arrive asynchronously, a
-- little after the setFrame call that triggered them.

local cfg = require("config")
local layout = require("lib.tile_layout")
local M = {frames = {}} -- also the baseline for the asynchronous drag watcher

local expiry = {}     -- winId -> time after which suppression lapses
local DEFAULT = 0.7   -- seconds

function M.suspend(winId, dur)
    if not winId then return end
    expiry[winId] = hs.timer.secondsSinceEpoch() + (dur or DEFAULT)
end

function M.isSuspended(winId)
    local t = expiry[winId]
    if not t then return false end
    if hs.timer.secondsSinceEpoch() > t then
        expiry[winId] = nil
        return false
    end
    return true
end

local function write(win, frame)
    local id = win:id()
    M.suspend(id)
    win:setFrame(frame, 0)
    local actual = win:frame()
    M.frames[id] = actual
    return actual
end

local function inside(f, bounds)
    return f.x >= bounds.x and f.y >= bounds.y
       and f.x + f.w <= bounds.x + bounds.w and f.y + f.h <= bounds.y + bounds.h
end

-- Enumerating all applications on every 20ms timer tick is expensive. Reuse
-- the window list during a hold, but read current frames before each plan.
local function snapshot(win, bounds, gesture)
    local id = win:id()
    local now = hs.timer.secondsSinceEpoch()
    local list
    if gesture and gesture.id == id and now < gesture.refresh then
        list = gesture.windows
    else
        list = {}
        for _, n in ipairs(hs.window.visibleWindows()) do
            if n:id() and n:id() ~= id and n:isStandard() and not n:isFullScreen() then
                list[#list+1] = n
            end
        end
        if gesture then
            gesture.id, gesture.windows, gesture.refresh = id, list, now + 0.25
        end
    end
    local windows, frames = {win}, {win:frame()}
    for _, n in ipairs(list) do
        if n:id() and n:isVisible() then
            local f = n:frame()
            if f and inside(f, bounds) then
                windows[#windows+1], frames[#frames+1] = n, f
            end
        end
    end
    return windows, frames
end

-- Validate every write against the actual AX frame. Some apps silently clamp
-- sizes, ignore moves, or disappear mid-operation. Undo attempted writes in
-- reverse order, including the one that failed, before accepting another step.
local function apply(windows, frames, targets)
    local attempted, undo = {}, {}
    for i, win in ipairs(windows) do
        local old, target = frames[i], targets[i]
        if not layout.equal(old, target) then
            local ok = pcall(function()
                assert(layout.equal(win:frame(), old))
                attempted[#attempted+1] = i
                assert(layout.equal(write(win, target), target))
                undo[win:id()] = {from = target, to = old}
            end)
            if not ok then
                for j = #attempted, 1, -1 do
                    local k = attempted[j]
                    pcall(write, windows[k], frames[k])
                end
                return false
            end
        end
    end
    return next(undo) ~= nil, undo
end

-- A move to another slot, including switching sides, is a placement. It
-- must not pull a neighbour through the old position of the focused window.
local function relocating(old, f)
    local dx, dy = f.x - old.x, f.y - old.y
    return (old.w == f.w and old.h == f.h)
        or (dx > 1 and dx + f.w - old.w > 1) or (dx < -1 and dx + f.w - old.w < -1)
        or (dy > 1 and dy + f.h - old.h > 1) or (dy < -1 and dy + f.h - old.h < -1)
end

-- A gesture table identifies held Ctrl+Option grow/shrink. Discrete snaps
-- return the exact group that Ctrl+Option+Delete can safely restore.
function M.resize(win, target, gesture, independent)
    local old = win:frame()
    local function alone()
        write(win, target)
        return true
    end
    local conf = cfg.tile or {}
    if independent or conf.enabled == false or (not gesture and relocating(old, target))
        or not win:isStandard() or win:isFullScreen() or hs.eventtap.checkKeyboardModifiers().cmd then
        return alone()
    end
    local screen = win:screen()
    local bounds = screen and screen:frame()
    if not bounds or not inside(old, bounds) or (not gesture and not inside(target, bounds)) then
        return alone()
    end
    if gesture and gesture.blocked == win:id() then return false end
    local windows, frames = snapshot(win, bounds, gesture)
    -- Hammerspoon floors each field of a rect before setting it.
    local requested = {x = math.floor(target.x), y = math.floor(target.y),
                       w = math.floor(target.w), h = math.floor(target.h)}
    local targets = layout.plan(frames, requested, gesture ~= nil, conf)
    if targets == nil then return alone() end
    if not targets then return false end
    local ok, undo = apply(windows, frames, targets)
    if gesture and not ok then gesture.blocked = win:id() end
    return ok, undo
end

-- Never apply old neighbour coordinates to a new layout or a different Space.
function M.restore(win, undo)
    local screen = win:screen()
    if not screen or not undo[win:id()] then return false end
    local windows, frames = snapshot(win, screen:frame())
    local targets, found = {}, {}
    for i, n in ipairs(windows) do
        local change = undo[n:id()]
        if change then
            if not layout.equal(frames[i], change.from) then return false end
            found[n:id()] = true
        end
        targets[i] = change and change.to or frames[i]
    end
    for id in pairs(undo) do if not found[id] then return false end end
    return apply(windows, frames, targets)
end

return M

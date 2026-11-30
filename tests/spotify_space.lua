-- Run from the repo root with luajit tests/spotify_space.lua.
-- The app-window helper and Space transitions are simulated at the OS boundary.
local spotifyID, otherID = 1001, 1002
local desktops, windows, moved, created, frame, resizeCalls, positionCalls, shortcut
local bounds = {x = 0, y = 30, w = 5120, h = 1410}
local screen = {frame = function() return bounds end}
local rect = {__eq = function(a, b)
    return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end}
local function rectangle(x, y, w, h)
    return setmetatable({x = x, y = y, w = w, h = h}, rect)
end
local app = {bundleID = function() return "com.spotify.client" end}
local win = {
    id = function() return spotifyID end,
    application = function() return app end,
    isFullScreen = function() return false end,
    screen = function() return screen end,
    frame = function()
        return rectangle(frame.x, frame.y, frame.w, frame.h)
    end,
    setSize = function(_, w, h)
        resizeCalls = resizeCalls + 1
        -- Ignore the first resize as can happen during a Space transition.
        if resizeCalls > 1 then frame.w, frame.h = w, h end
    end,
    setTopLeft = function(_, x, y)
        positionCalls = positionCalls + 1
        frame.x, frame.y = x, y
    end,
    raise = function(self) return self end,
    focus = function() end,
}

local watcher = {start = function() end, enable = function() end}
local watcherAPI = {new = function() return watcher end}
package.loaded["lib.coupling"] = {suspend = function(id) assert(id == spotifyID) end}
package.loaded["hs.spaces"] = {
    screensHaveSeparateSpaces = function() return true end,
    spacesForScreen = function(s) assert(s == screen) return desktops end,
    spaceType = function(id) return id == 99 and "fullscreen" or "user" end,
    windowsForSpace = function(id, minimized) assert(minimized == false) return windows[id] end,
    addSpaceToScreen = function(s)
        assert(s == screen)
        desktops[#desktops + 1] = 42
        windows[42] = {}
        created = created + 1
        return true
    end,
    closeMissionControl = function() end,
    gotoSpace = function(id) assert(id == moved) return true end,
}

hs = {
    configdir = ".", printf = function() end, alert = {show = error},
    geometry = {rect = rectangle},
    window = {frontmostWindow = function() return win end},
    application = {frontmostApplication = function() return app end, watcher = watcherAPI},
    hotkey = {new = function(_, _, callback) shortcut = callback return watcher end},
    eventtap = {new = watcherAPI.new, event = {types = {keyDown = 1, keyUp = 2}}},
    timer = {doAfter = function(_, callback) callback() end},
    task = {new = function(_, callback, args)
        return {start = function()
            if args[1] == "--app-windows" then
                callback(0, table.concat(args, "\n", 2), "")
            else
                assert(tonumber(args[1]) == spotifyID)
                moved = assert(tonumber(args[2]))
                frame = {x = -1550, y = 55, w = 500, h = 400}
                callback(0, "verified", "")
            end
            return true
        end}
    end},
}

local module = require("modules.spotify_space")
module.start()
local wideShort = rectangle(1500, 391, 2120, 688)
local preferred = rectangle(1549, 131, 2022, 1208)
local function check(order, contents, expectedMove, expectedCreated, start, expected)
    desktops, windows, created, moved = order, contents, 0, nil
    resizeCalls, positionCalls = 0, 0
    start, expected = start or wideShort, expected or preferred
    frame = rectangle(start.x, start.y, start.w, start.h)
    shortcut()
    assert(not module.busy)
    assert(moved == expectedMove and created == expectedCreated)
    assert(win:frame() == expected)
    if not expectedMove and start == expected then
        assert(resizeCalls == 0 and positionCalls == 0)
    end
end

check({8}, {[8] = {spotifyID, otherID}}, 42, 1)
check({8}, {[8] = {spotifyID}}, nil, 0)
check({8, 3}, {[3] = {otherID, spotifyID}}, 42, 1)
check({8, 3}, {[3] = {spotifyID}}, nil, 0)
check({8, 3}, {[3] = {otherID}}, 42, 1)
check({8, 3, 99}, {[3] = {}}, 3, 0)
check({8, 3}, {[3] = {spotifyID}}, nil, 0, preferred)

bounds = {x = -1600, y = 30, w = 1600, h = 1000}
local compact = rectangle(-1438.5, 94.5, 1100.5, 700.5)
check({8, 3}, {[3] = {}}, 3, 0, compact, compact)
print("Spotify Desktop placement checks passed")

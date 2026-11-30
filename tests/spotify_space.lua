-- Run from the repo root with luajit tests/spotify_space.lua.
-- The app-window helper and Space transitions are simulated at the OS boundary.
local spotifyID, otherID = 1001, 1002
local desktops, windows, moved, created, resized, shortcut
local screen = {frame = function() return {x = -1600, y = 30, w = 1600, h = 1000} end}
local size
local app = {bundleID = function() return "com.spotify.client" end}
local win = {
    id = function() return spotifyID end,
    application = function() return app end,
    isFullScreen = function() return false end,
    screen = function() return screen end,
    size = function() return {w = size.w, h = size.h} end,
    setFrame = function(_, frame) resized = frame end,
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
    window = {frontmostWindow = function() return win end},
    application = {frontmostApplication = function() return app end, watcher = watcherAPI},
    hotkey = {new = function(_, _, callback) shortcut = callback return watcher end},
    eventtap = {new = watcherAPI.new, event = {types = {keyDown = 1, keyUp = 2}}},
    screen = {watcher = watcherAPI},
    timer = {doAfter = function(_, callback) callback() end},
    task = {new = function(_, callback, args)
        return {start = function()
            if args[1] == "--app-windows" then
                callback(0, table.concat(args, "\n", 2), "")
            else
                assert(tonumber(args[1]) == spotifyID)
                moved = assert(tonumber(args[2]))
                -- Simulate the OS changing the size during the move.
                size = {w = 500, h = 400}
                callback(0, "verified", "")
            end
            return true
        end}
    end},
}

local module = require("modules.spotify_space")
module.start()
local function check(order, contents, expectedMove, expectedCreated)
    desktops, windows, created, moved, resized = order, contents, 0, nil, nil
    size = {w = 1100, h = 700}
    shortcut()
    assert(not module.busy)
    assert(moved == expectedMove and created == expectedCreated)
    if expectedMove then
        assert(resized.w == 1100 and resized.h == 700)
        assert(resized.x == -1350 and resized.y == 180)
    else
        assert(resized == nil)
    end
end

check({8}, {[8] = {spotifyID, otherID}}, 42, 1)
check({8}, {[8] = {spotifyID}}, nil, 0)
check({8, 3}, {[3] = {otherID, spotifyID}}, 42, 1)
check({8, 3}, {[3] = {spotifyID}}, nil, 0)
check({8, 3}, {[3] = {otherID}}, 42, 1)
check({8, 3, 99}, {[3] = {}}, 3, 0)
print("Spotify Desktop placement checks passed")

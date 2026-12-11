-- Quick throw: hold Cmd+Option to lock the cursor (white dot), move the mouse
-- in a direction to fling the window under the cursor into a target zone.
-- Release the modifiers to commit the previewed zone.

local cfg      = require("config")
local util     = require("lib.util")
local coupling = require("lib.coupling")
local halfAndQuarterZones = require("lib.half_and_quarter_zones")

local log = util.logger("throw")

local M = {}

-- Replaced by start() once its private gesture state has been created. Other
-- Cmd+Option features use this to ensure a keyboard chord cannot commit a throw.
function M.cancel() end

function M.start()
    local profiles = cfg.throw.profiles or {}
    local deadzone = cfg.throw.deadzone
    local animation = cfg.throw.animation or 0

    -- State
    local active = false
    local origin = nil
    local window = nil
    local dir    = nil
    local timer  = nil
    local inputTap = nil
    local count  = 0
    local zones  = nil   -- zone set for the screen of the current throw

    local function zonesForScreen(screen)
        if not screen then return nil end
        local ff = screen:fullFrame()
        for _, p in ipairs(profiles) do
            if math.abs(ff.w - p.screen.w) < 2 and math.abs(ff.h - p.screen.h) < 2 then
                return p.zones
            end
        end
        if screen:getUUID() == cfg.throw.macBookDisplayUUID then
            return halfAndQuarterZones(screen:frame())
        end
        return nil
    end

    -- Persistent overlay canvases, created once and reused (never recreated per
    -- throw -- doing that previously caused Hammerspoon to lag after a few uses).
    local dotSize = 28
    local dotC = dotSize / 2
    local dot = hs.canvas.new({x = 0, y = 0, w = dotSize, h = dotSize})
    dot:appendElements(
        {   -- soft white glow
            type = "circle", action = "fill",
            center = {x = dotC, y = dotC}, radius = 9,
            fillColor = {red = 1, green = 1, blue = 1, alpha = 0.25},
        },
        {   -- white core
            type = "circle", action = "fill",
            center = {x = dotC, y = dotC}, radius = 4.5,
            fillColor = {red = 1, green = 1, blue = 1, alpha = 0.98},
        }
    )
    dot:level(hs.canvas.windowLevels.overlay)

    local preview = hs.canvas.new({x = 0, y = 0, w = 100, h = 100})
    preview[1] = {
        type = "rectangle", action = "strokeAndFill",
        fillColor   = util.rgba(cfg.accent, 0.18),
        strokeColor = util.rgba(cfg.accent, 0.9),
        strokeWidth = 4,
        roundedRectRadii = {xRadius = 12, yRadius = 12},
    }
    preview:level(hs.canvas.windowLevels.overlay)

    local function showDot(pt)
        dot:topLeft({x = pt.x - dotC, y = pt.y - dotC})
        dot:show()
    end

    local function showPreview(zone)
        if not zone then preview:hide(); return end
        preview:frame(zone)
        preview:show()
    end

    -- 8-way direction picker. A flick counts as diagonal when its smaller axis
    -- is at least tan(22.5deg) of its larger one (i.e. within the 45deg wedge).
    local DIAG_RATIO = 0.414
    local function pickDirection(pt)
        local dx = pt.x - origin.x
        local dy = pt.y - origin.y
        local ax, ay = math.abs(dx), math.abs(dy)
        if math.max(ax, ay) < deadzone then
            return nil
        end
        if math.min(ax, ay) / math.max(ax, ay) > DIAG_RATIO then
            local v = dy < 0 and "top" or "bottom"
            local h = dx < 0 and "left" or "right"
            return v .. h   -- topleft / topright / bottomleft / bottomright
        elseif ax >= ay then
            return dx < 0 and "left" or "right"
        else
            return dy < 0 and "up" or "down"
        end
    end

    -- Topmost visible standard window whose frame contains the given point.
    local function windowUnderPoint(pt)
        for _, win in ipairs(hs.window.orderedWindows()) do
            if win:isStandard() and win:isVisible() then
                local f = win:frame()
                if pt.x >= f.x and pt.x <= f.x + f.w
                    and pt.y >= f.y and pt.y <= f.y + f.h then
                    return win
                end
            end
        end
        return nil
    end

    local function endThrow(shouldCommit)
        if not active then return end
        active = false
        if timer then timer:stop(); timer = nil end
        local target = dir and zones[dir]
        if shouldCommit ~= false and target and window then
            coupling.suspend(window:id())  -- don't drag neighbours on a throw
            local ok, err = pcall(function()
                window:setFrame(target, animation)
                window:raise()   -- bring it above the other windows at that spot
                window:focus()   -- and make it the active window
            end)
            log("endThrow #%d: dir=%s ok=%s err=%s", count, tostring(dir), tostring(ok), tostring(err))
        else
            log("endThrow #%d: no commit (dir=%s win=%s)", count, tostring(dir), tostring(window))
        end
        dot:hide()
        preview:hide()
        origin, window, dir = nil, nil, nil
    end

    M.cancel = function()
        if active then endThrow(false) end
    end

    local function tick()
        if not active then return end
        -- Commit the moment Cmd or Option is released (polled, so never missed).
        local mods = hs.eventtap.checkKeyboardModifiers()
        if not (mods.cmd and mods.alt) then
            endThrow()
            return
        end
        local d = pickDirection(hs.mouse.absolutePosition())
        if d ~= dir then
            dir = d
            showPreview(d and zones[d] or nil)
        end
    end

    local function startThrow()
        if active then
            log("startThrow IGNORED: already active (count=%d)", count)
            return
        end
        count = count + 1
        origin = hs.mouse.absolutePosition()

        -- Only activate on a display that has a matching throw profile.
        zones = zonesForScreen(hs.mouse.getCurrentScreen())
        if not zones then
            log("startThrow #%d: no throw profile for current screen -- ignoring", count)
            return
        end

        window = windowUnderPoint(origin)
        if not window then
            log("startThrow #%d: no window under cursor at (%.0f,%.0f)", count, origin.x, origin.y)
            return
        end
        active = true
        dir = nil
        showDot(origin)
        showPreview(nil)
        timer = hs.timer.doEvery(0.02, function()
            local ok, err = pcall(tick)
            if not ok then log("tick ERROR #%d: %s", count, tostring(err)) end
        end)
        log("startThrow #%d: win=[%s]", count, tostring(window:title()))
    end

    -- Activate as soon as Cmd+Option (and nothing else) is held; the timer
    -- commits on release. This also catches release via the flagsChanged event.
    inputTap = hs.eventtap.new({
        hs.eventtap.event.types.flagsChanged,
        hs.eventtap.event.types.keyDown,
    }, function(e)
        local ok, err = pcall(function()
            -- A real keyboard shortcut that begins with Cmd+Option takes
            -- precedence over the mouse gesture. Do not consume the key event;
            -- Chrome extensions and other apps still need to receive it.
            if e:getType() == hs.eventtap.event.types.keyDown then
                if active then endThrow(false) end
                return
            end

            local f = e:getFlags()
            if f.cmd and f.alt and not f.ctrl and not f.shift then
                startThrow()
            elseif active and not (f.cmd and f.alt) then
                endThrow()
            end
        end)
        if not ok then log("inputTap ERROR: %s", tostring(err)) end
        return false
    end)
    inputTap:start()
    log("inputTap started, enabled=%s", tostring(inputTap:isEnabled()))

    -- Watchdog: macOS will disable an eventtap if a callback ever stalls (the
    -- classic "stops working after a while"). Detect and re-enable it.
    hs.timer.doEvery(1, function()
        if inputTap and not inputTap:isEnabled() then
            log("WATCHDOG: inputTap was DISABLED -- re-enabling")
            inputTap:start()
        end
    end)

    -- Manual state dump
    hs.hotkey.bind(cfg.mods.debugKey, "d", function()
        log("STATE DUMP: count=%d active=%s timer=%s inputTapEnabled=%s",
            count, tostring(active), tostring(timer ~= nil),
            tostring(inputTap and inputTap:isEnabled()))
    end)
end

return M

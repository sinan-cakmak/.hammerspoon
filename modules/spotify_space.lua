-- Fn+F and Ctrl+Cmd+F place Spotify alone on the rightmost Desktop of its display.

local spaces = require("hs.spaces")
local coupling = require("lib.coupling")
local spotifySize = require("config").spotifySize

local MOVE_HELPER = hs.configdir .. "/bin/move-window-to-space"
local M = { busy = false }

local SPOTIFY_BUNDLE_ID = "com.spotify.client"
local SETTLE_DELAY = 0.7
local FRAME_ATTEMPTS = 4
local SPACE_POLL_DELAY = 0.1
local SPACE_POLL_ATTEMPTS = 20

local function logError(message, detail)
    hs.alert.show(message)
    hs.printf("[spotify_space] %s: %s", message, tostring(detail))
end

local function isSpotify(app)
    return app and app:bundleID() == SPOTIFY_BUNDLE_ID
end

local function windowID(win)
    if not win then return nil end
    local ok, id = pcall(function() return win:id() end)
    return ok and id or nil
end

-- A Space switch and the subsequent focus change can both alter the frame.
-- Read it back after focus settles, and retry if macOS ignores a write.
local function applyFrame(win, frame, attemptsLeft)
    M.frameTimer = hs.timer.doAfter(0.2, function()
        local id = windowID(win)
        if not id then
            M.busy = false
            return
        end

        local actual = win:frame()
        if actual == frame then
            M.busy = false
            return
        end
        if attemptsLeft == 0 then
            M.busy = false
            logError("Could not apply Spotify’s window position and size",
                string.format("wanted %s, got %s", tostring(frame), tostring(actual)))
            return
        end

        coupling.suspend(id)
        -- setFrame rounds to whole points. These setters preserve fractional
        -- coordinates too, and positioning last accounts for resize constraints.
        win:setSize(frame.w, frame.h)
        win:setTopLeft(frame.x, frame.y)
        applyFrame(win, frame, attemptsLeft - 1)
    end)
end

local function finishMove(win, frame)
    M.settleTimer = hs.timer.doAfter(SETTLE_DELAY, function()
        if not windowID(win) then
            M.busy = false
            return
        end
        win:raise():focus()
        applyFrame(win, frame, FRAME_ATTEMPTS)
    end)
end

local function moveToSpace(win, targetSpace, frame, missionControlIsOpen)
    local id = windowID(win)
    if not id then
        if missionControlIsOpen then spaces.closeMissionControl() end
        M.busy = false
        logError("Could not move Spotify to its Desktop", "Spotify window disappeared")
        return
    end

    local function startVerifiedMove()
        M.moveTask = hs.task.new(
            MOVE_HELPER,
            function(exitCode, stdout, stderr)
                if exitCode ~= 0 then
                    local detail = stderr and stderr:gsub("%s+$", "") or ""
                    if detail == "" then detail = "helper exited with status " .. exitCode end
                    M.busy = false
                    logError("Could not move Spotify to its Desktop", detail)
                    return
                end

                hs.printf("[spotify_space] %s", (stdout or "move verified"):gsub("%s+$", ""))

                local switched, started, switchError = pcall(spaces.gotoSpace, targetSpace)
                if not switched or not started then
                    M.busy = false
                    logError(
                        "Spotify moved, but its Desktop could not be opened",
                        switchError or started
                    )
                    return
                end

                finishMove(win, frame)
            end,
            {tostring(id), tostring(targetSpace)}
        )

        if not M.moveTask or not M.moveTask:start() then
            M.busy = false
            logError("Could not start Spotify's Desktop move", MOVE_HELPER)
        end
    end

    if missionControlIsOpen then
        spaces.closeMissionControl()
        M.moveDelayTimer = hs.timer.doAfter(0.35, startVerifiedMove)
    else
        startVerifiedMove()
    end
end

local function rightmostDesktop(screenSpaces)
    for index = #screenSpaces, 1, -1 do
        local id = screenSpaces[index]
        local kind, err = spaces.spaceType(id)
        if not kind then return nil, err end
        if kind == "user" then return id end
    end
    return nil, "no regular Desktop on this display"
end

local function waitForNewSpace(win, screen, knownSpaces, frame, attemptsLeft)
    local current = spaces.spacesForScreen(screen)
    local rightmost = current and rightmostDesktop(current)
    if rightmost and not knownSpaces[rightmost] then
        moveToSpace(win, rightmost, frame, true)
        return
    end

    if attemptsLeft <= 0 then
        spaces.closeMissionControl()
        M.busy = false
        logError("Could not identify Spotify's new Desktop", "new Space did not appear")
        return
    end

    M.spacePollTimer = hs.timer.doAfter(SPACE_POLL_DELAY, function()
        waitForNewSpace(win, screen, knownSpaces, frame, attemptsLeft - 1)
    end)
end

local function createDesktop(win, screen, existingSpaces, frame)
    local knownSpaces = {}
    for _, spaceID in ipairs(existingSpaces) do knownSpaces[spaceID] = true end

    local added, addError = spaces.addSpaceToScreen(screen, false)
    if not added then
        spaces.closeMissionControl()
        M.busy = false
        logError("Could not create a Desktop for Spotify", addError)
        return
    end

    waitForNewSpace(win, screen, knownSpaces, frame, SPACE_POLL_ATTEMPTS)
end

local function preferredFrame(win, screen)
    local bounds = screen:frame()
    if bounds.w < spotifySize.w or bounds.h < spotifySize.h then
        return win:frame()
    end
    return hs.geometry.rect(
        bounds.x + math.floor((bounds.w - spotifySize.w) / 2),
        bounds.y + math.floor((bounds.h - spotifySize.h) / 2),
        spotifySize.w, spotifySize.h
    )
end

local function placeSpotify(win)
    local screen = win:screen()
    local frame = preferredFrame(win, screen)
    local screenSpaces, listError = spaces.spacesForScreen(screen)
    local target, err = rightmostDesktop(screenSpaces or {})
    if not target then
        M.busy = false
        logError("Could not read the rightmost Desktop", listError or err)
        return
    end

    -- Space membership works off-screen. Filter its IDs by window layer to
    -- avoid mistaking the desktop wallpaper or menu bar for another app.
    local ids, windowError = spaces.windowsForSpace(target, false)
    if not ids then
        M.busy = false
        logError("Could not inspect the rightmost Desktop", windowError)
        return
    end
    local args = {"--app-windows"}
    for _, id in ipairs(ids) do args[#args + 1] = tostring(id) end
    M.inspectTask = hs.task.new(MOVE_HELPER, function(code, stdout, stderr)
        local id = windowID(win)
        if code ~= 0 or not id then
            M.busy = false
            logError("Could not inspect the rightmost Desktop", code ~= 0 and stderr or "Spotify window disappeared")
            return
        end

        local alreadyThere = false
        for other in stdout:gmatch("%d+") do
            if tonumber(other) ~= id then
                createDesktop(win, screen, screenSpaces, frame)
                return
            end
            alreadyThere = true
        end
        if alreadyThere then
            applyFrame(win, frame, FRAME_ATTEMPTS)
        else
            moveToSpace(win, target, frame, false)
        end
    end, args)
    if not M.inspectTask or not M.inspectTask:start() then
        M.busy = false
        logError("Could not inspect the rightmost Desktop", MOVE_HELPER)
    end
end

local function handleSpotifyShortcut()
    if M.busy then return end

    local win = hs.window.frontmostWindow()
    if not win or not isSpotify(win:application()) then return end

    M.busy = true

    -- If Spotify was already in native fullscreen before this module loaded,
    -- leave fullscreen first and retry after macOS finishes the transition.
    if win:isFullScreen() then
        win:setFullScreen(false)
        M.fullscreenTimer = hs.timer.doAfter(1.2, function()
            M.busy = false
            handleSpotifyShortcut()
        end)
        return
    end

    if not spaces.screensHaveSeparateSpaces() then
        M.busy = false
        logError(
            "Spotify Spaces needs ‘Displays have separate Spaces’ enabled",
            "System Settings > Desktop & Dock > Mission Control"
        )
        return
    end

    placeSpotify(win)
end

local function setHotkeysEnabled(app)
    for _, hotkey in ipairs(M.hotkeys) do
        if isSpotify(app) then
            hotkey:enable()
        else
            hotkey:disable()
        end
    end
end

-- hs.hotkey does not support Fn as a modifier, so catch Fn+F at the event level.
-- Dispatch asynchronously so the event callback returns before Mission Control
-- begins its animation.
local function handleFnFullScreen(event)
    local eventType = event:getType()
    local keyCode = event:getKeyCode()

    if M.swallowFnF and keyCode == hs.keycodes.map.f then
        if eventType == hs.eventtap.event.types.keyUp then
            M.swallowFnF = false
            if M.fnResetTimer then M.fnResetTimer:stop() end
        end
        return true
    end

    if eventType ~= hs.eventtap.event.types.keyDown or keyCode ~= hs.keycodes.map.f then
        return false
    end

    local flags = event:getFlags()
    if not flags.fn or flags.cmd or flags.ctrl or flags.alt or flags.shift then
        return false
    end

    if not isSpotify(hs.application.frontmostApplication()) then return false end

    M.swallowFnF = true
    M.fnResetTimer = hs.timer.doAfter(1, function() M.swallowFnF = false end)
    M.fnDispatchTimer = hs.timer.doAfter(0, handleSpotifyShortcut)
    return true
end

function M.start()
    M.hotkeys = {
        hs.hotkey.new({"ctrl", "cmd"}, "f", handleSpotifyShortcut),
    }

    M.appWatcher = hs.application.watcher.new(function(_, event, app)
        if event == hs.application.watcher.activated then
            setHotkeysEnabled(app)
        end
    end)
    M.appWatcher:start()
    setHotkeysEnabled(hs.application.frontmostApplication())

    M.fnTap = hs.eventtap.new({
        hs.eventtap.event.types.keyDown,
        hs.eventtap.event.types.keyUp,
    }, handleFnFullScreen)
    M.fnTap:start()
end

return M

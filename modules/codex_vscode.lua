-- Open the focused Codex chat's checkout in VS Code or a new Warp tab.
local cfg = require("config")
local projects = require("lib.codex_projects")
local M = {}
local CODEX_BUNDLE_ID = "com.openai.codex"
local NO_PROJECT = "Select a local Codex project first"

-- Electron wraps its app document in native views. Stop at the first web area
-- so embedded browser tabs and other windows never supply the selection.
local function appDocument(window)
    local node = window
    for _ = 1, 16 do
        if not node then break end
        if node:attributeValue("AXRole") == "AXWebArea" then return node end
        local children = node:attributeValue("AXChildren")
        node = children and children[1]
    end
end

local function search(node, key, text)
    return node:parameterizedAttributeValue("AXUIElementsForSearchPredicate", {
        AXSearchKey = key, AXSearchText = text,
        AXDirection = "AXDirectionNext", AXResultsLimit = 10,
    }) or {}
end

-- Chromium puts the accessible description in a binary NSKeyedArchiver
-- property list. Read the strings without deserializing any archived objects.
local function description(button)
    local data = button:attributeValue("AXCustomContent")
    if type(data) ~= "string" then return nil end
    local archive = hs.plist.readString(data, true)
    for _, value in ipairs(archive and archive["$objects"] or {}) do
        if type(value) == "string" and value ~= "$null" and value ~= "description" then
            return value
        end
    end
end

local function chatProject(banner)
    for _, toolbar in ipairs(search(banner, "AXToolbarSearchKey", "Chat toolbar")) do
        if toolbar:attributeValue("AXRole") == "AXToolbar"
            and toolbar:attributeValue("AXTitle") == "Chat toolbar" then
            for _, button in ipairs(toolbar:attributeValue("AXChildren") or {}) do
                if button:attributeValue("AXRole") == "AXPopUpButton" then
                    local name = (description(button) or ""):match("^Project: (.+)$")
                    if name then return name, button:attributeValue("AXTitle") end
                end
            end
        end
    end
end

-- A new chat has no thread yet. Its project picker sits alongside Location
-- in the composer. Limit the search to that row, away from chat content.
local function draftProject(main)
    for _, button in ipairs(search(main, "AXButtonSearchKey", "Location")) do
        if button:attributeValue("AXRole") == "AXPopUpButton"
            and button:attributeValue("AXTitle") == "Location" then
            if description(button) ~= "This computer" then return nil end
            local row = button:attributeValue("AXParent")
            if not row then return nil end
            for _, picker in ipairs(search(row, "AXButtonSearchKey", "Change project:")) do
                if picker:attributeValue("AXRole") == "AXPopUpButton" then
                    return (picker:attributeValue("AXTitle") or ""):match("^Change project: (.+)$")
                end
            end
        end
    end
end

local function windowProject(window)
    local doc = appDocument(window)
    if not doc then return nil end
    for _, area in ipairs(search(doc, "AXLandmarkSearchKey")) do
        local role = area:attributeValue("AXSubrole")
        if role == "AXLandmarkBanner" then
            local name, title = chatProject(area)
            if name then return name, title end
        elseif role == "AXLandmarkMain" then
            return draftProject(area)
        end
    end
end

function M.currentProjectPath(application)
    local app = hs.axuielement.applicationElement(application or CODEX_BUNDLE_ID)
    local window = app and app:attributeValue("AXFocusedWindow")
    local readable, name, title = pcall(windowProject, window)
    if not readable then return nil, "Could not read the focused Codex chat" end
    if not name then return nil, NO_PROJECT end
    local ok, path, err = pcall(projects.folder, name, title)
    if not ok then
        hs.printf("[codex_vscode] lookup failed: %s", tostring(path))
        return nil, "Could not read Codex's local projects"
    end
    return path, err
end

local function isCodex(app)
    return app ~= nil and app:bundleID() == CODEX_BUNDLE_ID
end

local tasks = {}
local function openFolder(target)
    local app = hs.application.frontmostApplication()
    if not isCodex(app) then return end
    local path, err = M.currentProjectPath(app)
    if not path then hs.alert.show(err); return end
    if hs.fs.attributes(path, "mode") ~= "directory" then
        hs.alert.show("The Codex chat's folder is unavailable")
        return
    end
    local args = {"-a", target, path}
    if target == "Warp" then
        -- A deep link starts a fresh tab without typing into an existing shell.
        args = {"-b", "dev.warp.Warp-Stable", "warp://action/new_tab?path=" .. hs.http.encodeForQuery(path)}
    end
    local task
    task = hs.task.new("/usr/bin/open", function(exitCode, _, stderr)
        tasks[task] = nil
        if exitCode ~= 0 then
            hs.alert.show("Could not open the folder in " .. target)
            hs.printf("[codex_vscode] open failed: %s", tostring(stderr))
        end
    end, args)
    if task then tasks[task] = true end
    if not task or not task:start() then
        if task then tasks[task] = nil end
        hs.alert.show("Could not launch " .. target)
    end
end

function M.openProject() openFolder("Visual Studio Code") end
function M.openWarp() openFolder("Warp") end

function M.start()
    if M.hotkey then return end
    M.hotkey = hs.hotkey.new(cfg.mods.codexOpenCode or {"ctrl", "alt", "cmd"}, "v", M.openProject)
    M.warpHotkey = hs.hotkey.new(cfg.mods.codexOpenWarp or {"ctrl", "alt", "cmd"}, "w", M.openWarp)
    local function updateHotkey()
        if isCodex(hs.application.frontmostApplication()) then
            M.hotkey:enable()
            M.warpHotkey:enable()
        else
            M.hotkey:disable()
            M.warpHotkey:disable()
        end
    end
    M.watcher = hs.application.watcher.new(function(_, event)
        if event == hs.application.watcher.activated
            or event == hs.application.watcher.deactivated then
            hs.timer.doAfter(0, updateHotkey)
        end
    end)
    M.watcher:start()
    updateHotkey()
end

return M

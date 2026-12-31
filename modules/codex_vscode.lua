-- Ctrl+Option+Cmd+V opens the focused Codex chat's primary source in VS Code.
local cfg = require("config")
local M = {}
local CODEX_BUNDLE_ID = "com.openai.codex"
local CODEX_HOME = os.getenv("CODEX_HOME") or (os.getenv("HOME") .. "/.codex")
local NO_PROJECT = "Select a local Codex project first"
local NO_FOLDER = "Could not find the selected project's main folder"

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
                    if name then return name end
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
            local name = chatProject(area)
            if name then return name end
        elseif role == "AXLandmarkMain" then
            return draftProject(area)
        end
    end
end

-- Codex moved the project catalog to the versioned app-server database.
-- Never use a stale global selection or a thread's most recent working folder.
local function stateDatabase()
    local newest, path = 0, nil
    for file in hs.fs.dir(CODEX_HOME) do
        local version = tonumber(file:match("^state_(%d+)%.sqlite$"))
        if version and version > newest then
            newest, path = version, CODEX_HOME .. "/" .. file
        end
    end
    return path
end

local function query(path, sql, visit)
    local sqlite = hs.sqlite3
    local db = sqlite.open(path, sqlite.OPEN_READONLY)
    if not db then return false end
    db:busy_timeout(100)
    local result = db:exec(sql, function(_, _, values)
        visit(values)
        return 0
    end)
    db:close()
    return result == sqlite.OK
end

local function legacyProjects()
    local base = CODEX_HOME .. "/.codex-global-state"
    if hs.fs.attributes(base .. ".sqlite", "mode") then
        local raw
        local ok = query(base .. ".sqlite",
            "SELECT value FROM settings WHERE scope = 'global' AND key = 'local-projects'",
            function(row) raw = row[1] end)
        if ok and raw then return hs.json.decode(raw) end
    else
        local state = hs.json.read(base .. ".json")
        return state and state["local-projects"]
    end
end

local function localProjects()
    local path = stateDatabase()
    if not path then return legacyProjects() end
    local projects = {}
    local ok = query(path, [[
        SELECT p.name, r.path
        FROM projects p LEFT JOIN project_roots r
            ON r.project_id = p.id AND r.position = 0
    ]], function(row)
        projects[#projects + 1] = {name = row[1], rootPaths = {row[2]}}
    end)
    if ok then return projects end
    -- Pre-migration databases have threads but no project tables.
    local found = false
    if query(path, "SELECT 1 FROM sqlite_master WHERE name = 'projects'",
        function() found = true end) and not found then
        return legacyProjects()
    end
end

function M.currentProjectPath(application)
    local app = hs.axuielement.applicationElement(application or CODEX_BUNDLE_ID)
    local window = app and app:attributeValue("AXFocusedWindow")
    local readable, name = pcall(windowProject, window)
    if not readable then return nil, "Could not read the focused Codex chat" end
    if not name then return nil, NO_PROJECT end
    local ok, projects = pcall(localProjects)
    if not ok or type(projects) ~= "table" then
        return nil, "Could not read Codex's local projects"
    end
    local match
    for _, project in pairs(projects) do
        if type(project) == "table" and project.name == name then
            if match then return nil, "Multiple local Codex projects are named " .. name end
            match = project
        end
    end
    local roots = match and match.rootPaths
    local path = type(roots) == "table" and roots[1]
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" then return nil, NO_FOLDER end
    return path
end

local function isCodex(app)
    return app ~= nil and app:bundleID() == CODEX_BUNDLE_ID
end

function M.openProject()
    local app = hs.application.frontmostApplication()
    if not isCodex(app) then return end
    local path, err = M.currentProjectPath(app)
    if not path then hs.alert.show(err); return end
    if hs.fs.attributes(path, "mode") ~= "directory" then
        hs.alert.show("The Codex project's main folder is unavailable")
        return
    end
    local task
    task = hs.task.new("/usr/bin/open", function(exitCode, _, stderr)
        M.task = nil
        if exitCode ~= 0 then
            hs.alert.show("Could not open the project in Visual Studio Code")
            hs.printf("[codex_vscode] open failed: %s", tostring(stderr))
        end
    end, {"-a", "Visual Studio Code", path})
    M.task = task
    if not task or not task:start() then
        M.task = nil
        hs.alert.show("Could not launch Visual Studio Code")
    end
end

function M.start()
    if M.hotkey then return end
    M.hotkey = hs.hotkey.new(cfg.mods.codexOpenCode or {"ctrl", "alt", "cmd"}, "v", M.openProject)
    local function updateHotkey()
        if isCodex(hs.application.frontmostApplication()) then
            M.hotkey:enable()
        else
            M.hotkey:disable()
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

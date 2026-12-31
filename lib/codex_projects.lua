-- Read Codex's local project catalog and the checkout for one focused chat.
local M = {}
local CODEX_HOME = os.getenv("CODEX_HOME") or (os.getenv("HOME") .. "/.codex")
local WORKTREES = CODEX_HOME .. "/worktrees/"
local NO_FOLDER = "Could not find the selected project's main folder"

-- Codex moved the project catalog to the versioned app-server database.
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

local function localProjects(path)
    if not path then return legacyProjects() end
    local projects = {}
    local ok = query(path, [[
        SELECT p.id, p.name, r.position, r.path FROM projects p
        LEFT JOIN project_roots r ON r.project_id = p.id
    ]], function(row)
        local id, position = row[1], tonumber(row[3])
        local project = projects[id] or {id = id, name = row[2], rootPaths = {}}
        if position then project.rootPaths[position + 1] = row[4] end
        projects[id] = project
    end)
    if ok then return projects, path end
    -- Pre-migration databases have threads but no project tables.
    local found = false
    if query(path, "SELECT 1 FROM sqlite_master WHERE name = 'projects'",
        function() found = true end) and not found then
        return legacyProjects()
    end
end

-- The toolbar exposes a title, not a thread ID. Bind it as data and consider
-- every match. Recency and desktop-last-route can belong to another window.
local function matchingThreads(path, title)
    local db = hs.sqlite3.open(path, hs.sqlite3.OPEN_READONLY)
    if not db then return nil end
    db:busy_timeout(100)
    local stmt = db:prepare([[
        SELECT id, cwd, project_id FROM threads
        WHERE archived = 0 AND (name = ?1 OR ((name IS NULL OR name = '') AND title = ?1))
    ]])
    if not stmt then db:close(); return nil end
    stmt:bind_values(title)
    local rows = {}
    local rc = stmt:step()
    while rc == hs.sqlite3.ROW do
        rows[#rows + 1] = stmt:get_named_values()
        rc = stmt:step()
    end
    stmt:finalize()
    db:close()
    if rc == hs.sqlite3.DONE then return rows end
end

-- Project migration and chat assignment migration happen independently.
-- Older chats can still refer to the old project UUID in global settings.
local function assignments()
    local settings = {}
    local path = CODEX_HOME .. "/.codex-global-state.sqlite"
    if hs.fs.attributes(path, "mode") then
        query(path, [[
            SELECT key, value FROM settings WHERE scope = 'global' AND key IN (
                'thread-project-assignments', 'app-server-project-id-by-legacy-project-id-by-host'
            )
        ]], function(row) settings[row[1]] = hs.json.decode(row[2]) end)
    end
    local ids = settings["app-server-project-id-by-legacy-project-id-by-host"] or {}
    return settings["thread-project-assignments"] or {}, ids["local:" .. CODEX_HOME] or {}
end

-- Git stores a pointer to the main checkout in a linked worktree's .git file.
-- This also covers worktrees created outside Codex's managed directory.
local function linkedRoot(cwd)
    local path = cwd .. "/.git"
    if hs.fs.attributes(path, "mode") ~= "file" then return nil end
    local file = io.open(path, "r")
    if not file then return nil end
    local line = file:read("*l")
    file:close()
    local root = line and line:match("^gitdir: (.+)/%.git/worktrees/[^/]+$")
    if root and root:sub(1, 1) ~= "/" then root = hs.fs.pathToAbsolute(cwd .. "/" .. root) end
    return root
end

local function threadFolder(project, cwd, id)
    if id ~= nil and id ~= project.id then return nil end
    if type(cwd) ~= "string" or cwd:sub(1, 1) ~= "/" then return nil end

    -- Some records have no project assignment. Only accept those if the
    -- checkout itself links them to one of the selected project's sources.
    local root = linkedRoot(cwd)
    if not id then
        local belongs = false
        for _, source in pairs(project.rootPaths) do
            if cwd == source or root == source then belongs = true; break end
        end
        if not belongs then return nil end
    end
    if root or cwd:sub(1, #WORKTREES) == WORKTREES then return cwd end
    return project.rootPaths[1]
end

local function chatFolder(path, project, title)
    local main = project.rootPaths[1]
    local rows = matchingThreads(path, title)
    if not rows then return nil, "Could not read Codex chat directories" end
    local assigned, ids
    local result
    for _, thread in ipairs(rows) do
        local id = thread.project_id
        if not id then
            if not assigned then assigned, ids = assignments() end
            local old = assigned[thread.id]
            if old then
                id = old.projectKind == "local" and (ids[old.projectId] or old.projectId) or false
            end
        end
        local folder = threadFolder(project, thread.cwd, id)
        if folder and result and result ~= folder then
            return nil, "Multiple checkouts match this chat. Give the chat a unique title."
        end
        result = folder or result
    end
    return result or main
end

function M.folder(name, title)
    local projects, database = localProjects(stateDatabase())
    if type(projects) ~= "table" then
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
    if title and title ~= "" and match.id and database then
        return chatFolder(database, match, title)
    end
    return path
end

return M

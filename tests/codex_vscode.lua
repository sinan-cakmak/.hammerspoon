-- Run with luajit tests/codex_vscode.lua. Simulate the macOS and SQLite boundaries.
local function element(role, attrs, searches)
    attrs = attrs or {}
    attrs.AXRole = role
    return {
        attributeValue = function(_, key) return attrs[key] end,
        parameterizedAttributeValue = function(_, key, query)
            assert(key == "AXUIElementsForSearchPredicate")
            local results = searches and searches[query.AXSearchKey]
            if query.AXSearchText then return results and results[query.AXSearchText] end
            return results
        end,
    }
end

local function window(...)
    local doc = element("AXWebArea", {}, {AXLandmarkSearchKey = {...}})
    local wrapper = element("AXGroup", {AXChildren = {doc}})
    return element("AXWindow", {AXChildren = {wrapper}})
end

local function draft(name, location)
    local picker = element("AXPopUpButton", {
        AXTitle = name and "Change project: " .. name or "Choose project",
    })
    local row = element("AXGroup", {}, {AXButtonSearchKey = {["Change project:"] = {picker}}})
    local computer = element("AXPopUpButton", {
        AXTitle = "Location", AXCustomContent = location or "This computer", AXParent = row,
    })
    return element("AXGroup", {AXSubrole = "AXLandmarkMain"},
        {AXButtonSearchKey = {Location = {computer}}})
end

local function chat(name, label)
    -- The title can be identical in two projects, or even resemble a picker.
    local title = element("AXPopUpButton", {
        AXTitle = label or "Change project: Other", AXCustomContent = name and "Project: " .. name,
    })
    local toolbar = element("AXToolbar", {AXTitle = "Chat toolbar", AXChildren = {title}})
    return element("AXGroup", {AXSubrole = "AXLandmarkBanner"},
        {AXToolbarSearchKey = {["Chat toolbar"] = {toolbar}}})
end

local codex = {bundleID = function() return "com.openai.codex" end}
local app, focused, opened, alert = codex
local files = {"state_9.sqlite", "state_10.sqlite-wal", "state_10.sqlite"}
local rows = {
    {"app", "App: main", "1", "/secondary"}, {"app", "App: main", "0", "/current"},
    {"other", "Other", "0", "/other"}, {"bad", "Bad", "0", "relative"},
}
local home = os.getenv("CODEX_HOME") or (os.getenv("HOME") .. "/.codex")
local worktree = home .. "/worktrees/a1/checkout #1"
local second = home .. "/worktrees/a2/checkout"
local threads = {
    ["Fix it's #1"] = {
        {id = "wrong", project_id = "other", cwd = second},
        {id = "chat", cwd = worktree}, {id = "copy", project_id = "app", cwd = worktree},
    },
    ["Another"] = {{project_id = "app", cwd = second}},
    ["Ambiguous"] = {{project_id = "app", cwd = worktree}, {project_id = "app", cwd = "/current"}},
    ["Missing"] = {{project_id = "app", cwd = home .. "/worktrees/gone/project"}},
    ["Ordinary"] = {{project_id = "app", cwd = "/unrelated/folder"}},
    ["Linked"] = {{cwd = "/external"}},
    ["Migrating"] = {{id = "chat", cwd = worktree}},
}
local bindings = {}
local oldDatabase = false
local legacy = {
    ["selected-project"] = {type = "local", projectId = "old"},
    ["local-projects"] = {
        old = {name = "Other", rootPaths = {"/stale"}},
        current = {name = "App: main", rootPaths = {"/legacy", "/secondary"}},
    },
}
hs = {
    printf = function(_, message) error(message) end,
    application = {frontmostApplication = function() return app end},
    axuielement = {applicationElement = function(application)
        assert(application == codex or application == codex:bundleID())
        return element("AXApplication", {AXFocusedWindow = focused})
    end},
    plist = {readString = function(data, binary)
        assert(binary)
        return {["$objects"] = {"$null", {}, "description", {}, data}}
    end},
    fs = {
        dir = function()
            local i = 0
            return function() i = i + 1; return files[i] end
        end,
        attributes = function(path)
            if path == "/current" or path == worktree or path == second then return "directory" end
            if path == "/external/.git" or path:match("/%.codex%-global%-state%.sqlite$") then return "file" end
        end,
    },
    sqlite3 = {
        OK = 0, OPEN_READONLY = 1, ROW = 100, DONE = 101,
        open = function(path, mode)
            assert(mode == 1)
            return {
                busy_timeout = function() end, close = function() end,
                prepare = function(_, sql)
                    assert(sql:find("name = ?1", 1, true) and sql:find("archived = 0"))
                    local matches, index = {}, 0
                    return {
                        bind_values = function(_, label) matches = threads[label] or {} end,
                        step = function() index = index + 1; return matches[index] and 100 or 101 end,
                        get_named_values = function() return matches[index] end,
                        finalize = function() end,
                    }
                end,
                exec = function(_, sql, visit)
                    if path:match("/%.codex%-global%-state%.sqlite$") then
                        if sql:find("thread%-project%-assignments") then
                            visit(nil, 2, {"thread-project-assignments", "membership"})
                            visit(nil, 2, {"app-server-project-id-by-legacy-project-id-by-host", "ids"})
                            return 0
                        end
                        assert(sql:find("local%-projects"))
                        visit(nil, 1, {"catalog"})
                        return 0
                    end
                    assert(path:match("/state_10%.sqlite$"))
                    if oldDatabase then return sql:find("sqlite_master") and 0 or 1 end
                    assert(sql:find("project_roots") and sql:find("r.position"))
                    for _, row in ipairs(rows) do visit(nil, 4, row) end
                    return 0
                end,
            }
        end,
    },
    json = {
        read = function() return legacy end,
        decode = function(raw)
            if raw == "membership" then return {chat = {projectKind = "local", projectId = "legacy"}} end
            if raw == "ids" then return {["local:" .. home] = {legacy = "app"}} end
            assert(raw == "catalog")
            return {{name = "App: main", rootPaths = {"/sqlite"}}}
        end,
    },
    alert = {show = function(message) alert = message end},
    hotkey = {new = function(_, key, action)
        local binding = {action = action}
        binding.enable = function() binding.active = true end
        binding.disable = function() binding.active = false end
        bindings[key] = binding
        return binding
    end},
    http = {encodeForQuery = function(p) return (p:gsub(" ", "%%20"):gsub("#", "%%23")) end},
    task = {new = function(cmd, _, args)
        assert(cmd == "/usr/bin/open")
        assert((args[1] == "-a" and args[2] == "Visual Studio Code")
            or (args[1] == "-b" and args[2] == "dev.warp.Warp-Stable"))
        return {start = function() opened = args[3]; return true end}
    end},
}

local module = require("modules.codex_vscode")
local resolve = module.currentProjectPath
local blank, existing = window(draft("App: main")), window(chat("Other"))
focused = blank
assert(resolve() == "/current", "unsent chat needs no thread")
focused = existing
assert(resolve() == "/other", "the focused window changed within Codex")
focused = window(chat("App: main"))
assert(resolve() == "/current", "same title, different project")
focused = blank
module.openProject()
assert(opened == "/current" and not alert)
opened = nil
focused = existing
module.openProject()
assert(not opened and alert:find("unavailable"), "missing directory")
alert = nil
app = {bundleID = function() return "com.apple.finder" end}
module.openProject()
assert(not opened and not alert, "ignore non-Codex apps")
app = codex

local change
hs.timer = {doAfter = function(_, fn) fn() end}
hs.application.watcher = {activated = 1, new = function(fn)
    change = function() fn(nil, 1) end
    return {start = function() end}
end}
module.start()
assert(bindings.v.active and bindings.w.active)
focused = window(chat("App: main", "Fix it's #1"))
bindings.v.action()
assert(opened == worktree, "the matching chat's checkout wins")
bindings.w.action()
assert(opened == "warp://action/new_tab?path=" .. home .. "/worktrees/a1/checkout%20%231")
focused = window(chat("App: main", "Another"))
assert(resolve() == second, "two chats in the same project use different worktrees")
focused = window(chat("App: main", "Migrating"))
assert(resolve() == worktree, "legacy chat assignment maps to current project ID")
focused = window(chat("App: main", "Ordinary"))
assert(resolve() == "/current", "ordinary chat still opens the main source")
focused = window(chat("App: main", "Linked"))
local originalOpen = io.open
io.open = function(path)
    assert(path == "/external/.git")
    return {read = function() return "gitdir: /secondary/.git/worktrees/external" end, close = function() end}
end
assert(resolve() == "/external", "unassigned worktree linked to a secondary project root")
io.open = originalOpen
focused = window(chat("App: main", "Ambiguous"))
assert(not resolve(), "same title with conflicting checkouts must not guess")
focused = window(chat("App: main", "Missing"))
opened, alert = nil, nil
bindings.w.action()
assert(not opened and alert:find("unavailable"), "no fallback when a worktree is missing")
focused = blank
bindings.w.action()
assert(opened == "warp://action/new_tab?path=/current", "unsent chat in Warp")
app = {bundleID = function() return "dev.warp.Warp-Stable" end}
change()
assert(not bindings.v.active and not bindings.w.active)
app = codex
change()
assert(bindings.v.active and bindings.w.active)

for _, win in ipairs({
    window(draft(nil)), window(draft("Other", "Remote host")), window(chat(nil)),
    window(chat("Unknown")), window(draft("Bad")), window(),
}) do
    focused = win
    assert(not resolve(), "never substitute a global or previous selection")
end
focused = nil
assert(not resolve(), "no focused window")
focused = blank
rows[#rows + 1] = {"duplicate", "App: main", "0", "/duplicate"}
assert(not resolve(), "ambiguous name")
rows = {}
assert(not resolve(), "an empty current catalog takes precedence over old metadata")
oldDatabase = true
assert(resolve() == "/sqlite", "pre-migration SQLite catalog takes precedence over JSON")
oldDatabase = false
files = {}
local attrs = hs.fs.attributes
hs.fs.attributes = function(path) if not path:find("sqlite") then return attrs(path) end end
assert(resolve() == "/legacy", "legacy catalog uses the window name and first root")
focused = window(draft(nil))
assert(not resolve(), "legacy saved selection is stale")
print("Codex project shortcut checks passed")

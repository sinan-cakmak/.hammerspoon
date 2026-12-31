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

local function chat(name)
    -- The title can be identical in two projects, or even resemble a picker.
    local title = element("AXPopUpButton", {
        AXTitle = "Change project: Other", AXCustomContent = name and "Project: " .. name,
    })
    local toolbar = element("AXToolbar", {AXTitle = "Chat toolbar", AXChildren = {title}})
    return element("AXGroup", {AXSubrole = "AXLandmarkBanner"},
        {AXToolbarSearchKey = {["Chat toolbar"] = {toolbar}}})
end

local codex = {bundleID = function() return "com.openai.codex" end}
local app, focused, opened, alert = codex
local files = {"state_9.sqlite", "state_10.sqlite-wal", "state_10.sqlite"}
local rows = {{"App: main", "/current"}, {"Other", "/other"}, {"Bad", "relative"}}
local oldDatabase = false
local legacy = {
    ["selected-project"] = {type = "local", projectId = "old"},
    ["local-projects"] = {
        old = {name = "Other", rootPaths = {"/stale"}},
        current = {name = "App: main", rootPaths = {"/legacy", "/secondary"}},
    },
}
hs = {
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
            if path == "/current" then return "directory" end
            if oldDatabase and path:match("/%.codex%-global%-state%.sqlite$") then return "file" end
        end,
    },
    sqlite3 = {
        OK = 0, OPEN_READONLY = 1,
        open = function(path, mode)
            assert(mode == 1)
            return {
                busy_timeout = function() end, close = function() end,
                exec = function(_, sql, visit)
                    if path:match("/%.codex%-global%-state%.sqlite$") then
                        assert(sql:find("local%-projects"))
                        visit(nil, 1, {"catalog"})
                        return 0
                    end
                    assert(path:match("/state_10%.sqlite$"))
                    if oldDatabase then return sql:find("sqlite_master") and 0 or 1 end
                    assert(sql:find("project_roots") and sql:find("position = 0"))
                    for _, row in ipairs(rows) do visit(nil, 2, row) end
                    return 0
                end,
            }
        end,
    },
    json = {
        read = function() return legacy end,
        decode = function(raw)
            assert(raw == "catalog")
            return {{name = "App: main", rootPaths = {"/sqlite"}}}
        end,
    },
    alert = {show = function(message) alert = message end},
    task = {new = function(cmd, _, args)
        assert(cmd == "/usr/bin/open" and args[1] == "-a" and args[2] == "Visual Studio Code")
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
rows[#rows + 1] = {"App: main", "/duplicate"}
assert(not resolve(), "ambiguous name")
rows = {}
assert(not resolve(), "an empty current catalog takes precedence over old metadata")
oldDatabase = true
assert(resolve() == "/sqlite", "pre-migration SQLite catalog takes precedence over JSON")
oldDatabase = false
files = {}
assert(resolve() == "/legacy", "legacy catalog uses the window name and first root")
focused = window(draft(nil))
assert(not resolve(), "legacy saved selection is stale")
print("Codex project shortcut checks passed")

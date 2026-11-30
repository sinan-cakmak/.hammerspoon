-- Run from the config directory with luajit tests/codex_vscode.lua.
local resolve = require("modules.codex_vscode").projectPathFromState

local state = {
    ["selected-project"] = { type = "local", projectId = "old" },
    ["local-projects"] = {
        old = { rootPaths = { "/old" } },
        current = { rootPaths = { "/current", "/secondary" } },
    },
}
assert(resolve(state) == "/old", "legacy unscoped selection")

state["electron-renderer-content-owner"] = "alice"
state["electron-owner-value:selected-project:bob"] = state["selected-project"]
local key = "electron-owner-value:selected-project:alice"
state[key] = { type = "local", projectId = "current" }
assert(resolve(state) == "/current", "current owner's first project folder")

state[key] = nil
assert(resolve(state) == nil, "missing selection must not use a stale project")
state[key] = { type = "remote", projectId = "current" }
assert(resolve(state) == nil, "remote selection must not open a local folder")
state[key] = { type = "local", projectId = "missing" }
assert(resolve(state) == nil, "missing project metadata")

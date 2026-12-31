# Hammerspoon Window Manager

A keyboard- and mouse-driven window manager for macOS, built on
[Hammerspoon](https://www.hammerspoon.org/). It provides smooth window
movement/resizing, cycling snap presets, a one-key revert,
and a Rectangle-style "quick throw" where you fling the window under your cursor
into preset zones by holding a modifier and flicking the mouse.

The config is split into small, self-contained modules so it's easy to read,
tweak, and extend.

---

## Features

- **Held-arrow move & resize** with acceleration.
- **Magnetic edge-snapping**: while moving or resizing with the keyboard, edges
  snap flush to nearby window and screen edges so windows butt together instead
  of overlapping — keep pushing to break free.
- **Snapping** supports halves, full height, maximize, corner quarters,
  vertical thirds, two-thirds, and a measured four-up layout.
- **Cycling presets** start at the nearest position. Repeat the shortcut to
  cycle through corners, thirds, two-thirds, or the measured four-up slots.
- **Revert / toggle**: undo the last snap, press again to toggle back.
- **Quick throw**: hold `Cmd+Option`, a white dot locks onto the cursor, flick
  the mouse toward a zone, release to drop the window there — with a live
  preview overlay. Zones are defined per display profile.
- **Multi-display**: send the focused window to the previous/next display.
- **Click points**: `Fn+F1` / `Fn+F2` click a configured spot on screen, with a
  calibration hotkey for measuring the coordinates.
- **Search selected text**: send the active word or phrase to Google in the
  default browser without replacing the clipboard.
- **Open active directories in VS Code** from Finder or Warp without typing into
  a terminal pane that may already be running a process.
- **Open the focused Codex chat's worktree** in VS Code with `Ctrl+Option+Cmd+V`
  or a new Warp tab with `Ctrl+Option+Cmd+W`. Both also work in unsent chats.
- **Spotify Desktop mode** keeps Spotify alone on the rightmost Desktop of its
  display. It reuses that Desktop if empty or creates one to its right if
  occupied. The shortcut centers Spotify at 2022 × 1208, even when it is already
  alone on that Desktop. On displays too small for this preset, Spotify keeps
  its pre-move position and size.
- **Chrome vertical-tab extension**: move through vertical tabs with
  `Cmd+Option+Up/Down`, adding `Shift` to select every traversed tab.
- **Recenter** a window without changing its size.
- **Coupled window edges**: resize or move a window and every adjacent window
  touching one of its edges resizes too. Changes propagate through shared
  neighbours, keeping every window along a T-junction seam aligned. Hold
  **Command** while resizing or moving to leave neighbouring windows unchanged.
  Pressing Command during a mouse drag detaches it for the rest of that drag,
  including delayed resize events after release; the next normal drag couples again.
- **Unminimize** the frontmost app's minimized window.

---

## Requirements

- macOS
- [Hammerspoon](https://www.hammerspoon.org/) — install via
  [Homebrew](https://brew.sh/): `brew install --cask hammerspoon`, or download
  from the website.

Hammerspoon needs **Accessibility** permission to move windows:
**System Settings → Privacy & Security → Accessibility → enable Hammerspoon.**

---

## Installation

Your Hammerspoon config lives in `~/.hammerspoon`. Back up any existing config
first, then clone this repo into place:

```bash
# Back up an existing config, if you have one
[ -e ~/.hammerspoon ] && mv ~/.hammerspoon ~/.hammerspoon.backup

# Clone this repo as your Hammerspoon config
git clone https://github.com/sinan-cakmak/.hammerspoon/ ~/.hammerspoon
```

Then:

1. Launch **Hammerspoon**.
2. Grant **Accessibility** permission when prompted (see above).
3. Click the Hammerspoon menu-bar icon → **Reload Config** (or run
   `hs.reload()` in the console). You'll see a "Hammerspoon config loaded" alert.

Quick throw has layouts for the MacBook display and the 5120×1440 ultrawide.
See [Customizing throw zones](#customizing-throw-zones) to configure another display.

---

## Keyboard shortcuts

### Move & resize — `Ctrl + Shift` (hold)

| Keys                             | Action                                    |
| -------------------------------- | ----------------------------------------- |
| `Ctrl+Shift + ← ↑ → ↓`           | Move the window (accelerates while held)  |
| `Ctrl+Shift + ı / k / j / l`     | Expand toward top / bottom / left / right |
| `Ctrl+Shift+Alt + ı / k / j / l` | Shrink from top / bottom / left / right   |

Moving and directional resizing are **magnetic**: the moving edge snaps flush
when it comes within `move.snapDistance` (24px) of a neighbouring window's edge
or a screen edge. Keep holding the key to push past the magnet.

### Snapping & cycling — `Ctrl + Option`

| Keys                    | Action                                                         |
| ----------------------- | -------------------------------------------------------------- |
| `Ctrl+Option + ← →`     | Fill the left / right half                                     |
| `Ctrl+Option + ↑`       | Extend to full screen height (keeps width and x position)      |
| `Ctrl+Option + ↓`       | Fill the bottom half                                           |
| `Ctrl+Option + Return`  | Maximize to fill the whole display (not macOS fullscreen)      |
| `Ctrl+Option + *`       | Grow (centered)                                                |
| `Ctrl+Option + -`       | Shrink (centered)                                              |
| `Ctrl+Option + U`       | Cycle corner quarters, clockwise from the nearest              |
| `Ctrl+Option + D`       | Cycle vertical thirds (left → center → right) from the nearest |
| `Ctrl+Option + E`       | Toggle left and right two-thirds, starting on the nearer side   |
| `Ctrl+Option + J`       | Cycle four-up (left → up → down → right) from the nearest        |
| `Ctrl+Option + C`       | Recenter the window (keeps its current size)                   |
| `Ctrl+Option + Delete`  | Revert the last snap (press again to toggle back)              |

**Cycling behavior:** if the window isn't already in one of the cycle's slots, it
snaps to the nearest one; if it already is, it advances to the next. Cycle
progress is tracked against the frame the window *actually* ended up with, so
apps that refuse to shrink past a minimum size (e.g. Slack) still advance
through the slots instead of getting stuck.

The four-up slots on the 5120×1440 display run thin → thick → thick → thin
from left to right, with widths of 1096, 1464, 1660, and 899 pixels. They are fixed
layout positions; **J** moves whichever window is focused.
The same frames define quick throw's left, up, down, and right destinations.

### Multi-display — `Ctrl + Option + Cmd`

| Keys                      | Action                                       |
| ------------------------- | -------------------------------------------- |
| `Ctrl+Option+Cmd + ← →`   | Send the window to the previous / next display |

Displays are ordered left-to-right by their physical position, and the cycle
wraps around — so with two monitors this toggles back and forth. The window is
scaled proportionally onto the target display and kept fully on screen. A no-op
when only one display is connected.

### Quick throw — `Cmd + Option` (hold)

1. Hold `Cmd+Option`. A white dot locks onto the cursor and the window **under
   the cursor** is selected.
2. Move the mouse toward a direction — a highlighted preview shows the target
   zone.
3. Release the keys to drop the window into that zone (it's raised and focused).

Releasing without moving past the deadzone does nothing.

On the MacBook display, throw left or right to fill that half of the usable
screen. Throw diagonally to fill the matching corner quarter. Straight up and
down have no assigned zone.

On the 5120×1440 display, full-height throws use four columns in thin → thick →
thick → thin order. Diagonal throws align with the outer columns and use 55% of
their height, anchored at the top or bottom edge.

### Other

| Keys                 | Action                                                |
| -------------------- | ----------------------------------------------------- |
| `Cmd+F1` / `Cmd+F2`  | Click a fixed spot on screen (see [Click points](#click-points)) |
| `Cmd+Shift + M`      | Unminimize the frontmost app's first minimized window |
| `Ctrl+Option+Cmd + G` | Google the actively selected word or phrase |
| `Ctrl+Shift+Alt + C` | Calibration: show the `rx`/`ry` under the cursor      |
| `Ctrl+Shift+Alt + D` | Dump quick-throw diagnostics to the log               |
| `Ctrl+Option+Cmd + V` | Open Finder's or Warp's active directory in VS Code |
| `Ctrl+Option+Cmd + V` | Open the focused Codex chat's worktree or project folder in VS Code |
| `Ctrl+Option+Cmd + W` | Open the same Codex directory in a new Warp tab |
| `Fn+F` / `Ctrl+Cmd+F` | Place Spotify alone on the rightmost Desktop (Spotify only) |
| `Cmd+Option + ↑ / ↓` | Previous / next Chrome tab                             |
| `Cmd+Option+Shift + ↑ / ↓` | Travel while selecting Chrome tabs (extension required) |

> **Keyboard layout note:** the move/resize bindings use the `ı` (dotless i)
> key from the Turkish layout alongside `j/k/l`. On other layouts the `ı`
> binding may not fire — change it in `modules/window_move.lua` to a key your
> layout has (e.g. `i`).

---

## Project structure

```
~/.hammerspoon/
├── init.lua              # Thin loader: lists and starts modules
├── config.lua            # All tunables (modifiers, accent, throw zones, steps)
├── lib/
│   ├── util.lua          # Shared helpers (color, logger)
│   ├── codex_projects.lua # Resolve the focused chat's local worktree or project root
│   └── coupling.lua      # Suppression flag so placement operations don't
│                         #   resize neighbours via coupled edges
├── helpers/
│   └── move_window_to_space.m # macOS 26 verified window-to-Space helper source
├── bin/
│   └── move-window-to-space   # Compiled local helper used by Spotify mode
└── modules/
    ├── window_move.lua   # Held-arrow move / resize engine + magnetic snapping
    ├── window_snap.lua   # Halves, maximize, cycling presets, recenter, revert
    ├── window_throw.lua  # Cmd+Option quick throw
    ├── window_display.lua # Send the window between displays
    ├── window_tile_resize.lua # Coupled movement/resizing of adjacent windows
    ├── click_points.lua  # Fn+F1 / Fn+F2 click fixed screen spots
    ├── search_selection.lua # Google selected text in the default browser
    ├── finder_vscode.lua # Open Finder/Warp's current directory in VS Code
    ├── codex_vscode.lua  # Open the focused Codex chat's folder in VS Code or Warp
    ├── spotify_space.lua # Place Spotify alone on the rightmost Desktop
    ├── chrome_tabs.lua      # Bridge for Chrome traversal/selection shortcuts
    └── app_control.lua   # Unminimize, app utilities
```

The optional `chrome-tab-shortcuts/` unpacked Chrome extension provides
Chrome-only tab traversal and multi-selection shortcuts; see its own README for
installation instructions.

Each module returns a table with a `start()` function; `init.lua` requires and
starts them, isolating failures so one broken module won't take down the rest.

---

## Configuration

All tunables live in [`config.lua`](config.lua):

- **`mods`** — the modifier combos for each feature group.
- **`mods.codexOpenCode`** — modifiers for the Codex-to-VS-Code shortcut
  (`{"ctrl", "alt", "cmd"}` by default, with the `V` key).
- **`mods.codexOpenWarp`** — modifiers for the new Warp tab shortcut in Codex
  (`{"ctrl", "alt", "cmd"}` by default, with the `W` key).
- **`accent`** — the overlay color (azure by default).
- **`move`** — step sizes, acceleration, timer interval, minimum window size, and
  `snapDistance` (magnetic snap radius in px; `0` disables magnetism).
- **`throw`** — the cursor deadzone, drop animation, and per-display zone profiles.
- **`fourUp`** — exact left/up/down/right frames shared by quick throw and `Ctrl+Option+J`.
- **`spotifySize`** — width and height in screen points for the centered Spotify window.
- **`tile`** — coupled move/resizing: toggle, edge tolerance, neighbour min size.
- **`clicks`** — the `Fn+F1`/`Fn+F2` click targets and cursor-restore toggle.
- **`debug`** — set `true` to write logs to `/tmp/hs.log`.

### Codex worktrees in VS Code and Warp

With Codex focused, press `Ctrl+Option+Cmd+V` for Visual Studio Code or
`Ctrl+Option+Cmd+W` for a new Warp tab. Both shortcuts use the worktree of the
chat in the focused window. Warp opens a [new tab](https://docs.warp.dev/terminal/more-features/uri-scheme/)
without typing into an existing shell.

For a chat without a worktree, both shortcuts use the project's first source
folder. In a new chat, simply select a project on **This computer**. No message
is required.

Hammerspoon reads the project and chat title through macOS Accessibility and
checks Codex's local databases under `$CODEX_HOME` (default `~/.codex`). If
identically titled chats in the same project point to different checkouts,
rename one of them to disambiguate. An unavailable folder or ambiguous match
shows an alert.

### Click points

`Cmd+F1` and `Cmd+F2` click a fixed spot on the main display — useful for buttons
in a fullscreen app you hit constantly. Targets live in `config.clicks.points`
as **fractions** of the display (`rx`/`ry`, 0–1) so they survive a resolution
change; set `x`/`y` instead to pin absolute coordinates.

Fractions measured on one display are only approximate on another — a centered,
letterboxed layout shifts when the aspect ratio changes. **Calibrate on the
machine you'll actually use:** put the cursor over the target, press
`Ctrl+Shift+Alt + C`, and an alert shows the exact `rx`/`ry` to paste into
`config.lua`.

> Plain `Cmd+F1`/`Cmd+F2` works whether or not **Use F1, F2, etc. keys as
> standard function keys** is enabled: the module binds the real F1/F2 keycodes
> *and* intercepts the brightness keys (which is what the top row emits by
> default), firing on either. Brightness only changes when `Cmd` isn't held.

### Customizing throw zones

Quick throw uses the screen under the cursor when the gesture starts. Measured
profiles match the full display resolution. For the MacBook, `macBookDisplayUUID`
identifies the built-in panel and its current usable area determines the halves
and quarters. To find that value on another MacBook, run
`hs.mouse.getCurrentScreen():getUUID()` in the Hammerspoon console with the
pointer on the built-in screen.

A measured profile looks like this.

```lua
throw = {
    profiles = {
        {
            name = "ultrawide 32:9 (5120x1440)",
            screen = {w = 5120, h = 1440},  -- full display resolution to match
            zones = {
                left  = {x = 0, y = 30, w = 1069, h = 1410},
                -- ... right / up / down and the four corners
            },
        },
    },
},
```

Zone values are absolute screen coordinates (`x, y, w, h`). To capture your own,
position a window exactly where you want a zone, then with Hammerspoon running
open the **Console** (menu-bar icon → Console) and run:

```lua
hs.inspect(hs.window.focusedWindow():frame())
```

Repeat for each direction (left / right / up / down and the corners) and paste
the values into that profile's `zones`. To support another monitor, add a new
entry to `profiles` with its resolution and zones.

---

## Extending

To add a new feature:

1. Create `modules/your_feature.lua` that returns `{ start = function() ... end }`.
2. Read any settings from `require("config")`.
3. Add `"modules.your_feature"` to the `modules` list in `init.lua`.
4. Reload Hammerspoon.

---

## Troubleshooting

- **Nothing happens / windows don't move:** confirm Hammerspoon has
  **Accessibility** permission, then Reload Config.
- **A shortcut does nothing:** check for conflicts with macOS or other apps, and
  verify your keyboard layout has the key (see the layout note above).
- **Quick throw stops working:** a watchdog automatically re-enables the event
  tap if macOS disables it. Set `debug = true` in `config.lua` and inspect
  `/tmp/hs.log` for details.

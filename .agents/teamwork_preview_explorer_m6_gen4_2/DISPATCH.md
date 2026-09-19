# Task Assignment: teamwork_preview_explorer_m6_gen4_2

## Identity
- Archetype: teamwork_preview_explorer
- Role: LiveWindowManager Command Dispatch & State Model Explorer
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_2/
- Project Root: /Users/barut/OmniBlack

## Authoritative Instructions & Context
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically Milestone R6: Runtime IPC Control Socket & CLI msg subcommand)
- `/Users/barut/OmniBlack/AGENTS.md` (API Hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
- `/Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_4/PROJECT.md`

## Exploration Mission: Command Dispatch & State Model
Investigate how the IPC commands integrate with `LiveWindowManager`, `DwindleTree`, `HardwareBorderManager`, and `OmniConfig`:
1. Analyze Required IPC Commands:
   - `focus`: direction (`left`, `right`, `up`, `down`) or target `windowID`.
   - `swap`: direction (`left`, `right`, `up`, `down`) or target `windowID`.
   - `move`: direction (`left`, `right`, `up`, `down`).
   - `group_tab`: direction or target `windowID` to group active window into a tabbed container.
   - `ungroup_tab`: extract active window from tabbed group into standalone tile.
   - `cycle_tab`: forward (`true`) or backward (`false`).
   - `select_tab`: 0-indexed tab position.
   - `toggle_fullscreen`: toggle fullscreen state of focused window.
   - `toggle_floating`: toggle floating state of focused window (with hardware scale reset).
   - `toggle_overview`: open/close overview grid.
   - `get_state`: return full structured JSON model containing: displays, active workspaces, window tree hierarchy, tab groups, focused window, floating windows, border configuration.
   - `set_border`: update runtime border properties (`enabled`, `width`, `color`, `radius`).
   - `reload_config`: trigger `ConfigWatcher` or reload from `~/.config/omniblack/config.toml`.
2. Map to LiveWindowManager / DwindleTree APIs:
   - Inspect `LiveWindowManager.swift`, `DwindleTree.swift`, `HardwareBorderManager.swift`, and `ConfigWatcher.swift`.
   - Check existing public/internal methods, locks, and thread safety under Swift 6 strict concurrency (`@MainActor`, `Sendable`, or state locks).
   - Identify any missing convenience entrypoints or routing methods in `LiveWindowManager`.
3. Error Handling & Validation:
   - What happens when a command targets an invalid windowID, invalid direction string, or when no window is focused?
   - Ensure clear, structured error codes and messages are returned (e.g. `InvalidParams`, `WindowNotFound`, `NoFocusedWindow`).
4. Write your comprehensive analysis and recommendations to:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_2/handoff.md`.
   Report back with your key findings via send_message.

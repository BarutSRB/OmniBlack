# DISPATCH — 2026-09-19T01:19:40Z

## Target
`teamwork_preview_orchestrator_4` (Orchestrator)

## Parent Conversation ID
`f212481d-154e-4791-809c-ff6728831839` (Sentinel)

## Working Directory
`/Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_4`

## Project Root
`/Users/barut/OmniBlack`

## Mission
Implement the complete feature suite for OmniBlack per `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md`:

### R1. Tabbed / Grouped Containers in Dwindle BSP & Live Window Manager
- Extend `DwindleNode` to support tabbed containers (`tabbedWindows: [WindowInfo]`, `activeTabIndex: Int`, `isTabbed: Bool`).
- Add tree operations to `DwindleTree`:
  - `groupIntoTab(windowID:targetID:)`
  - `groupInDirection(windowID:direction:)`
  - `ungroup(windowID:)`
  - `cycleTab(windowID:forward:)`
  - `selectTab(windowID:index:)`
  - `moveWindowInDirection(windowID:direction:)`
- In `DwindleLayoutEngine` and `LiveWindowManager`:
  - Grouped windows share the same solved bounding rect.
  - In `applyLayout`, atomically order active tab front (`.above`) and order inactive tabs behind (`.below`) or hide them so they never obstruct.

### R2. Strict Single-Border Enforcement (Zero Background Surfaces)
- Strictly enforce `singleBorderOnly = true` in `HardwareBorderManager`.
- Remove legacy multi-border tracking dictionaries and any paths creating borders for unfocused windows.
- Exactly one `HardwareBorderWindow` exists in WindowServer, tracking the currently focused window. When focus is lost, order it out.

### R3. Declarative TOML Configuration Engine & Live Hot-Reloading
- Create native Swift TOML parser/serializer in `OmniCore` (`OmniConfig.swift`).
- Supports `~/.config/omniblack/config.toml` covering:
  - `[borders]`: enabled, width, color, radius.
  - `[dwindle]`: defaultSplitRatio, splitWidthMultiplier, smartSplit, innerGap, outerGap, singleWindowMode.
  - `[rules]`: float list, ignore list.
  - `[[hotkeys]]`: binding (e.g. "Option+h", "Option+Left Arrow") and action.
- Implement `ConfigWatcher` with `DispatchSourceFileSystemObject` for debounced hot-reloading without daemon restarts.

### R4. Restricted & Private SkyLight Hotkey Engine
- Bind private SkyLight SPIs (`_SLSEventTapCreate`, `_SLSSetEventTapTimeout`, `_SLSSetGlobalHotKeyOperatingMode`) in `OmniBridge`.
- Set operating mode to `kOmniGlobalHotKeyEnable = 0`.
- Implement `SkyLightHotkeyEngine` in `OmniCore` with `.cgSessionEventTap` interception, CFRunLoop source integration across `.commonModes` and `kCFRunLoopDefaultMode`, with 0 timeout (immune to app beachballs and `kCGEventTapDisabledByTimeout`).
- Auto-recovery callback returning `nil` on disabled events to drop invalid dummy events.

### R5. Restricted WindowServer Hardware Downscaling Transforms
- Implement `setTile(wid:targetBounds:physicalSize:)` in `WindowTransactionContext`:
  - If a target app window has minimum size limits (`kAXMinimumWindowSize` or AppKit constraints) and cannot shrink to fit target bounds, calculate exact scale factors `scaleX = targetBounds.width / physSize.width` and `scaleY = targetBounds.height / physSize.height`.
  - Atomically commit affine hardware scaling transform via `SLSTransactionSetWindowTransform` with `max(0.001, ...)` positive lower-bound clamping and zero double translation.
  - Integrated into `LiveWindowManager.applyPhysicalFrame` and `CompositorAnimationLoop.step` via `physicalSizeProvider`.

### R6. Runtime IPC Control Socket (UNIX Domain Socket)
- Server at `~/.config/omniblack/omniblack.sock`.
- JSON-RPC protocol supporting commands (`focus`, `swap`, `move`, `group_tab`, `ungroup_tab`, `cycle_tab`, `select_tab`, `toggle_fullscreen`, `toggle_floating`, `toggle_overview`, `get_state`, `set_border`, `reload_config`).
- Add `msg` CLI subcommand to `omniblackd` (e.g. `omniblackd msg focus left`, `omniblackd msg swap right`).

### R7. Swift 6 Concurrency & Verification
- Strict Swift 6 compliance (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with 0 warnings.
- Comprehensive test suites in `Tests/OmniCoreTests/` covering all new components.
- Pass `swift test` (267/267 tests pass across 21 suites).

## Authoritative Documentation & Guidelines
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (authoritative request under timestamp 2026-09-19T01:19:40Z)
- `/Users/barut/OmniBlack/AGENTS.md` (Strict API hierarchy: Restricted -> Private -> Public avoid; Zero stub policy; Swift 6 strict concurrency)

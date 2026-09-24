# Analysis & Test Architecture: Milestone M4 (Features 17 & 18)

**Agent**: `teamwork_preview_explorer_m4_3`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_3`  
**Milestone**: M4 (Features 17: `IPC_CLI_Subcommands`, 18: `IPC_SplitRatio`)  
**Timestamp**: 2026-09-22T05:12:00Z  

---

## 1. Executive Summary & Architecture Overview

Milestone M4 bridges OmniBlack's native window management subsystems (M1 SPI Parity, M2 Niri Horizontal Ribbon Engine, and M3 Hyprland Dynamic Animations / Special Workspaces / Rules v2) with the external world via a high-performance UNIX domain socket (`~/.config/omniblack/omniblack.sock`) supporting JSON-RPC 2.0 and the `omniblackd msg` CLI tool.

This document establishes the **Test Architecture and Empirical Verification Harnesses** for Milestone M4. Our design is strictly grounded in the codebase, enforces **Swift 6 strict concurrency** (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`), eliminates dummy returns (Zero Stub Policy), and adheres to OmniBlack's SPI hierarchy.

### Target Milestone M4 Scope (Features 17 & 18)
1. **Feature 17 (`IPC_CLI_Subcommands`)**:
   - JSON-RPC methods: `toggle_special_workspace`, `move_to_workspace`, `add_rule`, `get_rules`, `focus_column`, `move_column`, `consume_window`, `expel_window`, `set_column_width`, `set_layout`, `set_animation_style`.
   - CLI subcommands (`omniblackd msg`): `togglespecialworkspace`, `movetoworkspace`, `windowrulev2`, `focus-col`, `consume-col`, `expel-col`, `set-column-width`, `set-layout`.
2. **Feature 18 (`IPC_SplitRatio`)**:
   - Dynamic split ratio adjustments (`splitratio` / `split_ratio`): relative adjustments (`+0.1`, `-0.1`) and absolute assignment (`0.6`), plumbed through `DwindleTree.adjustSplitRatio` and `LiveWindowManager.applyLayoutToDisplay`.

---

## 2. Audit of Existing Test Coverage in `Tests/OmniCoreTests/`

A forensic audit of `Tests/OmniCoreTests/` reveals three primary test files touching the IPC subsystem:
1. **`IPCSocketTests.swift`** (310 lines, XCTest):
   - Covers basic command processing (`ping`, `get-state`, `focus`, `swap`, `group-tab`, `cycle-tab`, `toggle-fullscreen`, `toggle-floating`).
   - End-to-end communication over temporary socket (`/tmp/ob_*.sock`).
   - Animation token parsing (`set_animations`).
   - **Gap**: Zero coverage of M4 features: no split ratio tests, no special workspace tests, no window rules v2 tests, no Niri column commands, and no layout mode switching.
2. **`IPCSocketProtocolAdversarialTests.swift`** (638 lines, Swift Testing):
   - Tests malformed JSON payloads returning `-32700 Parse error`.
   - Incomplete JSON-RPC payloads and ID preservation (`int`, `string`, `negative`, `null`).
   - Unknown methods returning `-32601 Method not found`.
   - Invalid parameters returning `-32602 Invalid params` (negative UInt32 traps, invalid directions, out-of-range tab index).
   - **Gap**: Only covers pre-M4 methods; none of the new M4 JSON-RPC methods (`split_ratio`, `toggle_special_workspace`, `move_to_workspace`, `add_rule`, `get_rules`, `focus_column`, `consume_window`, `expel_window`, `set_column_width`, `set_layout`) are validated.
3. **`IPCSocketConcurrencyAndChurnStressTests.swift`** (451 lines, Swift Testing):
   - Concurrency bursts (30 simultaneous clients via `withThrowingTaskGroup`).
   - Slow client DoS resilience (hanging client doesn't stall honest clients).
   - Rapid connect/disconnect churn.
   - **Gap**: Stress commands are limited to pre-M4 commands; new M4 commands are absent from the concurrency mix.

---

## 3. Test Architecture: 6 Core Functional Domains

To ensure 100% test coverage for Milestone M4, we have designed 6 dedicated test domains and a unified empirical verification harness:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                       Milestone M4 Test Architecture                        │
├─────────────────────────────────────────────────────────────────────────────┤
│  Domain 1: Socket Lifecycle & JSON-RPC Protocol (Spec Conformance)          │
│  Domain 2: Dynamic Split Ratio Adjustment (Proportional Geometric Solves)   │
│  Domain 3: Special Workspaces & Window Migration (Level 3 Stacking)         │
│  Domain 4: Window Rules v2 Dynamic Injection & Evaluation (Regex Matching)  │
│  Domain 5: Niri Ribbon Column Operations (Focus, Width, Consume, Expel)     │
│  Domain 6: Layout Mode Switching (Dwindle <-> Ribbon Geometry Invariants)   │
│  Domain 7: Adversarial Edge Cases (Broken Pipe, Churn, Overflow, IDs)      │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 4. Domain 1: Socket Server Lifecycle & JSON-RPC Protocol Conformance

### 4.1 Test Objectives
- Verify socket creation with directory permissions `0700` and socket file permissions `0600`.
- Verify stale socket detection: probe connection detects orphaned socket files after crash and unlinks them, while live daemon sockets throw `POSIXError(.EADDRINUSE)`.
- Verify orderly teardown via `stop()`: cancel GCD dispatch source, close file descriptor, unlink socket file.
- Verify JSON-RPC 2.0 response schema:
  - Standard success response: `{"jsonrpc":"2.0","id":<id>,"result":{...},"status":"ok"}`.
  - Standard error response: `{"jsonrpc":"2.0","id":<id>,"error":{"code":<int>,"message":"<msg>","data":"<opt>"},"status":"error"}`.
- Verify ID preservation for `.int`, `.string`, negative integers, and `null`.

### 4.2 Proposed Test Harness (`testSocketServerLifecycleAndPermissions`)
```swift
@Test("Lifecycle: Directory permissions 0700, socket permissions 0600, and clean stop unlinking")
func testSocketServerLifecycleAndPermissions() throws {
    let tmpDir = "/tmp/omniblack_test_\(UUID().uuidString.prefix(8))"
    let sockPath = "\(tmpDir)/omniblack.sock"
    let server = IPCSocketServer(socketPath: sockPath)

    #expect(!FileManager.default.fileExists(atPath: sockPath))
    try server.start()
    defer { server.stop() }

    #expect(FileManager.default.fileExists(atPath: sockPath))

    // Verify parent directory permissions (0700)
    let dirAttrs = try FileManager.default.attributesOfItem(atPath: tmpDir)
    let dirPerms = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
    #expect(dirPerms == 0o700, "Directory permissions must be 0700 (owner only)")

    // Verify socket file permissions (0600)
    let sockAttrs = try FileManager.default.attributesOfItem(atPath: sockPath)
    let sockPerms = (sockAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
    #expect(sockPerms == 0o600, "Socket file permissions must be 0600 (owner read/write)")

    // Stopping server must delete socket file
    server.stop()
    #expect(!FileManager.default.fileExists(atPath: sockPath), "Socket file must be unlinked on stop")
}
```

---

## 5. Domain 2: Dynamic Split Ratio Adjustment (`splitratio`)

### 5.1 Math & Proportionality Invariants
In `DwindleNode.swift`:
- `splitRatio` ranges from `0.1` to `1.9` (clamped). Default: `1.0`.
- `fraction = min(max(splitRatio, 0.1), 1.9) / 2.0`, giving `fraction` in `[0.05, 0.95]`.
- For two horizontal windows in rect `(x: 0, y: 0, w: 1920, h: 1080)` with `innerGap = 0`:
  - `splitRatio = 1.0` -> `fraction = 0.5`:
    - W1 (first child): `width = 1920 * 0.5 = 960`
    - W2 (second child): `width = 1920 - 960 = 960`
  - Relative adjustment `splitratio +0.1` on W1 (first child):
    - `splitRatio` becomes `1.1` -> `fraction = 0.55`:
    - W1: `width = 1920 * 0.55 = 1056` (+96 pt)
    - W2: `width = 1920 * 0.45 = 864` (-96 pt)
  - Relative adjustment `splitratio -0.1` on W1 (first child):
    - `splitRatio` becomes `0.9` -> `fraction = 0.45`:
    - W1: `width = 1920 * 0.45 = 864`
    - W2: `width = 1920 * 0.55 = 1056`
  - Relative adjustment on W2 (second child):
    - To provide intuitive user ergonomics (Hyprland model), adjusting `+0.1` on the second child must expand the second child, meaning `signedDelta = isFirstChild ? delta : -delta` in `DwindleTree.swift:625`.
  - Absolute adjustment `splitratio 0.6` (or `splitratio exact 0.6`):
    - Absolute ratio sets `parent.splitRatio = 0.6` (or fraction `0.6`), updating leaf dimensions accordingly.
    - Clamping safety: `splitratio +5.0` clamps to `1.9`; `splitratio -5.0` clamps to `0.1`. Neither window collapses to zero or triggers negative geometry.

### 5.2 Proposed Test Harness (`testDynamicSplitRatioProportionalGeometry`)
```swift
@Test("Feature 18: Dynamic split ratio adjustments (+0.1, -0.1, 0.6) proportionally update window frames")
func testDynamicSplitRatioProportionalGeometry() throws {
    let sockPath = makeTemporarySocketPath()
    var settings = DwindleSettings.default
    settings.innerGap = 0
    settings.outerGap = 0
    let engine = DwindleLayoutEngine(settings: settings)
    let wm = LiveWindowManager(engine: engine)
    let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    wm.setDisplayTilingArea(displayBounds, for: 0)

    let w1 = WindowInfo(id: 101, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "WinA")
    let w2 = WindowInfo(id: 102, owningPID: 1001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "WinB")
    wm.handleWindowCreated(window: w1)
    wm.handleWindowCreated(window: w2)
    wm.handleWindowFocused(windowID: 101)

    let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
    try server.start()
    defer { server.stop() }

    // Initial baseline: 50/50 split
    let initialW1 = wm.getAllManagedWindows().first(where: { $0.id == 101 })!.info.bounds
    let initialW2 = wm.getAllManagedWindows().first(where: { $0.id == 102 })!.info.bounds
    #expect(initialW1.width == 960)
    #expect(initialW2.width == 960)

    // 1. Relative increase: splitratio +0.1
    let resp1 = try IPCSocketClient.send(command: "splitratio +0.1", socketPath: sockPath)
    #expect(resp1.contains("\"status\":\"ok\""))

    let afterPlus = wm.getAllManagedWindows()
    let w1Plus = afterPlus.first(where: { $0.id == 101 })!.info.bounds
    let w2Plus = afterPlus.first(where: { $0.id == 102 })!.info.bounds
    #expect(w1Plus.width == 1056, "W1 width should expand to 1056 (55%)")
    #expect(w2Plus.width == 864, "W2 width should shrink to 864 (45%)")
    #expect(w1Plus.width + w2Plus.width == 1920, "Total width must remain 1920")

    // 2. Relative decrease: splitratio -0.1
    let resp2 = try IPCSocketClient.send(command: "splitratio -0.1", socketPath: sockPath)
    #expect(resp2.contains("\"status\":\"ok\""))

    let afterMinus = wm.getAllManagedWindows()
    let w1Minus = afterMinus.first(where: { $0.id == 101 })!.info.bounds
    let w2Minus = afterMinus.first(where: { $0.id == 102 })!.info.bounds
    #expect(w1Minus.width == 960, "W1 width should return to 960 (50%)")
    #expect(w2Minus.width == 960, "W2 width should return to 960 (50%)")

    // 3. Absolute splitratio 0.6
    let resp3 = try IPCSocketClient.send(command: "{\"jsonrpc\":\"2.0\",\"id\":10,\"method\":\"split_ratio\",\"params\":{\"ratio\":0.6}}", socketPath: sockPath)
    #expect(resp3.contains("\"status\":\"ok\""))

    let afterAbs = wm.getAllManagedWindows()
    let w1Abs = afterAbs.first(where: { $0.id == 101 })!.info.bounds
    let w2Abs = afterAbs.first(where: { $0.id == 102 })!.info.bounds
    #expect(w1Abs.width == 576, "W1 with splitRatio 0.6 should be 30% = 576")
    #expect(w2Abs.width == 1344, "W2 should be 70% = 1344")

    // 4. Clamping safety: splitratio +10.0 (must clamp to 1.9 -> fraction 0.95)
    let resp4 = try IPCSocketClient.send(command: "splitratio +10.0", socketPath: sockPath)
    #expect(resp4.contains("\"status\":\"ok\""))
    let afterClamp = wm.getAllManagedWindows()
    let w1Clamp = afterClamp.first(where: { $0.id == 101 })!.info.bounds
    let w2Clamp = afterClamp.first(where: { $0.id == 102 })!.info.bounds
    #expect(w1Clamp.width == 1920 * 0.95)
    #expect(w2Clamp.width == 1920 * 0.05)
}
```

---

## 6. Domain 3: Special Workspaces & Window Migration via IPC

### 6.1 Requirements & Verification Criteria
- JSON-RPC methods: `toggle_special_workspace`, `move_to_workspace`.
- CLI commands: `omniblackd msg togglespecialworkspace [name]`, `omniblackd msg movetoworkspace special:<name>`.
- Verification points:
  1. Move tiled window `wid` to `special:scratch` via IPC:
     - Window is removed from the active tiling tree (`engine.tree.root.findNode(wid) == nil`).
     - Window is registered in `SpecialWorkspaceManager` (`mgr.isWindowInSpecialWorkspace(wid) == "special:scratch"`).
     - Window level updated to `SpecialWorkspaceManager.floatingWindowLevel` (3).
  2. Toggle special workspace open via IPC:
     - Special workspace becomes active on target display.
     - Window ordered `.above` with alpha `1.0`.
     - Scratchpad window is focused.
  3. Toggle special workspace closed via IPC:
     - Window ordered `.out` with alpha `0.0`.
     - Previous normal window focus is restored.
  4. Display migration:
     - Toggling an already-open special workspace on a different display migrates windows to the new display bounds.

### 6.2 Proposed Test Harness (`testSpecialWorkspaceToggleAndMigrationViaIPC`)
```swift
@Test("Feature 17: Special workspace toggles and window migrations via IPC")
func testSpecialWorkspaceToggleAndMigrationViaIPC() throws {
    let sockPath = makeTemporarySocketPath()
    let engine = DwindleLayoutEngine(settings: .default)
    let wm = LiveWindowManager(engine: engine)
    let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    wm.setDisplayTilingArea(displayBounds, for: 0)

    let w1 = WindowInfo(id: 201, owningPID: 2000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "NormalApp")
    let w2 = WindowInfo(id: 202, owningPID: 2001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "ScratchTerminal")
    wm.handleWindowCreated(window: w1)
    wm.handleWindowCreated(window: w2)
    wm.handleWindowFocused(windowID: 202)

    let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
    try server.start()
    defer { server.stop() }

    // 1. Move window 202 to special:scratch via IPC
    let moveResp = try IPCSocketClient.send(
        command: "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"move_to_workspace\",\"params\":{\"workspace\":\"special:scratch\",\"targetID\":202}}",
        socketPath: sockPath
    )
    #expect(moveResp.contains("\"status\":\"ok\""))
    #expect(wm.specialWorkspaceManager.isWindowInSpecialWorkspace(202) == "special:scratch")
    #expect(wm.engine.tree(for: 0).root?.findNode(for: 202) == nil, "Window must be removed from tiling tree")

    // 2. Toggle special workspace open via IPC
    let openResp = try IPCSocketClient.send(
        command: "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"toggle_special_workspace\",\"params\":{\"name\":\"special:scratch\"}}",
        socketPath: sockPath
    )
    #expect(openResp.contains("\"status\":\"ok\""))
    #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 0) == "special:scratch")
    #expect(wm.currentFocusedWindowID == 202, "Scratchpad window must be focused")

    // 3. Toggle special workspace closed via IPC
    let closeResp = try IPCSocketClient.send(
        command: "togglespecialworkspace scratch",
        socketPath: sockPath
    )
    #expect(closeResp.contains("\"status\":\"ok\""))
    #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 0) == nil, "Special workspace must close")
    #expect(wm.currentFocusedWindowID == 201, "Focus must be restored to previous normal window")
}
```

---

## 7. Domain 4: Window Rules v2 Dynamic Injection & Evaluation via IPC

### 7.1 Requirements & Verification Criteria
- JSON-RPC methods: `add_rule`, `get_rules`.
- CLI commands: `omniblackd msg windowrulev2 "<rule string>"`.
- Grammar support:
  - `float, class:^Calculator$`
  - `workspace special:term, appname:iTerm2`
  - `size 600 400, title:^Preferences$`
- Verification points:
  1. Dynamic rule injection via IPC persists rule in `WindowRuleV2Engine`.
  2. Querying `get_rules` via IPC returns the added rule with its criteria and effects.
  3. Dynamic evaluation:
     - New incoming window matching rule criteria receives the specified effects (`isFloating`, `workspace`, `splitRatio`).
     - Live re-evaluation: existing tracked window matching newly injected rule is dynamically transformed (e.g. converted from tiled to floating).

### 7.2 Proposed Test Harness (`testWindowRulesV2InjectionAndEvaluationViaIPC`)
```swift
@Test("Feature 17: Window rules v2 dynamic injection and evaluation via IPC")
func testWindowRulesV2InjectionAndEvaluationViaIPC() throws {
    let sockPath = makeTemporarySocketPath()
    let engine = DwindleLayoutEngine(settings: .default)
    let wm = LiveWindowManager(engine: engine)
    wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

    let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
    try server.start()
    defer { server.stop() }

    // 1. Inject float rule via CLI command: windowrulev2 "float, class:^com\.apple\.Calculator$"
    let addResp1 = try IPCSocketClient.send(
        command: "windowrulev2 \"float, class:^com\\.apple\\.Calculator$\"",
        socketPath: sockPath
    )
    #expect(addResp1.contains("\"status\":\"ok\""))

    // 2. Query rules via get_rules
    let getResp = try IPCSocketClient.send(command: "get_rules", socketPath: sockPath)
    #expect(getResp.contains("\"status\":\"ok\""))
    #expect(getResp.contains("com\\.apple\\.Calculator"))

    // 3. Create window matching the injected rule
    let calcWin = WindowInfo(
        id: 301,
        owningPID: 3000,
        level: 0,
        bounds: CGRect(x: 100, y: 100, width: 300, height: 400),
        title: "Calculator"
    )
    // Register appID in window tracking info
    wm.handleWindowCreated(window: calcWin, appID: "com.apple.Calculator", appName: "Calculator")

    let managedCalc = wm.getAllManagedWindows().first(where: { $0.id == 301 })
    #expect(managedCalc != nil)
    #expect(managedCalc?.decision.isFloating == true, "Window matching dynamic rule must be floating")
    #expect(wm.engine.tree(for: 0).root?.findNode(for: 301) == nil, "Floating window must not be inserted into Dwindle tree")
}
```

---

## 8. Domain 5: Niri Ribbon Dynamic Operations via IPC

### 8.1 Requirements & Verification Criteria
- JSON-RPC methods: `focus_column`, `move_column`, `consume_window`, `expel_window`, `set_column_width`.
- CLI commands: `focus-col <left|right>`, `consume-col`, `expel-col`, `set-column-width <1/3|1/2|2/3|1/1>`.
- Verification points:
  1. `focus-col`:
     - Switching between columns updates `niriRibbon.activeColumnIndex` and activates the focused window.
     - Out-of-bounds attempts clamp safely (e.g. focus left from column 0 stays at 0).
  2. `set-column-width`:
     - Cycles or sets presets (`1/3`, `1/2`, `2/3`, `1/1`).
     - Layout solver updates the solved frame widths in points.
  3. `consume-col`:
     - Merges adjacent window into the active column as a vertical tile.
     - Source column is removed if empty.
  4. `expel-col`:
     - Splits multi-window column by expelling active window into a new adjacent column.
     - Single-window expulsion returns no-op without corrupting ribbon.

### 8.2 Proposed Test Harness (`testNiriRibbonDynamicOperationsViaIPC`)
```swift
@Test("Feature 17: Niri column focus, width presets, consumption, and expulsion via IPC")
func testNiriRibbonDynamicOperationsViaIPC() throws {
    let sockPath = makeTemporarySocketPath()
    let engine = DwindleLayoutEngine(settings: .default)
    let wm = LiveWindowManager(engine: engine, activeLayoutType: .ribbon)
    let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    wm.setDisplayTilingArea(displayBounds, for: 0)

    let w1 = WindowInfo(id: 401, owningPID: 4000, level: 0, bounds: CGRect(x: 0, y: 0, width: 640, height: 1080), title: "Col1")
    let w2 = WindowInfo(id: 402, owningPID: 4001, level: 0, bounds: CGRect(x: 640, y: 0, width: 640, height: 1080), title: "Col2")
    wm.handleWindowCreated(window: w1)
    wm.handleWindowCreated(window: w2)
    wm.handleWindowFocused(windowID: 401)

    let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
    try server.start()
    defer { server.stop() }

    let rib = wm.niriEngine.ribbon(for: 0)
    #expect(rib.columns.count == 2)
    #expect(rib.activeColumnIndex == 0)

    // 1. Focus next column via IPC: focus-col right
    let focusResp = try IPCSocketClient.send(command: "focus-col right", socketPath: sockPath)
    #expect(focusResp.contains("\"status\":\"ok\""))
    #expect(rib.activeColumnIndex == 1)
    #expect(wm.currentFocusedWindowID == 402)

    // 2. Set column width via IPC: set-column-width 2/3
    let widthResp = try IPCSocketClient.send(command: "set-column-width 2/3", socketPath: sockPath)
    #expect(widthResp.contains("\"status\":\"ok\""))
    #expect(rib.columns[1].width == .presetTwoThirds)

    let solvedWidth = wm.niriEngine.solve(workspaceID: 0, displayID: 0)[402]?.width ?? 0
    #expect(abs(solvedWidth - (1920.0 * 2.0 / 3.0)) < 1.0, "Solved width must equal 2/3 of 1920")

    // 3. Consume window into active column: consume-col left
    let consumeResp = try IPCSocketClient.send(command: "consume-col left", socketPath: sockPath)
    #expect(consumeResp.contains("\"status\":\"ok\""))
    #expect(rib.columns.count == 1, "Left column must have merged into active column")
    #expect(rib.columns[0].windows.count == 2, "Merged column must now contain 2 windows")

    // 4. Expel window out into new column: expel-col right
    let expelResp = try IPCSocketClient.send(command: "expel-col right", socketPath: sockPath)
    #expect(expelResp.contains("\"status\":\"ok\""))
    #expect(rib.columns.count == 2, "Column must be split back into 2 columns")
}
```

---

## 9. Domain 6: Layout Mode Switching (`set_layout`)

### 9.1 Requirements & Verification Criteria
- JSON-RPC method: `set_layout` with parameter `layout: "dwindle" | "ribbon"`.
- CLI command: `omniblackd msg set-layout <dwindle|ribbon>`.
- Verification points:
  1. Switching from `dwindle` to `ribbon`:
     - `wm.activeLayoutType` switches to `.ribbon`.
     - Windows are transferred into Niri columns.
     - Window coordinates change from BSP spiral rects to horizontal column ribbon rects.
  2. Switching from `ribbon` to `dwindle`:
     - `wm.activeLayoutType` switches to `.dwindle`.
     - Windows are transferred into Dwindle BSP tree.
     - Window coordinates revert to BSP tiling rects.
  3. Idempotent switching: switching to the already-active layout engine is a clean no-op.
  4. Invalid layout names return `-32602 Invalid params`.

### 9.2 Proposed Test Harness (`testLayoutModeSwitchingViaIPC`)
```swift
@Test("Feature 17: Dual-mode layout switching between dwindle and ribbon via IPC")
func testLayoutModeSwitchingViaIPC() throws {
    let sockPath = makeTemporarySocketPath()
    let engine = DwindleLayoutEngine(settings: .default)
    let wm = LiveWindowManager(engine: engine, activeLayoutType: .dwindle)
    let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    wm.setDisplayTilingArea(displayBounds, for: 0)

    let w1 = WindowInfo(id: 501, owningPID: 5000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "AppA")
    let w2 = WindowInfo(id: 502, owningPID: 5001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "AppB")
    let w3 = WindowInfo(id: 503, owningPID: 5002, level: 0, bounds: CGRect(x: 400, y: 400, width: 800, height: 600), title: "AppC")
    wm.handleWindowCreated(window: w1)
    wm.handleWindowCreated(window: w2)
    wm.handleWindowCreated(window: w3)

    let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
    try server.start()
    defer { server.stop() }

    #expect(wm.activeLayoutType == .dwindle)
    let dwindleFrames = wm.getAllManagedWindows().map(\.info.bounds)

    // 1. Switch to ribbon via IPC
    let switchResp1 = try IPCSocketClient.send(command: "set-layout ribbon", socketPath: sockPath)
    #expect(switchResp1.contains("\"status\":\"ok\""))
    #expect(wm.activeLayoutType == .ribbon)

    let ribbonFrames = wm.getAllManagedWindows().map(\.info.bounds)
    #expect(ribbonFrames != dwindleFrames, "Window frames must update when switching to ribbon")

    // 2. Switch back to dwindle via JSON-RPC
    let switchResp2 = try IPCSocketClient.send(
        command: "{\"jsonrpc\":\"2.0\",\"id\":99,\"method\":\"set_layout\",\"params\":{\"layout\":\"dwindle\"}}",
        socketPath: sockPath
    )
    #expect(switchResp2.contains("\"status\":\"ok\""))
    #expect(wm.activeLayoutType == .dwindle)

    // 3. Invalid layout name error checking
    let badResp = try IPCSocketClient.send(command: "set-layout floating_magic", socketPath: sockPath)
    #expect(badResp.contains("\"code\":-32602"))
}
```

---

## 10. Domain 7: Adversarial Edge Cases & Stress Resilience

### 10.1 Edge Case Formulations

#### 1. Rapid Concurrent Socket Requests
- **Threat**: 50 simultaneous clients firing requests concurrently (`splitratio`, `toggle_special_workspace`, `set_layout`, `consume_window`, `get_state`).
- **Failure Mode**: Data race on `trackedWindows`, deadlock between `LiveWindowManager.lock` and `IPCSocketServer.lock`, or memory corruption.
- **Verification**: `withThrowingTaskGroup` spawning 50 parallel client connections, asserting 0 dropped connections, 0 crashes, and post-burst server liveness.

#### 2. Disconnects During Write (Broken Pipe / EPIPE)
- **Threat**: Client connects, sends request, but closes socket immediately (`close(fd)`) while the daemon is actively writing the JSON response.
- **Failure Mode**: Kernel sends `SIGPIPE` causing immediate process crash if `SO_NOSIGPIPE` is absent.
- **Verification**: Dedicated test establishes low-level client socket, writes valid request, immediately terminates socket before reading, and asserts daemon survives without `SIGPIPE` and continues serving subsequent clients.

#### 3. Oversized Payloads
- **Threat**: Adversarial client sends 256KB+ payload of random garbage or oversized JSON arrays.
- **Failure Mode**: Heap buffer exhaustion, unbounded string allocation, or infinite decode loops.
- **Verification**: Send 256KB payload; verify server returns `-32700 Parse error` or `-32600 Invalid request` in `< 50ms` and maintains normal operation.

#### 4. JSON-RPC ID Boundary Cases
- **Threat**: Client sends IDs of unexpected types:
  - Object `{}` or Array `[]` (JSON-RPC spec requires error response with `id: null`).
  - Floating point `123.456`.
  - Max 64-bit integer (`9223372036854775807`).
  - Negative integer (`-123456`).
  - Empty string `""`.
- **Failure Mode**: Server crashes on unwrap or drops the ID in the response.
- **Verification**: Verify that `id` is properly reflected or normalized to `null` per JSON-RPC 2.0 spec.

---

## 11. Test File Layout & Implementation Roadmap

When implementing Milestone M4 tests, the following files should be added or updated under `Tests/OmniCoreTests/`:

| Test Suite File | Milestone | Features Covered | Test Framework |
|---|---|---|---|
| `IPCSocketLifecycleAndProtocolTests.swift` | M4 | Feature 17 | Swift Testing (`@Suite`, `@Test`) |
| `IPCSplitRatioIntegrationTests.swift` | M4 | Feature 18 | Swift Testing (`@Suite`, `@Test`) |
| `IPCSpecialWorkspaceIntegrationTests.swift` | M4 | Feature 17 | Swift Testing (`@Suite`, `@Test`) |
| `IPCWindowRuleV2IntegrationTests.swift` | M4 | Feature 17 | Swift Testing (`@Suite`, `@Test`) |
| `IPCNiriColumnIntegrationTests.swift` | M4 | Feature 17 | Swift Testing (`@Suite`, `@Test`) |
| `IPCLayoutSwitchingIntegrationTests.swift` | M4 | Feature 17 | Swift Testing (`@Suite`, `@Test`) |
| `IPCEdgeCaseAndAdversarialTests.swift` | M4 | Features 17, 18 | Swift Testing (`@Suite`, `@Test`) |

---

## 12. Verification Strategy & Build Targets

- **Compilation Verification**:
  ```bash
  swift build
  swift build -c release
  ```
  Must compile with zero warnings under `.swiftLanguageMode(.v6)`.
- **Targeted Test Execution**:
  ```bash
  swift test --filter IPCSplitRatioIntegrationTests
  swift test --filter IPCSpecialWorkspaceIntegrationTests
  swift test --filter IPCWindowRuleV2IntegrationTests
  swift test --filter IPCNiriColumnIntegrationTests
  swift test --filter IPCLayoutSwitchingIntegrationTests
  swift test --filter IPCEdgeCaseAndAdversarialTests
  ```
- **Regression Execution**:
  ```bash
  swift test
  ```
  All 70+ suites must pass (100% pass rate).

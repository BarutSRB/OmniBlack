# Milestone R6 Handoff: LiveWindowManager Command Dispatch & State Model Analysis

## 1. Observation

### 1.1 Existing IPC Server Implementation & Request Model
In `Sources/OmniCore/IPCSocketServer.swift`, lines 6–29:
```swift
public struct IPCRequest: Sendable, Codable {
    public var command: String
    public var direction: String?
    public var targetID: UInt32?
    public var index: Int?
    public var width: Double?
    public var color: String?
```
- **Missing Parameters in Model**: `forward: Bool?` (for `cycle_tab`), `enabled: Bool?` (for `set_border`), `radius: Double?` (for `set_border`), and `windowID: UInt32?` (alias for `targetID`).
- **CLI Parsing Limitations** (`IPCSocketServer.swift:315–324`):
```swift
        } else if tokens.count > 1 {
            let second = tokens[1].lowercased()
            if ["left", "right", "up", "down", "forward", "backward", "next", "prev"].contains(second) {
                dir = second
            } else if let num = UInt32(second) {
                targetID = num
                index = Int(num)
            }
        }
```
Only the second token is evaluated. Commands taking multiple arguments (e.g. `set_border 3.5 #33D17A 10.0` or `group_tab right` vs `group_tab 102`) do not parse subsequent positional arguments like color or radius.

### 1.2 IPC Command Dispatch Handling in IPCSocketServer
In `Sources/OmniCore/IPCSocketServer.swift:340–405`:
1. `focus` (`lines 340–348`):
   ```swift
   case "focus":
       guard let dir = parseDirection(dirStr) else {
           return "{\"status\":\"error\",\"error\":\"Invalid direction (expected: left, right, up, down)\"}"
       }
       if let nextID = wm?.handleDirectionalMove(direction: dir) {
           return "{\"status\":\"ok\",\"focusedWindowID\":\(nextID)}"
       }
       return "{\"status\":\"noop\",\"message\":\"No window found in direction \(dir.rawValue)\"}"
   ```
   - **Observation**: Focusing by `targetID` is completely unhandled. If a user runs `focus 201` or passes `{"command":"focus", "targetID":201}`, it rejects it with `"Invalid direction"`.
2. `swap` (`lines 350–355`):
   ```swift
   case "swap":
       guard let dir = parseDirection(dirStr) else {
           return "{\"status\":\"error\",\"error\":\"Invalid direction\"}"
       }
       let success = wm?.handleSwap(direction: dir, animated: true) ?? false
   ```
   - **Observation**: Swapping with a specific `targetID` is unhandled. Only directional swap is attempted.
3. `group_tab` (`lines 363–366`):
   ```swift
   case "group_tab", "tab_group":
       let dir = parseDirection(dirStr) ?? .right
       let success = wm?.handleGroupInDirection(direction: dir, animated: true) ?? false
   ```
   - **Observation**: If `targetID` is specified, `wm.handleGroupIntoTab(windowID:targetID:)` is never invoked; it defaults to `groupInDirection(.right)`.
4. `cycle_tab` (`lines 372–377`):
   ```swift
   case "cycle_tab", "tab_cycle":
       let forward = !(dirStr == "backward" || dirStr == "prev")
       if let activeID = wm?.handleCycleTab(forward: forward, animated: true) {
   ```
   - **Observation**: Checks string equality against `"backward"` / `"prev"`. Lacks boolean `forward` deserialization in JSON payloads.
5. `set_border` (`lines 402–405`):
   ```swift
   case "set_border":
       onBorderUpdate?(request.width, request.color)
   ```
   - **Observation**: `onBorderUpdate` is defined as `(@Sendable (Double?, String?) -> Void)?` (`IPCSocketServer.swift:115`), omitting `enabled: Bool?` and `radius: Double?`. In `omniblackd/main.swift:731–741`, `borderManager?.rimWidth` and `borderManager?.focusedColor` are updated, but `isEnabled` and `cornerRadius` are ignored.
6. `get_state` (`lines 425–465`):
   ```swift
   private func buildSystemStateJSON() -> String {
       guard let wm = windowManager else { ... }
       let windows = wm.getAllManagedWindows()
       let focusedID = wm.focusedWindowID
       ...
       let state = SystemStateResponse(...)
   ```
   - In `IPCSocketServer.swift:71–79`:
   ```swift
   public struct SystemStateResponse: Sendable, Codable {
       public var status: String
       public var focusedWindowID: UInt32?
       public var managedCount: Int
       public var windows: [WindowStatePayload]
       public var bordersEnabled: Bool
       public var borderWidth: Double
       public var borderColor: String
   }
   ```
   - **Observation**: Currently missing:
     - `displays` (display ID, screen bounds, usable tiling area, active workspace ID)
     - `activeWorkspaces` mapping (displayID -> workspaceID)
     - `trees` (full recursive Dwindle BSP hierarchy per workspace)
     - `tabGroups` (active tab, tabbed container IDs, active tab index)
     - `floatingWindows` (list of floating window IDs)
     - complete border properties (`radius`, `followSystemAXBorders`).

### 1.3 LiveWindowManager APIs and Concurrency Inspection
In `Sources/OmniCore/LiveWindowManager.swift`:
- Concurrency Declaration (`line 355`):
  `public final class LiveWindowManager: @unchecked Sendable`
  Protected by `private let lock = NSRecursiveLock()` (`line 356`).
- Existing public window management entrypoints:
  - `handleDirectionalMove(direction: Direction) -> WindowID?` (`line 812`)
  - `handleSwap(direction: Direction, animated: Bool) -> Bool` (`line 834`)
  - `handleMoveWindow(direction: Direction, animated: Bool) -> Bool` (`line 859`)
  - `handleGroupInDirection(direction: Direction, animated: Bool) -> Bool` (`line 884`)
  - `handleGroupIntoTab(windowID: WindowID, targetID: WindowID, animated: Bool) -> Bool` (`line 909`)
  - `handleUngroup(windowID: WindowID?, animated: Bool) -> Bool` (`line 948`)
  - `handleCycleTab(forward: Bool, animated: Bool) -> WindowID?` (`line 973`)
  - `handleSelectTab(index: Int, animated: Bool) -> WindowID?` (`line 996`)
  - `handleSelectTab(windowID: WindowID, targetWindowID: WindowID, animated: Bool) -> Bool` (`line 1019`)
  - `toggleFullscreen(windowID: WindowID?, animated: Bool) -> Bool` (`line 1056`)
  - `toggleFloating(windowID: WindowID?, animated: Bool) -> Bool` (`line 1080`)
  - `activateSelectedWindow(wid: CGWindowID)` (`line 1433`)
  - `getAllManagedWindows() -> [ManagedWindow]` (`line 1331`)
- **Missing Convenience Entrypoints in LiveWindowManager**:
  - No `handleSwap(targetID: WindowID, animated: Bool) -> Bool` or `handleSwap(windowA: WindowID, windowB: WindowID, animated: Bool) -> Bool`. `DwindleTree.swift:555` provides `public func swap(windowA: WindowID, windowB: WindowID) -> Bool`, but `LiveWindowManager` has no method routing an explicit target window swap to the active workspace tree and triggering layout commit.
  - No `handleFocus(windowID: WindowID) -> Bool` returning boolean success.
  - `displayTilingAreas` (`line 367`) and `activeWorkspaces` (`line 368`) are private with no public thread-safe snapshot getters.
  - No method `allFloatingWindowIDs() -> [WindowID]`.
  - `public private(set) var focusedWindowID: WindowID?` (`line 370`) is a stored property whose getter does not acquire `lock`, exposing concurrent callers on background queues (like `IPCSocketServer`) to data races.

### 1.4 DwindleTree APIs
In `Sources/OmniCore/DwindleTree.swift`:
- `public private(set) var root: DwindleNode?` (`line 114`)
- `groupIntoTab(windowID:targetID:) -> Bool` (`line 369`)
- `groupInDirection(windowID:direction:) -> Bool` (`line 411`)
- `ungroup(windowID:) -> Bool` (`line 420`)
- `cycleTab(windowID:forward:) -> WindowID?` (`line 446`)
- `selectTab(windowID:index:) -> WindowID?` (`line 465`)
- `selectTab(windowID:targetWindowID:) -> Bool` (`line 479`)
- `moveWindowInDirection(windowID:direction:) -> Bool` (`line 493`)
- `swap(windowA:windowB:) -> Bool` (`line 555`)
- `findNeighbor(from:direction:) -> WindowID?` (`line 592`)
- `moveInDirection(windowID:direction:) -> WindowID?` (`line 628`)
- `swapInDirection(windowID:direction:) -> Bool` (`line 640`)
- `toggleFullscreen(windowID:) -> Bool` (`line 778`)
- `isTabbed(windowID:) -> Bool` (`line 531`)
- `tabbedWindows(for windowID:) -> [WindowInfo]?` (`line 538`)
- In `Sources/OmniCore/DwindleNode.swift`:
  Each node exposes `id`, `splitType`, `splitRatio`, `rect`, `isFullscreen`, `isPseudo`, `isTabbed`, `tabbedWindows`, `activeTabIndex`, `firstChild`, and `secondChild`.

### 1.5 HardwareBorderManager & Concurrency Isolation
In `Sources/OmniUI/HardwareBorderManager.swift:9–10`:
```swift
@MainActor
public final class HardwareBorderManager {
```
- Mutable properties: `isEnabled` (`line 12`), `cornerRadius` (`line 21`), `rimWidth` / `borderWidth` (`line 31`), `focusedColor` / `activeColor` (`line 46`), `unfocusedColor` (`line 57`), `followSystemAXShowBorders` (`line 69`).
- **Concurrency Invariant**: Because `HardwareBorderManager` is `@MainActor` isolated and `IPCSocketServer` executes on background queue `queue`, updates MUST be marshaled across actor boundaries via `Task { @MainActor in ... }` as currently done in `omniblackd/main.swift:732`.

### 1.6 ConfigWatcher & OmniConfig
In `Sources/OmniCore/ConfigWatcher.swift`:
- Thread-safe `@unchecked Sendable` monitor with `reloadNow() -> OmniConfig` (`line 284`) and debounced `onConfigReloaded` callback (`line 40`).
- Synchronously updates `currentConfig` under lock and propagates updates to `LiveWindowManager`, `HardwareBorderManager`, and `SkyLightHotkeyEngine`.

---

## 2. Logic Chain

1. **Premise 1 (IPC Command Protocol Completeness)**:
   - The user specification mandates 13 IPC commands: `focus`, `swap`, `move`, `group_tab`, `ungroup_tab`, `cycle_tab`, `select_tab`, `toggle_fullscreen`, `toggle_floating`, `toggle_overview`, `get_state`, `set_border`, and `reload_config`.
   - `focus` and `swap` can target either a spatial direction or an explicit `windowID`.
   - Current `IPCSocketServer` fails on target window IDs for `focus` and `swap` because `execute(request:)` only attempts directional resolution (`parseDirection`).
   - Therefore, `focus` must branch: if `request.targetID != nil`, route to `wm.activateSelectedWindow(wid:)`; if `request.direction != nil`, route to `wm.handleDirectionalMove(direction:)`.
   - Similarly, `swap` must branch: if `request.targetID != nil`, route to a new `wm.handleSwap(targetID:)`; if `request.direction != nil`, route to `wm.handleSwap(direction:)`.

2. **Premise 2 (Missing LiveWindowManager Entrypoints)**:
   - `DwindleTree` already has `swap(windowA:windowB:) -> Bool` (`DwindleTree.swift:555`).
   - `LiveWindowManager` only exposes `handleSwap(direction: Direction)` (`LiveWindowManager.swift:834`).
   - Therefore, `LiveWindowManager` requires `handleSwap(targetID: WindowID, animated: Bool = true) -> Bool`:
     It finds `focusedWindowID`, resolves the workspace and display, calls `tree.swap(windowA: focused, windowB: targetID)`, commits layout to display, and returns success.

3. **Premise 3 (Floating State & Hardware Scale Reset Invariant)**:
   - Requirement R6 / R5 specifies: "toggle_floating: toggle floating state of focused window (with hardware scale reset)".
   - In `LiveWindowManager.swift:1107–1111`, when `toggleFloating` toggles a window to floating (`isFloat == true`), it resets the affine transform:
     ```swift
     if isFloat && connection.isActive {
         _ = try? connection.withTransaction(synchronous: false) { txn in
             txn.setTransform(wid: wid, transform: .identity)
         }
     }
     ```
   - This invariant is already satisfied in `LiveWindowManager`, but IPC validation must ensure that if `targetID` is provided and invalid, `WindowNotFound` is returned, and if no window is focused, `NoFocusedWindow` is returned.

4. **Premise 4 (Structured Error Codes & Validation)**:
   - Current errors return unstructured strings (e.g. `"{\"status\":\"error\",\"error\":\"Invalid direction\"}"`).
   - External CLI tools, test harnesses, and GUI panels need deterministic error discrimination.
   - We define standard machine-readable error codes:
     - `InvalidParams`: Missing required direction/ID/index, out-of-range index, invalid numeric/hex values, malformed JSON.
     - `WindowNotFound`: Target `windowID` does not exist in `trackedWindows` or tree.
     - `NoFocusedWindow`: Command requires an active window context, but `focusedWindowID == nil`.
     - `TabGroupNotFound`: Active window is not in a tab group for tab operations (`ungroup_tab`, `cycle_tab`).
     - `NoNeighborInDirection`: Directional navigation reached display boundary with no adjacent tile.
     - `UnknownCommand`: Unrecognized IPC command string.
     - `InternalError`: Subsystem transaction or IPC failure.

5. **Premise 5 (Structured State Model for `get_state`)**:
   - `SystemStateResponse` must include:
     1. `displays`: list of `DisplayPayload(id, activeWorkspaceID, bounds, tilingArea)`
     2. `activeWorkspaces`: `[String: UInt64]` (displayID -> workspaceID)
     3. `trees`: `[String: TreeNodePayload]` (workspaceID -> recursive tree node hierarchy)
     4. `tabGroups`: list of `TabGroupPayload(nodeID, activeWindowID, activeIndex, windowIDs)`
     5. `focusedWindowID`: UInt32?
     6. `floatingWindows`: `[UInt32]`
     7. `windows`: list of `WindowStatePayload`
     8. `border`: `BorderConfigPayload(enabled, width, color, radius, followSystemAXBorders)`
   - To build this safely without deadlocks:
     - `LiveWindowManager` must expose a thread-safe snapshot method `getSystemStateSnapshot()` or accessors for displays, active workspaces, and tree snapshots.
     - Tree nodes are converted into a recursive `TreeNodePayload` struct.
     - Tabbed nodes are aggregated into `TabGroupPayload`.

6. **Premise 6 (Thread Safety & Swift 6 Concurrency)**:
   - `IPCSocketServer` invokes callbacks on GCD queue `com.omniblack.ipcserver`.
   - `HardwareBorderManager` is `@MainActor`. All border operations (`onBorderUpdate`) MUST be dispatched via `Task { @MainActor in ... }`.
   - `LiveWindowManager` uses `NSRecursiveLock()`. Reading `focusedWindowID` should be protected by lock to avoid data races with window event listener callbacks.
   - `ConfigWatcher` uses `NSLock()` and dispatches reloaded config to observers safely.

---

## 3. Caveats

1. **Display Geometry in Headless / Test Environments**:
   - When running unit tests without physical displays, `displayTilingAreas` falls back to default display `0` with synthetic rect `(0, 0, 1920, 1080)`. Tree solving and state serialization must handle both physical multi-display and synthetic single-display setups.
2. **Private SPI Availability**:
   - `CALayer.rimColor` and `OmniBridge_RegisterForSystemGestures` depend on WindowServer session availability. When running in containerized CI without a WindowServer session, mock or fallback paths are used; IPC control logic itself operates purely over UNIX domain sockets and is fully testable in CI.
3. **Interactive Overview Toggle**:
   - `toggle_overview` delegates to `onOverviewToggle` callback. If the daemon is started with overview disabled or without compositor loop, the callback is a no-op returning `{"status":"ok","action":"toggle_overview"}`.

---

## 4. Conclusion & Recommendations

### 4.1 Detailed Mapping of the 13 IPC Commands

| # | Command | Inputs | Target Subsystem & Method | Return Model | Error Codes Handled |
|---|---------|--------|---------------------------|--------------|---------------------|
| 1 | `focus` | `direction: String?`, `targetID: UInt32?` | `wm.activateSelectedWindow(wid:)` OR `wm.handleDirectionalMove(direction:)` | `{"status":"ok","focusedWindowID":wid}` | `InvalidParams`, `WindowNotFound`, `NoFocusedWindow`, `NoNeighborInDirection` |
| 2 | `swap` | `direction: String?`, `targetID: UInt32?` | `wm.handleSwap(targetID:)` OR `wm.handleSwap(direction:)` | `{"status":"ok","action":"swap"}` | `InvalidParams`, `WindowNotFound`, `NoFocusedWindow`, `NoNeighborInDirection` |
| 3 | `move` | `direction: String` | `wm.handleMoveWindow(direction:)` | `{"status":"ok","action":"move"}` | `InvalidParams`, `NoFocusedWindow`, `NoNeighborInDirection` |
| 4 | `group_tab` | `direction: String?`, `targetID: UInt32?` | `wm.handleGroupIntoTab(windowID:targetID:)` OR `wm.handleGroupInDirection(direction:)` | `{"status":"ok","action":"group_tab"}` | `InvalidParams`, `WindowNotFound`, `NoFocusedWindow` |
| 5 | `ungroup_tab` | `targetID: UInt32?` | `wm.handleUngroup(windowID:)` | `{"status":"ok","action":"ungroup_tab"}` | `WindowNotFound`, `NoFocusedWindow`, `TabGroupNotFound` |
| 6 | `cycle_tab` | `forward: Bool` (default true) | `wm.handleCycleTab(forward:)` | `{"status":"ok","activeWindowID":wid}` | `NoFocusedWindow`, `TabGroupNotFound` |
| 7 | `select_tab` | `index: Int` OR `targetID: UInt32` | `wm.handleSelectTab(index:)` OR `wm.handleSelectTab(windowID:targetWindowID:)` | `{"status":"ok","activeWindowID":wid}` | `InvalidParams`, `WindowNotFound`, `NoFocusedWindow`, `TabGroupNotFound` |
| 8 | `toggle_fullscreen` | `targetID: UInt32?` | `wm.toggleFullscreen(windowID:)` | `{"status":"ok","isFullscreen":bool}` | `WindowNotFound`, `NoFocusedWindow` |
| 9 | `toggle_floating` | `targetID: UInt32?` | `wm.toggleFloating(windowID:)` (with hardware scale reset) | `{"status":"ok","isFloating":bool}` | `WindowNotFound`, `NoFocusedWindow` |
| 10 | `toggle_overview` | None | `onOverviewToggle?()` | `{"status":"ok","action":"toggle_overview"}` | `InternalError` |
| 11 | `get_state` | None | `wm.getSystemStateSnapshot()` + `currentConfigProvider()` | `SystemStateResponse` (Full JSON tree model) | None (always succeeds) |
| 12 | `set_border` | `enabled: Bool?`, `width: Double?`, `color: String?`, `radius: Double?` | `onBorderUpdate?(enabled, width, color, radius)` -> `@MainActor` `borderManager` | `{"status":"ok","action":"set_border"}` | `InvalidParams` (negative width/radius, malformed hex) |
| 13 | `reload_config` | None | `onConfigReload?()` -> `configWatcher.reloadNow()` | `{"status":"ok","action":"reload_config"}` | `InternalError` |

### 4.2 Required Additions to `LiveWindowManager`
1. Add `handleSwap(targetID: WindowID, animated: Bool = true) -> Bool`:
```swift
@discardableResult
public func handleSwap(targetID: WindowID, animated: Bool = true) -> Bool {
    let target: (CGDirectDisplayID, UInt64)? = {
        lock.lock()
        defer { lock.unlock() }

        guard let focused = focusedWindowID, targetID != focused else { return nil }
        guard let managed = trackedWindows[focused], let _ = trackedWindows[targetID] else { return nil }
        let ws = managed.workspaceID
        let did = managed.displayID

        let tree = engine.tree(for: ws)
        if tree.swap(windowA: focused, windowB: targetID) {
            return (did, ws)
        }
        return nil
    }()

    if let (did, ws) = target {
        applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
        return true
    }
    return false
}
```
2. Add synchronized `currentFocusedWindowID` property:
```swift
public var currentFocusedWindowID: WindowID? {
    lock.lock()
    defer { lock.unlock() }
    return focusedWindowID
}
```
3. Add display and floating window snapshot methods:
```swift
public func getAllDisplayTilingAreas() -> [CGDirectDisplayID: CGRect] {
    lock.lock()
    defer { lock.unlock() }
    return displayTilingAreas
}

public func getAllActiveWorkspaces() -> [CGDirectDisplayID: UInt64] {
    lock.lock()
    defer { lock.unlock() }
    return activeWorkspaces
}

public func getAllFloatingWindowIDs() -> [WindowID] {
    lock.lock()
    defer { lock.unlock() }
    return trackedWindows.values.compactMap { m in
        if m.decision.isFloating || engine.isFloating(windowID: m.id) {
            return m.id
        }
        return nil
    }
}
```

### 4.3 Proposed Data Model for `get_state` & Error Handling in `IPCSocketServer`
```swift
public enum IPCErrorCode: String, Sendable, Codable {
    case invalidParams = "InvalidParams"
    case windowNotFound = "WindowNotFound"
    case noFocusedWindow = "NoFocusedWindow"
    case tabGroupNotFound = "TabGroupNotFound"
    case noNeighborInDirection = "NoNeighborInDirection"
    case unknownCommand = "UnknownCommand"
    case internalError = "InternalError"
}

public struct IPCErrorResponse: Sendable, Codable {
    public var status: String = "error"
    public var code: String
    public var message: String
}

public struct DisplayPayload: Sendable, Codable {
    public var id: UInt32
    public var activeWorkspaceID: UInt64
    public var bounds: CGRectPayload
    public var tilingArea: CGRectPayload
}

public struct CGRectPayload: Sendable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(_ rect: CGRect) {
        self.x = Double(rect.origin.x)
        self.y = Double(rect.origin.y)
        self.width = Double(rect.size.width)
        self.height = Double(rect.size.height)
    }
}

public struct TreeNodePayload: Sendable, Codable {
    public var id: String
    public var splitType: String?
    public var splitRatio: Double
    public var rect: CGRectPayload
    public var isFullscreen: Bool
    public var isPseudo: Bool
    public var isTabbed: Bool
    public var activeTabIndex: Int
    public var windowID: UInt32?
    public var tabbedWindowIDs: [UInt32]
    public var firstChild: TreeNodePayload?
    public var secondChild: TreeNodePayload?

    public init(node: DwindleNode) {
        self.id = node.id.uuidString
        self.splitType = node.splitType?.rawValue
        self.splitRatio = Double(node.splitRatio)
        self.rect = CGRectPayload(node.rect)
        self.isFullscreen = node.isFullscreen
        self.isPseudo = node.isPseudo
        self.isTabbed = node.isTabbed
        self.activeTabIndex = node.activeTabIndex
        self.windowID = node.windowID
        self.tabbedWindowIDs = node.tabbedWindowIDs
        self.firstChild = node.firstChild.map { TreeNodePayload(node: $0) }
        self.secondChild = node.secondChild.map { TreeNodePayload(node: $0) }
    }
}

public struct TabGroupPayload: Sendable, Codable {
    public var nodeID: String
    public var activeWindowID: UInt32
    public var activeIndex: Int
    public var windowIDs: [UInt32]
}

public struct BorderConfigPayload: Sendable, Codable {
    public var enabled: Bool
    public var width: Double
    public var color: String
    public var radius: Double
    public var followSystemAXBorders: Bool
}

public struct SystemStateResponse: Sendable, Codable {
    public var status: String
    public var focusedWindowID: UInt32?
    public var managedCount: Int
    public var displays: [DisplayPayload]
    public var activeWorkspaces: [String: UInt64]
    public var trees: [String: TreeNodePayload]
    public var tabGroups: [TabGroupPayload]
    public var floatingWindows: [UInt32]
    public var windows: [WindowStatePayload]
    public var border: BorderConfigPayload
}
```

---

## 5. Verification Method

### 5.1 Automated Test Execution
Run the full test suite under Swift 6 strict concurrency:
```bash
swift test
```
All 410 existing tests across 35 test suites must pass with 0 failures and 0 warnings.

### 5.2 Specific IPC & Concurrency Verification Test Cases
Add or inspect tests in `Tests/OmniCoreTests/IPCSocketTests.swift`:
1. **Focus Target Window**: Test `focus <targetID>` focuses window, returns `focusedWindowID`, and errors with `WindowNotFound` on unknown IDs.
2. **Swap Target Window**: Test `swap <targetID>` swaps window positions and triggers relayout.
3. **Tab Operations**: Test `group_tab <targetID>` and `group_tab <direction>`, `ungroup_tab`, `cycle_tab forward=false`, `select_tab <index>`. Verify `TabGroupNotFound` on untabbed windows.
4. **Toggle Floating Hardware Scale**: Test `toggle_floating` toggles state and resets hardware transform matrix to identity.
5. **Get State Complete Tree**: Validate that `get-state` outputs JSON decodable into `SystemStateResponse` containing non-empty `displays`, `activeWorkspaces`, `trees`, `tabGroups`, and `border`.
6. **Set Border Runtime Properties**: Verify updating `enabled`, `width`, `color`, and `radius` dispatches properly to `HardwareBorderManager` on `@MainActor`.
7. **Error Codes**: Verify invalid direction returns `code: "InvalidParams"`, unknown window ID returns `code: "WindowNotFound"`, tab commands on non-tabbed return `code: "TabGroupNotFound"`.

### 5.3 Invalidation Conditions
- Any IPC command crashing due to unhandled unwrap on `focusedWindowID` or nil window.
- Any regression breaking the single-border invariant in `HardwareBorderManager`.
- Any data race or warning reported under `swift test` with `-strict-concurrency=complete`.

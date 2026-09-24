# Specification: IPC Animation Control & Query (Feature 22)

**Milestone:** Milestone 3 (M3 — Configuration, IPC & Hot Reload)  
**Feature:** Feature 22 (IPC Animation Control & Query) & Feature 23 (IPC Integration Test Design)  
**Author:** `teamwork_preview_explorer_m3_3`  
**Parent Orchestrator:** `8653fecb-0ead-471b-a436-434589bc065e`  
**Date:** 2026-09-19  
**Status:** Complete Design Specification  

---

## 1. Executive Summary & Problem Statement

OmniBlack features a 120Hz hardware-synchronized compositor pipeline powered by `CompositorAnimationLoop`, `HyprlandPhysicsEngine`, `OverviewLayoutEngine`, and `HardwareBorderManager`. Under Milestone 3 (Gen 6), external clients, CLI invocations (`omniblackd msg`), and external status panels require:
1. **Real-time introspection**: Full visibility into animation settings, accessibility overrides (`reduce_motion`), Universal Owner status, compositor idle states, active spring oscillators, and hardware border tracking.
2. **Dynamic runtime control**: The ability to mutate animation parameters (toggle animations globally, switch spring curves, adjust overview dynamics) live via IPC without restarting the daemon or dropping frames.
3. **Ergonomic CLI integration**: Clean, expressive CLI subcommands via `omniblackd msg` that support both human-friendly syntax (`omniblackd msg set_animations enabled false`) and strict JSON-RPC 2.0.
4. **Strict Concurrency & Thread Safety**: Zero data races, lock contention, or `@MainActor` deadlocks between high-speed UNIX domain socket client threads and the AppKit/WindowServer runloop.

This document specifies the exact schemas, protocol extensions, provider architecture, CLI commands, and test suites for Feature 22 and Feature 23.

---

## 2. Protocol & Data Model Specification

### 2.1 Extended `get_state` JSON Schema

When an IPC client sends `get_state`, the daemon responds with the complete system state. Feature 22 extends this response with four top-level animation and hardware state payloads:
1. `animations_enabled`: `Bool` (User-configured/runtime animation switch).
2. `motion_policy_state`: `{ reduce_motion: Bool, is_universal_owner: Bool, no_animations_flag: Bool, effective_enabled: Bool }`.
3. `compositor`: `{ is_running: Bool, is_idle: Bool, idle_duration_ms: Double, active_springs_count: Int }`.
4. `border`: `{ active: Bool, target_wid: UInt32?, order: String, rim_color: String, width: Double, ... }`.

#### Complete Example JSON Response (`get_state`)
```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "status": "ok",
  "managedCount": 2,
  "focusedWindowID": 101,
  "animations_enabled": true,
  "motion_policy_state": {
    "reduce_motion": false,
    "is_universal_owner": true,
    "no_animations_flag": false,
    "effective_enabled": true
  },
  "compositor": {
    "is_running": true,
    "is_idle": true,
    "idle_duration_ms": 250.0,
    "active_springs_count": 0
  },
  "border": {
    "active": true,
    "target_wid": 101,
    "order": "below",
    "rim_color": "#33D17A",
    "width": 2.5,
    "enabled": true,
    "color": "#33D17A",
    "radius": 10.0,
    "follow_system_ax_borders": false
  },
  "displays": [
    {
      "id": 0,
      "activeWorkspaceID": 1,
      "bounds": { "x": 0.0, "y": 0.0, "width": 1920.0, "height": 1080.0 },
      "tilingArea": { "x": 0.0, "y": 25.0, "width": 1920.0, "height": 1055.0 }
    }
  ],
  "windows": [
    {
      "id": 101,
      "owningPID": 1042,
      "ownerName": "Ghostty",
      "title": "zsh — OmniBlack",
      "workspaceID": 1,
      "displayID": 0,
      "isTiled": true,
      "isFocused": true,
      "isFullscreen": false,
      "isFloating": false,
      "isTabbed": false,
      "tabCount": 1,
      "activeTabIndex": 0,
      "x": 0.0,
      "y": 25.0,
      "width": 960.0,
      "height": 1055.0
    }
  ]
}
```

---

### 2.2 Swift Data Models (`Sources/OmniCore/IPCSocketServer.swift`)

#### 1. `MotionPolicyStatePayload`
Encapsulates the deterministic motion evaluation matrix:
```swift
public struct MotionPolicyStatePayload: Sendable, Codable, Equatable {
    public var reduceMotion: Bool
    public var isUniversalOwner: Bool
    public var noAnimationsFlag: Bool
    public var effectiveEnabled: Bool

    enum CodingKeys: String, CodingKey {
        case reduceMotion = "reduce_motion"
        case isUniversalOwner = "is_universal_owner"
        case noAnimationsFlag = "no_animations_flag"
        case effectiveEnabled = "effective_enabled"
    }

    public init(
        reduceMotion: Bool,
        isUniversalOwner: Bool,
        noAnimationsFlag: Bool,
        effectiveEnabled: Bool
    ) {
        self.reduceMotion = reduceMotion
        self.isUniversalOwner = isUniversalOwner
        self.noAnimationsFlag = noAnimationsFlag
        self.effectiveEnabled = effectiveEnabled
    }

    public init(settings: MotionPolicy.Settings) {
        self.reduceMotion = settings.reduceMotion
        self.isUniversalOwner = settings.isUniversalOwner
        self.noAnimationsFlag = settings.noAnimationsFlag
        self.effectiveEnabled = MotionPolicy.shouldAnimate(settings: settings)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.reduceMotion = (try? container.decode(Bool.self, forKey: .reduceMotion)) ?? false
        self.isUniversalOwner = (try? container.decode(Bool.self, forKey: .isUniversalOwner)) ?? true
        self.noAnimationsFlag = (try? container.decode(Bool.self, forKey: .noAnimationsFlag)) ?? false
        self.effectiveEnabled = (try? container.decode(Bool.self, forKey: .effectiveEnabled)) ?? true
    }
}
```

#### 2. `CompositorStatePayload`
Provides live telemetry on the 120Hz VBlank animation pipeline:
```swift
public struct CompositorStatePayload: Sendable, Codable, Equatable {
    public var isRunning: Bool
    public var isIdle: Bool
    public var idleDurationMs: Double
    public var activeSpringsCount: Int

    enum CodingKeys: String, CodingKey {
        case isRunning = "is_running"
        case isIdle = "is_idle"
        case idleDurationMs = "idle_duration_ms"
        case activeSpringsCount = "active_springs_count"
    }

    public init(
        isRunning: Bool,
        isIdle: Bool,
        idleDurationMs: Double,
        activeSpringsCount: Int
    ) {
        self.isRunning = isRunning
        self.isIdle = isIdle
        self.idleDurationMs = idleDurationMs
        self.activeSpringsCount = activeSpringsCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isRunning = (try? container.decode(Bool.self, forKey: .isRunning)) ?? false
        self.isIdle = (try? container.decode(Bool.self, forKey: .isIdle)) ?? true
        self.idleDurationMs = (try? container.decode(Double.self, forKey: .idleDurationMs)) ?? 0.0
        self.activeSpringsCount = (try? container.decode(Int.self, forKey: .activeSpringsCount)) ?? 0
    }
}
```

#### 3. `BorderLiveStatePayload`
Unifies border configuration and live tracking state while preserving backward compatibility for existing tests:
```swift
public struct BorderLiveStatePayload: Sendable, Codable, Equatable {
    public var active: Bool
    public var targetWID: UInt32?
    public var order: String
    public var rimColor: String
    public var width: Double

    // Backward compatibility fields matching former BorderConfigPayload
    public var enabled: Bool
    public var color: String
    public var radius: Double
    public var followSystemAXBorders: Bool

    enum CodingKeys: String, CodingKey {
        case active
        case targetWID = "target_wid"
        case order
        case rimColor = "rim_color"
        case width
        case enabled
        case color
        case radius
        case followSystemAXBorders = "follow_system_ax_borders"
    }

    public init(
        active: Bool = false,
        targetWID: UInt32? = nil,
        order: String = "below",
        rimColor: String = "#33D17A",
        width: Double = 2.5,
        enabled: Bool = true,
        color: String? = nil,
        radius: Double = 10.0,
        followSystemAXBorders: Bool = false
    ) {
        self.active = active
        self.targetWID = targetWID
        self.order = order
        self.rimColor = rimColor
        self.width = width
        self.enabled = enabled
        self.color = color ?? rimColor
        self.radius = radius
        self.followSystemAXBorders = followSystemAXBorders
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.active = (try? container.decode(Bool.self, forKey: .active)) ?? false
        self.targetWID = try? container.decodeIfPresent(UInt32.self, forKey: .targetWID)
        self.order = (try? container.decode(String.self, forKey: .order)) ?? "below"
        self.rimColor = (try? container.decode(String.self, forKey: .rimColor)) ?? "#33D17A"
        self.width = (try? container.decode(Double.self, forKey: .width)) ?? 2.5
        self.enabled = (try? container.decode(Bool.self, forKey: .enabled)) ?? self.active
        self.color = (try? container.decode(String.self, forKey: .color)) ?? self.rimColor
        self.radius = (try? container.decode(Double.self, forKey: .radius)) ?? 10.0
        self.followSystemAXBorders = (try? container.decode(Bool.self, forKey: .followSystemAXBorders)) ?? false
    }
}
```

#### 4. Extended `SystemStateResponse`
```swift
public struct SystemStateResponse: Sendable, Codable {
    public var jsonrpc: String = "2.0"
    public var id: JSONRPCID?
    public var status: String
    public var focusedWindowID: UInt32?
    public var managedCount: Int
    public var displays: [DisplayPayload]
    public var activeWorkspaces: [String: UInt64]
    public var trees: [String: TreeNodePayload]
    public var tabGroups: [TabGroupPayload]
    public var floatingWindows: [UInt32]
    public var windows: [WindowStatePayload]
    
    // Legacy border config fields (retained for backward compatibility)
    public var bordersEnabled: Bool
    public var borderWidth: Double
    public var borderColor: String
    
    // Feature 22 additions
    public var animationsEnabled: Bool
    public var motionPolicyState: MotionPolicyStatePayload
    public var compositor: CompositorStatePayload
    public var border: BorderLiveStatePayload

    enum CodingKeys: String, CodingKey {
        case jsonrpc, id, status, focusedWindowID, managedCount
        case displays, activeWorkspaces, trees, tabGroups, floatingWindows, windows
        case bordersEnabled, borderWidth, borderColor
        case animationsEnabled = "animations_enabled"
        case motionPolicyState = "motion_policy_state"
        case compositor
        case border
    }

    public init(
        jsonrpc: String = "2.0",
        id: JSONRPCID? = nil,
        status: String = "ok",
        focusedWindowID: UInt32?,
        managedCount: Int,
        displays: [DisplayPayload] = [],
        activeWorkspaces: [String: UInt64] = [:],
        trees: [String: TreeNodePayload] = [:],
        tabGroups: [TabGroupPayload] = [],
        floatingWindows: [UInt32] = [],
        windows: [WindowStatePayload],
        bordersEnabled: Bool,
        borderWidth: Double,
        borderColor: String,
        animationsEnabled: Bool = true,
        motionPolicyState: MotionPolicyStatePayload = MotionPolicyStatePayload(
            reduceMotion: false,
            isUniversalOwner: true,
            noAnimationsFlag: false,
            effectiveEnabled: true
        ),
        compositor: CompositorStatePayload = CompositorStatePayload(
            isRunning: false,
            isIdle: true,
            idleDurationMs: 0.0,
            activeSpringsCount: 0
        ),
        border: BorderLiveStatePayload? = nil
    ) {
        self.jsonrpc = jsonrpc
        self.id = id
        self.status = status
        self.focusedWindowID = focusedWindowID
        self.managedCount = managedCount
        self.displays = displays
        self.activeWorkspaces = activeWorkspaces
        self.trees = trees
        self.tabGroups = tabGroups
        self.floatingWindows = floatingWindows
        self.windows = windows
        self.bordersEnabled = bordersEnabled
        self.borderWidth = borderWidth
        self.borderColor = borderColor
        self.animationsEnabled = animationsEnabled
        self.motionPolicyState = motionPolicyState
        self.compositor = compositor
        self.border = border ?? BorderLiveStatePayload(
            active: bordersEnabled && focusedWindowID != nil,
            targetWID: focusedWindowID,
            order: "below",
            rimColor: borderColor,
            width: borderWidth,
            enabled: bordersEnabled,
            color: borderColor,
            radius: 10.0,
            followSystemAXBorders: false
        )
    }
}
```

---

## 3. `set_animations` Command Specification

### 3.1 Command Overview & Intent
The `set_animations` IPC command provides dynamic, live mutation of animation runtime parameters without restarting the `omniblackd` daemon or disrupting window management state.

Supported mutations:
1. **Global Animation Toggle (`enabled`)**: Dynamically enable or disable animations. When disabled, active springs are cancelled, resting frames are committed immediately, and subsequent window operations snap instantly. When re-enabled, the motion policy is re-evaluated against Universal Owner and system Reduce Motion preferences.
2. **Curve / Preset Assignments**:
   - `window_move`: Configures the spring preset for tiling layout changes, window moves, and focus animations (e.g. `hyprlandSnappy`, `hyprlandEasy`).
   - `overview`: Configures the curve/spring for Mission Control overview open/close transitions.
   - `window_open`: Configures popin animation curve.
   - `window_close`: Configures window destruction animation curve.
   - `workspaces`: Configures workspace swipe animation curve.

### 3.2 Request Structure

#### JSON-RPC 2.0 Direct Parameters
```json
{
  "jsonrpc": "2.0",
  "id": 42,
  "command": "set_animations",
  "enabled": false,
  "window_move": "hyprlandSnappy",
  "overview": "missionControl"
}
```

#### JSON-RPC 2.0 Nested `params` Object
```json
{
  "jsonrpc": "2.0",
  "id": 43,
  "method": "set_animations",
  "params": {
    "enabled": true,
    "window_move": "hyprlandEasy",
    "overview": "hyprlandSnappy"
  }
}
```

### 3.3 Response Structure
```json
{
  "jsonrpc": "2.0",
  "id": 42,
  "status": "ok",
  "action": "set_animations",
  "animations_enabled": false,
  "effective_enabled": false,
  "window_move": "hyprlandSnappy",
  "overview": "missionControl"
}
```

If invalid parameters are supplied (e.g. malformed type):
```json
{
  "jsonrpc": "2.0",
  "id": 42,
  "status": "error",
  "code": -32602,
  "message": "Invalid params",
  "error": {
    "code": -32602,
    "message": "Invalid params",
    "data": "At least one animation parameter (enabled, window_move, overview, etc.) must be provided"
  }
}
```

---

### 3.4 Plain Text CLI Token Parsing (`processRequestString`)

In `IPCSocketServer.swift`, incoming text from `omniblackd msg` is tokenized by whitespace. `set_animations` parses both flag-style options and key-value arguments:

| Syntax | Example | Target Parameter |
|---|---|---|
| `enabled <bool>` | `set_animations enabled false` | `enabled = false` |
| `--enabled <bool>` | `set_animations --enabled true` | `enabled = true` |
| `--enable` / `enable` | `set_animations --enable` | `enabled = true` |
| `--disable` / `disable` | `set_animations --disable` | `enabled = false` |
| `window_move <preset>` | `set_animations window_move hyprlandSnappy` | `windowMove = "hyprlandSnappy"` |
| `--window-move <preset>` | `set_animations --window-move hyprlandEasy` | `windowMove = "hyprlandEasy"` |
| `overview <preset>` | `set_animations overview missionControl` | `overview = "missionControl"` |
| `--overview <preset>` | `set_animations --overview hyprlandSnappy` | `overview = "hyprlandSnappy"` |
| `window_open <preset>` | `set_animations window_open hyprlandEasy` | `windowOpen = "hyprlandEasy"` |
| `window_close <preset>` | `set_animations window_close hyprlandSnappy` | `windowClose = "hyprlandSnappy"` |
| `workspaces <preset>` | `set_animations workspaces hyprlandSnappy` | `workspaces = "hyprlandSnappy"` |

#### Code Implementation in `IPCSocketServer.processRequestString`:
```swift
} else if cmd == "set_animations" || cmd == "animations" {
    var i = 1
    while i < tokens.count {
        let tok = tokens[i].lowercased()
        if tok == "--enable" || tok == "enable" {
            enabled = true
        } else if tok == "--disable" || tok == "disable" {
            enabled = false
        } else if tok == "--enabled" || tok == "enabled" {
            if i + 1 < tokens.count {
                let val = tokens[i + 1].lowercased()
                if val == "true" || val == "1" || val == "yes" { enabled = true }
                else if val == "false" || val == "0" || val == "no" { enabled = false }
                i += 1
            }
        } else if tok == "--window-move" || tok == "window_move" || tok == "window-move" {
            if i + 1 < tokens.count { windowMove = tokens[i + 1]; i += 1 }
        } else if tok == "--overview" || tok == "overview" {
            if i + 1 < tokens.count { overview = tokens[i + 1]; i += 1 }
        } else if tok == "--window-open" || tok == "window_open" || tok == "window-open" {
            if i + 1 < tokens.count { windowOpen = tokens[i + 1]; i += 1 }
        } else if tok == "--window-close" || tok == "window_close" || tok == "window-close" {
            if i + 1 < tokens.count { windowClose = tokens[i + 1]; i += 1 }
        } else if tok == "--workspaces" || tok == "workspaces" {
            if i + 1 < tokens.count { workspaces = tokens[i + 1]; i += 1 }
        }
        i += 1
    }
}
```

---

## 4. Subsystem Hooks & Concurrency Architecture

### 4.1 Safe Multi-Threaded Provider Architecture
`IPCSocketServer` handles incoming client connections concurrently on background dispatch queues (`DispatchQueue.global(qos: .userInteractive)`).
- `HardwareBorderManager` is `@MainActor`. Direct property access from background threads violates Swift 6 strict concurrency and risks deadlock if calling `DispatchQueue.main.sync`.
- `CompositorAnimationLoop` uses an internal `NSLock`.
- `LiveWindowManager` coordinates layout and resting frames.

To guarantee sub-millisecond query responses and zero lock contention or deadlocks, `IPCSocketServer` is designed with provider closures and a thread-safe state snapshot:

```swift
// MARK: - Subsystem Providers in IPCSocketServer
public final class IPCSocketServer: @unchecked Sendable {
    ...
    // Configuration & Telemetry Providers
    public var currentConfigProvider: (@Sendable () -> OmniConfig)?
    public var motionPolicySettingsProvider: (@Sendable () -> MotionPolicy.Settings)?
    public var compositorStateProvider: (@Sendable () -> CompositorStatePayload)?
    public var borderLiveStateProvider: (@Sendable () -> BorderLiveStatePayload)?
    public var animationsEnabledProvider: (@Sendable () -> Bool)?

    // Live Mutation Callbacks
    public var onAnimationsUpdate: (@Sendable (
        _ enabled: Bool?,
        _ windowMove: String?,
        _ overview: String?,
        _ windowOpen: String?,
        _ windowClose: String?,
        _ workspaces: String?
    ) -> Void)?
}
```

### 4.2 Thread-Safe Live Border State Snapshot (`main.swift`)
To bridge `@MainActor` `HardwareBorderManager` to background IPC threads safely:
```swift
final class BorderStateSnapshot: @unchecked Sendable {
    private let lock = NSLock()
    private var _state: BorderLiveStatePayload

    init(initial: BorderLiveStatePayload) {
        self._state = initial
    }

    var state: BorderLiveStatePayload {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _state
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _state = newValue
        }
    }
}
```
Whenever `borderManager` changes focus, attaches, or toggles visibility on the MainActor, it writes the updated `BorderLiveStatePayload` to the snapshot. When `IPCSocketServer` builds the `get_state` response, `borderLiveStateProvider` returns `borderSnapshot.state` instantly with zero MainActor interruption.

### 4.3 Compositor Telemetry Extensions (`CompositorAnimationLoop.swift`)
To supply accurate telemetry to `compositorStateProvider`, add two computed accessors to `CompositorAnimationLoop`:

```swift
/// Current duration in milliseconds that the compositor has been in an idle resting state.
public var currentIdleDurationMs: Double {
    lock.lock()
    defer { lock.unlock() }
    return idleDuration * 1000.0
}

/// Total count of active spring oscillators currently in flight across all window tracks.
public var activeSpringCount: Int {
    physicsEngine.activeSpringCount
}
```

And in `HyprlandPhysicsEngine` (`PhysicsEngine.swift`):
```swift
/// Total count of active 1D spring oscillators currently simulating in the engine.
public var activeSpringCount: Int {
    lock.lock()
    defer { lock.unlock() }
    return activeFrames.values.reduce(0) { count, frame in
        count + (frame.x.isSettled(config: configuration) ? 0 : 1)
              + (frame.y.isSettled(config: configuration) ? 0 : 1)
              + (frame.width.isSettled(config: configuration) ? 0 : 1)
              + (frame.height.isSettled(config: configuration) ? 0 : 1)
              + (frame.alpha.isSettled(config: configuration) ? 0 : 1)
    }
}
```

---

## 5. CLI `omniblackd msg` Integration & User Guide

### 5.1 CLI Usage Documentation (`Sources/omniblackd/main.swift`)

Update `printIPCClientUsage()` in `main.swift`:
```swift
func printIPCClientUsage() {
    print("""
    Usage: omniblackd msg [OPTIONS] <command> [args...]

    Send IPC control commands to the running omniblackd daemon via UNIX domain socket.

    Commands:
      focus <left|right|up|down|id>   Focus adjacent window in direction or by window ID
      swap <left|right|up|down|id>    Swap focused window with adjacent window or target ID
      move <left|right|up|down>       Move window branch in layout tree
      group-tab [direction|id]        Group focused window into tabbed container
      ungroup-tab [id]                Extract active window from tab container
      cycle-tab [next|prev]           Cycle active tab within focused tab container
      select-tab <index>              Select specific tab by 0-based index
      toggle-fullscreen [id]          Toggle fullscreen state of focused window
      toggle-floating [id]            Toggle floating state (resets HW affine scale)
      toggle-overview                 Toggle Mission Control overview grid
      get-state                       Retrieve live window manager & animation state as JSON
      set-border [--width W] [--color HEX] [--radius R] [--enabled B]
                                      Dynamically update focused window border
      set-animations [--enabled B] [--window-move PRESET] [--overview PRESET]
                                      Dynamically configure runtime animation settings
      reload-config                   Hot-reload ~/.config/omniblack/config.toml
      ping                            Test IPC socket liveness

    Options:
      -s, --socket <path>             Custom socket path (default: ~/.config/omniblack/omniblack.sock)
      -t, --timeout <seconds>         Connection & read timeout in seconds (default: 2.0)
      -j, --json                      Output response formatted as JSON
      -h, --help                      Show this help message and exit
    """)
}
```

### 5.2 Example CLI Invocations & Output

#### 1. Query System & Animation State
```bash
$ omniblackd msg get-state
```
Output:
```json
{
  "animations_enabled" : true,
  "border" : {
    "active" : true,
    "color" : "#33D17A",
    "enabled" : true,
    "follow_system_ax_borders" : false,
    "order" : "below",
    "radius" : 10,
    "rim_color" : "#33D17A",
    "target_wid" : 101,
    "width" : 2.5
  },
  "compositor" : {
    "active_springs_count" : 0,
    "idle_duration_ms" : 250,
    "is_idle" : true,
    "is_running" : true
  },
  "focusedWindowID" : 101,
  "jsonrpc" : "2.0",
  "managedCount" : 2,
  "motion_policy_state" : {
    "effective_enabled" : true,
    "is_universal_owner" : true,
    "no_animations_flag" : false,
    "reduce_motion" : false
  },
  "status" : "ok",
  "windows" : [ ... ]
}
```

#### 2. Dynamically Disable Animations
```bash
$ omniblackd msg set_animations enabled false
```
Output:
```json
{"action":"set_animations","animations_enabled":false,"effective_enabled":false,"jsonrpc":"2.0","status":"ok"}
```

#### 3. Dynamically Re-enable Animations with Custom Spring Preset
```bash
$ omniblackd msg set_animations --enable --window-move hyprlandSnappy --overview missionControl
```
Output:
```json
{"action":"set_animations","animations_enabled":true,"effective_enabled":true,"jsonrpc":"2.0","overview":"missionControl","status":"ok","window_move":"hyprlandSnappy"}
```

---

## 6. Integration Test Suite Design (Feature 23)

### 6.1 Test Suite Architecture
The test suite for Feature 22 & 23 is structured across two primary test files:
1. `Tests/OmniCoreTests/IPCSocketTests.swift`: Command tokenization, JSON-RPC parsing, and request model initialization.
2. `Tests/OmniCoreTests/IPCSocketIntegrationAndStressTests.swift`: End-to-end socket client/server communication, JSON schema validation, state mutation confirmation, and multi-client concurrent stress testing.

---

### 6.2 Test Specification: `IPCSocketTests.swift`

```swift
import XCTest
import CoreGraphics
@testable import OmniCore

extension IPCSocketTests {

    func testSetAnimationsRequestTokenParsing() {
        let server = IPCSocketServer(socketPath: "/tmp/ob_unused.sock")

        var capturedEnabled: Bool?
        var capturedWindowMove: String?
        var capturedOverview: String?

        server.onAnimationsUpdate = { e, wm, ov, _, _, _ in
            capturedEnabled = e
            capturedWindowMove = wm
            capturedOverview = ov
        }

        // Test 1: plain CLI tokens "set_animations enabled false"
        let r1 = server.processRequestString("set_animations enabled false")
        XCTAssertTrue(r1.contains("\"status\":\"ok\""))
        XCTAssertEqual(capturedEnabled, false)

        // Test 2: flag style "--enable --window-move hyprlandSnappy"
        let r2 = server.processRequestString("set_animations --enable --window-move hyprlandSnappy --overview missionControl")
        XCTAssertTrue(r2.contains("\"status\":\"ok\""))
        XCTAssertEqual(capturedEnabled, true)
        XCTAssertEqual(capturedWindowMove, "hyprlandSnappy")
        XCTAssertEqual(capturedOverview, "missionControl")

        // Test 3: hyphenated alias "set-animations"
        let r3 = server.processRequestString("set-animations disable")
        XCTAssertTrue(r3.contains("\"status\":\"ok\""))
        XCTAssertEqual(capturedEnabled, false)

        // Test 4: JSON-RPC with params dictionary
        let jsonReq = """
        {
          "jsonrpc": "2.0",
          "id": 99,
          "method": "set_animations",
          "params": {
            "enabled": true,
            "window_move": "hyprlandEasy"
          }
        }
        """
        let r4 = server.processRequestString(jsonReq)
        XCTAssertTrue(r4.contains("\"status\":\"ok\""))
        XCTAssertEqual(capturedEnabled, true)
        XCTAssertEqual(capturedWindowMove, "hyprlandEasy")
    }

    func testSetAnimationsMissingParamsReturnsError() {
        let server = IPCSocketServer(socketPath: "/tmp/ob_unused.sock")
        let r = server.processRequestString("set_animations")
        XCTAssertTrue(r.contains("\"status\":\"error\""))
        XCTAssertTrue(r.contains("-32602"))
    }
}
```

---

### 6.3 Test Specification: `IPCSocketIntegrationAndStressTests.swift`

```swift
import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

extension IPCSocketIntegrationAndStressTests {

    @Test("State Schema: get_state returns animation status, motion policy, compositor, and border telemetry")
    func testGetStateAnimationFieldsSchemaAndFidelity() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        // Setup mock telemetry providers
        server.animationsEnabledProvider = { true }
        server.motionPolicySettingsProvider = {
            MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        }
        server.compositorStateProvider = {
            CompositorStatePayload(
                isRunning: true,
                isIdle: true,
                idleDurationMs: 250.0,
                activeSpringsCount: 0
            )
        }
        server.borderLiveStateProvider = {
            BorderLiveStatePayload(
                active: true,
                targetWID: 101,
                order: "below",
                rimColor: "#33D17A",
                width: 2.5,
                enabled: true,
                color: "#33D17A",
                radius: 10.0,
                followSystemAXBorders: false
            )
        }

        try server.start()
        defer { server.stop() }

        let stateJSON = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        guard let data = stateJSON.data(using: .utf8) else {
            Issue.record("get_state returned invalid UTF-8")
            return
        }

        let state = try JSONDecoder().decode(SystemStateResponse.self, from: data)

        // 1. Root animation switch
        #expect(state.animationsEnabled == true)

        // 2. Motion policy state verification
        #expect(state.motionPolicyState.reduceMotion == false)
        #expect(state.motionPolicyState.isUniversalOwner == true)
        #expect(state.motionPolicyState.noAnimationsFlag == false)
        #expect(state.motionPolicyState.effectiveEnabled == true)

        // 3. Compositor telemetry verification
        #expect(state.compositor.isRunning == true)
        #expect(state.compositor.isIdle == true)
        #expect(state.compositor.idleDurationMs == 250.0)
        #expect(state.compositor.activeSpringsCount == 0)

        // 4. Border live tracking verification
        #expect(state.border.active == true)
        #expect(state.border.targetWID == 101)
        #expect(state.border.order == "below")
        #expect(state.border.rimColor == "#33D17A")
        #expect(state.border.width == 2.5)

        // 5. Backward compatibility assertions
        #expect(state.border.color == "#33D17A")
        #expect(state.border.enabled == true)
    }

    @Test("Mutation: set_animations dynamically mutates live animation state reflected in subsequent get_state")
    func testSetAnimationsDynamicMutationRoundtrip() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        final class LiveDaemonState: @unchecked Sendable {
            private let lock = NSLock()
            private var _animationsEnabled = true
            private var _windowMove = "hyprlandSnappy"

            var animationsEnabled: Bool {
                get { lock.lock(); defer { lock.unlock() }; return _animationsEnabled }
                set { lock.lock(); defer { lock.unlock() }; _animationsEnabled = newValue }
            }
            var windowMove: String {
                get { lock.lock(); defer { lock.unlock() }; return _windowMove }
                set { lock.lock(); defer { lock.unlock() }; _windowMove = newValue }
            }
        }

        let daemonState = LiveDaemonState()
        server.animationsEnabledProvider = { daemonState.animationsEnabled }
        server.motionPolicySettingsProvider = {
            MotionPolicy.Settings(
                configEnabled: daemonState.animationsEnabled,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        }
        server.onAnimationsUpdate = { e, wm, _, _, _, _ in
            if let e = e { daemonState.animationsEnabled = e }
            if let wm = wm { daemonState.windowMove = wm }
        }

        try server.start()
        defer { server.stop() }

        // Initial state: animations enabled
        let r1 = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        let s1 = try JSONDecoder().decode(SystemStateResponse.self, from: r1.data(using: .utf8)!)
        #expect(s1.animationsEnabled == true)
        #expect(s1.motionPolicyState.effectiveEnabled == true)

        // Step 1: Send set_animations enabled false
        let rDisable = try IPCSocketClient.send(command: "set_animations enabled false", socketPath: sockPath)
        #expect(rDisable.contains("\"status\":\"ok\""))
        #expect(daemonState.animationsEnabled == false)

        // Step 2: Query get_state; verify immediate mutation
        let r2 = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        let s2 = try JSONDecoder().decode(SystemStateResponse.self, from: r2.data(using: .utf8)!)
        #expect(s2.animationsEnabled == false)
        #expect(s2.motionPolicyState.effectiveEnabled == false)

        // Step 3: Re-enable with curve preset
        let rEnable = try IPCSocketClient.send(command: "set_animations --enable --window-move hyprlandEasy", socketPath: sockPath)
        #expect(rEnable.contains("\"status\":\"ok\""))
        #expect(daemonState.animationsEnabled == true)
        #expect(daemonState.windowMove == "hyprlandEasy")

        // Step 4: Query get_state; verify restored
        let r3 = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        let s3 = try JSONDecoder().decode(SystemStateResponse.self, from: r3.data(using: .utf8)!)
        #expect(s3.animationsEnabled == true)
        #expect(s3.motionPolicyState.effectiveEnabled == true)
    }

    @Test("Stress & Concurrency: High-throughput concurrent get_state and set_animations do not deadlock or corrupt state")
    func testConcurrentGetStateAndSetAnimationsUnderLoad() async throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        // Concurrently run 50 queries and 20 mutations
        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 0..<50 {
                group.addTask {
                    let cmd = (i % 2 == 0) ? "get_state" : "set_animations enabled \((i % 4 == 0) ? "false" : "true")"
                    let response = try IPCSocketClient.send(command: cmd, socketPath: sockPath, timeoutSeconds: 5.0)
                    #expect(response.contains("\"status\":\"ok\""))
                }
            }
            try await group.waitForAll()
        }
    }
}
```

---

## 7. Swift 6 Concurrency & Zero Stub Compliance Checklist

| Rule / Principle | Design Enforcement |
|---|---|
| **Swift 6 Concurrency (`Sendable`)** | All payloads (`MotionPolicyStatePayload`, `CompositorStatePayload`, `BorderLiveStatePayload`, `SystemStateResponse`) conform to `Sendable` and `Codable`. |
| **Zero `@MainActor` Blocking** | Background IPC socket worker threads query thread-safe mutex snapshots (`BorderStateSnapshot`, `CompositorAnimationLoop.lock`) instead of calling `DispatchQueue.main.sync`. |
| **Zero Stub Policy** | All fields are derived from live WindowServer, MotionPolicy, and PhysicsEngine oscillators with real computed values. |
| **API Selection Hierarchy** | Window bounds queried via private SkyLight SPI `OmniBridge_GetWindowBounds`; display link synchronization via `OmniBridge_CreateDisplayLink`. |
| **Backward Compatibility** | Legacy border fields (`bordersEnabled`, `borderWidth`, `borderColor`, `border.color`, `border.enabled`) are fully maintained and aliased to prevent test regressions. |

---

## 8. Summary of Downstream Implementation Changes

When the implementer builds Feature 22 & 23, the following file edits will be applied:

1. **`Sources/OmniCore/IPCSocketServer.swift`**:
   - Add `MotionPolicyStatePayload`, `CompositorStatePayload`, and `BorderLiveStatePayload`.
   - Update `SystemStateResponse` with the 4 animation fields.
   - Extend `IPCRequest` with animation parameters (`windowMove`, `overview`, `windowOpen`, `windowClose`, `workspaces`).
   - Add command routing for `"set_animations"` and `"animations"` in `execute(request:)`.
   - Add plain text token parsing in `processRequestString(_:)`.
   - Add subsystem provider hooks (`motionPolicySettingsProvider`, `compositorStateProvider`, `borderLiveStateProvider`, `animationsEnabledProvider`, `onAnimationsUpdate`).
   - Populate animation fields in `buildSystemStateJSON(id:)`.

2. **`Sources/OmniCore/CompositorAnimationLoop.swift`**:
   - Add public `currentIdleDurationMs: Double`.
   - Add public `activeSpringCount: Int`.

3. **`Sources/OmniCore/PhysicsEngine.swift`**:
   - Add public `activeSpringCount: Int` counting non-settled 1D springs.

4. **`Sources/omniblackd/main.swift`**:
   - Update `printIPCClientUsage()` with `set-animations`.
   - Implement `BorderStateSnapshot` to bridge `@MainActor` `borderManager` to background IPC threads.
   - Wire `socketServer.motionPolicySettingsProvider`, `compositorStateProvider`, and `borderLiveStateProvider`.
   - Wire `socketServer.onAnimationsUpdate` to dynamically update `MotionPolicy.Settings`, cancel springs when disabled, and update curve presets.

5. **`Tests/OmniCoreTests/IPCSocketTests.swift` & `IPCSocketIntegrationAndStressTests.swift`**:
   - Add token parsing, schema verification, mutation roundtrip, and concurrency stress tests.

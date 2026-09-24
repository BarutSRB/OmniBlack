# Milestone M4: JSON-RPC Socket Server & IPC Routing Analysis

## 1. Executive Summary

This investigation analyzes the UNIX domain socket JSON-RPC 2.0 server (`Sources/OmniCore/IPCSocketServer.swift`), the daemon window management coordinator (`Sources/OmniCore/LiveWindowManager.swift`), the dwindle tree layout solver (`Sources/OmniCore/DwindleTree.swift`), the Niri ribbon engine (`Sources/OmniCore/NiriLayoutEngine.swift`, `NiriRibbon.swift`, `NiriColumn.swift`), and the Hyprland subsystems (`WindowRuleV2Engine.swift`, `SpecialWorkspaceManager.swift`, `AnimationStyle.swift`).

Milestone M4 extends OmniBlack's local socket control and CLI (`omniblackd msg`) to support:
1. Hyprland scratchpads and named special workspaces (`toggle_special_workspace`, `move_to_workspace`)
2. Dynamic split ratio adjustments in Dwindle BSP (`split_ratio`)
3. Dynamic window rules v2 matching engine control (`add_rule`, `get_rules`)
4. Dynamic animation style adjustments (`set_animation_style`)
5. Niri horizontal scrolling ribbon operations (`focus_column`, `move_column`, `consume_window`, `expel_window`, `set_column_width`, `set_layout`)

---

## 2. Examination of `IPCSocketServer.swift`

### 2.1 Message Frame Parsing & Socket Lifecycle
- **Socket Path**: Default `~/.config/omniblack/omniblack.sock` with parent directory permission enforced to `0700` and socket file permission to `0600` (lines 828, 920).
- **Socket Type**: POSIX UNIX domain stream socket (`AF_UNIX`, `SOCK_STREAM`) set to non-blocking (`O_NONBLOCK`, line 881).
- **Stale Socket Detection**: Lines 835–871 probe an existing socket with a test `connect()`. If `connect()` succeeds, `POSIXError(.EADDRINUSE)` is thrown; if connection is refused or fails, orphaned socket file is unlinked.
- **Signal Protection**: `SO_NOSIGPIPE` is applied to both listening socket and accepted client sockets (lines 885, 986) to prevent daemon termination on broken pipe writes.
- **Client Timeouts**: Configured with `SO_RCVTIMEO` = 2.0s and `SO_SNDTIMEO` = 2.0s (lines 989–991). Inherited `O_NONBLOCK` flags are cleared on client descriptors (line 996) so timeouts take effect.
- **Concurrency Model**: Incoming connections are accepted on `com.omniblack.ipcserver` dispatch queue via `DispatchSourceRead` (lines 931–940), and each client connection is dispatched to `DispatchQueue.global(qos: .userInteractive).async` in `handleClient(fd:)` (line 1000).
- **Framing Protocol**: Client reads up to 16,384 bytes (`[UInt8](repeating: 0, count: 16384)`, line 1009), decodes as UTF-8 string, trims whitespaces/newlines. Outgoing responses are formatted as single-line newline-terminated JSON strings (`response + "\n"`, line 1023) written in a restartable `EINTR` loop (lines 1028–1036).

### 2.2 Dual-Mode Payload Dispatch (`processRequestString`)
`IPCSocketServer.processRequestString(_ raw: String)` (lines 1043–1174) implements dual-mode parsing:
1. **Structured JSON-RPC 2.0 Payload**:
   - If `trimmed.starts(with: "{")`, parses into `IPCRequest` using `JSONDecoder()`.
   - Handles parse failures with standard JSON-RPC `-32700 Parse error` (line 1058).
2. **Space-Delimited CLI Tokens**:
   - Tokenizes plain text strings (e.g. `focus left`, `set-border --width 3`, `swap right`, `group-tab right`).
   - Normalizes hyphens to underscores (`cmd.replacingOccurrences(of: "-", with: "_")`).
   - Maps flags and positional arguments into an `IPCRequest` struct, then invokes `execute(request:)`.

### 2.3 Request and Response Models
- **`JSONRPCID`** (lines 6–40): Polymorphic enum supporting `.int(Int)`, `.string(String)`, `.null`. Preserves negative ints and UUID strings across requests and responses.
- **`AnyCodableValue`** (lines 42–130): Type-erased parameter container with helper accessors (`stringValue`, `intValue`, `uint32Value`, `doubleValue`, `boolValue`).
- **`JSONRPCErrorPayload`** (lines 132–149): Standard JSON-RPC 2.0 error representation.
- **`IPCRequest`** (lines 153–299): Codable model decoding root-level fields or extracting from nested `"params": [String: AnyCodableValue]` dictionary.
- **`formatResult`** (lines 1386–1425): Emits `{"jsonrpc": "2.0", "id": id, "result": {...}, ...}` when `id` is present, maintaining backward compatibility with legacy consumers expecting top-level status/fields.
- **`formatError`** (lines 1427–1461): Emits compliant JSON-RPC 2.0 error envelopes with `code`, `message`, `data`, and `id`.

### 2.4 Standard Error Codes
| Code | Error Type | Trigger Conditions |
|---|---|---|
| `-32700` | Parse error | Invalid JSON syntax, unclosed quotes, truncated payload, invalid UTF-8 bytes |
| `-32600` | Invalid Request | Empty request payload, missing command |
| `-32601` | Method not found | Unrecognized method name / command token |
| `-32602` | Invalid params | Invalid direction token, unknown WindowID, negative tab index, unparseable width / ratio / rule / style |
| `-32603` | Internal error | WindowManager subsystem failure, WindowServer transaction abort |

---

## 3. Existing vs Required M4 Methods

### 3.1 Existing IPC Methods in `IPCSocketServer.swift`
- `ping` -> Liveness check returning `"message": "pong"` (line 1203)
- `focus` -> Focus by WindowID or directional (`left`, `right`, `up`, `down`) (line 1206)
- `swap` -> Swap focused window by target ID or direction (line 1225)
- `move` -> Move window node branch within tree (line 1239)
- `group_tab` / `tab_group` -> Combine window into tab container (line 1246)
- `ungroup_tab` / `tab_ungroup` -> Extract window from tab container (line 1260)
- `cycle_tab` / `tab_cycle` -> Cycle active tab forward/backward (line 1267)
- `select_tab` / `tab_select` -> Select tab by index (line 1274)
- `toggle_fullscreen` / `fullscreen` -> Toggle fullscreen state (line 1284)
- `toggle_floating` / `float` -> Toggle floating mode and reset hardware transforms (line 1291)
- `toggle_overview` / `overview` -> Toggle Mission Control overview (line 1298)
- `reload_config` / `reload` -> Hot-reload configuration file (line 1302)
- `set_border` -> Dynamically modify focused border properties (line 1306)
- `set_animations` / `animations` -> Dynamically configure animation curve and enable flags (line 1311)
- `get_state` / `state` / `status` -> Return comprehensive system state JSON (line 1367)

---

### 3.2 Required M4 Methods: Routing, Payloads, and Specifications

#### 1. `toggle_special_workspace`
- **Purpose**: Toggles the visibility of a named scratchpad / special workspace on the active display.
- **Aliases**: `togglespecialworkspace`, `toggle_scratchpad`, `scratchpad`
- **Arguments**:
  - `name: String?` (optional, defaults to `"special"` if nil or empty)
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "toggle_special_workspace",
    "params": {
      "name": "term"
    }
  }
  ```
- **CLI Syntax**: `omniblackd msg togglespecialworkspace [name]`
- **Routing Target**: `LiveWindowManager.toggleSpecialWorkspace(name: String, on: CGDirectDisplayID? = nil)`
  - Currently, `LiveWindowManager.toggleSpecialWorkspace` takes a non-optional `name: String`.
  - Passing `let wsName = name ?? "special"` provides clean default semantics.
  - Automatically handles backdrop dimming panel at level 2 (`SpecialWorkspaceManager.backdropWindowLevel`), scratchpad window ordering at level 3 (`SpecialWorkspaceManager.floatingWindowLevel`), and animated entrance/exit physics via `WindowAnimationGeometry`.
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "result": {
      "status": "ok",
      "action": "toggle_special_workspace",
      "workspace": "special:term"
    }
  }
  ```
- **Error Codes**:
  - `-32603`: WindowManager reference unavailable.

---

#### 2. `move_to_workspace`
- **Purpose**: Migrates a window (specified by WindowID or currently focused) to a designated regular workspace (e.g. `"1"`, `"2"`) or named special workspace (e.g. `"special:scratchpad"`).
- **Aliases**: `movetoworkspace`, `move_to_special_workspace`, `movetospecialworkspace`
- **Arguments**:
  - `workspace: String` (required)
  - `wid: WindowID?` / `targetID: UInt32?` (optional, defaults to `LiveWindowManager.currentFocusedWindowID`)
  - `silent: Bool?` (optional, default `false`)
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 2,
    "method": "move_to_workspace",
    "params": {
      "workspace": "special:scratchpad",
      "wid": 402,
      "silent": false
    }
  }
  ```
- **CLI Syntax**:
  - `omniblackd msg movetoworkspace special:<name> [wid]`
  - `omniblackd msg movetoworkspace <workspace_id> [wid]`
- **Routing Target**:
  - If `workspace.lowercased().hasPrefix("special")`:
    Routes to `LiveWindowManager.moveToSpecialWorkspace(windowID: targetID, toSpecial: workspace, silent: silent)`.
  - Else (regular workspace):
    Parse `UInt64(workspace)`.
    Routes to `LiveWindowManager.moveToWorkspace(windowID: targetID, workspaceID: wsID, silent: silent)`.
    Window is unmapped from the old DwindleTree/NiriRibbon, mapped into the destination workspace, migrated via `txn.moveWindow(wid:targetID, toSpace: wsID)`, and layout is re-applied atomically.
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 2,
    "result": {
      "status": "ok",
      "action": "move_to_workspace",
      "windowID": 402,
      "workspace": "special:scratchpad"
    }
  }
  ```
- **Error Codes**:
  - `-32602`: Missing `workspace` parameter.
  - `-32602`: Target `wid` not found or not tracked by `LiveWindowManager`.
  - `-32602`: Unparseable numeric workspace identifier.

---

#### 3. `split_ratio`
- **Purpose**: Dynamically adjusts the split ratio for the focused window's container in Dwindle BSP layout.
- **Aliases**: `splitratio`, `adjust_split_ratio`, `set_split_ratio`
- **Arguments**:
  - `delta: Double?` (incremental adjustment, e.g. `+0.05` or `-0.05`)
  - `ratio: Double?` (absolute ratio in range `0.1 ... 1.9`, where `1.0` = 50%/50%)
  - `wid: WindowID?` (optional, defaults to focused window)
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 3,
    "method": "split_ratio",
    "params": {
      "delta": 0.05
    }
  }
  ```
- **CLI Syntax**: `omniblackd msg splitratio +0.05` or `omniblackd msg splitratio 0.6`
- **Routing Target**:
  - `LiveWindowManager.adjustSplitRatio(windowID: wid, delta: delta, ratio: ratio, animated: true) -> Bool`
  - Routes to `DwindleTree.adjustSplitRatio(windowID: delta:)` or `DwindleTree.setSplitRatio(windowID: ratio:)`.
  - Re-solves layout in Quartz coordinates and animates newly calculated bounds through `applyLayoutToDisplay`.
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 3,
    "result": {
      "status": "ok",
      "action": "split_ratio",
      "windowID": 101,
      "splitRatio": 1.05
    }
  }
  ```
- **Error Codes**:
  - `-32602`: Neither `delta` nor `ratio` provided.
  - `-32602`: Target window is not found or not currently in a split container.

---

#### 4. `add_rule`
- **Purpose**: Dynamically parses and injects a new `WindowRuleV2` into the runtime rule evaluation engine.
- **Aliases**: `addrule`, `windowrulev2`, `windowrule`
- **Arguments**:
  - `rule: String?` / `ruleString: String?` (raw Hyprland-style `windowrulev2` string)
  - Or structured object containing `effects: WindowRuleEffects` and `criteria: WindowRuleCriteria`
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 4,
    "method": "add_rule",
    "params": {
      "rule": "float, title:^Preferences$, class:^com\\.apple\\.finder$"
    }
  }
  ```
- **CLI Syntax**: `omniblackd msg windowrulev2 "float, title:^Preferences$"`
- **Routing Target**:
  - `LiveWindowManager.ruleV2Engine.parseAndAddRule(string:)` or `LiveWindowManager.ruleV2Engine.addRule(rule)`
  - Thread-safely stored in `WindowRuleV2Engine.rules` under lock and cached for subsequent window evaluation.
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 4,
    "result": {
      "status": "ok",
      "action": "add_rule",
      "ruleID": "9A1D844A-B68C-4D2A-949B-514BDCF22744",
      "rawRule": "float, title:^Preferences$, class:^com\\.apple\\.finder$"
    }
  }
  ```
- **Error Codes**:
  - `-32602`: Missing `rule` / `ruleString` parameter.
  - `-32602`: Failed to parse window rule v2 syntax.

---

#### 5. `get_rules`
- **Purpose**: Returns the full active list of configured `windowrulev2` rules.
- **Aliases**: `getrules`, `rules`, `list_rules`
- **Arguments**: None.
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 5,
    "method": "get_rules"
  }
  ```
- **CLI Syntax**: `omniblackd msg get-rules`
- **Routing Target**: `LiveWindowManager.ruleV2Engine.allRules() -> [WindowRuleV2]`
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 5,
    "result": {
      "status": "ok",
      "count": 2,
      "rules": [
        {
          "id": "9A1D844A-B68C-4D2A-949B-514BDCF22744",
          "raw_rule": "float, title:^Preferences$",
          "criteria": { "title": "^Preferences$" },
          "effects": { "floating": true }
        }
      ]
    }
  }
  ```
- **Error Codes**: None.

---

#### 6. `set_animation_style`
- **Purpose**: Dynamically updates the default entrance and exit animation style across the desktop.
- **Aliases**: `setanimationstyle`, `animation_style`, `animationstyle`
- **Arguments**:
  - `style: String` (e.g. `"popin 85%"`, `"slide right"`, `"slidefade auto"`, `"fade"`, `"gnomed"`)
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 6,
    "method": "set_animation_style",
    "params": {
      "style": "slide right"
    }
  }
  ```
- **CLI Syntax**: `omniblackd msg set-animation-style "slide right"`
- **Routing Target**:
  - Parse via `AnimationStyle.parse(string: style)`.
  - Update `LiveWindowManager.setDefaultAnimationStyle(parsedStyle)`.
  - Invoke `IPCSocketServer.onAnimationStyleUpdate?(parsedStyle)`.
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 6,
    "result": {
      "status": "ok",
      "action": "set_animation_style",
      "style": "slide right"
    }
  }
  ```
- **Error Codes**:
  - `-32602`: Missing `style` parameter.
  - `-32602`: Unparseable animation style string.

---

#### 7. `focus_column`
- **Purpose**: In Niri ribbon mode, shifts focus to the adjacent column in the given direction.
- **Aliases**: `focuscol`, `focus_col`, `focus-col`
- **Arguments**:
  - `direction: String` (`"left"` | `"right"`, with aliases `"h"`, `"l"`, `"west"`, `"east"`)
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 7,
    "method": "focus_column",
    "params": {
      "direction": "right"
    }
  }
  ```
- **CLI Syntax**: `omniblackd msg focus-col right`
- **Routing Target**:
  - `LiveWindowManager.focusColumn(direction: Direction, animated: Bool = true) -> WindowID?`
  - Operates on the active ribbon for the focused workspace, updating `activeColumnIndex` and activating the newly focused window via `handleWindowFocused(wid:)`.
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 7,
    "result": {
      "status": "ok",
      "action": "focus_column",
      "direction": "right",
      "focusedWindowID": 204
    }
  }
  ```
- **Error Codes**:
  - `-32602`: Invalid direction (must be left or right).
  - Status `"noop"` if at ribbon boundary or no window in that direction.

---

#### 8. `move_column`
- **Purpose**: In Niri ribbon mode, swaps the entire active column with its adjacent column neighbor.
- **Aliases**: `movecol`, `move_col`, `move-col`
- **Arguments**:
  - `direction: String` (`"left"` | `"right"`)
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 8,
    "method": "move_column",
    "params": {
      "direction": "left"
    }
  }
  ```
- **CLI Syntax**: `omniblackd msg move-col left`
- **Routing Target**:
  - `LiveWindowManager.moveColumn(direction: Direction, animated: Bool = true) -> Bool`
  - Routes to `NiriRibbon.moveColumn(index:direction:)`, swapping column elements in `columns` array, updating `activeColumnIndex`, and re-solving layout via `applyLayoutToDisplay`.
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 8,
    "result": {
      "status": "ok",
      "action": "move_column",
      "direction": "left"
    }
  }
  ```
- **Error Codes**:
  - `-32602`: Invalid direction (must be left or right).

---

#### 9. `consume_window`
- **Purpose**: Consumes a window from the adjacent column into the active column (vertical stacking).
- **Aliases**: `consumewindow`, `consume_col`, `consume-col`
- **Arguments**:
  - `direction: String?` (optional, `"left"` | `"right"`, default: `"right"`)
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 9,
    "method": "consume_window",
    "params": {
      "direction": "right"
    }
  }
  ```
- **CLI Syntax**: `omniblackd msg consume-col` or `omniblackd msg consume-col left`
- **Routing Target**:
  - `LiveWindowManager.consumeWindow(direction: Direction, animated: Bool = true) -> Bool`
  - Already implemented in `LiveWindowManager.swift:2208`!
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 9,
    "result": {
      "status": "ok",
      "action": "consume_window",
      "direction": "right"
    }
  }
  ```
- **Error Codes**:
  - `-32602`: Invalid direction.

---

#### 10. `expel_window`
- **Purpose**: Expels the active window from its current column into a newly created adjacent column.
- **Aliases**: `expelwindow`, `expel_col`, `expel-col`
- **Arguments**:
  - `direction: String?` (optional, `"left"` | `"right"`, default: `"right"`)
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 10,
    "method": "expel_window",
    "params": {
      "direction": "right"
    }
  }
  ```
- **CLI Syntax**: `omniblackd msg expel-col` or `omniblackd msg expel-col right`
- **Routing Target**:
  - `LiveWindowManager.expelWindow(direction: Direction, animated: Bool = true) -> Bool`
  - Already implemented in `LiveWindowManager.swift:2230`!
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 10,
    "result": {
      "status": "ok",
      "action": "expel_window",
      "direction": "right"
    }
  }
  ```
- **Error Codes**:
  - `-32602`: Invalid direction.

---

#### 11. `set_column_width`
- **Purpose**: Sets the horizontal width specification of the active column in Niri ribbon mode.
- **Aliases**: `setcolumnwidth`, `set-column-width`, `column_width`, `columnwidth`
- **Arguments**:
  - `width: String` (`"1/3"`, `"1/2"`, `"2/3"`, `"1/1"`, or numeric proportion/fixed width)
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 11,
    "method": "set_column_width",
    "params": {
      "width": "2/3"
    }
  }
  ```
- **CLI Syntax**: `omniblackd msg set-column-width 2/3`
- **Routing Target**:
  - Helper parses width string into `ColumnWidth` (.proportion or .fixed).
  - Routes to `LiveWindowManager.setColumnWidth(_ width: ColumnWidth, animated: Bool = true) -> Bool`.
  - Re-solves ribbon column coordinates and animates geometry to displays.
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 11,
    "result": {
      "status": "ok",
      "action": "set_column_width",
      "width": "2/3"
    }
  }
  ```
- **Error Codes**:
  - `-32602`: Missing `width` parameter.
  - `-32602`: Unparseable column width token.

---

#### 12. `set_layout`
- **Purpose**: Switches the active desktop layout engine between Dwindle BSP and Niri horizontal column ribbon.
- **Aliases**: `setlayout`, `set-layout`, `layout`
- **Arguments**:
  - `layout: String` (`"dwindle"` | `"ribbon"`)
- **JSON-RPC Request Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 12,
    "method": "set_layout",
    "params": {
      "layout": "ribbon"
    }
  }
  ```
- **CLI Syntax**: `omniblackd msg set-layout ribbon`
- **Routing Target**:
  - `LiveWindowManager.setLayoutType(_ type: LayoutEngineType)`
  - Already implemented in `LiveWindowManager.swift:565`!
- **Response Schema**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 12,
    "result": {
      "status": "ok",
      "action": "set_layout",
      "layout": "ribbon"
    }
  }
  ```
- **Error Codes**:
  - `-32602`: Missing `layout` parameter.
  - `-32602`: Unrecognized layout name (must be `dwindle` or `ribbon`).

---

## 4. Split Ratio Subsystem Analysis (`DwindleTree` & `LiveWindowManager`)

### 4.1 Implementation in `DwindleTree.swift`
- `DwindleNode.splitRatio` (lines 88, 183–192):
  - Normal ratio is `1.0` (equal 50%/50% split, `fraction = 0.5`).
  - Clamped to range `[0.1, 1.9]` (`fraction` in `[0.05, 0.95]`).
  - `fraction` allocates horizontal or vertical proportion of parent bounding rectangle to `firstChild`.
- `DwindleTree.adjustSplitRatio(windowID:delta:)` (lines 616–631):
  - Finds target node and parent.
  - Determines branch direction: `let signedDelta = node.isFirstChild ? delta : -delta`.
  - Updates `parent.splitRatio = min(max(parent.splitRatio + signedDelta, 0.1), 1.9)`.
  - Calls `solveInternal(in: area)` to update all subtree rects in Quartz coordinates.
- **Dynamic Absolute Split Ratio**:
  - `DwindleTree` currently lacks an absolute ratio setter `setSplitRatio(windowID: WindowID, ratio: CGFloat) -> Bool`.
  - Adding `setSplitRatio` allows clients to set exact split percentages (e.g. 0.6) directly, while `adjustSplitRatio` handles delta adjustments (e.g. +0.05 / -0.05).

### 4.2 Integration into `LiveWindowManager.swift`
- `LiveWindowManager` currently does not expose an `adjustSplitRatio` method.
- Implementation blueprint:
  ```swift
  @discardableResult
  public func adjustSplitRatio(
      windowID: WindowID? = nil,
      delta: CGFloat? = nil,
      ratio: CGFloat? = nil,
      animated: Bool = true
  ) -> Bool {
      let target: (CGDirectDisplayID, UInt64)? = {
          lock.lock()
          defer { lock.unlock() }
          guard let wid = windowID ?? focusedWindowID, let managed = trackedWindows[wid] else { return nil }
          let ws = managed.workspaceID
          let did = managed.displayID
          let tree = engine.tree(for: ws)
          let success: Bool
          if let r = ratio {
              success = tree.setSplitRatio(windowID: wid, ratio: r)
          } else if let d = delta {
              success = tree.adjustSplitRatio(windowID: wid, delta: d)
          } else {
              success = false
          }
          return success ? (did, ws) : nil
      }()

      if let (did, ws) = target {
          applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
          return true
      }
      return false
  }
  ```
- **Dynamic Physics Animation**:
  Calling `applyLayoutToDisplay` ensures that the newly solved geometric bounds are submitted to `HyprlandPhysicsEngine` and animated smoothly at 120Hz VBlank via `CompositorAnimationLoop` and atomic `SLSTransactionSetWindowTransform`.

---

## 5. Thread-Safety & Concurrency Invariants

| Component | Synchronization Mechanism | Invariants Enforced |
|---|---|---|
| `IPCSocketServer` | `NSLock` (`lock`) | Guard server file descriptor, accept source, and lifecycle state flags (`isRunning`). Accepts on dedicated queue; dispatches client handles to QoS `.userInteractive`. |
| `LiveWindowManager` | `NSRecursiveLock` (`lock`) | All internal collections (`trackedWindows`, `activeWorkspaces`, `displayTilingAreas`, `dyingWindows`, `classificationCache`), layout engines (`engine`, `niriEngine`), and special workspaces are accessed under lock. Re-entrant calls from callbacks avoid deadlocks. |
| `DwindleTree` | `NSLock` (`lock`) | Tree node mutation and coordinate solving are fully synchronized. |
| `NiriLayoutEngine` / `NiriRibbon` | `NSLock` (`lock`) | Ribbon registry, column insertions/deletions, and camera view offsets are synchronized under lock. |
| `WindowRuleV2Engine` | `NSLock` (`lock`) | Regex pattern compilation cache and rule array mutation are guarded under lock. |
| AppKit UI Boundaries | `MainActor` isolation | Backdrop dimming panels (`SpecialWorkspaceBackdropPanel`) and status bars are marshaled cleanly via `Task { @MainActor in ... }` or `MainActor.assumeIsolated`. |
| WindowServer Operations | `SLSTransaction` batching | All hardware window level, alpha, transform, and ordering updates are committed atomically through `WindowServerConnection.withTransaction`. |

---

## 6. Implementation Blueprint for M4

### A. Extensions to `Sources/OmniCore/DwindleTree.swift`
Add absolute ratio setter:
```swift
@discardableResult
public func setSplitRatio(windowID: WindowID, ratio: CGFloat) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard let node = root?.findNode(for: windowID), let parent = node.parent else { return false }
    parent.splitRatio = min(max(ratio, 0.1), 1.9)
    if let area = lastTilingArea { _ = solveInternal(in: area) }
    return true
}
```

### B. Extensions to `Sources/OmniCore/NiriRibbon.swift` & `NiriLayoutEngine.swift`
Add column movement:
```swift
// NiriRibbon:
@discardableResult
public func moveColumn(index: Int, direction: Direction) -> Bool {
    guard !columns.isEmpty, index >= 0 && index < columns.count else { return false }
    switch direction {
    case .left:
        guard index > 0 else { return false }
        columns.swapAt(index, index - 1)
        activeColumnIndex = index - 1
        return true
    case .right:
        guard index < columns.count - 1 else { return false }
        columns.swapAt(index, index + 1)
        activeColumnIndex = index + 1
        return true
    default: return false
    }
}

// NiriLayoutEngine:
@discardableResult
public func moveColumn(direction: Direction, in workspaceID: UInt64 = 0) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }
    return rib.moveColumn(index: rib.activeColumnIndex, direction: direction)
}
```

### C. Extensions to `Sources/OmniCore/LiveWindowManager.swift`
1. `adjustSplitRatio(windowID:delta:ratio:animated:) -> Bool`
2. `moveToWorkspace(windowID:workspace:silent:animated:) -> Bool`
3. `focusColumn(direction:animated:) -> WindowID?`
4. `moveColumn(direction:animated:) -> Bool`
5. `setColumnWidth(_ width: ColumnWidth, animated: Bool) -> Bool`
6. `setDefaultAnimationStyle(_ style: AnimationStyle)`

### D. Additions to `Sources/OmniCore/IPCSocketServer.swift`
1. Extend `IPCRequest` and `processRequestString` to parse the 12 M4 commands and CLI tokens.
2. Extend `execute(request:)` with the 12 M4 switch cases.
3. Add helper parsing function `parseColumnWidth(_ str: String) -> ColumnWidth?`.
4. Define response models: `RulesListResponse`.

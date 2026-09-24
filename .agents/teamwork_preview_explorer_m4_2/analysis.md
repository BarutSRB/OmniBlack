# Milestone M4 (Feature 17): CLI Subcommand Intake Architecture & Specification

**Target Component**: `Sources/omniblackd/main.swift`, `Sources/OmniCore/IPCSocketServer.swift`  
**Milestone**: M4 (CLI & IPC Integration — Features 17, 18)  
**Author**: `teamwork_preview_explorer_m4_2`  
**Date**: 2026-09-22  

---

## 1. Executive Summary

Milestone M4 establishes complete command-line interface (CLI) parity for OmniBlack, exposing the dual-mode window manager subsystems engineered in Milestone M2 (Niri horizontal scrolling column ribbon) and Milestone M3 (Hyprland dynamic animations, scratchpad special workspaces, and window rules v2) through the `omniblackd msg` command suite.

This exploration analyzes the intake pipeline in `Sources/omniblackd/main.swift`, audits the existing tokenization and socket communication mechanics, identifies architectural risks (specifically whitespace mangling in ad-hoc token splitting), and formulates an exact, type-safe CLI grammar, JSON-RPC 2.0 mapping table, socket resolution hierarchy, and error-handling contract for the 9 required M4 subcommands:
1. `omniblackd msg togglespecialworkspace [name]`
2. `omniblackd msg movetoworkspace special:<name>` (or regular workspace ID)
3. `omniblackd msg splitratio <float>`
4. `omniblackd msg windowrulev2 "<rule string>"`
5. `omniblackd msg focus-col <left|right>`
6. `omniblackd msg consume-col [left|right]`
7. `omniblackd msg expel-col [left|right]`
8. `omniblackd msg set-column-width <1/3|1/2|2/3|1/1>`
9. `omniblackd msg set-layout <dwindle|ribbon>`

---

## 2. Current Codebase Architecture & Intake Flow

### 2.1 Daemon Entrypoint & Mode Demuxing (`Sources/omniblackd/main.swift`)

In `Sources/omniblackd/main.swift`:
```swift
// Lines 238-244
if CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "msg" {
    let rawArgs = Array(CommandLine.arguments.dropFirst(2))
    if rawArgs.isEmpty || rawArgs.contains("-h") || rawArgs.contains("--help") || rawArgs.first == "help" {
        printIPCClientUsage()
        exit(0)
    }
    ...
```
When `omniblackd msg` is invoked, execution diverts **immediately** before daemon configuration or WindowServer connection initialization. It runs in lightweight IPC client mode, parses client flags, dispatches commands across a local UNIX domain socket, awaits response, formats output, and terminates with an exit status code.

### 2.2 Existing Token Intake vs Socket Transmission

The current client intake logic in `main.swift:246-281` proceeds as follows:
1. Iterates through `rawArgs`:
   - Extracts `-s / --socket <path>`
   - Extracts `-t / --timeout <seconds>`
   - Extracts `-j / --json`
   - Unrecognized tokens are appended to `commandTokens: [String]`.
2. Assembles raw string:
   ```swift
   let commandStr = commandTokens.joined(separator: " ")
   ```
3. Sends raw string over UNIX domain socket:
   ```swift
   let response = try IPCSocketClient.send(command: commandStr, socketPath: socketPath, timeoutSeconds: timeoutSeconds)
   ```
4. Parses response:
   - Checks for `status == "error"` or `rpcError = json["error"]` -> prints to `stderr` and exits 1.
   - If `forceJSON` or `get_state`/`status` -> pretty-prints JSON and exits 0.
   - Otherwise prints `response` and exits 0.

### 2.3 Critical Architectural Defect in Naive Token Concatenation

The existing practice of executing `commandTokens.joined(separator: " ")` creates a severe vulnerability for subcommands with structured arguments containing whitespace:
- **Case in point**: `omniblackd msg windowrulev2 "float, class:kitty, title:terminal"`
- When passed through `commandTokens.joined(separator: " ")`, the client produces:  
  `windowrulev2 float, class:kitty, title:terminal`
- In `IPCSocketServer.swift:1063`:
  ```swift
  let tokens = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
  ```
  The server splits this line on spaces, resulting in:  
  `tokens = ["windowrulev2", "float,", "class:kitty,", "title:terminal"]`.
- The rule string is fractured. Comma-separated pairs with internal spaces or window titles with spaces (e.g. `"title:Google Chrome"`) cannot be parsed cleanly.

### 2.4 Architectural Remedy: Client-Side JSON-RPC 2.0 Mapping

To resolve this defect cleanly and maintain Swift 6 strict concurrency compliance with zero stub policy:
1. **Client-Side Validation & Mapping**: `omniblackd msg` must validate arguments locally and serialize subcommands directly into standard **JSON-RPC 2.0 payloads** (`{"jsonrpc": "2.0", "id": 1, "method": "...", "params": { ... }}`).
2. **Payload Integrity**: JSON encoding completely preserves quoted strings, nested delimiters, floats, negative numbers, and spaces without clobbering.
3. **Backward Compatibility**: If a user enters an unmapped legacy command or raw JSON, it is forwarded seamlessly.

---

## 3. The 9 Required M4 Subcommands: Grammar, Payloads & Semantics

| # | Subcommand Syntax | Positional Arguments | JSON-RPC Method | JSON-RPC Params | Target Subsystem / Action |
|---|-------------------|----------------------|-----------------|-----------------|----------------------------|
| 1 | `togglespecialworkspace [name]` | `name: String?` (default: `"special"`) | `toggle_special_workspace` | `{"name": "special"}` | `LiveWindowManager.toggleSpecialWorkspace` |
| 2 | `movetoworkspace <workspace> [wid]` | `workspace: String`, `wid: UInt32?` | `move_to_workspace` | `{"workspace": "special:scratch", "window_id": 101}` | `LiveWindowManager.moveToSpecialWorkspace` or regular workspace |
| 3 | `splitratio <float>` | `delta: Double` | `split_ratio` | `{"delta": 0.05}` | `LiveWindowManager.adjustSplitRatio` -> `DwindleTree.adjustSplitRatio` |
| 4 | `windowrulev2 "<rule string>"` | `rule: String` | `add_rule` | `{"rule": "float, class:kitty"}` | `WindowRuleV2Engine.parseAndAddRule` |
| 5 | `focus-col <left\|right>` | `direction: String` (`"left" \| "right"`) | `focus_column` | `{"direction": "left"}` | `NiriLayoutEngine.focusColumn` + `LiveWindowManager.activateAndFocus` |
| 6 | `consume-col [left\|right]` | `direction: String?` (default: `"right"`) | `consume_window` | `{"direction": "right"}` | `LiveWindowManager.consumeWindow(direction:)` |
| 7 | `expel-col [left\|right]` | `direction: String?` (default: `"right"`) | `expel_window` | `{"direction": "right"}` | `LiveWindowManager.expelWindow(direction:)` |
| 8 | `set-column-width <1/3\|1/2\|2/3\|1/1>` | `width: String` | `set_column_width` | `{"width": "1/2"}` | `NiriLayoutEngine.setColumnWidth` (via `ColumnWidth`) |
| 9 | `set-layout <dwindle\|ribbon>` | `layout: String` (`"dwindle" \| "ribbon"`) | `set_layout` | `{"layout": "ribbon"}` | `LiveWindowManager.setLayoutType` |

---

### Detailed Subcommand Specifications

#### 1. `togglespecialworkspace [name]`
- **CLI Grammar**: `omniblackd msg togglespecialworkspace [<name: String>]`
- **Aliases**: `togglespecialworkspace`, `toggle-special-workspace`
- **Parameter Rules**:
  - Optional `[name]`: String identifier for the special workspace scratchpad (e.g. `"scratch"`, `"music"`, `"special:scratch"`).
  - If omitted, defaults to `"special"`.
  - Normalization: Prefixed with `"special:"` automatically via `SpecialWorkspaceManager.normalizeName`.
- **Generated JSON-RPC Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "toggle_special_workspace",
    "params": {
      "name": "scratch"
    }
  }
  ```
- **Daemon Execution**: Invokes `LiveWindowManager.toggleSpecialWorkspace(name: "special:scratch")`. Atomically brings scratchpad windows to `kCGFloatingWindowLevel` with popin/slide physics or animates exit to `order: .out`.
- **Success Output**: `[+] Toggled special workspace 'special:scratch'`

---

#### 2. `movetoworkspace <workspace> [window_id]`
- **CLI Grammar**: `omniblackd msg movetoworkspace <workspace: String> [<window_id: UInt32>]`
- **Aliases**: `movetoworkspace`, `move-to-workspace`
- **Parameter Rules**:
  - `<workspace>`: Required. Can be `special:<name>`, `special`, or integer workspace ID (e.g. `1`, `2`).
  - `[window_id]`: Optional. If omitted, target is the currently focused window (`nil` in payload, server resolves `focusedWindowID`).
  - Error if missing: `[-] Error: movetoworkspace requires target workspace (e.g. special:scratch or 2)`
- **Generated JSON-RPC Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "move_to_workspace",
    "params": {
      "workspace": "special:scratch",
      "window_id": 402
    }
  }
  ```
- **Daemon Execution**:
  - If starts with `special:` or is `special`: invokes `LiveWindowManager.moveToSpecialWorkspace(windowID:toSpecial:silent:)`.
  - Otherwise numeric: invokes `LiveWindowManager.moveWindowToWorkspace(windowID:workspaceID:)`.
- **Success Output**: `[+] Moved window 402 to workspace 'special:scratch'`

---

#### 3. `splitratio <float>`
- **CLI Grammar**: `omniblackd msg splitratio <delta: Float>`
- **Aliases**: `splitratio`, `split-ratio`
- **Parameter Rules**:
  - `<float>`: Required signed or unsigned floating-point delta (e.g. `+0.05`, `-0.1`, `0.05`).
  - Must parse as finite, non-NaN `Double`. Clamped internally by `DwindleTree` in `[0.1, 1.9]`.
  - Error if missing/invalid: `[-] Error: splitratio requires numeric float delta (e.g. splitratio 0.05 or splitratio -0.1)`
- **Generated JSON-RPC Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "split_ratio",
    "params": {
      "delta": 0.05
    }
  }
  ```
- **Daemon Execution**: Invokes `LiveWindowManager.adjustSplitRatio(delta: CGFloat)` which calls `DwindleLayoutEngine.adjustSplitRatio` -> `DwindleTree.adjustSplitRatio(windowID:delta:)`. Atomically animates child leaves via `SLSTransaction`.
- **Success Output**: `[+] Adjusted split ratio by +0.05`

---

#### 4. `windowrulev2 "<rule string>"`
- **CLI Grammar**: `omniblackd msg windowrulev2 <rule: String>`
- **Aliases**: `windowrulev2`, `windowrule-v2`, `add-rule`
- **Parameter Rules**:
  - `<rule string>`: Required. Quoted string following Hyprland window rule v2 format:  
    `EFFECT [ARGS], CRITERION:VALUE, ...`  
    Example: `"float, class:kitty, title:terminal"`, `"size 800 600, app_id:com.apple.Safari"`.
  - Client-side validation: Checks that string contains at least an effect token and criterion token.
  - Error if missing: `[-] Error: windowrulev2 requires rule string (e.g. windowrulev2 "float, class:kitty")`
- **Generated JSON-RPC Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "add_rule",
    "params": {
      "rule": "float, class:kitty, title:terminal"
    }
  }
  ```
- **Daemon Execution**: Invokes `WindowRuleV2Engine.parseAndAddRule(string:)`. Compiles regex patterns and immediately applies effects to matching active windows.
- **Success Output**: `[+] Added window rule v2: float, class:kitty, title:terminal`

---

#### 5. `focus-col <left|right>`
- **CLI Grammar**: `omniblackd msg focus-col <direction: "left" | "right">`
- **Aliases**: `focus-col`, `focus_col`, `focus-column`
- **Parameter Rules**:
  - `<direction>`: Required. Accepted values: `left`, `right` (also accepts aliases `prev`, `next`, `l`, `r`, `h`).
  - Error if invalid: `[-] Error: focus-col requires direction 'left' or 'right' (e.g. focus-col left)`
- **Generated JSON-RPC Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "focus_column",
    "params": {
      "direction": "left"
    }
  }
  ```
- **Daemon Execution**: In ribbon layout mode, adjusts `activeColumnIndex` on `NiriRibbon`, centers camera viewport, queries `col.activeWindowID`, and activates window via `LiveWindowManager.activateAndFocus(wid:)`.
- **Success Output**: `[+] Focused column left`

---

#### 6. `consume-col [left|right]`
- **CLI Grammar**: `omniblackd msg consume-col [<direction: "left" | "right">]`
- **Aliases**: `consume-col`, `consume_col`, `consume-window`
- **Parameter Rules**:
  - Optional `[direction]`: `left` or `right`. Defaults to `"right"`.
  - Error if invalid: `[-] Error: consume-col direction must be 'left' or 'right'`
- **Generated JSON-RPC Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "consume_window",
    "params": {
      "direction": "right"
    }
  }
  ```
- **Daemon Execution**: Invokes `LiveWindowManager.consumeWindow(direction: animated: true)`. Takes the adjacent column's active window and absorbs it into the focused column as an additional vertical tile.
- **Success Output**: `[+] Consumed adjacent right window into column`

---

#### 7. `expel-col [left|right]`
- **CLI Grammar**: `omniblackd msg expel-col [<direction: "left" | "right">]`
- **Aliases**: `expel-col`, `expel_col`, `expel-window`
- **Parameter Rules**:
  - Optional `[direction]`: `left` or `right`. Defaults to `"right"`.
  - Error if invalid: `[-] Error: expel-col direction must be 'left' or 'right'`
- **Generated JSON-RPC Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "expel_window",
    "params": {
      "direction": "right"
    }
  }
  ```
- **Daemon Execution**: Invokes `LiveWindowManager.expelWindow(direction: animated: true)`. Expels the currently active window from a multi-window column into a newly created standalone adjacent column.
- **Success Output**: `[+] Expelled window into new column`

---

#### 8. `set-column-width <1/3|1/2|2/3|1/1>`
- **CLI Grammar**: `omniblackd msg set-column-width <preset: "1/3" | "1/2" | "2/3" | "1/1">`
- **Aliases**: `set-column-width`, `set_column_width`
- **Parameter Rules**:
  - `<preset>`: Required. Must match one of the 4 standard presets: `1/3`, `1/2`, `2/3`, `1/1` (or corresponding decimal `0.333`, `0.5`, `0.667`, `1.0`).
  - Error if invalid: `[-] Error: set-column-width requires valid preset: 1/3, 1/2, 2/3, 1/1 (e.g. set-column-width 1/2)`
- **Generated JSON-RPC Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "set_column_width",
    "params": {
      "width": "1/2"
    }
  }
  ```
- **Daemon Execution**: Maps string to `ColumnWidth.presetOneHalf`, assigns to `column.width`, and re-solves horizontal ribbon layout.
- **Success Output**: `[+] Set column width to 1/2`

---

#### 9. `set-layout <dwindle|ribbon>`
- **CLI Grammar**: `omniblackd msg set-layout <layout: "dwindle" | "ribbon">`
- **Aliases**: `set-layout`, `set_layout`
- **Parameter Rules**:
  - `<layout>`: Required. Must be either `dwindle` or `ribbon`.
  - Error if invalid: `[-] Error: set-layout requires layout type 'dwindle' or 'ribbon' (e.g. set-layout ribbon)`
- **Generated JSON-RPC Payload**:
  ```json
  {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "set_layout",
    "params": {
      "layout": "ribbon"
    }
  }
  ```
- **Daemon Execution**: Invokes `LiveWindowManager.setLayoutType(.ribbon)`. Switches active layout solver and re-positions all windows across displays.
- **Success Output**: `[+] Active layout set to 'ribbon'`

---

## 4. Socket Client Communication Architecture & Resolution Hierarchy

### 4.1 Socket Path Resolution Policy

In the project specification and user request, two socket paths are referenced:
1. `~/.config/omniblack/omniblack.sock` (historical default in `IPCSocketServer.defaultSocketPath`)
2. `/tmp/omniblack.sock` (specified in M4 user prompt)

To provide total predictability, seamless multi-user safety, and compatibility, the client resolves the socket path using a strict 4-tier hierarchy:
```swift
func resolveSocketPath(explicitPath: String?) -> String {
    // Tier 1: Explicit CLI flag (-s or --socket)
    if let explicit = explicitPath, !explicit.isEmpty {
        return explicit
    }
    
    // Tier 2: Environment variable override (OMNIBLACK_SOCKET)
    if let env = ProcessInfo.processInfo.environment["OMNIBLACK_SOCKET"], !env.isEmpty {
        return env
    }
    
    // Tier 3: Probe /tmp/omniblack.sock
    if FileManager.default.fileExists(atPath: "/tmp/omniblack.sock") {
        return "/tmp/omniblack.sock"
    }
    
    // Tier 4: Configured default ~/.config/omniblack/omniblack.sock
    return IPCSocketServer.defaultSocketPath
}
```

### 4.2 Low-Level Socket Client Protocol (`IPCSocketClient.send`)

1. **POSIX Stream Socket Initialization**:
   - `socket(AF_UNIX, SOCK_STREAM, 0)`
   - Set `SO_NOSIGPIPE = 1` via `setsockopt` to prevent SIGPIPE termination on broken pipe.
   - Set `SO_RCVTIMEO` and `SO_SNDTIMEO` with `timeoutSeconds` (default 2.0s).
2. **Address Binding & Path Length Safety**:
   - Darwin ARM64 `sockaddr_un` has `sun_path` limited to 104 bytes (`MemoryLayout.size(ofValue: addr.sun_path)`).
   - If `pathBytes.count > 104`, throws `POSIXError(.ENAMETOOLONG)`.
3. **Connection & Handshake**:
   - `connect(fd, sa, len)`
   - Handles `ENOENT` (daemon not running) and `ECONNREFUSED` (stale socket).
4. **Message Framing**:
   - Payload is appended with `\n` newline delimiter.
   - Handled via `write` loop accounting for `EINTR` and partial writes.
5. **Response Reception**:
   - Reads into 64KB buffer.
   - **Audit finding**: If `bytesRead == 0`, server closed socket prematurely (connection reset). Must throw `POSIXError(.ECONNRESET)`.
   - On timeout, Darwin BSD sockets return `errno = 35 (EAGAIN)` on `SO_RCVTIMEO`. Must map both `.ETIMEDOUT` and `.EAGAIN` to timeout error.

---

## 5. Exit Codes & Error Formatting Contract

### 5.1 Exit Codes Standard

| Code | Semantics | Condition |
|------|-----------|-----------|
| `0` | **Success / Informational** | Command succeeded; help displayed (`-h`, `--help`); ping pong received. |
| `1` | **Client Error / Runtime Error** | Invalid arguments; connection failure; daemon returned error; timeout. |

### 5.2 Stream Separation & Prefix Conventions

- **Standard Error (`stderr`)**:
  - Failures: `[-] Error: <description>`
  - Hints / Diagnostics: `[i] <instruction>`
- **Standard Output (`stdout`)**:
  - Success confirmations: `[+] <summary>`
  - Structured data: Pretty-printed JSON when `-j / --json` is passed or for query commands (`get-state`).

---

## 6. Subcommand Dispatch Table Formulation

```swift
/// Strongly-typed definition of an IPC subcommand handler.
struct CLISubcommandDef {
    let name: String
    let aliases: [String]
    let description: String
    let usage: String
    let transform: ([String]) throws -> (method: String, params: [String: Any])
}

/// Dispatch table registering all M4 subcommands and mapping them to JSON-RPC 2.0.
final class CLISubcommandRegistry {
    static let shared = CLISubcommandRegistry()

    private var table: [String: CLISubcommandDef] = [:]

    init() {
        register(CLISubcommandDef(
            name: "togglespecialworkspace",
            aliases: ["toggle-special-workspace", "togglespecial"],
            description: "Toggle visibility of named special workspace (scratchpad)",
            usage: "togglespecialworkspace [name]",
            transform: { args in
                let name = args.first ?? "special"
                return ("toggle_special_workspace", ["name": name])
            }
        ))

        register(CLISubcommandDef(
            name: "movetoworkspace",
            aliases: ["move-to-workspace"],
            description: "Move focused or specified window to special workspace or workspace ID",
            usage: "movetoworkspace <workspace> [window_id]",
            transform: { args in
                guard let ws = args.first else {
                    throw CLIError.missingArgument("movetoworkspace requires target workspace (e.g. special:scratch or 2)")
                }
                var params: [String: Any] = ["workspace": ws]
                if args.count > 1, let wid = UInt32(args[1]) {
                    params["window_id"] = wid
                }
                return ("move_to_workspace", params)
            }
        ))

        register(CLISubcommandDef(
            name: "splitratio",
            aliases: ["split-ratio"],
            description: "Adjust split ratio of focused dwindle container by float delta",
            usage: "splitratio <float>",
            transform: { args in
                guard let raw = args.first, let delta = Double(raw), !delta.isNaN, !delta.isInfinite else {
                    throw CLIError.missingArgument("splitratio requires numeric float delta (e.g. splitratio 0.05 or splitratio -0.1)")
                }
                return ("split_ratio", ["delta": delta])
            }
        ))

        register(CLISubcommandDef(
            name: "windowrulev2",
            aliases: ["windowrule-v2", "add-rule"],
            description: "Add dynamic Hyprland-style window rule v2",
            usage: "windowrulev2 \"<rule string>\"",
            transform: { args in
                let ruleStr = args.joined(separator: " ")
                guard !ruleStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw CLIError.missingArgument("windowrulev2 requires a rule string (e.g. windowrulev2 \"float, class:kitty\")")
                }
                return ("add_rule", ["rule": ruleStr])
            }
        ))

        register(CLISubcommandDef(
            name: "focus-col",
            aliases: ["focus_col", "focus-column"],
            description: "Focus adjacent column in ribbon layout mode",
            usage: "focus-col <left|right>",
            transform: { args in
                guard let dir = args.first?.lowercased(), ["left", "right", "prev", "next", "l", "r", "h"].contains(dir) else {
                    throw CLIError.missingArgument("focus-col requires direction 'left' or 'right' (e.g. focus-col left)")
                }
                let normDir = (dir == "left" || dir == "prev" || dir == "h") ? "left" : "right"
                return ("focus_column", ["direction": normDir])
            }
        ))

        register(CLISubcommandDef(
            name: "consume-col",
            aliases: ["consume_col", "consume-window"],
            description: "Consume adjacent window into active ribbon column",
            usage: "consume-col [left|right]",
            transform: { args in
                let dir = args.first?.lowercased() ?? "right"
                let normDir = (dir == "left" || dir == "prev" || dir == "h") ? "left" : "right"
                return ("consume_window", ["direction": normDir])
            }
        ))

        register(CLISubcommandDef(
            name: "expel-col",
            aliases: ["expel_col", "expel-window"],
            description: "Expel active window from column into adjacent new column",
            usage: "expel-col [left|right]",
            transform: { args in
                let dir = args.first?.lowercased() ?? "right"
                let normDir = (dir == "left" || dir == "prev" || dir == "h") ? "left" : "right"
                return ("expel_window", ["direction": normDir])
            }
        ))

        register(CLISubcommandDef(
            name: "set-column-width",
            aliases: ["set_column_width", "col-width"],
            description: "Set width of active column to preset (1/3, 1/2, 2/3, 1/1)",
            usage: "set-column-width <1/3|1/2|2/3|1/1>",
            transform: { args in
                guard let w = args.first, ["1/3", "1/2", "2/3", "1/1", "0.333", "0.5", "0.667", "1.0"].contains(w) else {
                    throw CLIError.missingArgument("set-column-width requires valid preset: 1/3, 1/2, 2/3, 1/1 (e.g. set-column-width 1/2)")
                }
                return ("set_column_width", ["width": w])
            }
        ))

        register(CLISubcommandDef(
            name: "set-layout",
            aliases: ["set_layout", "layout"],
            description: "Switch active layout engine between dwindle and ribbon",
            usage: "set-layout <dwindle|ribbon>",
            transform: { args in
                guard let lay = args.first?.lowercased(), ["dwindle", "ribbon"].contains(lay) else {
                    throw CLIError.missingArgument("set-layout requires layout type 'dwindle' or 'ribbon' (e.g. set-layout ribbon)")
                }
                return ("set_layout", ["layout": lay])
            }
        ))
    }

    private func register(_ def: CLISubcommandDef) {
        table[def.name.lowercased()] = def
        for alias in def.aliases {
            table[alias.lowercased()] = def
        }
    }

    func lookup(_ name: String) -> CLISubcommandDef? {
        table[name.lowercased().replacingOccurrences(of: "_", with: "-")]
            ?? table[name.lowercased()]
    }
}
```

---

## 7. Complete Updated Help Text

```
Usage: omniblackd msg [OPTIONS] <command> [args...]

Send IPC control commands to the running omniblackd daemon via UNIX domain socket.

Niri Ribbon Commands:
  focus-col <left|right>          Focus adjacent column on active ribbon
  consume-col [left|right]        Consume adjacent window into active column (default: right)
  expel-col [left|right]          Expel active window from column into new column
  set-column-width <1/3|1/2|2/3|1/1> Set width preset for active column
  set-layout <dwindle|ribbon>     Switch layout engine between dwindle BSP and ribbon

Hyprland Subsystem Commands:
  togglespecialworkspace [name]   Toggle named scratchpad special workspace (default: special)
  movetoworkspace <ws> [wid]      Move window to special workspace (special:name) or workspace ID
  splitratio <float>              Adjust split ratio of focused dwindle container (e.g. +0.05, -0.1)
  windowrulev2 "<rule string>"    Add dynamic window rule v2 (e.g. "float, class:kitty")

Window & Container Commands:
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

System & Diagnostics:
  get-state                       Retrieve live window manager & animation state as JSON
  set-border [OPTIONS]            Dynamically update focused window border
  set-animations [OPTIONS]        Dynamically configure runtime animation settings
  reload-config                   Hot-reload ~/.config/omniblack/config.toml
  ping                            Test IPC socket liveness

Options:
  -s, --socket <path>             Custom socket path (default: /tmp/omniblack.sock or per config)
  -t, --timeout <seconds>         Connection & read timeout in seconds (default: 2.0)
  -j, --json                      Output response formatted as JSON
  -h, --help                      Show this help message and exit
```

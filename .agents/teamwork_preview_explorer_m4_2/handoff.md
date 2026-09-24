# Handoff Report — Milestone M4 (Feature 17): CLI Subcommand Intake in Sources/omniblackd/

**Author**: `teamwork_preview_explorer_m4_2`  
**Target Milestone**: Milestone M4 (Feature 17: CLI & IPC Integration)  
**Date**: 2026-09-22T05:12:00Z  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2`  

---

## 1. Observation

### 1.1 Existing CLI Intake & IPC Client (`Sources/omniblackd/main.swift`)
1. **CLI Parsing Entrypoint**:
   In `Sources/omniblackd/main.swift` lines 238–250:
   ```swift
   if CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "msg" {
       let rawArgs = Array(CommandLine.arguments.dropFirst(2))

       if rawArgs.isEmpty || rawArgs.contains("-h") || rawArgs.contains("--help") || rawArgs.first == "help" {
           printIPCClientUsage()
           exit(0)
       }

       var socketPath = IPCSocketServer.defaultSocketPath
       var timeoutSeconds: Double = 2.0
       var forceJSON = false
       var commandTokens: [String] = []
   ```
2. **Current Token Concatenation & Socket Transmission**:
   In `Sources/omniblackd/main.swift` lines 278–281:
   ```swift
       let commandStr = commandTokens.joined(separator: " ")

       do {
           let response = try IPCSocketClient.send(command: commandStr, socketPath: socketPath, timeoutSeconds: timeoutSeconds)
   ```
3. **Response Status & Error Demuxing**:
   In `Sources/omniblackd/main.swift` lines 287–297:
   ```swift
       if let status = json["status"] as? String, status == "error" {
           let err = (json["message"] as? String) ?? (json["error"] as? String) ?? "Command failed"
           fputs("[-] Error: \(err)\n", stderr)
           exit(1)
       }
       if let rpcError = json["error"] as? [String: Any] {
           let msg = (rpcError["data"] as? String) ?? (rpcError["message"] as? String) ?? "JSON-RPC error"
           fputs("[-] Error: \(msg)\n", stderr)
           exit(1)
       }
   ```
4. **Existing Client Usage Output**:
   In `Sources/omniblackd/main.swift` lines 205–235 (`printIPCClientUsage`), only legacy Phase 4 and Gen6 commands (`focus`, `swap`, `move`, `group-tab`, `ungroup-tab`, `cycle-tab`, `select-tab`, `toggle-fullscreen`, `toggle-floating`, `toggle-overview`, `get-state`, `set-border`, `set-animations`, `reload-config`, `ping`) are listed. None of the 9 Milestone M4 commands (`togglespecialworkspace`, `movetoworkspace`, `splitratio`, `windowrulev2`, `focus-col`, `consume-col`, `expel-col`, `set-column-width`, `set-layout`) are documented in help text.

### 1.2 IPC Socket Server & Protocol Types (`Sources/OmniCore/IPCSocketServer.swift`)
1. **JSON-RPC 2.0 Foundation**:
   In `Sources/OmniCore/IPCSocketServer.swift` lines 6–40:
   - `JSONRPCID` enum (`.int(Int)`, `.string(String)`, `.null`).
   - `JSONRPCErrorPayload` struct lines 132–149 with standard codes:
     - `parseError = -32700`
     - `invalidRequest = -32600`
     - `methodNotFound = -32601`
     - `invalidParams = -32602`
     - `internalError = -32603`
2. **Server-Side Request String Handling**:
   In `Sources/OmniCore/IPCSocketServer.swift` lines 1050–1068:
   - If trimmed starts with `"{"`: decodes `IPCRequest` via `JSONDecoder().decode(IPCRequest.self, from: data)`.
   - Else: executes `let tokens = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }`. This splits on every whitespace character, clobbering arguments that contain spaces (e.g. `windowrulev2` rules or window titles).
3. **Socket Path Definition**:
   In `Sources/OmniCore/IPCSocketServer.swift` lines 795–798:
   ```swift
   public static var defaultSocketPath: String {
       let home = FileManager.default.homeDirectoryForCurrentUser
       return home.appendingPathComponent(".config/omniblack/omniblack.sock").path
   }
   ```
4. **Socket Client Implementation (`IPCSocketClient`)**:
   In `Sources/OmniCore/IPCSocketServer.swift` lines 1693–1767:
   - Uses `socket(AF_UNIX, SOCK_STREAM, 0)`.
   - Configures `SO_NOSIGPIPE`, `SO_RCVTIMEO`, `SO_SNDTIMEO`.
   - Writes payload with trailing newline.
   - Reads response buffer up to 65536 bytes.

### 1.3 Subsystem Integration Points in `Sources/OmniCore/`
1. **Special Workspaces**:
   - `LiveWindowManager.swift:2344`: `public func toggleSpecialWorkspace(name: String, on displayID: CGDirectDisplayID? = nil)`
   - `LiveWindowManager.swift:2519`: `public func moveToSpecialWorkspace(windowID: WindowID, toSpecial name: String, silent: Bool = false)`
   - `SpecialWorkspaceManager.swift:101`: `SpecialWorkspaceManager.normalizeName(name)` ensures `special:<name>` format.
2. **Dynamic Split Ratio**:
   - `DwindleTree.swift:616`: `public func adjustSplitRatio(windowID: WindowID, delta: CGFloat) -> Bool` modifies `parent.splitRatio = min(max(parent.splitRatio + signedDelta, 0.1), 1.9)`.
   - `DwindleLayoutEngine.swift:253`: `adjustSplitRatio(windowID:delta:workspaceID:)`.
3. **Window Rules v2**:
   - `WindowRuleV2Engine.swift:9`: `WindowRuleV2Parser.parse(ruleString: String) -> WindowRuleV2?` parses `EFFECT [ARGS], CRITERION:VALUE, ...`.
   - `WindowRuleV2Engine.swift:302`: `parseAndAddRule(string: String) -> WindowRuleV2?`.
4. **Niri Horizontal Column Ribbon**:
   - `NiriColumn.swift:16–20`: Standard presets `.presetOneThird (1/3)`, `.presetOneHalf (1/2)`, `.presetTwoThirds (2/3)`, `.presetFull (1/1)`.
   - `NiriLayoutEngine.swift:289`: `focusColumn(index:in:)`.
   - `LiveWindowManager.swift:2208`: `consumeWindow(direction: Direction, animated: Bool = true) -> Bool`.
   - `LiveWindowManager.swift:2230`: `expelWindow(direction: Direction, animated: Bool = true) -> Bool`.
   - `LiveWindowManager.swift:2274`: `cyclePresetWidth(forward: Bool, animated: Bool) -> Bool`.
   - `LiveWindowManager.swift:565`: `setLayoutType(_ type: LayoutEngineType)`.

---

## 2. Logic Chain

1. **Premise 1**: The user request and PROJECT.md demand 9 specific CLI subcommands under `omniblackd msg ...` (`togglespecialworkspace`, `movetoworkspace`, `splitratio`, `windowrulev2`, `focus-col`, `consume-col`, `expel-col`, `set-column-width`, `set-layout`).
2. **Premise 2**: Observation 1.1 shows that `omniblackd msg` currently joins arguments with spaces (`commandTokens.joined(separator: " ")`) and relies on `IPCSocketServer`'s whitespace component splitting (`trimmed.components(separatedBy: .whitespaces)`).
3. **Premise 3**: Subcommands like `windowrulev2 "<rule string>"` frequently contain internal spaces (e.g. `"float, class:kitty, title:terminal"`). Naive whitespace splitting divides `"class:kitty,"` and `"title:terminal"` into separate disconnected tokens, breaking the parser.
4. **Premise 4**: Observation 1.2 shows that `IPCSocketServer` natively supports JSON-RPC 2.0 object payloads via `JSONDecoder().decode(IPCRequest.self, from: data)`.
5. **Deduction 1 (Mapping Architecture)**: Rather than passing fractured strings, `omniblackd msg` must validate CLI arguments client-side and map each subcommand directly to a structured **JSON-RPC 2.0 payload** before socket transmission.
6. **Deduction 2 (Socket Path Resolution)**: Observation 1.2 shows the daemon socket defaults to `~/.config/omniblack/omniblack.sock`, while the M4 task specifies `/tmp/omniblack.sock` or per config. A 4-tier resolution hierarchy (`-s/--socket` -> `OMNIBLACK_SOCKET` -> `/tmp/omniblack.sock` -> `~/.config/omniblack/omniblack.sock`) guarantees zero regressions and full compliance with both conventions.
7. **Deduction 3 (Exit Codes & Stderr Discipline)**: Observation 1.1 shows that `omniblackd msg` exits with `0` on success and `1` on error. Argument validation errors must be caught immediately on the client side with usage printed to `stderr` with prefix `[-] Error: ...`, exiting with code `1`.
8. **Deduction 4 (Client Resilience)**: In `IPCSocketClient.send`, when a server drops connection, `read` returns 0. Returning an empty string causes silent failure; it must throw `POSIXError(.ECONNRESET)`. Furthermore, on Darwin ARM64, `SO_RCVTIMEO` generates `EAGAIN` (code 35), which `main.swift` correctly maps alongside `ETIMEDOUT`.

---

## 3. Caveats

1. **Dual Path Existence**: `IPCSocketServer.defaultSocketPath` currently points to `~/.config/omniblack/omniblack.sock`. If the daemon starts with that default, any client defaulting exclusively to `/tmp/omniblack.sock` without checking the fallback would fail to connect with `ENOENT`. The proposed 4-tier resolution hierarchy resolves this cleanly.
2. **Server-Side Dispatch Table Sync**: This report covers the CLI client intake in `Sources/omniblackd/main.swift`. Peer explorer `m4_1` is exploring the server-side methods in `IPCSocketServer.swift`. Both sides must adhere strictly to the JSON-RPC 2.0 method names (`toggle_special_workspace`, `move_to_workspace`, `split_ratio`, `add_rule`, `focus_column`, `consume_window`, `expel_window`, `set_column_width`, `set_layout`).
3. **Quoting in Shells**: When invoking `windowrulev2`, the shell strips outer quotes. The client intake must join multi-token rule parameters if the user omitted quotes (e.g. `omniblackd msg windowrulev2 float, class:kitty` vs `omniblackd msg windowrulev2 "float, class:kitty"`).

---

## 4. Conclusion

The CLI subcommand intake architecture for Milestone M4 has been completely formulated:
1. **Intake Flow**: A type-safe `CLISubcommandRegistry` in `Sources/omniblackd/main.swift` maps incoming positional CLI tokens to validated JSON-RPC 2.0 payloads.
2. **Grammar & Dispatch**:
   - `togglespecialworkspace [name]` -> `{"method": "toggle_special_workspace", "params": {"name": name ?? "special"}}`
   - `movetoworkspace <ws> [wid]` -> `{"method": "move_to_workspace", "params": {"workspace": ws, "window_id": wid}}`
   - `splitratio <float>` -> `{"method": "split_ratio", "params": {"delta": delta}}`
   - `windowrulev2 "<rule string>"` -> `{"method": "add_rule", "params": {"rule": rule}}`
   - `focus-col <left|right>` -> `{"method": "focus_column", "params": {"direction": dir}}`
   - `consume-col [left|right]` -> `{"method": "consume_window", "params": {"direction": dir ?? "right"}}`
   - `expel-col [left|right]` -> `{"method": "expel_window", "params": {"direction": dir ?? "right"}}`
   - `set-column-width <1/3|1/2|2/3|1/1>` -> `{"method": "set_column_width", "params": {"width": width}}`
   - `set-layout <dwindle|ribbon>` -> `{"method": "set_layout", "params": {"layout": layout}}`
3. **Socket Client Logic**: Multi-tier socket resolution (`--socket` -> `OMNIBLACK_SOCKET` -> `/tmp/omniblack.sock` -> config -> `~/.config/omniblack/omniblack.sock`), Darwin `SO_NOSIGPIPE`, timeout handling (`ETIMEDOUT` / `EAGAIN`), zero-byte EOF check (`ECONNRESET`).
4. **Exit Codes & Output**: Exit `0` for success and help text; exit `1` for invalid syntax and errors. Errors formatted with `[-] Error: <msg>` to `stderr`. Results output as human summaries by default, or structured JSON when `-j / --json` is passed.

All technical details, dispatch structures, and help text are documented in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_2/analysis.md`.

---

## 5. Verification Method

### 5.1 Static & Build Verification
```bash
cd /Users/barut/OmniBlack
swift build
swift build -c release
```
*Expected Result*: Zero build warnings, zero errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)` / `-strict-concurrency=complete`).

### 5.2 Unit & Integration Test Verification
```bash
# Run existing IPC test suites
swift test --filter IPCSocketTests
swift test --filter IPCSocketProtocolAdversarialTests
swift test --filter IPCSocketIntegrationAndStressTests
```

### 5.3 CLI Subcommand Grammar Invalidation Tests
1. **Invalid Parameters Rejected Client-Side (Exit Code 1)**:
   - `omniblackd msg splitratio invalid_float` -> Stderr: `[-] Error: splitratio requires numeric float delta`, Exit Code: 1
   - `omniblackd msg focus-col diagonal` -> Stderr: `[-] Error: focus-col requires direction 'left' or 'right'`, Exit Code: 1
   - `omniblackd msg set-column-width 5/8` -> Stderr: `[-] Error: set-column-width requires valid preset: 1/3, 1/2, 2/3, 1/1`, Exit Code: 1
   - `omniblackd msg set-layout floating` -> Stderr: `[-] Error: set-layout requires layout type 'dwindle' or 'ribbon'`, Exit Code: 1
   - `omniblackd msg movetoworkspace` -> Stderr: `[-] Error: movetoworkspace requires target workspace`, Exit Code: 1
2. **Valid Parameters Emit Proper JSON-RPC Payload**:
   - `omniblackd msg togglespecialworkspace scratch` -> Generates `{"jsonrpc":"2.0","id":1,"method":"toggle_special_workspace","params":{"name":"scratch"}}`
   - `omniblackd msg windowrulev2 "float, class:kitty, title:terminal"` -> Preserves quoted string without whitespace fragmentation.
3. **Socket Not Found Handling**:
   - `omniblackd msg -s /tmp/nonexistent.sock ping` -> Stderr: `[-] Error: omniblackd socket not found at /tmp/nonexistent.sock`, Exit Code: 1

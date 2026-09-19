# Task Assignment: teamwork_preview_worker_m6_gen4

## Identity
- Archetype: teamwork_preview_worker
- Role: Worker (Milestone M6 Implementation)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_gen4/
- Project Root: /Users/barut/OmniBlack

## MANDATORY INTEGRITY WARNING
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Authoritative Instructions & Context
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically Milestone R6: Runtime IPC Control Socket & CLI msg subcommand)
- `/Users/barut/OmniBlack/AGENTS.md` (API Hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
- `/Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_4/PROJECT.md`
- Explorer Reports:
  - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_1/handoff.md` (Socket Architecture & JSON-RPC 2.0 Protocol)
  - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_2/handoff.md` (Command Dispatch & State Model)
  - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_3/handoff.md` (CLI msg Subcommand & Integration Tests)
  - Proposed test code: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_3/proposed_IPCSocketIntegrationAndStressTests.swift`

## Implementation Mission: Milestone M6
Implement the complete Runtime IPC Control Socket & CLI `msg` Subcommand:

1. **File Ownership**:
   - `Sources/OmniCore/IPCSocketServer.swift`
   - `Sources/OmniCore/LiveWindowManager.swift`
   - `Sources/omniblackd/main.swift`
   - `Tests/OmniCoreTests/IPCSocketIntegrationTests.swift` (or `Tests/OmniCoreTests/IPCSocketIntegrationAndStressTests.swift`)

2. **Socket Server & Lifecycle (`Sources/OmniCore/IPCSocketServer.swift`)**:
   - Socket path defaults to `~/.config/omniblack/omniblack.sock` with support for custom paths.
   - Create parent directory with secure POSIX permissions `0700`.
   - Set socket file permissions to `0600` via `chmod` immediately after `bind()`.
   - Implement `SO_NOSIGPIPE` on server and client file descriptors to prevent `SIGPIPE` crashes.
   - Implement non-blocking probe connect before unlinking to detect active running daemons.
   - Handle concurrent client connections on background dispatch queues with socket receive/send timeouts (`SO_RCVTIMEO`/`SO_SNDTIMEO`).
   - Cleanly unlink socket file on `stop()`.

3. **JSON-RPC 2.0 Protocol & Dual-Mode Parsing**:
   - Implement standard JSON-RPC 2.0 request/response structures:
     - Request: `{"jsonrpc": "2.0", "id": <id>, "method": "<method>", "params": { ... }}`
     - Success: `{"jsonrpc": "2.0", "id": <id>, "result": { ... }}`
     - Error: `{"jsonrpc": "2.0", "id": <id>, "error": {"code": <code>, "message": "<msg>", "data": { ... }}}`
   - Support dual-mode parsing so both JSON-RPC 2.0 JSON and raw token commands (`focus left`, `swap right`) work seamlessly, preserving backward compatibility.
   - Implement standardized error codes (`-32700` Parse Error, `-32600` Invalid Request, `-32601` Method Not Found, `-32602` Invalid Params, `-32603` Internal Error, etc.).

4. **13 IPC Commands & LiveWM Dispatch (`Sources/OmniCore/IPCSocketServer.swift` & `LiveWindowManager.swift`)**:
   - `focus`: direction or windowID (via `wm.activateSelectedWindow(wid:)`).
   - `swap`: direction or windowID (add `wm.handleSwap(targetID:animated:)` if needed).
   - `move`: direction (`left`, `right`, `up`, `down`).
   - `group_tab`: direction or target windowID.
   - `ungroup_tab`: extract active window from tab group.
   - `cycle_tab`: forward / backward boolean.
   - `select_tab`: index.
   - `toggle_fullscreen`: toggle fullscreen state of focused window.
   - `toggle_floating`: toggle floating state (verifying hardware transform reset to `.identity`).
   - `toggle_overview`: toggle overview grid.
   - `get_state`: return rich recursive JSON state: `displays`, `activeWorkspaces`, `trees`, `tabGroups`, `focusedWindowID`, `floatingWindows`, `border`.
   - `set_border`: runtime update of border `enabled`, `width`, `color`, `radius` dispatched to `HardwareBorderManager` on `@MainActor`.
   - `reload_config`: trigger `ConfigWatcher` reload.

5. **CLI `msg` Subcommand (`Sources/omniblackd/main.swift`)**:
   - Parse `omniblackd msg <command> [args...]` early, bypassing daemon WindowServer initialization.
   - Support flags: `--socket <path>`, `--timeout <seconds>`, `--json`, `--help`.
   - Connect to socket with timeout, send JSON-RPC request, receive response.
   - Output formatted results (pretty-printed JSON for `get_state` or with `--json`).
   - Exit with code 0 on success, exit with non-zero code (1) on errors with clear error messages to `stderr`.

6. **Comprehensive Test Suite (`Tests/OmniCoreTests/`)**:
   - Implement comprehensive tests covering:
     - Socket server start, stop, round-trip ping.
     - All 13 IPC commands via socket.
     - `get_state` schema verification and accuracy against live window state.
     - Malformed JSON, unknown method, missing params, and error code verification.
     - Concurrent client connections (10 simultaneous clients) & churn stress.
     - Crash recovery over stale socket files.

7. **Verification & Standards**:
   - Build and test commands:
     - `swift test --filter IPCSocket`
     - `swift test` (ensure 100% of full test suite passes)
     - `swift build --build-tests -Xswiftc -warnings-as-errors` (0 warnings, 0 errors under Swift 6 strict concurrency)
     - `swift build -c release` (clean release compilation)
   - Write full handoff report to:
     `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_gen4/handoff.md`.
   - Report back via send_message.

## 2026-09-18T23:57:38Z
Dispatched to implement Milestone M6 (Runtime IPC Control Socket & CLI msg subcommand).
Target files:
- Sources/OmniCore/IPCSocketServer.swift
- Sources/OmniCore/LiveWindowManager.swift
- Sources/omniblackd/main.swift
- Tests/OmniCoreTests/IPCSocketIntegrationAndStressTests.swift

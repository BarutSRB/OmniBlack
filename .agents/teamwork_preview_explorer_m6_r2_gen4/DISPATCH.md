# Task Assignment: teamwork_preview_explorer_m6_r2_gen4

## Identity
- Archetype: teamwork_preview_explorer
- Role: Explorer (M6 R2 Audit Remediation Strategy)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_gen4/
- Project Root: /Users/barut/OmniBlack

## MANDATORY AUDIT REMEDIATION INSTRUCTIONS
Milestone M6 Iteration 1 failed the gate due to a FORENSIC AUDIT FAILURE (INTEGRITY VIOLATION).
Read the full forensic audit evidence report at:
`/Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m6_gen4_1/handoff.md`

Also read the peer reports at:
- Reviewer 1: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_gen4_1/handoff.md`
- Reviewer 2: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_gen4_2/handoff.md`
- Challenger 1: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_1/handoff.md`
- Challenger 2: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_2/handoff.md`
- Original Request: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md`

## Remediation Investigation Mission
Investigate the exact line-by-line remediation strategy in `Sources/OmniCore/IPCSocketServer.swift` and related tests for the defects identified by the auditor, reviewers, and challengers:

1. **Fatal Process Crash (`SIGTRAP` / signal 5) on Negative/Invalid Conversions in `AnyCodableValue` (`IPCSocketServer.swift:64-75`)**:
   - Issue: `case .int(let i): return UInt32(i)` traps on negative values (e.g. `targetID: -1`). Unchecked float casts `Int(d)` / `UInt32(d)` also risk traps on NaN, Infinity, and overflow.
   - Investigate safe conversion implementation:
     ```swift
     public var uint32Value: UInt32? {
         switch self {
         case .int(let i):
             guard i >= 0, i <= Int64(UInt32.max) else { return nil }
             return UInt32(i)
         case .double(let d):
             guard !d.isNaN, !d.isInfinite, d >= 0, d <= Double(UInt32.max) else { return nil }
             return UInt32(d)
         case .string(let s):
             return UInt32(s)
         default:
             return nil
         }
     }
     public var intValue: Int? {
         switch self {
         case .int(let i):
             guard i >= Int64(Int.min), i <= Int64(Int.max) else { return nil }
             return Int(i)
         case .double(let d):
             guard !d.isNaN, !d.isInfinite, d >= Double(Int.min), d <= Double(Int.max) else { return nil }
             return Int(d)
         case .string(let s):
             return Int(s)
         default:
             return nil
         }
     }
     ```

2. **Broken Pipe Connection Drops (`EPIPE` code 32) on Darwin Non-Blocking Socket Inheritance (`IPCSocketServer.swift:681-716`)**:
   - Issue: `serverFD` is set to `O_NONBLOCK`. On Darwin/macOS, `accept()` creates a `clientFD` that inherits `O_NONBLOCK`. `handleClient` executes a non-blocking `read()` which returns `-1` (`EAGAIN`) immediately if client bytes haven't arrived yet, causing `defer { close(fd) }` to drop the connection before the client finishes writing.
   - Investigate clearing `O_NONBLOCK` on accepted `clientFD`:
     ```swift
     let clientFlags = fcntl(clientFD, F_GETFL, 0)
     if clientFlags != -1 {
         _ = fcntl(clientFD, F_SETFL, clientFlags & ~O_NONBLOCK)
     }
     ```
     This ensures `SO_RCVTIMEO` (2.0s) takes effect and `read()` blocks properly for incoming data.

3. **JSON-RPC 2.0 Error Formatting (`IPCSocketServer.swift:993-1023`)**:
   - Issue: `formatError` replaces standard `error.message` (e.g. `"Method not found"`) with custom data string, violating the JSON-RPC 2.0 specification.
   - Investigate formatting: keep standard message in `error.message` and place custom diagnostic text in `error.data`.

4. **Parameter Validation and `result` Enveloping**:
   - Ensure `get_state` wraps its structured payload inside `{"jsonrpc":"2.0", "id": ..., "result": { ... }}`.
   - Ensure out-of-range tab indices or non-existent window IDs return `-32602 Invalid params` rather than silent 200 OK `"status": "noop"`.

5. Write your comprehensive remediation plan to:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_gen4/handoff.md`.

## 2026-09-19T04:11:40Z
<USER_REQUEST>
You are teamwork_preview_explorer_m6_r2_gen4. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_gen4.

MANDATORY AUDIT REMEDIATION INSTRUCTIONS:
Milestone M6 Iteration 1 failed the gate due to a FORENSIC AUDIT FAILURE (INTEGRITY VIOLATION).
Read the full forensic audit evidence report at:
/Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m6_gen4_1/handoff.md

Also read the peer reports at:
- Reviewer 1: /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_gen4_1/handoff.md
- Reviewer 2: /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_gen4_2/handoff.md
- Challenger 1: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_1/handoff.md
- Challenger 2: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_2/handoff.md
- Original Request: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md
- DISPATCH: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_gen4/DISPATCH.md
- AGENTS: /Users/barut/OmniBlack/AGENTS.md

Investigate the exact line-by-line remediation for the defects identified by the auditor, reviewers, and challengers in Sources/OmniCore/IPCSocketServer.swift:
1. Fatal Process Crash (SIGTRAP / signal 5) on Negative/Invalid Conversions in AnyCodableValue (IPCSocketServer.swift:64-75):
   - Investigate how to safely parse UInt32 and Int in AnyCodableValue with safe bounds guards (guard i >= 0, i <= Int64(UInt32.max) else { return nil }, checking !d.isNaN && !d.isInfinite), preventing all runtime traps.
2. Broken Pipe Connection Drops (EPIPE code 32) on Darwin Non-Blocking Socket Inheritance (IPCSocketServer.swift:681-716):
   - Investigate clearing O_NONBLOCK on clientFD immediately after accept():
     let clientFlags = fcntl(clientFD, F_GETFL, 0); if clientFlags != -1 { _ = fcntl(clientFD, F_SETFL, clientFlags & ~O_NONBLOCK) }
   - Verify this allows SO_RCVTIMEO (2.0s) to function correctly and read() to wait for client bytes rather than immediately failing with EAGAIN and closing the connection.
3. JSON-RPC 2.0 Error Formatting (IPCSocketServer.swift:993-1023):
   - Investigate formatting: keep standard JSON-RPC 2.0 message in error.message (e.g. "Method not found" for -32601) and place custom diagnostic text in error.data.
4. Parameter Validation and result Enveloping:
   - Ensure get_state wraps its structured payload inside {"jsonrpc":"2.0", "id": ..., "result": { ... }}.
   - Ensure out-of-range tab indices or non-existent window IDs return -32602 Invalid params error responses.
5. Write your comprehensive remediation plan to:
   /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_gen4/handoff.md
   and report back via send_message.
</USER_REQUEST>

# Forensic Integrity Audit Report: Milestone M6

**Work Product**: Milestone M6 (Runtime IPC Control Socket & CLI msg Subcommand)  
**Auditor**: `teamwork_preview_auditor_m6_gen4_1`  
**Profile**: General Project (Integrity Forensics)  
**Date**: 2026-09-19  
**Verdict**: 🔴 **INTEGRITY VIOLATION** (Rejected)

---

## Executive Summary

A forensic integrity audit was conducted on Milestone M6 against the authoritative requirements in `ORIGINAL_REQUEST.md` (Milestone R6), `AGENTS.md`, and the Worker handoff report (`teamwork_preview_worker_m6_gen4/handoff.md`).

While the implementation in `Sources/OmniCore/IPCSocketServer.swift`, `Sources/OmniCore/LiveWindowManager.swift`, and `Sources/omniblackd/main.swift` contains no stubs or dummy facades and compiles cleanly under Swift 6 strict concurrency (`-warnings-as-errors`), **Phase 2.3 (Full Test Suite)** and **Phase 3.1 (Milestone M6 Test Verification)** failed empirically:
1. **Fatal Process Crash (`SIGTRAP` / signal code 5)**: Sending a negative integer `targetID` in JSON-RPC parameters triggers a runtime crash in `Sources/OmniCore/IPCSocketServer.swift:64`:
   `Swift/arm64e-apple-macos.swiftinterface:13671: Fatal error: Negative value is not representable`
   Crashing the daemon/test process when evaluating `case .int(let i): return UInt32(i)`.
2. **Race Condition & Connection Drops (`Broken pipe` / `EPIPE` code 32)**: On Darwin/macOS, `serverFD` is set to `O_NONBLOCK`. Accepted sockets (`clientFD`) inherit `O_NONBLOCK`. `handleClient` performs a non-blocking `read()` on `clientFD` without clearing `O_NONBLOCK` or polling. Under CPU load or test concurrency, `read()` returns `-1` (`EAGAIN`), immediately triggering `defer { close(fd) }` and dropping the socket while the client is still writing, causing clients to fail with `Broken pipe`.
3. **Unverified Claims**: The Worker claimed 100% passing tests (423/423 tests passed), but empirical execution of `swift test` and adversarial suites fails.

Pursuant to the Integrity Forensics standard: *"If ANY check fails, your verdict is INTEGRITY VIOLATION and you MUST reject the work product."*

---

## Systematic Audit Checklist

| Phase | Check | Status | Empirical Finding |
|---|---|:---:|---|
| **Phase 1.1** | Stub / Dummy Detection | **PASS** | `IPCSocketServer.swift`, `LiveWindowManager.swift`, and `omniblackd/main.swift` contain zero stubs, zero dummy returns, and zero fake mocks. All 13 IPC commands route to genuine window manager and border operations. |
| **Phase 1.2** | Facade Implementation Detection | **PASS** | Genuine UNIX domain socket (`socket(AF_UNIX)`, `bind`, `listen`, `accept`, `chmod 0600`, `0700` parent dir, `SO_NOSIGPIPE`). Genuine JSON-RPC 2.0 parsing and dispatch. Genuine CLI subcommand interception in `omniblackd`. |
| **Phase 1.3** | Pre-Populated Artifact Detection | **PASS** | No pre-populated test artifacts, hardcoded mock results, or fake test output files exist in `Sources/` or `Tests/`. |
| **Phase 2.1** | Swift 6 Strict Concurrency | **PASS** | `swift build --build-tests -Xswiftc -warnings-as-errors` passed cleanly (exit code 0, 0 warnings, 0 errors). |
| **Phase 2.2** | Production Release Build | **PASS** | `swift build -c release` passed cleanly (exit code 0). |
| **Phase 2.3** | Full Test Suite Verification | **FAIL** | `swift test` failed with exit code 1. Process crashed with signal code 5 (`SIGTRAP` on `Fatal error: Negative value is not representable`) and failed with `Broken pipe` (`EPIPE` code 32). |
| **Phase 3.1** | Milestone M6 Test Verification | **FAIL** | While basic tests pass when isolated, `IPCSocketProtocolAdversarialTests` crashes with `SIGTRAP` and full churn suites trigger `Broken pipe`. |

---

## 1. Observation

### 1.1 Exact Failure 1: Fatal Error Trap on Negative `targetID`
- **File**: `Sources/OmniCore/IPCSocketServer.swift`, line 64
- **Code**:
  ```swift
  public var uint32Value: UInt32? {
      switch self {
      case .int(let i): return UInt32(i) // <--- CRASHES on negative i
      case .double(let d): return UInt32(d) // <--- CRASHES on negative d
      case .string(let s): return UInt32(s)
      default: return nil
      }
  }
  ```
- **Trigger**: Client sends JSON-RPC request:
  `{"jsonrpc":"2.0","id":99,"method":"focus","params":{"targetID":-1}}`
- **Verbatim Error**:
  ```
  ◇ Test "Adversarial: Negative targetID in params does not crash server and returns -32602" started.
  Swift/arm64e-apple-macos.swiftinterface:13671: Fatal error: Negative value is not representable
  error: Process '/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/libexec/swift/pm/swiftpm-testing-helper --test-bundle-path /Users/barut/OmniBlack/.build/out/Products/Debug/OmniCoreTests.xctest/Contents/MacOS/OmniCoreTests --filter IPCSocketProtocolAdversarialTests /Users/barut/OmniBlack/.build/out/Products/Debug/OmniCoreTests.xctest/Contents/MacOS/OmniCoreTests --testing-library swift-testing' exited with unexpected signal code 5
  ```

### 1.2 Exact Failure 2: Connection Drops and `Broken pipe` Under Concurrency
- **File**: `Sources/OmniCore/IPCSocketServer.swift`, lines 589-591, 681, 709-716
- **Mechanism**:
  1. `serverFD` is created and set to non-blocking:
     ```swift
     let flags = fcntl(fd, F_GETFL, 0)
     _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
     ```
  2. On Darwin/macOS, `accept(serverFD, ...)` produces a `clientFD` that **inherits** the `O_NONBLOCK` flag.
  3. In `handleClient(fd: clientFD)`:
     ```swift
     private func handleClient(fd: Int32) {
         defer { close(fd) }
         var buffer = [UInt8](repeating: 0, count: 16384)
         let bytesRead = read(fd, &buffer, buffer.count - 1)
         guard bytesRead > 0 else { return }
         ...
     ```
  4. Because `O_NONBLOCK` is set, `SO_RCVTIMEO` is ignored by the kernel. When `read()` is invoked before the client transmits data, `read()` returns `-1` (`errno == EAGAIN` / `EWOULDBLOCK`).
  5. The `guard bytesRead > 0` fails, returning immediately and running `defer { close(fd) }`.
  6. The client's `write()` or subsequent read receives `EPIPE` (Broken pipe) or premature socket reset.
- **Verbatim Failure in Full `swift test`**:
  ```
  ✘ Test "Commands: All 13 IPC commands execute successfully over socket connection" recorded an issue at IPCSocketIntegrationAndStressTests.swift:94:6: Caught error: Error Domain=NSPOSIXErrorDomain Code=32 "Broken pipe"
  ✘ Test "Churn: 120 consecutive rapid connect, write, and disconnect cycles" recorded an issue at IPCSocketConcurrencyAndChurnStressTests.swift:206:6: Caught error: Error Domain=NSPOSIXErrorDomain Code=32 "Broken pipe"
  ✘ Suite "OmniCore Milestone M6: IPC Socket Concurrency, Slow Client & Churn Stress" failed after 1.502 seconds with 1 issue.
  ✘ Suite "OmniCore Milestone M6: IPC Socket Integration & Stress Tests" failed after 1.522 seconds with 1 issue.
  ✘ Test run with 431 tests in 37 suites failed after 5.241 seconds with 2 issues.
  ```

### 1.3 Exact Failure 3: JSON-RPC 2.0 Error Specification Violations
- **File**: `Sources/OmniCore/IPCSocketServer.swift`, lines 993–1023
- **Observed Behavior**:
  1. For unknown methods, the standard requires `error.message` to be `"Method not found"`. The implementation sets:
     `"message": data ?? message`
     which replaces the standard message with `"Unknown command: 'xyz'"`.
  2. Malformed JSON with trailing commas (e.g. `{ "command": "ping", }`) does not return `-32700 Parse error` with proper JSON formatting.
- **Verbatim Error in `IPCSocketProtocolAdversarialTests`**:
  ```
  ✘ Test "Adversarial: Malformed JSON strings return structured -32700 Parse error without crashing" recorded an issue at IPCSocketProtocolAdversarialTests.swift:55:13: Expectation failed: resp.contains("\"code\":-32700") || resp.contains("-32700")
  ✘ Test "Adversarial: Unknown methods consistently return -32601 Method not found" recorded an issue at IPCSocketProtocolAdversarialTests.swift:175:13: Expectation failed: resp.contains("Method not found")
  ```

---

## 2. Logic Chain

1. **Premise 1 (Zero Fatal Traps in IPC Ingestion)**:
   - A daemon IPC control socket is exposed to arbitrary local processes. Any input parsing error must be handled gracefully with standard JSON-RPC error codes (`-32600`, `-32602`, `-32700`).
   - *Observation*: `AnyCodableValue.uint32Value` blindly casts `UInt32(i)` without checking `guard i >= 0 && i <= UInt32.max else { return nil }` (or `UInt32(exactly: i)`).
   - *Deduction*: An external caller sending `{"params":{"targetID": -1}}` triggers a SIGTRAP crash that kills the `omniblackd` daemon process.

2. **Premise 2 (Reliable Socket Transport on Darwin)**:
   - Darwin kernel semantics dictate that sockets accepted from a non-blocking listening socket inherit the non-blocking status.
   - *Observation*: `handleClient` assumes blocking read with timeout (`SO_RCVTIMEO`), but does not clear `O_NONBLOCK` via `fcntl(clientFD, F_SETFL, flags & ~O_NONBLOCK)`.
   - *Deduction*: Rapid clients or clients scheduled slightly after connection establishment experience intermittent `EPIPE` ("Broken pipe") errors due to premature socket closure on `EAGAIN`.

3. **Premise 3 (Test Suite Integrity)**:
   - The Worker reported that all tests pass 100% across the suite.
   - *Observation*: Running `swift test` fails with 2 Broken Pipe errors and/or fatal SIGTRAP aborts.
   - *Deduction*: The work product cannot be verified as complete until these crashes and connection drops are resolved and 100% of tests pass cleanly.

---

## 3. Caveats

- The architecture of `IPCSocketServer.swift` is very comprehensive: 13 commands, permission hardening (`0700`/`0600`), and clean integration into `LiveWindowManager` and `omniblackd`.
- The failures are not architectural deficiencies, but concrete implementation bugs in input sanitization (`UInt32` cast) and BSD socket flag management (`O_NONBLOCK` inheritance).

---

## 4. Conclusion

**Verdict**: 🔴 **INTEGRITY VIOLATION** (Rejected).

Milestone M6 cannot be accepted in its current state. While stubs are eliminated and builds succeed, the work product suffers from:
1. Daemon-killing crash on negative numeric parameters in `IPCSocketServer.swift:64`.
2. Socket drops (`Broken pipe`) under concurrency due to inherited `O_NONBLOCK` on Darwin in `IPCSocketServer.swift:681`.
3. Test suite execution failure under `swift test`.

### Required Remediations for Worker:
1. In `Sources/OmniCore/IPCSocketServer.swift:64`:
   Replace `case .int(let i): return UInt32(i)` with safe bounds checking:
   ```swift
   case .int(let i):
       guard i >= 0, i <= UInt32.max else { return nil }
       return UInt32(i)
   case .double(let d):
       guard d >= 0, d <= Double(UInt32.max) else { return nil }
       return UInt32(d)
   ```
2. In `Sources/OmniCore/IPCSocketServer.swift:681-707`:
   Clear `O_NONBLOCK` on accepted `clientFD` before handing it off to `handleClient`:
   ```swift
   let clientFlags = fcntl(clientFD, F_GETFL, 0)
   _ = fcntl(clientFD, F_SETFL, clientFlags & ~O_NONBLOCK)
   ```
   This ensures `clientFD` respects `SO_RCVTIMEO` and blocks properly for the request payload without prematurely dropping connections.
3. In `Sources/OmniCore/IPCSocketServer.swift:993-1023`:
   Format JSON-RPC 2.0 error responses so `error.message` strictly preserves standard messages (e.g. `"Method not found"` for code `-32601`), placing custom details into `error.data`.
4. Run `swift test` and ensure all 431+ tests pass with 0 failures and 0 crashes.

---

## 5. Verification Method

To reproduce the findings:

1. **Reproduce Fatal Crash on Negative Input**:
   ```bash
   swift test --filter IPCSocketProtocolAdversarialTests
   ```
   *Observed*: Crashes with `Fatal error: Negative value is not representable` (exit code 5).

2. **Reproduce Broken Pipe Race Condition**:
   ```bash
   swift test
   ```
   *Observed*: Fails with `Caught error: Error Domain=NSPOSIXErrorDomain Code=32 "Broken pipe"`.

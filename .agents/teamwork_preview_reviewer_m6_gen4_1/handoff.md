# Milestone M6 Review & Adversarial Critic Report: IPCSocketServer & Protocol

**Agent**: `teamwork_preview_reviewer_m6_gen4_1`  
**Roles**: reviewer, critic  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_gen4_1`  
**Target Recipient**: `parent` (`6616cef2-7460-4c15-b7ab-c3558ea04b5d`)  
**Date**: 2026-09-19  
**Verdict**: **REQUEST_CHANGES**

---

## 1. Observation

Direct code inspection of `Sources/OmniCore/IPCSocketServer.swift`, `Sources/OmniCore/LiveWindowManager.swift`, `Sources/omniblackd/main.swift`, and test suite execution revealed the following exact facts:

### 1.1 Verbatim Compilation and Test Execution Results

1. **Focused Socket Unit & Integration Tests**:
   Command: `swift test --filter IPCSocket`
   Result: **PASSED** (0.066s)
   ```
   ✔ Suite "OmniCore Milestone M6: IPC Socket Integration & Stress Tests" passed after 0.066 seconds.
   ✔ Test run with 13 tests in 1 suite passed after 0.066 seconds.
   Test Suite 'IPCSocketTests' passed (2 tests)
   ```

2. **Strict Concurrency Compilation**:
   Command: `swift build --build-tests -Xswiftc -warnings-as-errors`
   Result: **PASSED** (7.35s, 0 warnings, 0 errors under Swift 6 mode `.v6`).

3. **Release Build Compilation**:
   Command: `swift build -c release`
   Result: **PASSED** (11.54s, exit code 0).

4. **CLI Help and Socket Error Verification**:
   Command: `.build/debug/omniblackd msg --help` -> Exit code 0, prints documented commands and options.  
   Command: `.build/debug/omniblackd msg -s /tmp/nonexistent_test.sock ping` -> Exit code 1, stderr:
   ```
   [-] Error: omniblackd socket not found at /tmp/nonexistent_test.sock
   [i] Ensure omniblackd daemon is running. Start with: omniblackd
   ```

5. **Exhaustive Project Test Suite Execution**:
   Command: `swift test`
   Result: **FAILED** with exit code 1, signal code 5 (SIGTRAP):
   ```
   Swift/arm64e-apple-macos.swiftinterface:13671: Fatal error: Negative value is not representable
   error: Process exited with unexpected signal code 5
   ```
   And concurrent client burst failures:
   ```
   ✘ Test "Concurrency Burst: 30 simultaneous clients issuing diverse commands in parallel via TaskGroup" recorded an issue at IPCSocketConcurrencyAndChurnStressTests.swift:33:6: Caught error: Error Domain=NSPOSIXErrorDomain Code=32 "Broken pipe"
   ✘ Test "Churn: 120 consecutive rapid connect, write, and disconnect cycles" recorded an issue at IPCSocketConcurrencyAndChurnStressTests.swift:206:6: Caught error: Error Domain=NSPOSIXErrorDomain Code=32 "Broken pipe"
   ✘ Test "Churn: Parallel rapid churn across 5 concurrent workers executing 25 cycles each (125 total)" recorded an issue at IPCSocketConcurrencyAndChurnStressTests.swift:229:6: Caught error: Error Domain=NSPOSIXErrorDomain Code=32 "Broken pipe"
   ```

6. **Adversarial Protocol Test Suite Execution**:
   Command: `swift test --filter IPCSocketProtocolAdversarialTests`
   Result: **FAILED** with exit code 1, signal code 5:
   ```
   Swift/arm64e-apple-macos.swiftinterface:13671: Fatal error: Negative value is not representable
   error: Process exited with unexpected signal code 5
   ✘ Test "Adversarial: Unknown methods consistently return -32601 Method not found" recorded an issue at IPCSocketProtocolAdversarialTests.swift:175:13: Expectation failed: resp.contains("Method not found")
   ↳   resp → "{"code":-32601,"error":{"code":-32601,"data":"Unknown command: 'nonexistent_method'","message":"Unknown command: 'nonexistent_method'"},"id":"probe-1","jsonrpc":"2.0","message":"Unknown command: 'nonexistent_method'","status":"error"}"
   ```

---

### 1.2 Code Inspection Observations

#### Finding 1 (Critical): Unchecked `UInt32` Cast in `AnyCodableValue` Causes Fatal Process Crash
- **Location**: `Sources/OmniCore/IPCSocketServer.swift:62-68`:
  ```swift
  public var uint32Value: UInt32? {
      switch self {
      case .int(let i): return UInt32(i)
      case .double(let d): return UInt32(d)
      case .string(let s): return UInt32(s)
      default: return nil
      }
  }
  ```
- **Observed Behavior**: Line 64 performs `UInt32(i)` without checking `guard i >= 0, i <= UInt32.max else { return nil }`. When a client passes a negative number in JSON-RPC parameters (e.g. `{"jsonrpc":"2.0","id":99,"method":"focus","params":{"targetID":-1}}`), `IPCRequest.init(from: decoder)` invokes `paramsDict["targetID"]?.uint32Value`. The Swift standard library throws:
  `Fatal error: Negative value is not representable`
  causing an unconditional immediate process abort (`SIGTRAP`, signal 5). Any unauthenticated user or script with local socket access can instantly crash the `omniblackd` daemon (Denial of Service).

#### Finding 2 (Critical): Inherited `O_NONBLOCK` on Accepted Client Sockets Induces `Broken pipe` (`EPIPE`)
- **Location**: `Sources/OmniCore/IPCSocketServer.swift:589-591` and `lines 683-715`:
  ```swift
  // Line 589-590: Server socket set non-blocking
  let flags = fcntl(fd, F_GETFL, 0)
  _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
  ```
  ```swift
  // Line 697-705: acceptConnections
  var tv = timeval(tv_sec: 2, tv_usec: 0)
  setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
  setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

  DispatchQueue.global(qos: .userInteractive).async { [weak self] in
      self?.handleClient(fd: clientFD)
  }
  ```
- **Observed Behavior**: On Darwin / macOS, sockets returned by `accept()` from a non-blocking listening socket inherit the `O_NONBLOCK` flag. POSIX ignores `SO_RCVTIMEO` on non-blocking sockets. In `handleClient`, `read(fd, &buffer, buffer.count - 1)` is called immediately. If the client has connected but thread scheduling delays its `write()` call by even microseconds, `read()` returns `-1` (`EAGAIN`) or `0`. `guard bytesRead > 0 else { return }` triggers, and `defer { close(fd) }` closes the socket immediately. The client's subsequent write fails with `EPIPE` ("Broken pipe", error 32).

#### Finding 3 (Major): Standard JSON-RPC 2.0 Error Message Overwritten by `data`
- **Location**: `Sources/OmniCore/IPCSocketServer.swift:993-1007`:
  ```swift
  private func formatError(code: Int, message: String, data: String? = nil, id: JSONRPCID? = nil) -> String {
      var errorDict: [String: Any] = [
          "code": code,
          "message": data ?? message
      ]
      if let d = data {
          errorDict["data"] = d
      }
      var responseDict: [String: Any] = [
          "jsonrpc": "2.0",
          "status": "error",
          "code": code,
          "message": data ?? message,
          "error": errorDict
      ]
  ```
- **Observed Behavior**: At line 996 and 1005, `"message": data ?? message` overwrites the standard JSON-RPC 2.0 error message with the variable detail string. For example, for code `-32601`, instead of returning `"message": "Method not found"` with `"data": "Unknown command: 'foo'"`, it returns `"message": "Unknown command: 'foo'"`, breaking conforming clients that match on standard error messages.

#### Finding 4 (Major): Overstated Claim: Probe `connect()` is Blocking, Not Non-Blocking
- **Location**: `Sources/OmniCore/IPCSocketServer.swift:545-568`:
  ```swift
  let probeFD = socket(AF_UNIX, SOCK_STREAM, 0)
  if probeFD >= 0 {
      var nosigpipe: Int32 = 1
      setsockopt(probeFD, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))
      ...
      connect(probeFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
  ```
- **Observed Behavior**: Worker handoff claimed: *"Implemented non-blocking probe `connect()` to detect active daemons"*. In reality, `probeFD` is opened in blocking mode with neither `O_NONBLOCK` nor socket timeouts. If the socket file connects to a frozen or unresponsive process, `start()` blocks indefinitely during daemon boot.

#### Finding 5 (Minor): Unchecked Single `write()` Incurs Partial Send Risk on Large Payloads
- **Location**: `Sources/OmniCore/IPCSocketServer.swift:727` and `line 1216`:
  ```swift
  _ = write(fd, responseData, responseData.utf8.count)
  ```
- **Observed Behavior**: `write()` is invoked once without a loop checking bytes transmitted. On macOS, default AF_UNIX stream send buffer size is ~8KB (`net.local.stream.sendspace`). While adequate for simple commands, large `get_state` payloads with numerous windows across multi-monitor setups will be partially written and truncated, resulting in JSON decode failures on the client.

---

## 2. Logic Chain

1. **Premise 1 (Stability & Security)**:
   - A daemon IPC control socket must never crash due to unexpected client input.
   - *Observation*: `AnyCodableValue.uint32Value` casts `Int` to `UInt32` without bounds checking.
   - *Deduction*: Sending `{"params":{"targetID":-1}}` causes a fatal runtime trap, allowing any local process to crash `omniblackd`.

2. **Premise 2 (Concurrency Invariants)**:
   - Client sockets handled on concurrent background queues must respect timeouts (`SO_RCVTIMEO`) and never prematurely disconnect active clients.
   - *Observation*: `serverFD` sets `O_NONBLOCK`. Accepted sockets on Darwin inherit `O_NONBLOCK`, causing `read()` to return `EAGAIN` immediately instead of waiting for `SO_RCVTIMEO`.
   - *Deduction*: Under multi-client load, clients receive `Broken pipe` (`EPIPE`), causing test failures and dropped requests.

3. **Premise 3 (Protocol Fidelity)**:
   - JSON-RPC 2.0 specifies that standard error codes must maintain standard `message` values, with implementation details relegated to `data`.
   - *Observation*: `formatError` replaces `message` with `data`.
   - *Deduction*: Conforming JSON-RPC 2.0 clients and tests fail when validating standard error structures.

4. **Premise 4 (Worker Claim Discrepancies)**:
   - The worker claimed that `connect()` was non-blocking.
   - *Observation*: `probeFD` is opened as a standard blocking socket.
   - *Deduction*: The handoff claim is inaccurate, leaving a hanging socket failure mode unmitigated.

---

## 3. Caveats

1. **Integrity Check**:
   - No evidence of intentional cheating, hardcoded test results, or dummy stubs was found in `IPCSocketServer.swift` or `main.swift`.
   - The failures stem from edge-case handling bugs (integer bounds checking in Codable conversion and Darwin-specific socket inheritance behavior under high concurrency).
2. **Backward Compatibility**:
   - Dual-mode parsing for legacy raw tokens (`focus left`, `swap right`, `get-state`) is genuinely implemented and functions correctly for non-adversarial inputs.
3. **Permissions Verification**:
   - Directory permissions (`0700`) and socket file permissions (`chmod 0600`) are correctly implemented and verified.

---

## 4. Conclusion

**Verdict: REQUEST_CHANGES**

Milestone M6 cannot be approved in its current state due to:
1. **Critical DoS Crash**: Unchecked `UInt32` conversion in `AnyCodableValue` crashes `omniblackd` via SIGTRAP on negative numeric params.
2. **Critical Race Condition**: Inherited `O_NONBLOCK` causes `Broken pipe` (`EPIPE`) under concurrent client bursts.
3. **Major Protocol Defect**: JSON-RPC 2.0 error payloads overwrite standard `message` with `data`.
4. **Major Claim Discrepancy**: Probe `connect()` is blocking, not non-blocking.

### Actionable Remediation Steps Required from Implementer:

1. **Fix `AnyCodableValue.uint32Value` & `intValue`** in `Sources/OmniCore/IPCSocketServer.swift`:
   ```swift
   public var uint32Value: UInt32? {
       switch self {
       case .int(let i):
           guard i >= 0, i <= UInt32.max else { return nil }
           return UInt32(i)
       case .double(let d):
           guard d.isFinite, d >= 0, d <= Double(UInt32.max) else { return nil }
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
           return i
       case .double(let d):
           guard d.isFinite, d >= Double(Int.min), d <= Double(Int.max) else { return nil }
           return Int(d)
       default:
           return nil
       }
   }
   ```

2. **Clear `O_NONBLOCK` on Accepted Sockets** in `acceptConnections()`:
   ```swift
   let clientFlags = fcntl(clientFD, F_GETFL, 0)
   _ = fcntl(clientFD, F_SETFL, clientFlags & ~O_NONBLOCK)
   ```

3. **Preserve Standard JSON-RPC 2.0 Error `message`** in `formatError`:
   ```swift
   private func formatError(code: Int, message: String, data: String? = nil, id: JSONRPCID? = nil) -> String {
       var errorDict: [String: Any] = [
           "code": code,
           "message": message
       ]
       if let d = data {
           errorDict["data"] = d
       }
       var responseDict: [String: Any] = [
           "jsonrpc": "2.0",
           "status": "error",
           "code": code,
           "message": message,
           "error": errorDict
       ]
       if let d = data {
           responseDict["data"] = d
       }
       ...
   ```

4. **Make Probe Socket Non-Blocking** in `start()`:
   ```swift
   let probeFD = socket(AF_UNIX, SOCK_STREAM, 0)
   if probeFD >= 0 {
       let probeFlags = fcntl(probeFD, F_GETFL, 0)
       _ = fcntl(probeFD, F_SETFL, probeFlags | O_NONBLOCK)
       ...
   ```

5. **Loop Socket Writes** in `handleClient` and `IPCSocketClient.send` to prevent truncation on large responses.

---

## 5. Verification Method

To independently verify the fixes:

1. **Verify Crash Resolution on Negative Numeric Params**:
   ```bash
   swift test --filter IPCSocketProtocolAdversarialTests
   ```
   *Expected*: Passes with 0 crashes and 0 signal traps.

2. **Verify Concurrency & Churn Under Load**:
   ```bash
   swift test --filter IPCSocketConcurrencyAndChurnStressTests
   ```
   *Expected*: All 8 tests pass with 0 `Broken pipe` errors.

3. **Verify Complete Project Test Suite**:
   ```bash
   swift test
   ```
   *Expected*: All suites pass with 0 failures and 0 crashes.

4. **Verify Strict Concurrency & Release Build**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   swift build -c release
   ```
   *Expected*: 0 warnings, clean compilation.

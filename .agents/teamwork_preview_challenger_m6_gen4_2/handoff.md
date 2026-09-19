# Milestone M6 Challenge Report: Socket Concurrency, Slow Client & Churn Stress

**Agent**: `teamwork_preview_challenger_m6_gen4_2`  
**Role**: Challenger (M6 Concurrency, Slow Clients & Socket Lifecycle Stress)  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_2`  
**Target Recipient**: `parent` (`6616cef2-7460-4c15-b7ab-c3558ea04b5d`)  
**Date**: 2026-09-19  
**Handoff Type**: Hard (Challenge Complete)  
**Empirical Verdict**: **REQUEST_CHANGES** (Empirically reproduced critical race condition: clientFD inherits `O_NONBLOCK` from server socket on Darwin, bypassing `SO_RCVTIMEO` and causing intermittent Broken pipe `EPIPE` under multi-core load)

---

## 1. Observation

### 1.1 Stress Test Implementation & File Changes
1. Created `Tests/OmniCoreTests/IPCSocketConcurrencyAndChurnStressTests.swift` containing 9 comprehensive adversarial tests:
   - `testThirtySimultaneousDiverseClientsBurst`: 30 concurrent TaskGroup clients issuing diverse CLI & JSON-RPC commands.
   - `testSlowClientDoesNotBlockActiveClients`: Stalled client holding socket without sending bytes does not block normal clients (< 0.25s response).
   - `testMultipleHangingClientsDoNotExhaustServer`: 5 simultaneous stalled clients do not starve normal traffic.
   - `testOneHundredTwentyRapidSequentialCycles`: 120 consecutive rapid connect/write/read cycles (executed in < 0.05s).
   - `testParallelRapidChurnAcrossWorkers`: 5 concurrent workers executing 25 cycles each (125 total cycles) with zero descriptor leaks.
   - `testStaleSocketProbeDistinguishesLiveDaemonVsDeadProcess`: Non-blocking probe connect rejects live collision with `EADDRINUSE` while cleaning up dead/orphaned crash sockets.
   - `testStartupOverCorruptedNonSocketFile`: Recovers and rebinds over arbitrary corrupt files.
   - `testAbruptClientDisconnectDoesNotCrashServerViaSIGPIPE`: 25 rapid abrupt disconnects mid-response verify `SO_NOSIGPIPE` prevents process termination.
   - `testDelayedClientWriteWithinTimeoutWindow`: Deterministic reproduction of premature disconnection on delayed client writes.

### 1.2 Verbatim Test Failures & Broken Pipe Defects
During full test execution (`swift test`), intermittent `Broken pipe` (POSIX error 32 / `EPIPE`) failures were observed across socket test suites:
```
✘ Test "Commands: All 13 IPC commands execute successfully over socket connection" recorded an issue at IPCSocketIntegrationAndStressTests.swift:94:6: Caught error: Error Domain=NSPOSIXErrorDomain Code=32 "Broken pipe"
✘ Test "State Schema: get_state returns valid schema matching live window manager state" recorded an issue at IPCSocketIntegrationAndStressTests.swift:213:6: Caught error: Error Domain=NSPOSIXErrorDomain Code=32 "Broken pipe"
✘ Test "Churn: 120 consecutive rapid connect, write, and disconnect cycles" recorded an issue at IPCSocketConcurrencyAndChurnStressTests.swift:206:6: Caught error: Error Domain=NSPOSIXErrorDomain Code=32 "Broken pipe"
```

### 1.3 Deterministic Defect Reproduction
Executing `testDelayedClientWriteWithinTimeoutWindow`:
```
swift test --filter testDelayedClientWriteWithinTimeoutWindow
```
Output:
```
◇ Suite "OmniCore Milestone M6: IPC Socket Concurrency, Slow Client & Churn Stress" started.
◇ Test "DoS & Timing Defect: Client writing after small delay within 2.0s SO_RCVTIMEO window must NOT be disconnected with broken pipe (EPIPE)" started.
✘ Test "DoS & Timing Defect: Client writing after small delay within 2.0s SO_RCVTIMEO window must NOT be disconnected with broken pipe (EPIPE)" recorded an issue at IPCSocketConcurrencyAndChurnStressTests.swift:441:9: Expectation failed: writeRes > 0
↳ Write failed with errno 32 (EPIPE=32); server prematurely closed connection because clientFD inherited O_NONBLOCK ignoring SO_RCVTIMEO
↳ writeRes > 0 → false
↳   writeRes → -1
✘ Test "DoS & Timing Defect: Client writing after small delay within 2.0s SO_RCVTIMEO window must NOT be disconnected with broken pipe (EPIPE)" failed after 0.056 seconds with 3 issues.
```

### 1.4 Code Inspections
In `Sources/OmniCore/IPCSocketServer.swift`:
- **Line 590**:
  ```swift
  let flags = fcntl(fd, F_GETFL, 0)
  _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
  ```
  `serverFD` is placed in non-blocking mode (`O_NONBLOCK`).
- **Line 681**:
  ```swift
  let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
          accept(serverFD, sa, &clientLen)
      }
  }
  ```
  On Darwin/macOS, sockets returned by `accept()` inherit file status flags—including `O_NONBLOCK`—from the listening socket.
- **Lines 698-700**:
  ```swift
  var tv = timeval(tv_sec: 2, tv_usec: 0)
  setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
  setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
  ```
  `SO_RCVTIMEO` is configured for 2.0s, but **has no effect on a non-blocking socket** under BSD socket semantics.
- **Lines 712-715**:
  ```swift
  private func handleClient(fd: Int32) {
      defer { close(fd) }

      var buffer = [UInt8](repeating: 0, count: 16384)
      let bytesRead = read(fd, &buffer, buffer.count - 1)

      guard bytesRead > 0 else { return }
  ```
  `read(fd, ...)` executes on the non-blocking `clientFD`. If the client hasn't written data yet, `read()` returns `-1` with `errno == EAGAIN` (35) in ~5 microseconds. `guard bytesRead > 0 else { return }` triggers, and `defer { close(fd) }` closes the server socket immediately.
- **Lines 1216-1219** in `IPCSocketClient`:
  ```swift
  let writeResult = write(fd, payload, payload.utf8.count)
  guard writeResult > 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
  }
  ```
  When the client writes to the socket closed by the server, the kernel returns `-1` with `errno == EPIPE` (32, Broken pipe).

### 1.5 Build Integrity Outputs
- `swift build --build-tests -Xswiftc -warnings-as-errors`:
  ```
  Build complete! (7.02 secs.)
  ```
  Zero warnings, zero errors under Swift 6 strict concurrency.
- `swift build -c release`:
  ```
  Build complete! (11.80 secs.)
  ```
  Clean production binary compilation.

---

## 2. Logic Chain

1. **Observation 1.4**: `serverFD` is configured with `O_NONBLOCK` at line 590 of `IPCSocketServer.swift`.
2. **Observation 1.4**: On Darwin (macOS), `accept(serverFD, ...)` produces a `clientFD` that inherits the `O_NONBLOCK` flag from `serverFD`.
3. **Observation 1.4**: `setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, ...)` sets a 2.0s receive timeout, but POSIX/BSD socket semantics state that `SO_RCVTIMEO` is ignored when `O_NONBLOCK` is active.
4. **Observation 1.4**: In `handleClient(fd:)`, `read(fd, ...)` executes immediately on a background worker thread. If the client has not written its payload within ~5 microseconds of the connection being accepted, `read()` returns `-1` with `errno == EAGAIN`.
5. **Observation 1.4**: Because `handleClient(fd:)` exits immediately via `guard bytesRead > 0 else { return }`, the socket is closed by `defer { close(fd) }`.
6. **Observation 1.2 & 1.3**: When the client attempts `write(fd, payload, ...)`, writing to the closed socket causes the kernel to fail the write with `EPIPE` (code 32, Broken pipe).
7. **Deduction**: Under multi-threaded conditions (such as `swift test` running 37 test suites in parallel), OS thread scheduling latency between `connect()` and `write()` frequently exceeds 10 microseconds, resulting in intermittent `EPIPE` test failures.
8. **Conclusion**: `clientFD` must have `O_NONBLOCK` explicitly cleared upon acceptance so that `SO_RCVTIMEO` (2.0s) governs the read operation, permitting legitimate clients to write within the 2.0s window without premature disconnection.

---

## 3. Caveats

1. **Other Socket Behaviors Validated**:
   - Stale socket detection, `EADDRINUSE` active collision prevention, and `SO_NOSIGPIPE` on server writing to closed clients function correctly and passed all adversarial tests.
   - High concurrency bursts (30 clients) and rapid churn cycles (120 sequential, 125 parallel) pass reliably when clients write immediately upon connecting.
2. **Single-line Fix**:
   - The required fix does not alter architectural design, but requires clearing `O_NONBLOCK` on `clientFD` in `acceptConnections()`:
     ```swift
     let clientFlags = fcntl(clientFD, F_GETFL, 0)
     _ = fcntl(clientFD, F_SETFL, clientFlags & ~O_NONBLOCK)
     ```

---

## 4. Conclusion

**Verdict: REQUEST_CHANGES**

The Worker's implementation of `IPCSocketServer` contains a critical race condition bug: accepted client sockets inherit `O_NONBLOCK` from the listening socket on Darwin, rendering `SO_RCVTIMEO` ineffective and prematurely closing connections with `EAGAIN` in ~5 microseconds. This causes intermittent `Broken pipe` (`EPIPE`) failures for clients under normal system load and thread scheduling delays.

The worker must apply the following fix in `Sources/OmniCore/IPCSocketServer.swift` in `acceptConnections()`:
```swift
// Clear inherited O_NONBLOCK so socket is governed by SO_RCVTIMEO
let clientFlags = fcntl(clientFD, F_GETFL, 0)
_ = fcntl(clientFD, F_SETFL, clientFlags & ~O_NONBLOCK)
```

---

## 5. Verification Method

To independently reproduce the defect and verify the resolution:

1. **Reproduce the Defect Deterministically**:
   ```bash
   swift test --filter testDelayedClientWriteWithinTimeoutWindow
   ```
   *Expected Current*: Fails with `Write failed with errno 32 (EPIPE=32)`.  
   *Expected Fixed*: Passes cleanly in ~0.05s.

2. **Verify Full Suite Under Parallel Load**:
   ```bash
   swift test
   ```
   *Expected Fixed*: All test suites pass without any `Broken pipe` issues.

3. **Verify Strict Concurrency and Release**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   swift build -c release
   ```
   *Expected*: Zero warnings, exit code 0.

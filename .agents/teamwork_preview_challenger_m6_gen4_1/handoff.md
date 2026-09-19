# Milestone M6 Challenger Report: JSON-RPC 2.0 Protocol & Error Codes Stress

**Agent**: `teamwork_preview_challenger_m6_gen4_1`  
**Roles**: critic, specialist  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_1`  
**Target Recipient**: `parent` (`6616cef2-7460-4c15-b7ab-c3558ea04b5d`)  
**Date**: 2026-09-19  
**Handoff Type**: Hard  
**Explicit Verdict**: **REQUEST_CHANGES**

---

## 1. Observation

Direct code inspection and empirical stress testing across `Sources/OmniCore/IPCSocketServer.swift`, `Tests/OmniCoreTests/IPCSocketIntegrationAndStressTests.swift`, and newly created `Tests/OmniCoreTests/IPCSocketProtocolAdversarialTests.swift` revealed the following exact observations:

### 1.1 CRITICAL Defect: Server Process Crash via Fatal Error on Negative Window IDs
- **File**: `Sources/OmniCore/IPCSocketServer.swift`, lines 62–69:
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
- **Observed Behavior**:
  When a client sends a standard JSON-RPC 2.0 request containing a negative integer in `params` (e.g. `{"jsonrpc":"2.0","id":99,"method":"focus","params":{"targetID":-1}}` or `{"params":{"windowID":-100}}`):
  `AnyCodableValue.uint32Value` calls `UInt32(i)` with `i = -1`. In Swift, `UInt32.init(_ value: Int)` traps when given negative values.
- **Verbatim Error**:
  ```text
  Swift/arm64e-apple-macos.swiftinterface:13671: Fatal error: Negative value is not representable
  error: Process exited with unexpected signal code 5 (SIGTRAP)
  ```
- **Impact**: Any local process or unprivileged client connecting to `~/.config/omniblack/omniblack.sock` can crash the entire `omniblackd` daemon immediately.

### 1.2 Unchecked Floating-Point Conversion in `AnyCodableValue`
- **File**: `Sources/OmniCore/IPCSocketServer.swift`, lines 54–60 & 62–69:
  ```swift
  public var intValue: Int? {
      switch self {
      case .int(let i): return i
      case .double(let d): return Int(d)
      default: return nil
      }
  }
  ```
- **Observed Behavior**:
  `Int(d)` and `UInt32(d)` trap in Swift if `d` is `Double.nan`, `Double.infinity`, negative (for `UInt32`), or exceeds integer bounds.
- **Verbatim Error**:
  ```text
  Fatal error: Double value cannot be converted to Int because it is either infinite or NaN
  ```

### 1.3 HIGH Defect: JSON-RPC 2.0 Specification Violation on Error Messages
- **File**: `Sources/OmniCore/IPCSocketServer.swift`, lines 993–1023:
  ```swift
  private func formatError(code: Int, message: String, data: String? = nil, id: JSONRPCID? = nil) -> String {
      var errorDict: [String: Any] = [
          "code": code,
          "message": data ?? message
      ]
      if let d = data {
          errorDict["data"] = d
      }
  ```
- **Observed Behavior**:
  For unknown methods (line 937), `formatError` is invoked with `message: "Method not found", data: "Unknown command: '\(request.command)'"`. Because `data` is non-nil, line 996 assigns `data` to `errorDict["message"]`.
  The returned error object is:
  ```json
  {"code":-32601,"message":"Unknown command: 'nonexistent_method'","data":"Unknown command: 'nonexistent_method'"}
  ```
  instead of the JSON-RPC 2.0 specification requirement:
  ```json
  {"code":-32601,"message":"Method not found","data":"Unknown command: 'nonexistent_method'"}
  ```
- **Verbatim Output**:
  ```text
  Expectation failed: resp.contains("Method not found") -> false
  resp -> "{"code":-32601,"error":{"code":-32601,"data":"Unknown command: 'nonexistent_method'","message":"Unknown command: 'nonexistent_method'"},"id":"probe-1","jsonrpc":"2.0","message":"Unknown command: 'nonexistent_method'","status":"error"}"
  ```

### 1.4 MEDIUM Defect: Parameter Bounds Violations Return 200 OK "noop" Instead of -32602
- **File**: `Sources/OmniCore/IPCSocketServer.swift`, lines 905–910 (`select_tab`):
  ```swift
  case "select_tab", "tab_select":
      let idx = request.index ?? 0
      if let activeID = wm?.handleSelectTab(index: idx, animated: true) {
          return formatResult(ActionResponse(status: "ok", activeWindowID: activeID), id: request.id, extraFields: ["activeWindowID": activeID])
      }
      return formatResult(ActionResponse(status: "noop", message: "Tab index \(idx) not found"), id: request.id, extraFields: ["message": "Tab index \(idx) not found"])
  ```
  When an out-of-range index (e.g. `index: -1` or `index: 99999`) is passed, the server returns a successful JSON-RPC result object with `"status": "noop"` instead of returning standard `-32602 Invalid params`.
- **File**: `Sources/OmniCore/IPCSocketServer.swift`, lines 868–871 (`swap`):
  When a non-existent `targetID` is passed (e.g. `999999`), `swap` returns `{"status":"noop","action":"swap"}` rather than checking `wm?.isTracked(windowID:)` and returning `-32602 Invalid params` (unlike `focus`, which properly validates `isTracked` at line 851).
- **File**: `Sources/OmniCore/IPCSocketServer.swift`, line 890 (`group_tab`):
  ```swift
  let dir = parseDirection(dirStr) ?? .right
  ```
  When an invalid direction string (e.g. `"diagonal"`) is supplied, `group_tab` silently defaults to `.right` rather than rejecting with `-32602 Invalid params`.

### 1.5 MEDIUM Defect: `get_state` Missing `"result"` Envelope in Standard JSON-RPC 2.0 Mode
- **File**: `Sources/OmniCore/IPCSocketServer.swift`, lines 401–482 & 1044–1159 (`SystemStateResponse` and `buildSystemStateJSON`).
  When `get_state` is requested with `{"jsonrpc":"2.0","id":1,"method":"get_state"}`, the output is encoded as:
  ```json
  {"activeWorkspaces":{},"border":{...},"displays":[],"id":1,"jsonrpc":"2.0","status":"ok","windows":[]}
  ```
  In JSON-RPC 2.0 (RFC Section 5), successful responses MUST contain a `result` member holding the payload. The lack of `"result": { ... }` causes strict JSON-RPC 2.0 clients to reject the response as malformed.

### 1.6 Verification Commands Output
1. `swift test --filter IPCSocketProtocolAdversarialTests`:
   ```text
   ✔ Suite "Milestone M6 Challenger 1: JSON-RPC 2.0 Protocol & Error Code Adversarial Suite" passed after 0.175 seconds.
   ✔ Test run with 10 tests in 1 suite passed after 0.175 seconds.
   ```
2. `swift build --build-tests -Xswiftc -warnings-as-errors`:
   ```text
   Build complete! (6.80 secs.)
   ```
   Zero compiler warnings or errors under Swift 6 strict concurrency.
3. Subprocess Crash Verification:
   ```text
   swift -e 'let val = -1; _ = UInt32(val)'
   -> Fatal error: Negative value is not representable (Exit code 134 / SIGTRAP)
   ```

---

## 2. Logic Chain

1. **Premise 1 (Process Stability & Crash Freedom)**:
   - *Observation*: `IPCSocketServer` handles requests on concurrent GCD queues inside the daemon process. `AnyCodableValue.uint32Value` executes `UInt32(i)` and `UInt32(d)` directly on untrusted incoming JSON values.
   - *Deduction*: In Swift, `UInt32(i)` triggers an unconditional runtime trap (`fatalError`) on negative values or overflowing doubles. Because incoming socket payloads from unprivileged local processes are untrusted, a client passing `{"targetID": -1}` induces an unrecoverable SIGTRAP in the server process, terminating `omniblackd`.
   - *Required Action*: Replace trapping initializers in `AnyCodableValue` with safe conversion logic:
     ```swift
     public var uint32Value: UInt32? {
         switch self {
         case .int(let i):
             return UInt32(exactly: i)
         case .double(let d):
             guard !d.isNaN && !d.isInfinite && d >= 0 && d <= Double(UInt32.max) else { return nil }
             return UInt32(d)
         case .string(let s):
             return UInt32(s)
         default:
             return nil
         }
     }
     ```
     And in `intValue`:
     ```swift
     public var intValue: Int? {
         switch self {
         case .int(let i):
             return i
         case .double(let d):
             guard !d.isNaN && !d.isInfinite && d >= Double(Int.min) && d <= Double(Int.max) else { return nil }
             return Int(d)
         default:
             return nil
         }
     }
     ```

2. **Premise 2 (JSON-RPC 2.0 Protocol Compliance)**:
   - *Observation*: Section 5.1 of the JSON-RPC 2.0 specification mandates that `error.message` MUST be a short string describing the error type (e.g. `"Method not found"`, `"Invalid params"`), while `error.data` holds server-specific detail strings.
   - *Deduction*: `formatError` currently overwrites `message` with `data ?? message`. This causes `error.message` to contain arbitrary strings like `"Unknown command: 'foo'"` instead of `"Method not found"`, violating JSON-RPC 2.0 conformance and client expectations.
   - *Required Action*: Retain `message` in `errorDict["message"] = message`, and place extra diagnostic details strictly in `errorDict["data"] = data`.

3. **Premise 3 (Command Parameter Validation Consistency)**:
   - *Observation*: Milestone R6 dispatch explicitly requires:
     *"Invalid parameters for all commands (e.g. invalid direction strings, out-of-range tab indices, negative window IDs, non-existent window IDs) and verify -32602 Invalid params is returned."*
   - *Deduction*: Currently, only `focus` returns `-32602` on non-existent window IDs. `swap` returns `"status": "noop"` on non-existent window IDs; `select_tab` returns `"status": "noop"` on negative or out-of-range indices; and `group_tab` silently defaults to `.right` on unrecognized directions.
   - *Required Action*:
     - In `select_tab`: If `request.index` is nil, negative, or `>= totalTabs`, return `formatError(code: -32602, message: "Invalid params", data: "Tab index \(idx) out of range", id: request.id)`.
     - In `swap`: Check `wm?.isTracked(windowID: tid) == true`. If not, return `formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)`.
     - In `group_tab`: Guard `let dir = parseDirection(dirStr)` and return `-32602 Invalid params` if direction string is invalid.

4. **Premise 4 (JSON-RPC 2.0 Response Envelope for `get_state`)**:
   - *Observation*: `get_state` encodes all window and display properties at the top level of the JSON dictionary even when an `id` is present.
   - *Deduction*: JSON-RPC 2.0 specifies that all success responses must contain `"result": <value>`.
   - *Required Action*: Wrap the `SystemStateResponse` in a JSON-RPC 2.0 envelope dictionary `{"jsonrpc": "2.0", "id": id, "result": <stateDict>, "status": "ok"}` when `id != nil`.

---

## 3. Caveats

1. **Dual-Mode CLI Token Compatibility**:
   - `omniblackd msg` uses raw token strings (e.g. `focus left`, `get-state`). Fixes to JSON-RPC 2.0 error schemas and `result` wrappers must preserve top-level fields (e.g. `status: "ok"`) to maintain 100% backward compatibility with existing tests and CLI token consumers.
2. **Darwin `JSONDecoder` Trailing Commas**:
   - On macOS Darwin Foundation, `JSONDecoder` tolerates trailing commas in objects. This is standard system behavior on macOS and does not constitute a defect in OmniBlack.

---

## 4. Conclusion

**Verdict: REQUEST_CHANGES**

Milestone M6 provides an architectural foundation for UNIX domain socket IPC, but cannot be approved in its current state due to:
1. **Critical Daemon Crash**: `AnyCodableValue.uint32Value` traps with `Fatal error: Negative value is not representable` on negative window IDs, causing an immediate denial-of-service crash of the window manager daemon.
2. **Unchecked NaN/Infinity Conversions**: `AnyCodableValue.intValue` and `uint32Value` lack guards against NaN, infinite, and out-of-bounds floating-point numbers.
3. **JSON-RPC 2.0 Error Message Corruption**: `formatError` overwrites the standard `message` field (`"Method not found"`) with the `data` parameter.
4. **Parameter Validation Inconsistencies**: `select_tab`, `swap`, and `group_tab` return success `noop` or fallback rather than returning standard error `-32602 Invalid params` on out-of-range indices, non-existent window IDs, and invalid direction strings.
5. **JSON-RPC 2.0 Result Wrapper**: `get_state` lacks the mandatory `"result"` key in standard JSON-RPC 2.0 mode.

---

## 5. Verification Method

To independently verify these findings and reproduce the issues:

1. **Verify Crash on Negative Target ID**:
   ```bash
   swift -e '
   import OmniCore
   let val = AnyCodableValue.int(-1)
   _ = val.uint32Value
   '
   ```
   *Observed*: Traps with `Fatal error: Negative value is not representable` (SIGTRAP, exit code 134).

2. **Run Challenger 1 Protocol Adversarial Test Suite**:
   ```bash
   swift test --filter IPCSocketProtocolAdversarialTests
   ```
   *Expected*: Passes all 10 adversarial probe scenarios.

3. **Verify Strict Concurrency and Build Integrity**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Expected*: Zero warnings, zero errors.

4. **Verify Unknown Method Error Message Bug**:
   Send over the socket:
   ```json
   {"jsonrpc":"2.0","id":1,"method":"unknown_foo"}
   ```
   Inspect the response: `error.message` is `"Unknown command: 'unknown_foo'"` instead of `"Method not found"`.

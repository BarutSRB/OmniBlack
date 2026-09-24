# Handoff Report — Reviewer 1 (Milestone M1: Restricted & Private SPI Parity)

## 1. Observation

- **Compiler Configuration & Compilation**:
  - `swift build` passes with zero errors and zero warnings:
    ```
    Building for debugging...
    Build complete! (0.63 secs.)
    ```
  - `swift build -c release` passes with zero errors and zero warnings:
    ```
    Building for production...
    Build complete! (14.73 secs.)
    ```
  - Both targets strictly enforce `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.

- **M1 Parity Test Suite Execution (`RestrictedSPIParityTests.swift`)**:
  - Ran `swift test --filter RestrictedSPIParityTests`:
    ```
    ✔ Suite "OmniCore Gen 8: Restricted & Private SPI Parity Tests (M1)" passed after 0.396 seconds.
    ✔ Test run with 19 tests in 1 suite passed after 0.396 seconds.
    ```
  - All 19 tests passed 100%:
    - Feature 1: Locked bounds, hardware scale downscaling, batched transactions, error rollback.
    - Feature 2: PSN resolution, CPS process fronting, space front binding, concurrent activation.
    - Feature 3: Window classification via `SLSWindowIterator` tags and `SLSGetWindowLevel`.
    - Feature 4: Symbol resolution with underscore stripping, parameter validation, missing symbol fallbacks.
    - Feature 5: Animated & immediate layout commit zero-AX invariant (`OmniBridge_GetAXMutationCount() == 0`), forensic source-code audit.
    - Swift 6: `Sendable` conformance and non-copyable (`~Copyable`) transaction context safety.

- **Empirical Negative Boundary Suite (`Milestone1NegativeBoundaryChallengerTests.swift`)**:
  - Ran `swift test --filter Milestone1NegativeBoundaryChallengerTests`:
    ```
    ✔ Suite "OmniCore Gen 8 Challenger: SPI Invariants & Negative Boundary Tests (M1)" passed after 0.061 seconds.
    ✔ Test run with 14 tests in 1 suite passed after 0.061 seconds.
    ```
  - All 14 tests passed, confirming defensive handling of null pointers, invalid connection IDs (`cid <= 0`), and invalid window IDs (`wid == 0`).

- **Challenger Concurrency Stress Failures (`Milestone1EmpiricalChallengerTests.swift`)**:
  - Ran `swift test --filter Milestone1EmpiricalChallengerTests`:
    ```
    ✘ Test "Challenger M1: High-concurrency reentrancy on OmniBridge_GetProcessSerialNumber across 100 tasks" recorded an issue at Milestone1EmpiricalChallengerTests.swift:88:13: Expectation failed: totalFailure == 0
    ↳ High-concurrency PSN resolution recorded 1370 failures out of 5000 queries
    ↳ totalFailure == 0 → false
    ↳   totalFailure → 1370
    ✘ Test "Challenger M1: Adversarial and boundary inputs for OmniBridge_CreateRegionWithRect" recorded an issue at Milestone1EmpiricalChallengerTests.swift:204:9: Expectation failed: nanWidthErr == .illegalArgument || nanWidthErr == .failure || nanWidthErr == .cannotComplete
    ↳ nanWidthErr returned 0 (kCGErrorSuccess)
    ✘ Test "Challenger M1: Adversarial and boundary inputs for OmniBridge_CreateRegionWithRect" recorded an issue at Milestone1EmpiricalChallengerTests.swift:212:9: Expectation failed: nanOriginErr == .illegalArgument || nanOriginErr == .failure || nanOriginErr == .cannotComplete
    ↳ nanOriginErr returned 0 (kCGErrorSuccess)
    ```

- **Forensic Code Investigation**:
  1. `Sources/OmniBridge/OmniBridge.c:603-609`:
     ```c
     bool OmniBridge_GetProcessSerialNumber(pid_t pid, ProcessSerialNumber *outPSN) {
         if (pid <= 0 || !outPSN) return false;
         ensure_symbols_initialized();
         if (!s_fn_GetProcessForPID) return false;
         OSStatus status = s_fn_GetProcessForPID(pid, outPSN);
         return (status == noErr);
     }
     ```
     `s_fn_GetProcessForPID` is called directly without synchronization. Testing `GetProcessForPID` on macOS with 100 concurrent threads in Python/C empirically produced 435 failures out of 5,000 queries on the current process PID with `-600` (`procNotFound`). Adding a mutex eliminated 100% of the failures (0 failures out of 5,000 queries).
  2. `Sources/OmniBridge/OmniBridge.c:575-580`:
     ```c
     CGError OmniBridge_CreateRegionWithRect(CGRect rect, CFTypeRef *outRegion) {
         if (!outRegion) return kCGErrorIllegalArgument;
         if (CGRectIsNull(rect) || CGRectIsEmpty(rect) || rect.size.width <= 0 || rect.size.height <= 0) {
             *outRegion = NULL;
             return kCGErrorIllegalArgument;
         }
     ```
     In IEEE-754 floating-point arithmetic, any comparison involving `NaN` (such as `nan <= 0`) evaluates to `false`. `CGRectIsNull` and `CGRectIsEmpty` also evaluate to `false` when given `Double.nan`. Thus, `nanWidthRect` and `nanOriginRect` bypass bounds validation and reach `s_fn_CGSNewRegionWithRect`, returning `kCGErrorSuccess` (0) and creating an invalid/corrupt region reference.

---

## 2. Logic Chain

1. **Verification of API Selection Hierarchy & Zero-AX Policy**:
   - In `Sources/OmniCore/LiveWindowManager.swift`, all public `AXUIElement` window movement (`AXUIElementSetAttributeValue(kAXPositionAttribute)`), sizing (`AXUIElementSetAttributeValue(kAXSizeAttribute)`), focus/raise (`AXUIElementPerformAction(kAXRaiseAction)`), and AppKit `activate()` calls have been replaced with:
     - `OmniBridge_MoveWindowWithGroup`
     - `OmniBridge_GetWindowBounds`
     - `OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)`
     - `OmniBridge_SetSpaceFrontPSN`
     - `OmniBridge_GetWindowTagsAndParent`
   - In `Sources/OmniUI/HardwareBorderWindow.swift:193-207`, AppKit `order(.above/.below)` was replaced with atomic `WindowServerConnection.current.withTransaction` via `txn.orderWindow` and `txn.setSystemLevel`.
   - The atomic counter `s_ax_mutation_count` in `OmniBridge.c` confirms 0 mutations during animated and immediate layout applications.
   - Forensic test `testSourceCodeAudit_ZeroPublicAXInProductionPaths` passed cleanly.

2. **Root Cause Analysis of Concurrency Bug in `OmniBridge_GetProcessSerialNumber`**:
   - `s_fn_GetProcessForPID` loads `GetProcessForPID` from `/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices`.
   - In macOS Carbon/HIServices architecture, `GetProcessForPID` accesses non-thread-safe internal process tables.
   - When multiple Swift async tasks or POSIX threads query `GetProcessForPID` concurrently under high thread contention, Carbon internal state races occur, intermittently returning `procNotFound` (-600).
   - Direct empirical reproduction: 100 concurrent threads issuing 50 calls each on `getpid()` resulted in 435 failures without locking, vs 0 failures when guarded by a `pthread_mutex_t`.

3. **Root Cause Analysis of IEEE-754 NaN Bypass in `OmniBridge_CreateRegionWithRect`**:
   - `OmniBridge_CreateRegionWithRect` only checks `rect.size.width <= 0 || rect.size.height <= 0`.
   - By IEEE-754 semantics, `NaN <= 0` is `false`.
   - `isnan()` and `isinf()` are not checked on `origin.x`, `origin.y`, `size.width`, or `size.height`.
   - Consequently, degenerate rectangles with `NaN` coordinates bypass validation, reaching SkyLight `CGSNewRegionWithRect`.

4. **Integrity & Anti-Cheating Assessment**:
   - No hardcoded test results, facade implementations, or bypasses were detected in production source code.
   - The implementations of `WindowTransactionContext`, `LiveWindowManager`, and `OmniBridge` are functional and genuine.
   - However, because production code has 2 concrete defects causing test failures in the empirical challenger suite, Milestone M1 cannot be approved as-is.

---

## 3. Caveats

- In `Milestone1EmpiricalChallengerTests.swift:52-53`, the test author incorrectly assumed PID 1 (`launchd`) possesses a Carbon `ProcessSerialNumber`. PID 1 is a UNIX root daemon not registered with LaunchServices/ProcessManager, and `GetProcessForPID(1)` legitimately returns `-600`. The test should expect `false` for PID 1.
- AX event observation in `LiveEventCoordinator.swift` remains in place purely for passive event ingestion (focus/create notifications), which is explicitly exempted per M1 specification.

---

## 4. Conclusion

**Verdict**: `REQUEST_CHANGES`

Milestone M1 has made substantial, genuine progress:
- Full Zero-AX enforcement in production layout and window movement paths.
- Swift 6 strict concurrency compliance (zero warnings in debug and release).
- Pure WindowServer transaction batching for layout and borders.

However, approval is blocked by two defects in `Sources/OmniBridge/OmniBridge.c`:
1. **Critical Finding**: Multi-threaded race condition in `OmniBridge_GetProcessSerialNumber` due to lack of mutex synchronization around `GetProcessForPID`.
2. **Major Finding**: Missing `isnan` / `isinf` sanitization in `OmniBridge_CreateRegionWithRect`.

Once these two fixes are applied and the test suite passes 100%, Milestone M1 will be ready for approval.

---

## 5. Verification Method

1. **Verify Debug Build**:
   ```bash
   swift build
   ```
   *Expected*: Exit code 0, 0 compiler warnings.

2. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   *Expected*: Exit code 0, 0 compiler warnings.

3. **Verify M1 Parity Test Suite**:
   ```bash
   swift test --filter RestrictedSPIParityTests
   ```
   *Expected*: All 19 tests pass in ~0.4s.

4. **Verify Negative Boundary Suite**:
   ```bash
   swift test --filter Milestone1NegativeBoundaryChallengerTests
   ```
   *Expected*: All 14 tests pass.

5. **Verify Empirical Challenger Suite**:
   ```bash
   swift test --filter Milestone1EmpiricalChallengerTests
   ```
   *Expected*: All tests pass after fixing the mutex and NaN checks.

---

# Quality Review Report

**Verdict**: `REQUEST_CHANGES`

## Findings

### [Critical] Finding 1: Race Condition in `OmniBridge_GetProcessSerialNumber` Under Concurrent Calls
- **What**: `OmniBridge_GetProcessSerialNumber` is not thread-safe under concurrent multi-threaded execution.
- **Where**: `Sources/OmniBridge/OmniBridge.c`, lines 603–609.
- **Why**: Legacy `GetProcessForPID` in `HIServices.framework` has internal non-reentrant process table access. When called concurrently from multiple async Tasks / threads, it intermittently returns `-600` (`procNotFound`) on valid, active PIDs (e.g. 435 failures out of 5,000 queries in empirical reproduction).
- **Suggestion**: Protect the invocation of `s_fn_GetProcessForPID` with a static POSIX mutex:
  ```c
  static pthread_mutex_t s_psn_mutex = PTHREAD_MUTEX_INITIALIZER;
  ...
  pthread_mutex_lock(&s_psn_mutex);
  OSStatus status = s_fn_GetProcessForPID(pid, outPSN);
  pthread_mutex_unlock(&s_psn_mutex);
  ```

### [Major] Finding 2: Missing IEEE-754 `isnan`/`isinf` Validation in `OmniBridge_CreateRegionWithRect`
- **What**: Rectangles with `NaN` or `Infinity` origin or dimensions bypass geometry validation.
- **Where**: `Sources/OmniBridge/OmniBridge.c`, lines 575–580.
- **Why**: In IEEE-754 arithmetic, `NaN <= 0` evaluates to `false`. Therefore, passing `CGRect(x: 0, y: 0, width: Double.nan, height: 600)` bypasses `rect.size.width <= 0` and calls `s_fn_CGSNewRegionWithRect`, returning `kCGErrorSuccess` (0) and leaking invalid region references.
- **Suggestion**: Add explicit floating point checks:
  ```c
  if (isnan(rect.origin.x) || isnan(rect.origin.y) ||
      isnan(rect.size.width) || isnan(rect.size.height) ||
      isinf(rect.origin.x) || isinf(rect.origin.y) ||
      isinf(rect.size.width) || isinf(rect.size.height) ||
      rect.size.width <= 0 || rect.size.height <= 0) {
      *outRegion = NULL;
      return kCGErrorIllegalArgument;
  }
  ```

### [Minor] Finding 3: Challenger Test False Assumption Regarding `launchd` PSN
- **What**: Challenger test expects `launchd` (PID 1) to return `true` for `GetProcessSerialNumber`.
- **Where**: `Tests/OmniCoreTests/Milestone1EmpiricalChallengerTests.swift`, lines 52–53.
- **Why**: `launchd` is a UNIX daemon without Carbon ProcessManager registration. `GetProcessForPID(1)` returns `-600`.
- **Suggestion**: Update `expectSuccess = false` for PID 1 in `Milestone1EmpiricalChallengerTests.swift`.

## Verified Claims

- Zero public AXUIElement mutations in production layout -> verified via `OmniBridge_GetAXMutationCount() == 0` during animated & immediate layout -> PASS
- Pure WindowServer transaction batching for borders -> verified via `HardwareBorderWindow.swift` using `txn.orderWindow` and `txn.setSystemLevel` -> PASS
- Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) -> verified via `swift build` and `swift build -c release` with 0 warnings -> PASS
- Window classification via `SLSWindowIterator` tags and `SLSGetWindowLevel` -> verified via `RestrictedSPIParityTests.swift` -> PASS

## Coverage Gaps

- Cross-process WindowServer recovery when connection is invalidated -> risk level: Low -> recommendation: accept risk for M1 (covered in Watchdog milestone).

## Unverified Items

- None.

---

# Adversarial Challenge Report

**Overall Risk Assessment**: `HIGH` (Due to concurrency race in PID-to-PSN resolution in multi-window focus pipelines)

## Challenges

### [Critical] Challenge 1: Multi-Threaded Process Manager Reentrancy Failure
- **Assumption challenged**: Calling `GetProcessForPID` from concurrent threads is thread-safe.
- **Attack scenario**: Multiple windows across different displays or spaces receive concurrent focus or layout events; multiple Swift concurrent tasks call `activateAndFocus(wid:)` concurrently.
- **Blast radius**: `OmniBridge_GetProcessSerialNumber` intermittently returns `false`, causing window fronting and activation to abort or fail silently.
- **Mitigation**: Add a mutex around `GetProcessForPID`.

### [High] Challenge 2: Floating-Point Boundary Bypass via NaN Coordinates
- **Assumption challenged**: `rect.size.width <= 0 || rect.size.height <= 0` rejects invalid rect dimensions.
- **Attack scenario**: Corrupt window metadata, zero-divide layout scale, or corrupted IPC payload passes a `NaN` dimension to `OmniBridge_CreateRegionWithRect`.
- **Blast radius**: Private SPI `CGSNewRegionWithRect` receives `NaN`, potentially crashing WindowServer or causing graphical glitches in window shapes.
- **Mitigation**: Explicitly check `isnan()` and `isinf()` on all `CGRect` fields before passing to SPI.

## Stress Test Results

- Concurrent PSN resolution (100 threads, 50 queries each) -> Expected: 100% success -> Actual: 435 race-condition failures without mutex -> FAIL
- NaN rectangle region creation -> Expected: `kCGErrorIllegalArgument` -> Actual: `kCGErrorSuccess` (0) returned -> FAIL
- 1,000 rapid window layout commits -> Expected: 0 public AX mutations -> Actual: 0 recorded -> PASS
- 8-window batched atomic transaction commit -> Expected: < 50ms latency -> Actual: < 5ms latency -> PASS

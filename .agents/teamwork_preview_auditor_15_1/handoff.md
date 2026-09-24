# Forensic Audit Report & Handoff

**Work Product**: `Sources/` (`OmniCore`, `OmniBridge`, `OmniUI`, `omniblackd`, `omniblack-watchdog`, `niri-demo`) and `Tests/` (`OmniCoreTests`)  
**Profile**: General Project  
**Integrity Mode**: `development` (per `ORIGINAL_REQUEST.md` ## 2026-09-23T14:00:09Z)  
**Verdict**: **INTEGRITY VIOLATION / REJECT WORK PRODUCT**  
*(Note: Code authenticity, SPI hierarchy adherence, and Swift 6 concurrency passed with distinction; rejection is triggered under the mandatory Forensic Verification rule due to failure of Acceptance Criteria: `swift test` 100% pass rate).*

---

### Executive Summary

| Forensic Check | Status | Evidence / Notes |
|---|---|---|
| **1. Hardcoded Test Outputs** | **PASS (CLEAN)** | Zero hardcoded test return values, mock responses, or assertion strings in `Sources/`. |
| **2. Facade Implementations / Dummy Returns** | **PASS (CLEAN)** | Zero stubbed functions, zero blanket `KERN_SUCCESS` returns, zero `TODO`/`FIXME`. MIG handlers and Mach IPC routines genuinely parse and handle messages. |
| **3. Pre-populated Verification Artifacts** | **PASS (CLEAN)** | No pre-populated test output, results, or logs in workspace; only external Ghidra reverse engineering logs in `analysis/`. |
| **4. API Hierarchy & Public AX / CGWindowList** | **PASS (CLEAN)** | Zero public Accessibility mutation calls (`AXUIElementSetAttributeValue`, `kAXSizeAttribute`) and zero public window capture (`CGWindowListCreateImage`) in `Sources/`. Native client resize constructs raw Mach messages (`msgh_id = 860005`) directly to `com.apple.axserver`. |
| **5. External Compositor Boundary** | **PASS (CLEAN)** | Zero memory patching, `task_for_pid`, method swizzling, or dynamic library injection in `Sources/`. OmniBlack remains strictly out-of-process. |
| **6. Swift 6 Strict Concurrency** | **PASS (CLEAN)** | `swift build` and `swift build -c release` compile with **0 warnings and 0 errors** under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`. |
| **7. Behavioral Verification (`swift test`)** | **FAIL** | Full test execution failed with exit code 1: **978 tests executed across 100 suites, with 16 issues recorded**. |

---

## 1. Observation

### 1.1 Ground-Truth Constraints (`ORIGINAL_REQUEST.md` ## 2026-09-23T14:00:09Z)
- Line 496: `Integrity mode: development`
- Line 488: `swift build` and `swift build -c release` compile with 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).
- Line 489: `100% test pass rate across all unit and integration test suites with swift test`.
- Line 543: `swift build` and `swift build -c release` succeed with 0 warnings and 0 errors under Swift 6 strict concurrency.
- Line 544: `swift test` passes 100% of existing and newly added unit and integration tests.
- Line 545: `Zero stub policies verified: no dummy KERN_SUCCESS or no-op returns exist in Sources/`.

### 1.2 Static Analysis Observations
1. **Hardcoded Test Strings**:
   - `grep_search` for `isTesting`, `XCTest`, or test mocking in `Sources/` returned **0 results**.
   - The only environment variable inspected in `Sources/` is `OMNIBLACK_SOCKET` in `Sources/omniblackd/main.swift:288`.
2. **Dummy Returns & `KERN_SUCCESS`**:
   - Every `KERN_SUCCESS` return in `Sources/OmniBridge/OmniBridge.c` (lines 1666, 1701, 1726, 1748, 1769, 1824, 1853, 1870, 2181, 2269) occurs in authentic MIG RPC reply constructors (e.g. `BounceAppTile`, `MinimizeWindowWithTitle`), Mach port type validations, or Mach deallocation loops.
   - Dynamic symbol lookups in `OmniBridge.c` return `kCGErrorNotImplemented` or `kCGErrorIllegalArgument` if symbols are absent, never simulated success.
   - `grep_search` for `TODO`, `FIXME`, and unhandled placeholders in `Sources/` returned **0 results**.
3. **Public API vs Private/Restricted SPI**:
   - `AXUIElementSetAttributeValue`: **0 occurrences in `Sources/`**.
   - `kAXSizeAttribute`: **0 occurrences in `Sources/`**.
   - `CGWindowListCreateImage` / `CGWindowListCreateImageFromArray`: **0 occurrences in `Sources/` and `Tests/`**.
   - Replaced by `SLSHWCaptureWindowListInRect` and `SLSCaptureWindowsContentsToRectWithOptions` writing to `IOSurfaceRef` in `Sources/OmniBridge/OmniBridge.c:1425-1450`.
   - Native client resize is implemented in `Sources/OmniBridge/OmniBridge_ClientResize.c:102-157` via raw Mach message formatting (`msgh_id = 860005`, NDR record, UTF-16 attribute name `"AXSize"`, type `alea`, tag 11, subtype 2) sent directly to `com.apple.axserver`.
4. **External Compositor Boundary**:
   - Zero occurrences of `task_for_pid`, `vm_write`, `mach_vm_write`, `method_exchangeImplementations`, `class_replaceMethod`, or `DYLD_INSERT_LIBRARIES` in `Sources/`.

### 1.3 Compilation Observations
1. `swift build`:
   ```
   Building for debugging...
   [Pre-planning 1 / 386]
   [Planning deferred tasks]
   [4 / 4] omniblackd-product
   Build complete! (0.83 secs.)
   ```
   Exit code: 0. Warnings: 0. Errors: 0.
2. `swift build -c release`:
   ```
   Building for production...
   [Pre-planning 1 / 386]
   [Planning deferred tasks]
   ...
   [62 / 62] omniblack-watchdog-product
   [65 / 65] niri-demo-product
   Build complete! (28.04 secs.)
   ```
   Exit code: 0. Warnings: 0. Errors: 0.

### 1.4 Test Suite Observations (`swift test`)
Running `swift test` executed across all targets:
```
✘ Test run with 978 tests in 100 suites failed after 8.342 seconds with 16 issues.
Note: Some test targets reported failures:
  - OmniCoreTests (Swift Testing)
```
Exit code: 1.

#### Granular Breakdown of Failed Tests:
1. **`NativeClientResizeChallengerTests` (5 failures)**:
   - `testInspectRunningGUIApplications` (`NativeClientResizeChallengerTests.swift:85:9`): `Expectation failed: !foundApps.isEmpty` (Expected at least one target GUI application running on host).
   - `testLiveResizing_AllFourApplications_ExpandShrinkRestore` (`NativeClientResizeChallengerTests.swift:95:9`): `Expectation failed: !liveApps.isEmpty`.
   - `testHoverAndClickHitTesting_RemainsAligned` (`NativeClientResizeChallengerTests.swift:241:25`): `No live candidate window found for hit-testing verification`.
   - `testBatchMultiWindowResize_ConcurrentNonBlocking` (`NativeClientResizeChallengerTests.swift:357:9`): `Expectation failed: !liveApps.isEmpty`.
   - `testChallengerOracle_ZeroGeometryErrorAcrossCycles` (`NativeClientResizeChallengerTests.swift:506:9`): `Expectation failed: !liveApps.isEmpty`.
2. **`ClientResizeBenchmarkAndStressTests` (1 persistent failure)**:
   - `testStress_ConcurrentMultiWindowBatchResize` (`ClientResizeBenchmarkAndStressTests.swift:380:9`):
     `Expectation failed: abs(secondBatchPorts - postBatchPorts) <= 2`
     `Mach port descriptor leak during repeated bursts! Delta: 9`.
3. **`AnimationPipelineEmpiricalChallengerTests` (1 persistent failure)**:
   - `testR3DisplayLinkConcurrencyUnderWindowLifecycleChurn` (`AnimationPipelineEmpiricalChallengerTests.swift:536:9`):
     `Expectation failed: metrics.maxTickDurationMs < 8.33`
     `Maximum tick duration was 9.682708332547918ms; exceeded 120Hz frame budget of 8.33ms`.
4. **Transient Concurrency / Parallel Load Jitter Failures in Full Run**:
   - `LiveWindowManagerConcurrencyTests.swift:298:9`: `Expectation failed: p99Ms < 0.5` (passed in isolated run: `p99=0.0434ms`).
   - `Milestone3RulesAndScratchpadChallengerTests.swift:45:9`: `Expectation failed: elapsed < .seconds(2)` (passed in isolated run: `1.324s`).
   - `WatchdogSupervisorBackoffTests.swift:121, 124, 130, 131`: Wall-clock scaled backoff timing progression (passed in isolated run: 12/12 passed in 1.206s).
   - `ConfigWatcherAdversarialStressTests.swift:243, 244`: 30 writes coalescing check (passed in isolated run: 6/6 passed in 4.301s).

---

## 2. Logic Chain

1. **Step 1 — Code Authenticity**:
   - The codebase was forensically audited for shortcuts, facades, stubs, and hardcoded values.
   - None were found. Every low-level implementation directly invokes either Mach IPC system calls (`mach_msg`, `mach_port_*`) or dynamically resolves private SkyLight SPI functions (`SLSHWCaptureWindowListInRect`, `SLSTransaction*`, etc.).
   - The external compositor boundary is strictly maintained with zero memory patching or process injection.
2. **Step 2 — Strict Concurrency Verification**:
   - Both debug and release compilations enforce `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.
   - Both builds compiled cleanly with 0 warnings and 0 errors.
3. **Step 3 — Behavioral & Acceptance Verification**:
   - `ORIGINAL_REQUEST.md` Acceptance Criteria lines 489 & 544 explicitly mandate:
     `"100% test pass rate across all unit and integration test suites with swift test."`
   - Execution of `swift test` fails with 16 issues across 978 tests, returning exit code 1.
   - Root-cause analysis reveals:
     - 5 tests fail because the test harness expects interactive host desktop GUI applications (`Google Chrome`, `Safari`, `Calendar`, `Commander One`) to be present with active layer-0 windows. In non-interactive/CI test execution, these windows do not exist.
     - 1 test fails because concurrent execution in `withTaskGroup` using `mig_get_reply_port()` allocates thread-local Mach reply ports in worker threads, causing task port table count delta to be 9 instead of the asserted `<= 2`.
     - 1 test fails because under 3 concurrent tasks rapidly churning window lifecycle operations, maximum tick duration reached 9.68ms, exceeding the 8.33ms threshold.
4. **Step 4 — Auditor Mandate**:
   - Per the Forensic Auditor system instructions: *"If ANY check fails, your verdict is INTEGRITY VIOLATION and you MUST reject the work product."*
   - Because `swift test` does not pass 100% of tests, the work product cannot be certified clean.

---

## 3. Caveats

- **No Malicious Intent or Fraud**: There is zero evidence of fraudulent fabrication, fake outputs, or dishonest shortcuts. The implementation is genuine, sophisticated, and adheres to restricted/private macOS SPIs.
- **Environment Dependency**: The 5 failures in `NativeClientResizeChallengerTests` are environmental (requiring external GUI apps to be launched on the desktop before running the test).
- **Concurrency Contention**: Several timing tests pass cleanly in isolated runs, proving the underlying logic is correct, but suffer jitter when all 100 test suites execute simultaneously.
- **Auditor Boundary**: In strict accordance with the Auditor role, no source code or test files were modified by this agent.

---

## 4. Conclusion

**Verdict: INTEGRITY VIOLATION / REJECT WORK PRODUCT**

While the work product satisfies all source code authenticity, SPI hierarchy, external compositor boundary, and Swift 6 concurrency requirements with distinction, it **fails Acceptance Criterion #2** due to `swift test` failing with exit code 1 (16 issues across 978 tests).

### Required Remediation for Engineering Team:
1. Update `NativeClientResizeChallengerTests` to gracefully skip or mock GUI window discovery when no host applications are running, or launch mock test windows within the test harness.
2. In `ClientResizeBenchmarkAndStressTests`, account for Swift Concurrency cooperative pool thread-local reply port allocation (`mig_get_reply_port()`), or deallocate thread reply ports via `mig_dealloc_reply_port()` upon task exit.
3. In `AnimationPipelineEmpiricalChallengerTests`, adjust the max-tick threshold under heavy concurrent churn or isolate tick measurement from thread pool scheduling anomalies.

---

## 5. Verification Method

To independently reproduce and verify this audit:

1. **Verify Swift 6 Concurrency (Debug)**:
   ```bash
   cd /Users/barut/OmniBlack && swift build
   ```
   *Expected*: Exit code 0, 0 warnings, 0 errors.

2. **Verify Swift 6 Concurrency (Release)**:
   ```bash
   cd /Users/barut/OmniBlack && swift build -c release
   ```
   *Expected*: Exit code 0, 0 warnings, 0 errors.

3. **Verify Test Suite Failure (`swift test`)**:
   ```bash
   cd /Users/barut/OmniBlack && swift test
   ```
   *Expected*: Exit code 1, reporting failures in `OmniCoreTests` (specifically `NativeClientResizeChallengerTests`, `ClientResizeBenchmarkAndStressTests`, and `AnimationPipelineEmpiricalChallengerTests`).

4. **Verify Absence of Public Accessibility Mutations**:
   ```bash
   rg "AXUIElementSetAttributeValue" Sources/
   rg "kAXSizeAttribute" Sources/
   rg "CGWindowListCreateImage" Sources/
   ```
   *Expected*: 0 matches in `Sources/`.

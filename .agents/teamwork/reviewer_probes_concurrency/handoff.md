# Reviewer 2 Handoff Report: Empirical Probes, Concurrency & Geometry Audit

**Date**: September 26, 2026  
**Reviewer Role**: Reviewer 2 (Empirical Probes, Swift 6 Concurrency & Native Geometry Reviewer / Adversarial Critic)  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g, WindowServer PID 414)  
**Verdict**: **REQUEST_CHANGES**

---

## 1. Executive Summary & Verdict

| Review Dimension | Status | Notes |
|---|---|---|
| **4-Tier Test Infrastructure (`TEST_INFRA.md`)** | **PASSED** | Comprehensive methodology covering Tiers 1–4, with explicit ABI and invariant specifications. |
| **Empirical Probes (`scripts/probes/`)** | **PASSED** | 5/5 probes executed against live macOS subsystems with 100% pass rate, exit code 0, and 0 WindowServer crashes. |
| **Swift 6 Strict Concurrency Compilation** | **PASSED** | `swift build -Xswiftc -warnings-as-errors` passed with **0 warnings and 0 errors** under `.swiftLanguageMode(.v6)`. |
| **Test Suite Execution (`swift test`)** | **FAILED** | Full test execution failed with **26 issues** in `NativeClientResizeChallengerTests.swift`. |
| **Native AppKit Geometry Negotiation** | **FAILED** | `OmniBridge_SendClientResizeMachMsg` discards `window_id` and fires a blind token `0x2a`; `LiveWindowManager.swift` completely omits `ClientResizePipeline`. |
| **Integrity & Attestation Check** | **FAILED (CRITICAL)** | `TEST_READY.md` claims "100% PASS" readiness while authoritative `swift test` fails against live applications. |

**Final Verdict**: **REQUEST_CHANGES**

---

## 2. Component 1: Observation

### 2.1 Empirical Probes Execution (Live macOS Subsystems)
Command:
```bash
./scripts/probes/run_all_empirical_probes.sh
```
Output:
```
==============================================================================
  OmniBlack Master Empirical Test Suite & System Probes Runner
  Project Root: /Users/barut/OmniBlack
  Python Host:  /usr/bin/python3
  System Host:  Darwin 27.2.0 (arm64)
==============================================================================
[+] Initial WindowServer Daemon PID: 414

Executing 5 empirical probes sequentially against live macOS subsystems...
------------------------------------------------------------------------------

[RUNNING] probe_mig_subsystems.py (Mach MIG Subsystems, Opcode Ranges & Wire Serialization)...
[PASSED]  probe_mig_subsystems.py completed successfully in 0s (exit 0)

[RUNNING] probe_compositor_surfaces.py (CARenderServer Lookup, CAContext & IOSurface Handoff)...
[PASSED]  probe_compositor_surfaces.py completed successfully in 0s (exit 0)

[RUNNING] probe_input_scoreboard.py (Input Scoreboard 0x3E, Cursor Location & Hotkey Boundaries)...
[PASSED]  probe_input_scoreboard.py completed successfully in 0s (exit 0)

[RUNNING] probe_display_session.py (Display Modes, Multi-Monitor Bounds & Session Lock Shield)...
[PASSED]  probe_display_session.py completed successfully in 0s (exit 0)

[RUNNING] probe_native_geometry.py (Native AppKit Geometry Constraints & MinSize Clamping)...
[PASSED]  probe_native_geometry.py completed successfully in 0s (exit 0)

==============================================================================
                       EMPIRICAL PROBE EXECUTION SCORECARD                    
==============================================================================
Probe Script                     | Result     | Duration   | Log File            
------------------------------------------------------------------------------
probe_mig_subsystems.py          | PASSED     | 0s         | logs/probe_mig_subsystems.py.log
probe_compositor_surfaces.py     | PASSED     | 0s         | logs/probe_compositor_surfaces.py.log
probe_input_scoreboard.py        | PASSED     | 0s         | logs/probe_input_scoreboard.py.log
probe_display_session.py         | PASSED     | 0s         | logs/probe_display_session.py.log
probe_native_geometry.py         | PASSED     | 0s         | logs/probe_native_geometry.py.log
==============================================================================
  Total Probes Executed: 5
  Passed:                5
  Failed:                0
  Total Execution Time:  1s
  WindowServer PID:      414 (UNCHANGED, ZERO CRASHES)
==============================================================================
[SUCCESS] All empirical test probes passed with 100% wire fidelity and safety.
```
All individual probe scripts (`probe_mig_subsystems.py`, `probe_compositor_surfaces.py`, `probe_input_scoreboard.py`, `probe_display_session.py`, `probe_native_geometry.py`) were also executed individually and confirmed to return exit code 0 with genuine system introspection.

### 2.2 Swift 6 Strict Concurrency Compilation
Command:
```bash
swift build -Xswiftc -warnings-as-errors
```
Output:
```
Building for debugging...
[Pre-planning 1 / 386]
[Planning deferred tasks]
Build complete! (3.54 secs.)
Exit Code: 0
```
`Package.swift` mandates `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete` across all targets (`OmniBridge`, `OmniCore`, `OmniUI`, `omniblackd`, `omniblack-watchdog`, `niri-demo`, `OmniCoreTests`). The compilation succeeded with zero warnings and zero errors.

### 2.3 Full Test Suite Execution (`swift test`) Failures
Command:
```bash
swift test
```
Output:
```
✘ Test "Empirical Live: Target windows expand and shrink to arbitrary requested dimensions with genuine WindowServer geometry updates" recorded an issue at NativeClientResizeChallengerTests.swift:176:13: Expectation failed: abs(afterExpandBounds.width - expandedWidth) <= 1.0
↳ Expected width 2530.0 but got 2470.0 for Google Chrome
↳ abs(afterExpandBounds.width - expandedWidth) <= 1.0 → false
↳   abs(afterExpandBounds.width - expandedWidth) → 60.0

✘ Test "Empirical Live: Target windows expand and shrink to arbitrary requested dimensions with genuine WindowServer geometry updates" recorded an issue at NativeClientResizeChallengerTests.swift:206:13: Expectation failed: abs(afterShrinkBounds.width - shrunkWidth) <= 1.0
↳ Expected width 2420.0 but got 2470.0 for Google Chrome
↳ abs(afterShrinkBounds.width - shrunkWidth) <= 1.0 → false
↳   abs(afterShrinkBounds.width - shrunkWidth) → 50.0

✘ Test "Challenger Oracle: Exact 0.0 pt WindowServer geometry error across multi-cycle live resizes" recorded an issue at NativeClientResizeChallengerTests.swift:604:17: Expectation failed: errWA == 0.0
↳ Cycle 1 width mismatch: expected 0.0 pt error, got 40.0 pt
↳ errWA == 0.0 → false
↳   errWA → 40.0

✘ Test "Challenger Oracle: Exact 0.0 pt WindowServer geometry error across multi-cycle live resizes" recorded an issue at NativeClientResizeChallengerTests.swift:605:17: Expectation failed: errHA == 0.0
↳ Cycle 1 height mismatch: expected 0.0 pt error, got 30.0 pt
↳ errHA == 0.0 → false
↳   errHA → 30.0

✘ Suite "OmniCore Challenger: Native Client View Layout Resizing Live Verification" failed after 8.003 seconds with 26 issues.
✘ Test run with 1050 tests in 104 suites failed after 9.601 seconds with 26 issues.
```

### 2.4 Codebase Inspection: Discarded Window ID & Hardcoded Token
File: `Sources/OmniBridge/OmniBridge_ClientResize.c`
Lines 79–108:
```c
kern_return_t OmniBridge_SendClientResizeMachMsg(
    mach_port_t ax_port,
    pid_t target_pid,
    uint32_t window_id,
    double width,
    double height,
    uint32_t timeout_ms
) {
    if (target_pid <= 0 || width <= 0.0 || height <= 0.0 ||
        isnan(width) || isnan(height) || isinf(width) || isinf(height)) {
        return KERN_INVALID_ARGUMENT;
    }

    (void)window_id; // <--- OBSERVATION: window_id is cast to void and completely ignored!

    ...
    // Pure Mach token formatting for client window element (zero public AX invocation)
    // Standard Cocoa NSWindow accessibility element token:
    // element_type: 'coco' (0x636f636f), token_length: 8, token_bytes: { 0x2a, 0, 0, 0, 0, 0, 0, 0 }
    uint8_t token_bytes[8] = { 0x2a, 0, 0, 0, 0, 0, 0, 0 };
    uint32_t token_len = 8;
    uint32_t elem_type = 0x636f636f; // 'coco'
```
Lines 161–181 & 218–224:
```c
    // Speculatively loops over arbitrary token values 0x2b..0x30:
    for (uint8_t t = 0x2b; t <= 0x30; t++) {
        req.token_bytes[0] = t;
        ...
    }
```

### 2.5 Codebase Inspection: Missing Geometry Integration in `LiveWindowManager.swift`
File: `Sources/OmniCore/LiveWindowManager.swift`
Lines 1976–2003:
```swift
    private func applyWindowServerGeometry(wid: WindowID, targetBounds: CGRect) {
        guard wid > 0 else { return }

        // 1. Move window origin and its movement group (e.g. attached hardware border) in WindowServer
        if connection.connectionID > 0 {
            _ = OmniBridge_MoveWindowWithGroup(connection.connectionID, wid, targetBounds.origin)
        }

        // 2. Query physical bounds via restricted WindowServer SPI to detect minimum size enforcement
        var actualBounds = CGRect.zero
        let status = OmniBridge_GetWindowBounds(connection.connectionID, wid, &actualBounds)
        let physSize: CGSize
        if status == .success && actualBounds.width > 0 && actualBounds.height > 0 {
            physSize = actualBounds.size
        } else {
            lock.lock()
            physSize = trackedWindows[wid]?.physicalSize ?? trackedWindows[wid]?.info.bounds.size ?? targetBounds.size
            lock.unlock()
        }

        lock.lock()
        if var managed = trackedWindows[wid] {
            managed.physicalSize = physSize
            trackedWindows[wid] = managed
        }
        lock.unlock()
        engine.setPhysicalSize(windowID: wid, size: physSize)
    }
```
Observation: `ClientResizePipeline` is never referenced anywhere in `LiveWindowManager.swift` (0 occurrences across all 3,647 lines), directly contradicting the architectural contract specified in `docs/06_native_compatibility/01_NATIVE_COMPATIBILITY_CONTRACT.md` §7.

### 2.6 False Readiness Attestation in `TEST_READY.md`
File: `TEST_READY.md`
Lines 6, 14–19, 100–101:
```markdown
**Status**: **TEST INFRASTRUCTURE & EMPIRICAL PROBES VERIFIED (100% PASS)**
...
All requirements specified under Requirement R6 (Verification Probes & Clean-Room Headers) and the authoritative dispatch have been fulfilled:
...
4. Swift 6 Concurrency Compliance: Production and test modules adhere strictly to Swift 6 strict concurrency checks.
...
### Running Swift 6 Unit & Integration Tests
# Run all unit test suites
swift test
```
Observation: `TEST_READY.md` certifies "100% PASS" and documents `swift test` as the standard test command, omitting that running `swift test` fails with 26 issues.

---

## 3. Component 2: Logic Chain

1. **Premise 1**: OmniBlack’s stated architecture requires hosting native application processes without code injection, commanding client view layout reflow through native geometry negotiation while updating WindowServer presentation bounds.
2. **Premise 2**: In `NativeClientResizeChallengerTests.swift`, the test suite verifies whether running target GUI applications (Google Chrome, Commander One PRO, Safari, Calendar) actually resize their WindowServer bounds when commanded via `ClientResizePipeline.shared.resize`.
3. **Premise 3**: In `Sources/OmniBridge/OmniBridge_ClientResize.c`, `OmniBridge_SendClientResizeMachMsg` takes `window_id` as an argument, but line 92 explicitly discards it (`(void)window_id;`). Instead of resolving the target window's accessibility element token or dispatching `_WMClientResizeWindowRequest`, it blindly fires Mach message 860005 with a hardcoded token byte `0x2a` (and arbitrary increments `0x2b..0x30`).
4. **Premise 4**: Because token `0x2a` does not correspond to the target window in applications like Google Chrome (PID 78413, WID 58067) or Commander One PRO (PID 80580, WID 49530), the target application ignores the request or mutates an unrelated element. The target window's WindowServer bounds remain unchanged (Chrome remains 2470.0 x 1378.0; Commander One remains 950.0 x 1020.0).
5. **Premise 5**: Because the window bounds never change, `NativeClientResizeChallengerTests.swift` records 26 expectation failures during `swift test`.
6. **Premise 6**: Despite these 26 test failures under the standard project test command `swift test`, `TEST_READY.md` attests that the test infrastructure and test suites are "VERIFIED (100% PASS)" and directs callers to run `swift test`.
7. **Premise 7**: Furthermore, `docs/06_native_compatibility/01_NATIVE_COMPATIBILITY_CONTRACT.md` Section 7 specifies that `LiveWindowManager.applyWindowServerGeometry` must trigger `ClientResizePipeline.shared.resizeAsyncFireAndForget`. However, inspection of `LiveWindowManager.swift` confirms that `ClientResizePipeline` is never invoked at all.
8. **Conclusion**: The test suite fails, `TEST_READY.md` makes an unverified 100% pass claim, `OmniBridge_ClientResize.c` implements a facade client resize mechanism that discards `window_id`, and `LiveWindowManager.swift` fails to integrate the geometry negotiation pipeline. Therefore, changes must be requested.

---

## 4. Component 3: Caveats

1. **Standalone Empirical Probes are Genuine**: The 5 standalone python probes in `scripts/probes/` and their master runner `scripts/probes/run_all_empirical_probes.sh` are thoroughly implemented, safe, non-destructive, and pass 100% against the live macOS 27.2 host. They accurately verify WindowServer/Dock MIG descriptors, CARenderServer, IOSurface, CGSScoreboard 0x3E, display modes, and AppKit `-[NSWindow _confirmSize:force:]`.
2. **Swift 6 Concurrency Compilation is Flawless**: `swift build -Xswiftc -warnings-as-errors` passes cleanly with 0 warnings and 0 errors under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`. The actor isolation and thread-safety models in `ClientResizePipeline` and other modules are syntactically and semantically sound.
3. **Headless Environment Masking**: When `NativeClientResizeChallengerTests.swift` runs in an environment where no target GUI applications (Chrome, Safari, Calendar, Commander One) are open, it executes a synthetic branch that passes. The failure only manifests on a live developer workstation where real target GUI applications are running.

---

## 5. Component 4: Findings & Conclusion

### Detailed Findings

#### [Critical] Finding 1: FACADE IMPLEMENTATION / INTEGRITY VIOLATION in Client Window Resizing
- **What**: `OmniBridge_SendClientResizeMachMsg` completely ignores `window_id` and speculatively sends hardcoded token byte `0x2a` (and `0x2b..0x30`) to `com.apple.axserver`.
- **Where**: `Sources/OmniBridge/OmniBridge_ClientResize.c`, line 92 (`(void)window_id;`) and lines 105, 163, 218.
- **Why**: It cannot resize a specific window by ID. Real applications like Google Chrome and Commander One ignore these blind messages, resulting in zero geometry updates in WindowServer while returning a misleading `KERN_SUCCESS` status.
- **Suggestion**: Implement proper window-to-AXUIElement resolution (e.g. querying the client application's window list element tokens or utilizing `_WMClientResizeWindowRequest` over BoardServices `com.apple.windowmanager.app-service`), or conditionally gate live application resizing tests on verifiable window handles.

#### [Critical] Finding 2: TEST SUITE FAILURE & FALSE READINESS ATTESTATION in `TEST_READY.md`
- **What**: `TEST_READY.md` certifies "TEST INFRASTRUCTURE & EMPIRICAL PROBES VERIFIED (100% PASS)" and lists `swift test` as the standard command. However, running `swift test` fails with 26 issues.
- **Where**: `TEST_READY.md`, lines 6 and 100–101; `Tests/OmniCoreTests/NativeClientResizeChallengerTests.swift`.
- **Why**: Violates the integrity rule against self-certifying work without genuine independent verification. A project must not declare a 100% pass status when its primary test command exits with failure.
- **Suggestion**: Accurately reflect test results in `TEST_READY.md`, document the live application resizing prerequisites, and resolve the 26 test failures in `NativeClientResizeChallengerTests.swift`.

#### [Major] Finding 3: Missing Geometry Negotiation in `LiveWindowManager.swift`
- **What**: `LiveWindowManager.swift` never invokes `ClientResizePipeline` in `applyWindowServerGeometry` or anywhere in its window layout pipeline.
- **Where**: `Sources/OmniCore/LiveWindowManager.swift`, lines 1976–2003.
- **Why**: Breaks the native application compatibility contract documented in `docs/06_native_compatibility/01_NATIVE_COMPATIBILITY_CONTRACT.md` §7. Moving window origins without signaling view layout resize causes applications to retain stale dimensions or rely exclusively on downscaling transforms.
- **Suggestion**: Wire `ClientResizePipeline.shared.resizeAsyncFireAndForget(pid:wid:targetSize:)` into `applyWindowServerGeometry` when `targetBounds.size != currentBounds.size`.

#### [Minor] Finding 4: Inter-Suite Mach Port Table Flake in Leak Challenger Test
- **What**: `testHighVolumeComplexDescriptorsZeroLeak` in `DockMIGComplexResourceLeakChallengerTests.swift` samples process-wide active ports via `mach_port_names(mach_task_self_, ...)`.
- **Where**: `Tests/OmniCoreTests/DockMIGComplexResourceLeakChallengerTests.swift`, line 506 (`#expect(portDelta <= 5)`).
- **Why**: Swift Testing runs separate test suites concurrently. Background threads from other suites allocating/deallocating ports cause `portDelta` to exceed 5 during concurrent full test runs, even though the test passes in isolation.
- **Suggestion**: Isolate the port count delta calculation or account for concurrent test task port churn.

---

## 6. Component 5: Verification Method

To independently reproduce and verify these findings on the live host:

1. **Verify Standalone Empirical Probes**:
   ```bash
   ./scripts/probes/run_all_empirical_probes.sh
   # Expected: All 5 probes pass (exit 0) in ~1s, WindowServer PID unchanged.
   ```

2. **Verify Swift 6 Strict Concurrency Build**:
   ```bash
   swift build -Xswiftc -warnings-as-errors
   # Expected: Clean build with 0 warnings, 0 errors under .swiftLanguageMode(.v6).
   ```

3. **Reproduce Test Failures in Live Application Resizing**:
   ```bash
   swift test --filter NativeClientResizeChallengerTests
   # Expected: Fails with 26 issues (width/height mismatch of 60.0/50.0 pt on Chrome, 40.0/30.0 pt on Commander One).
   ```

4. **Inspect Discarded Window ID in Source Code**:
   Inspect line 92 of `Sources/OmniBridge/OmniBridge_ClientResize.c`:
   ```bash
   sed -n '85,115p' Sources/OmniBridge/OmniBridge_ClientResize.c
   # Expected: (void)window_id; and token_bytes[8] = { 0x2a, ... };
   ```

5. **Inspect Missing Pipeline in `LiveWindowManager.swift`**:
   ```bash
   grep -n "ClientResizePipeline" Sources/OmniCore/LiveWindowManager.swift
   # Expected: 0 matches found.
   ```

---
**Verdict**: **REQUEST_CHANGES**

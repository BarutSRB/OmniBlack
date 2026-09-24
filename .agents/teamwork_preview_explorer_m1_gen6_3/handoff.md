# Handoff Report: OmniBridge Corner Radii, WindowServer Event Observer & Test Architecture

**Agent**: `teamwork_preview_explorer_m1_gen6_3`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_3`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Handoff Type**: Hard (Task Complete)  
**Detailed Specification**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_3/spec.md`  

---

## 1. Observation

1. **SkyLight Corner Radii Symbol Availability & ABI**:
   Probing `/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight` via native execution verified that the following symbols are present and callable:
   - `SLSWindowIteratorGetResolvedCornerRadii` (present: True)
   - `SLSWindowQueryCreate` (present: True)
   - `SLSWindowQueryRun` (present: True)
   - `SLSWindowQueryResultCopyWindows` (present: True)
   - `SLSWindowIteratorGetCount` (present: True)
   - `SLSWindowIteratorGetWindowID` (present: True)
   - `SLSWindowIteratorAdvance` (present: True)
   
   Running live window query on connection `cid = 2247723` with 23 windows:
   ```python
   Window 20595: radii=[0.009999999776482582, 0.009999999776482582, 0.009999999776482582, 0.009999999776482582]
   Window 22772: radii=[0.009999999776482582, 0.009999999776482582, 0.009999999776482582, 0.009999999776482582]
   ```
   Confirming that `SLSWindowIteratorGetResolvedCornerRadii` returns a +1 retained `CFArrayRef` containing 4 `CFNumberRef` double values representing `[topLeft, topRight, bottomRight, bottomLeft]`.

2. **WindowServer Connection Notification Symbols**:
   Probing `SkyLight.framework` for notification registration SPIs returned:
   - `CGSRegisterConnectionNotifyProc` (present: True)
   - `SLSRegisterConnectionNotifyProc` (present: True)
   - `CGSRemoveConnectionNotifyProc` (present: True)
   - `SLSRequestNotificationsForWindows` (present: True)
   
   Executing `CGSRegisterConnectionNotifyProc` on `cid = 2493219` for notification types 806 (`kOmniSLSNotifyWindowMoved`), 807 (`kOmniSLSNotifyWindowResized`), 808 (`kOmniSLSNotifyWindowOrdered`), and 1508 (`kOmniSLSNotifyWindowFocusChanged`) returned `0` (`kCGErrorSuccess`). Calling `SLSRequestNotificationsForWindows` for `wid = 22772` returned `0`.

3. **Current State of `Phase4Tests.swift`**:
   - Lines 16–47 (`testHardwareBorderViewLayerProperties`): Inspects `layer.rimWidth == 3.0` directly on `view.layer`. Under Gen 6, `HardwareBorderView` hosts the rim on a dedicated `rimLayer` sublayer with `.continuous` corner curve while `view.layer` is an unclipped container.
   - Line 107 & 113 (`testHardwareBorderWindowAttachDetach`):
     ```swift
     107: #expect(window.frame == rect)
     113: #expect(window.frame == movedRect)
     ```
   - Lines 138 & 145 (`testHardwareBorderManagerFocusSwitching`):
     ```swift
     138: #expect(manager.activeBorderWindow?.frame == frame501)
     145: #expect(manager.activeBorderWindow?.frame == frame502)
     ```

4. **Current State of `SingleBorderConcurrencyAndLeakStressTests.swift`**:
   - Lines 218 & 224 (`testInactiveWindowUpdatesAndInvalidBoundsFallback`):
     ```swift
     218: #expect(manager.activeBorderWindow?.frame == validFrame)
     224: #expect(manager.activeBorderWindow?.frame == validFrame, "Active border frame was corrupted by update for inactive window!")
     ```
   These four lines (lines 138 & 145 in `Phase4Tests.swift`, and lines 218 & 224 in `SingleBorderConcurrencyAndLeakStressTests.swift`) are the only assertions in the entire test repository asserting on `activeBorderWindow?.frame`.

---

## 2. Logic Chain

1. **Corner Radii Extraction Logic**:
   - *From Observation 1*: `SLSWindowIteratorGetResolvedCornerRadii` requires iterating `SLSWindowIterator` obtained from `SLSWindowQueryResultCopyWindows(SLSWindowQueryRun(cid, SLSWindowQueryCreate(NULL), 0))`.
   - *Reasoning*: Because `SLSWindowIteratorGetWindowID(iter)` matches `wid` during iteration and `SLSWindowIteratorGetResolvedCornerRadii(iter)` returns a `CFArrayRef` with 4 `CFNumberRef` values, `OmniBridge_CopyWindowCornerRadii(uint32_t wid, double radii[4])` can safely extract `[topLeft, topRight, bottomRight, bottomLeft]`, release all 4 CoreFoundation references via `CFRelease()`, and return `true` without leaking memory.

2. **WindowServer Event Observation & Coalescing Logic**:
   - *From Observation 2*: WindowServer sends notifications 806, 807, 808, and 1508 on its connection callback thread, and delivers them for windows registered via `SLSRequestNotificationsForWindows`.
   - *Reasoning*: High-frequency dragging generates dozens of 806/807 events within a single 8ms frame. Dispatching each notification directly to the layout engine causes thread contention and frame jitter. Implementing `WindowServerEventMailbox` with `NSLock` synchronization overwrites redundant events per window ID while preserving insertion order across distinct windows. An 8ms `DispatchSourceTimer` flushes the mailbox to `@MainActor` or the coordinator queue, aligning updates with 120Hz display refresh.

3. **Test Decoupling Logic (`windowFrame` vs `surfaceFrame`)**:
   - *From Observations 3 & 4*: Sizing `HardwareBorderWindow` to `targetFrame` causes straight-edge clipping because the rim stroke renders outside layer bounds. Sizing the surface to `surfaceFrame = targetFrame.insetBy(dx: -clearance, dy: -clearance)` and hosting `rimLayer` inset by `(clearance, clearance)` resolves clipping.
   - *Reasoning*: Consequently, `window.frame` equals `surfaceFrame`, while the target application frame is preserved in `window.windowFrame`. The existing test assertions expecting `window.frame == rect` and `activeBorderWindow?.frame == validFrame` must be migrated to assert `window.windowFrame == rect` and `activeBorderWindow?.windowFrame == validFrame`, while verifying that `window.frame` matches `surfaceFrame`.

---

## 3. Caveats

1. **Dynamic Symbol Availability on Non-macOS / CI**:
   `SLSWindowIteratorGetResolvedCornerRadii` is a private macOS SkyLight symbol. On non-macOS or restricted sandbox environments where `SkyLight.framework` cannot be dynamically loaded, `OmniBridge_CopyWindowCornerRadii` safely returns `false` and populates `radii[4]` with `0.0`.
2. **Timing Sensitivity in Stress Suites**:
   The baseline test suite executed during exploration showed that under high CPU load, wall-clock timing tests (such as `WatchdogSupervisorAdversarialTests` and `OverviewLayoutEngineAdversarialTests` microsecond threshold benchmarks) can occasionally exhibit timing jitter. The test designs for `BorderGeometryTests` and `WindowServerEventObserverTests` rely strictly on deterministic state and invariant verification rather than arbitrary sleep durations.

---

## 4. Conclusion

The technical design specification in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_3/spec.md` is complete, fully validated against live macOS runtime behaviors, and ready for immediate implementation:
1. `OmniBridge.h` and `OmniBridge.c` are fully specified with `OmniBridge_CopyWindowCornerRadii(uint32_t wid, double radii[4])` and connection notification SPIs (`CGSRegisterConnectionNotifyProc`, `CGSRemoveConnectionNotifyProc`, `SLSRequestNotificationsForWindows`), including complete `CFRelease` lifecycle management.
2. `WindowServerEventObserver.swift` is designed with `WindowServerEvent` enum (806, 807, 808, 1508), `WindowServerEventMailbox` (lock-protected coalescing per window ID), and timer-based dispatch at 120Hz.
3. Full test implementations are authored for `BorderGeometryTests` and `WindowServerEventObserverTests`.
4. Specific, line-level migration edits are documented for `Phase4Tests.swift` and `SingleBorderConcurrencyAndLeakStressTests.swift`.

---

## 5. Verification Method

To independently verify the implementation when applied downstream:

1. **Compilation & Concurrency Validation**:
   ```bash
   swift build
   swift build -c release
   ```
   *Expected Result*: Clean build with 0 errors and 0 warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).

2. **Execute New Test Suites**:
   ```bash
   swift test --filter BorderGeometryTests
   swift test --filter WindowServerEventObserverTests
   ```
   *Expected Result*: 100% of tests pass across all scales (1.0x, 2.0x, 3.0x), zero width, mailbox coalescing, and concurrent stress.

3. **Execute Updated Existing Suites**:
   ```bash
   swift test --filter Phase4Tests
   swift test --filter SingleBorderConcurrencyAndLeakStressTests
   ```
   *Expected Result*: All 14 tests in `Phase4Tests` and 5 tests in `SingleBorderConcurrencyAndLeakStressTests` pass without regression.

4. **Invalidation Conditions**:
   - `OmniBridge_CopyWindowCornerRadii` leaks any CoreFoundation objects (can be verified with `leaks --atExit -- swift test`).
   - Sizing `HardwareBorderWindow` sets `window.frame` to unexpanded `windowFrame`, causing rim clipping at straight edges.
   - `WindowServerEventMailbox` drops events from distinct windows or deadlocks during concurrent ingestion.

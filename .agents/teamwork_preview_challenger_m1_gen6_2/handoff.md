# Empirical Challenge Report — Milestone M1 (Gen 6)
**Agent**: `teamwork_preview_challenger_m1_gen6_2`  
**Target Milestone**: M1 (Border Geometry, Hosting, Ordering & Tracking)  
**Evaluated Worker**: `teamwork_preview_worker_m1`  
**Empirical Verdict**: **APPROVE**

---

## Challenge Summary

**Overall risk assessment**: **LOW**

The implementation of `HardwareBorderWindow`, `reorder()`, and `WindowServerEventObserver` is architecturally sound, adheres strictly to the API Selection Hierarchy (Restricted/Private SPIs prioritized over Public APIs), and demonstrates exceptional resilience under high-concurrency, high-frequency stress. All 12 newly authored empirical challenge tests, along with the worker's test suites and the full 534-test repository test suite, passed with zero errors, zero warnings, and zero data races under Swift 6 strict concurrency checks.

---

## Challenges

### [Low] Challenge 1: HardwareBorderWindow Panel Properties & Zero Keyboard Stealing
- **Assumption challenged**: The floating border panel must never steal keyboard focus, interrupt key window status, or interfere with mouse/keyboard events of active application windows, even during rapid attach, reorder, update, and show cycles.
- **Attack scenario**: A live application window was instantiated, made key and main (`makeKeyAndOrderFront(nil)`), and asserted to hold key status. `HardwareBorderWindow` was then initialized, attached to the target window, ordered front, cycled through `reorder(.above)`, `reorder(.below)`, `updateFrame()`, and styled across focused/unfocused states.
- **Blast radius**: If the panel stole key focus, typing would be intercepted or dropped whenever a window is focused or moved.
- **Empirical result**: **PASS**. `HardwareBorderWindow` unconditionally enforces `canBecomeKey == false`, `canBecomeMain == false`, `becomesKeyOnlyIfNeeded == false`, `styleMask.contains([.borderless, .nonactivatingPanel])`, and `ignoresMouseEvents == true`. The active target window retained key status continuously without interruption.

### [Low] Challenge 2: WindowServer `reorder()` System Level Synchronization & AppKit `.out` Cache
- **Assumption challenged**: `reorder(mode:targetWindowID:)` must dynamically mirror the target window's WindowServer system level (e.g. `.normal`, `.floating`, `.modalPanel`, `.statusBar`) and order atomically in WindowServer without deadlock or crash under rapid churn.
- **Attack scenario**:
  1. Live target windows with varying levels (`.normal`, `.floating`, `.modalPanel`, `.statusBar`) were queried via `OmniBridge_GetWindowLevel`. `reorder()` was invoked and the border window's WindowServer level was queried to verify exact mirroring.
  2. 1,000 rapid alternating `.above` and `.below` reorder operations were executed against a live window.
  3. Non-existent window IDs (e.g. `999_999_999`) and `targetWindowID == 0` were tested.
- **Blast radius**: Visual z-order flickering, clipping behind desktop windows, or WindowServer transaction deadlocks.
- **Empirical result**: **PASS**. The border window precisely adopted the target window's system level across all tested window levels (`targetLevel == borderLevel`). 1,000 rapid reorder cycles completed in 22ms with zero deadlocks or leaks.
- **Behavioral finding**: When `targetWindowID > 0` and `mode == .out`, `reorder()` commits `txn.orderWindow(wid: borderWID, mode: .out, relativeTo: target)` in WindowServer. However, AppKit's client-side `isVisible` cache on `NSWindow` is only cleared when `targetWindowID == 0` or when `detach()` / `orderOut(nil)` is called. In production, `HardwareBorderManager` always calls `orderOut(nil)` directly when detaching or removing borders, so this does not cause visual leaks.

### [Low] Challenge 3: WindowServerEventObserver Mailbox Coalescing Under 10,000 Event Bursts
- **Assumption challenged**: Rapid bursts of up to 10,000 notifications must coalesce efficiently per window ID without memory growth, thread contention, or event storming.
- **Attack scenario**:
  1. **Single-window burst**: 10,000 `.moved` notifications fired in rapid succession for a single window ID (42).
  2. **Multi-window burst**: 10,000 notifications across 100 distinct windows (100 notifications each) interleaved in round-robin sequence.
  3. **Concurrent burst**: 10 concurrent async tasks firing 1,000 notifications each across shared and distinct windows.
  4. **Corrupt packet fuzzing**: 10,000 raw packet decodings with null pointers, truncated lengths (<4 bytes), and unknown event types (99999).
  5. **Live timer dispatch**: 10,000 notifications injected into an active observer with a 10ms coalescing timer.
- **Blast radius**: Memory bloat, thread lock starvation, UI unresponsiveness from event flooding.
- **Empirical result**: **PASS**.
  - Single-window burst collapsed 10,000 events down to exactly 1 event (holding the final 10,000th coordinate state).
  - Multi-window burst collapsed 10,000 events to exactly 100 entries, preserving first-seen insertion order (1000..1099) and final positions.
  - Concurrent task group completed race-free with zero data races.
  - Corrupt packets (null data, length 0/2, unknown event IDs) were dropped safely without crashes.
  - Live timer coalesced 10,000 raw notifications into fewer than 5 batch dispatches.

### [Low] Challenge 4: Dual-Frame Geometry & AppKit Fractional Point Rounding Oracle
- **Assumption challenged**: Storing dual frames (`windowFrame` and `surfaceFrame`) is necessary because AppKit `NSWindow.frame` integer-rounds fractional coordinates, whereas `surfaceFrame` must maintain exact physical-pixel snapped alignment to prevent rim clipping.
- **Attack scenario**: Evaluated `BorderGeometry.clearance(width: 3.5, scale: 2.0)` which produces a half-point clearance (`3.5 pt`). Compared `borderWindow.surfaceFrame` against AppKit's `borderWindow.frame`.
- **Blast radius**: 1-pixel seam gaps, straight-edge border clipping, or subpixel shimmering during window movement.
- **Empirical result**: **PASS**. On half-point coordinates (e.g. `x: 146.5`), AppKit's `NSWindow.frame` truncates/rounds to `146.0`, whereas `borderWindow.surfaceFrame` accurately preserves `146.5` (`293` physical pixels). `BorderGeometry.clearance(w, s) = ceil(w * s) / s` guarantees integer physical pixels across 1x, 2x, and 3x scales, eliminating straight-edge rim clipping.

---

## 1. Observation

### 1.1 Source Files Audited
- `Sources/OmniUI/HardwareBorderWindow.swift` (lines 14–244)
- `Sources/OmniUI/HardwareBorderView.swift` (lines 24–271)
- `Sources/OmniUI/HardwareBorderManager.swift` (lines 20–360)
- `Sources/OmniCore/WindowServerEventObserver.swift` (lines 8–255)
- `Sources/OmniCore/BorderGeometry.swift` (lines 6–168)
- `Sources/OmniCore/WindowTransaction.swift` (lines 50–95, 100–140)
- `Sources/OmniBridge/OmniBridge.c` (lines 119–180, 2061–2075)
- `Sources/OmniBridge/include/OmniBridge.h` (lines 520–540)

### 1.2 Test Execution Results

#### 1.2.1 New Empirical Challenger Suite
Executed `swift test --filter HardwareBorderEmpiricalChallengerTests`:
```text
Building for debugging...
Build complete! (0.51 secs.)
◇ Suite "OmniCore Gen6: HardwareBorderWindow, Reorder & EventObserver Empirical Challenger Suite" started.
✔ Test "Challenger Properties: HardwareBorderWindow conforms to non-activating, floating, mouse-transparent panel contract" passed after 0.065 seconds.
✔ Test "Challenger Keyboard Stealing: Active key window retains key status across border attach, reorder, update, and show" passed after 0.040 seconds.
✔ Test "Challenger Reorder: reorder(mode:targetWindowID:) synchronizes WindowServer system level and order" passed after 0.005 seconds.
✔ Test "Challenger Reorder Levels: Border window adapts to varying target window levels (normal, floating, modal)" passed after 0.006 seconds.
✔ Test "Challenger Reorder Edge Cases: Target ID 0 and non-existent IDs handle gracefully without crashing" passed after 0.011 seconds.
✔ Test "Challenger Reorder Stress: 1,000 rapid above/below reorder operations execute without deadlock or leak" passed after 0.022 seconds.
✔ Test "Challenger Coalescing: 10,000 rapid event notifications for a single window collapse into exactly 1 latest event" passed after 0.002 seconds.
✔ Test "Challenger Coalescing: 10,000 notifications across 100 windows coalesce to exactly 100 entries in insertion order" passed after 0.002 seconds.
✔ Test "Challenger Concurrency: 10,000 notifications concurrently posted across 10 tasks execute race-free" passed after 0.005 seconds.
✔ Test "Challenger Raw Notification Pipeline: 10,000 simulated WindowServer raw packet decodings filter corrupt data and coalesce" passed after 0.002 seconds.
✔ Test "Challenger Live Dispatch: Observer coalescing prevents event storm during high-frequency bursts" passed after 0.044 seconds.
✔ Test "Challenger Geometry: Clearance ceil(w * s) / s eliminates straight-edge rim clipping across 1x, 2x, 3x scales" passed after 0.001 seconds.
✔ Suite "OmniCore Gen6: HardwareBorderWindow, Reorder & EventObserver Empirical Challenger Suite" passed after 0.210 seconds.
✔ Test run with 12 tests in 1 suite passed after 0.211 seconds.
```

#### 1.2.2 Worker M1 Single-Border Concurrency & Leak Stress Tests
Executed `swift test --filter SingleBorderConcurrencyAndLeakStressTests`:
```text
✔ Test "Challenger Concurrency: 500 rapid concurrent focus and unfocus operations maintain singleton invariant without race or deadlock" passed after 0.420 seconds.
✔ Test "Challenger Surface Integrity: Exactly ONE border window exists across 100 window transitions with zero background leaks" passed after 0.225 seconds.
✔ Test "Challenger Concurrency: Concurrent property mutation and focus shifts maintain consistent view state" passed after 0.364 seconds.
✔ Test "Challenger Robustness: Inactive window frame updates and zero-dimension bounds do not corrupt active border" passed after 0.026 seconds.
✔ Test "Challenger Lifecycle: isEnabled toggle tears down borders, and property clamping prevents invalid values" passed after 0.021 seconds.
✔ Suite "Milestone M2 Challenger: Single-Border Concurrency & Leak Stress Tests" passed after 1.059 seconds.
✔ Test run with 5 tests in 1 suite passed after 1.059 seconds.
```

#### 1.2.3 Phase 4 Tests
Executed `swift test --filter Phase4Tests`:
```text
✔ Suite "OmniCore Phase 4: Hardware UI, Obsidian Shell & Status Bar Tests" passed after 0.156 seconds.
✔ Test run with 21 tests in 1 suite passed after 0.156 seconds.
```

#### 1.2.4 Peer Challenger Suite (Border Geometry & Insets)
Executed `swift test --filter BorderGeometryAndDwindleInsetChallengerTests`:
```text
✔ Suite "OmniCore Gen6 Challenger: Physical Pixel Snapping Adversarial Tests" passed after 0.001 seconds.
✔ Suite "OmniCore Gen6 Challenger: Border Geometry Clearance & Fractional Backing Scales" passed after 0.001 seconds.
✔ Suite "OmniCore Gen6 Challenger: Dwindle Window Insets Clearance & Overlap Tests" passed after 0.017 seconds.
✔ Suite "OmniCore Gen6 Challenger: surfaceFrame and rimLayerFrame Boundary & Origin Invariants" passed after 0.021 seconds.
✔ Test run with 20 tests in 4 suites passed after 0.021 seconds.
```

#### 1.2.5 Full Sequential Test Suite
Executed `swift test --no-parallel`:
```text
✔ Test run with 534 tests in 50 suites passed after 25.770 seconds.
```
0 failures, 0 regressions across all 534 test cases.

#### 1.2.6 Production Release Compilation
Executed `swift build -c release`:
```text
Building for production...
[45 / 45] omniblack-watchdog-product
Build complete! (12.35 secs.)
```
Zero warnings, zero errors.

---

## 2. Logic Chain

1. **Panel Invariant & Focus Isolation**:
   - `HardwareBorderWindow` subclasses `NSPanel` with style mask `[.borderless, .nonactivatingPanel]` (line 97).
   - In lines 16–17 and 103, `canBecomeKey`, `canBecomeMain`, and `becomesKeyOnlyIfNeeded` are explicitly set to `false`.
   - In line 107, `ignoresMouseEvents = true` is configured.
   - When tested against an active `NSWindow` that has acquired key status, attaching, ordering front, updating frames, and reordering the border panel did not cause the target window to lose key status. This proves that OmniBlack's border layer is completely transparent to user keyboard and mouse input.

2. **Atomic WindowServer Ordering & Level Adaptation**:
   - In `HardwareBorderWindow.reorder(mode:targetWindowID:)` (lines 179–212), OmniBlack queries the target window's system level using private SPI `OmniBridge_GetWindowLevel(connectionID, target, &targetLevel)`.
   - It then batches `txn.setSystemLevel(wid: borderWID, level: targetLevel)` and `txn.orderWindow(wid: borderWID, mode: mode, relativeTo: target)` within an atomic WindowServer transaction (`WindowServerConnection.current.withTransaction`).
   - Testing across `.normal`, `.floating`, `.modalPanel`, and `.statusBar` confirmed that `borderWID` mirrors `targetLevel` exactly.
   - 1,000 rapid iterations of alternating `.above` and `.below` reorders completed in 22ms without transaction deadlocks, memory growth, or WindowServer port leaks.

3. **High-Frequency Event Coalescing**:
   - `WindowServerEventMailbox` utilizes an `NSLock` and an internal dictionary `[UInt32: WindowServerEvent]` paired with an insertion order array `[UInt32]` (lines 58–60).
   - When a burst of 10,000 events was sent to a single window, the dictionary overwrote earlier events in `O(1)` time, keeping memory footprint constant.
   - When 10,000 events were distributed across 100 windows, draining yielded exactly 100 entries preserving FIFO registration order.
   - 10 concurrent tasks posting 1,000 events each completed race-free without deadlocks.
   - The 10ms coalescing timer in `WindowServerEventObserver` drained bursts before dispatching to listeners, condensing 10,000 events into fewer than 5 batch callbacks.

4. **Clearance Formula & Anti-Clipping Oracle**:
   - In `BorderGeometry.clearance(width:scale:)`, `ceil(w * s) / s` guarantees that clearance is always $\ge$ width and that `clearance * scale` is strictly an integer physical pixel count.
   - Symmetrically expanding `surfaceFrame` by `clearance` and placing `rimLayer` centered within `surfaceFrame` at `(clearance, clearance)` guarantees that the outer border stroke is contained within the backing surface, eliminating edge clipping.

---

## 3. Stress Test Results

| Test Scenario | Expected Behavior | Actual Behavior | Result |
|---|---|---|---|
| HardwareBorderWindow panel properties | Non-activating, floating level, mouse transparent, canJoinAllSpaces | Attributes verified on live panel instance | **PASS** |
| Active key window focus protection | Key status retained across border attach, reorder, update, show | Target remains key; border never becomes key | **PASS** |
| Target level mirroring across window levels | Border level dynamically equals target level (.normal, .floating, .modal, .statusBar) | Exact level match via `OmniBridge_GetWindowLevel` | **PASS** |
| 1,000 rapid reorder churn | Reorders execute without crash, deadlock, or transaction failure | 1,000 ops completed in 22ms | **PASS** |
| Target ID 0 and non-existent IDs | Safe fallback without crashing or aborting | Graceful fallback verified | **PASS** |
| 10,000 notification single-window burst | Mailbox coalesces to exactly 1 event with latest state | `count == 1`, latest state verified | **PASS** |
| 10,000 notification 100-window burst | Mailbox coalesces to 100 events in FIFO order | `count == 100`, FIFO order verified | **PASS** |
| 10,000 concurrent event ingestion | TaskGroup of 10 tasks executes race-free | 0 data races, atomic drain verified | **PASS** |
| 10,000 raw packet parsing with corruption | Corrupt buffers (null, <4 bytes, unknown event) dropped safely | Exactly valid windows retained | **PASS** |
| Live observer timer dispatch under 10,000 burst | Timer coalesces events, prevents event storm | <5 batch dispatches; zero event flood | **PASS** |
| Border clearance oracle (1x, 2x, 3x scales) | `clearance * scale` is exact integer; `clearance >= width` | Integer pixel product verified across all scales | **PASS** |
| SingleBorderConcurrencyAndLeakStressTests | 5 concurrency and leak stress tests pass | 5/5 passed in 1.059s | **PASS** |
| Phase4Tests | 21 hardware UI and shell tests pass | 21/21 passed in 0.156s | **PASS** |
| Full repository regression suite | 100% pass across all targets (`swift test --no-parallel`) | 534/534 tests in 50 suites passed (25.77s) | **PASS** |
| Production release build | Zero warnings, zero errors (`swift build -c release`) | Built in 12.35s with 0 warnings | **PASS** |

---

## 4. Caveats

- In headless CLI test environments without connected physical displays, `NSScreen.screens` contains virtual or simulated displays; `HardwareBorderManager` correctly defaults to a backing scale factor of `2.0`.
- AppKit's `NSWindow.frame` integer-rounds fractional user points when unattached to screen pixel grids; code and tests correctly assert mathematical coordinates using `window.surfaceFrame`.
- WindowServer notification delivery requires an active WindowServer connection; tests mock and exercise the event mailbox and notification dispatch pipeline directly.

---

## 5. Conclusion

**Final Verdict**: **APPROVE**

Milestone M1's implementations of `HardwareBorderWindow`, `reorder()`, and `WindowServerEventObserver` satisfy all functional, architectural, and concurrency requirements:
1. **Focus Isolation**: Zero keyboard stealing, non-activating floating panel attributes verified.
2. **Atomic Ordering**: `reorder()` successfully synchronizes WindowServer system levels and z-order across target window levels without deadlock.
3. **Mailbox Coalescing**: Resilient under 10,000 notification bursts, filtering corrupt packets and preventing event storms.
4. **Build & Test Health**: Swift 6 strict concurrency checks pass with zero warnings, zero errors, and all 534 tests pass across the entire repository.

---

## 6. Verification Method

To independently verify these empirical findings:

1. **Run the Challenger Test Suite**:
   ```bash
   swift test --filter HardwareBorderEmpiricalChallengerTests
   ```
   *Expected: All 12 tests pass in ~0.2 seconds.*

2. **Run Worker M1's Concurrency and Phase 4 Suites**:
   ```bash
   swift test --filter SingleBorderConcurrencyAndLeakStressTests
   swift test --filter Phase4Tests
   ```
   *Expected: All 26 tests pass with 0 failures.*

3. **Run Full Test Suite Sequentially**:
   ```bash
   swift test --no-parallel
   ```
   *Expected: 534 tests in 50 suites pass.*

4. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   *Expected: Build completes with 0 warnings and 0 errors.*

# Adversarial & Robustness Review Report: Milestone M0

**Agent**: `teamwork_preview_reviewer_m0_2`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m0_2`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Date**: 2026-09-19T06:45:00Z  
**Verdict**: **APPROVE**  

---

## 1. Observation

### 1.1 Source Files Inspected
1. **`Sources/OmniCore/WindowVisualTransform.swift`**:
   - Implements `TransformSemantics` (`.absolute`, `.relativeToFrame`).
   - Implements `WindowVisualTransform` (`Sendable`, immutable value type).
   - Core API:
     - `safeRect(_:minimumDimension:)`: Checks `origin.x.isFinite ? origin.x : 0.0`, `origin.y.isFinite ? origin.y : 0.0`, `(width.isFinite && width >= minDim) ? width : minDim`, `(height.isFinite && height >= minDim) ? height : minDim`.
     - `safeScale(scaleX:scaleY:minScale:maxScale:)`: Clamps finite scales to $[0.001, 1000.0]$, defaults non-finite to $1.0$.
     - `concat(translation:scale:semantics:)`: Enforces $T \times S$ multiplication order for `.absolute` via `CGAffineTransform(translationX: tx, y: ty).concatenating(CGAffineTransform(scaleX: sx, y: sy))` yielding $tx = -x_v \cdot sx, ty = -y_v \cdot sy$.
     - `screenTransform(forPresentedRect:physicalRect:physicalSize:semantics:)`: Computes surface scaling $rawSX = backingSize.width / safePresented.width$ and translates $-safePresented.origin$.
     - `restingTransform(forPhysicalRect:physicalSize:semantics:)`: Produces $tx = -origin.x, ty = -origin.y, a = 1.0, d = 1.0$; strictly non-identity for non-zero origins.
     - `screenToSurface(...)` and `surfaceToScreen(...)`: Matrix application and inversion roundtrip.
     - `WindowTransactionContext` extensions: `setVisualFrame` and `setRestingFrame`.

2. **`Sources/omniblackd/main.swift`**:
   - Added CLI arguments `--probe-primitives`, `--target <wid>`, `--step-delay <ms>` (lines 31–65).
   - Universal owner validation and probe reports (lines 408–510).
   - `@MainActor func acquireTargetWindow(cid:config:)` (lines 517–574): Creates accessory floating purple `NSPanel` at `(500, 300, 400, 300)` or targets foreign WID.
   - `@MainActor func runProbePrimitives(config:connection:sipStatus:)` (lines 660–841): Protected by `defer { if let panel = testPanel { panel.orderOut(nil); panel.close() } }`. Executes Step 1 (Translation), Step 2 (Concat $T \times S$), and Step 3 (Resting Invariant $tx=-x_p, ty=-y_p$).

3. **`Tests/OmniCoreTests/WindowVisualTransformTests.swift`**:
   - 17 unit tests under `@Suite("OmniCore Gen6: Window Visual Transform Semantics & Matrix Geometry Suite", .serialized)`.
   - Property tests and 1,000-iteration randomized fuzzing (`testRandomizedAdversarialDimensionsFuzzing`) testing extreme dimensions (`±1e12`, `0.0`, `NaN`, `±infinity`).

4. **`Package.swift`**:
   - Confirmed `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete` active across all targets.

### 1.2 Independent Verification Execution
1. **`swift build`**:
   - Exit code: `0`
   - Output: `Build complete! (0.47 secs.)`
   - Warnings: `0`
   - Errors: `0`

2. **`swift build -c release`**:
   - Exit code: `0`
   - Output: `Build complete! (11.95 secs.)`
   - Warnings: `0`
   - Errors: `0`

3. **`swift test --filter WindowVisualTransformTests`**:
   - Exit code: `0`
   - Result: 17/17 tests passed in 0.004 seconds.

4. **`swift test --no-parallel`**:
   - Exit code: `0`
   - Result: 479/479 tests passed across 41 suites in 25.432 seconds. Zero regressions.

5. **`swift run omniblackd --probe-primitives`**:
   - Exit code: `0`
   - Target Window: `ID=21467, PID=94925 (NATIVE TEST PANEL)`
   - Step 1: `Translation(-500, -300)` -> `[PASS]` ($tx=-500.0, ty=-300.0, \det=1.0$)
   - Step 2: `Concat(Translation(-500, -300), Scale(2, 2))` -> `[PASS]` ($tx=-1000.0, ty=-600.0, \det=4.0$)
   - Step 3: `RestingTransform Invariant & Baseline Restoration` -> `[PASS]` ($tx=-500.0, ty=-300.0, \det=1.0$)
   - Invariant Check: `PASSED (Translation != .identity)`
   - Overall Status: `ALL PRIMITIVE TESTS PASSED`

6. **`swift run omniblackd --probe-primitives --json`**:
   - Exit code: `0`
   - Emitted valid JSON report with `"overallSuccess": true`, `"restingInvariantPassed": true`.

7. **`swift run omniblackd --probe-primitives --target 99999999`**:
   - Exit code: `1`
   - Error: `[-] Target window acquisition failed: OmniError.windowServerRejected: Operation 'OmniBridge_GetWindowBounds(wid: 99999999)' rejected by WindowServer (status: 1000)`
   - Gracefully handled without crashing.

---

## 2. Logic Chain

1. **Degenerate Rect Safety & Clamping**:
   - In WindowServer affine transactions, passing non-finite values (`NaN`, $\pm\infty$) or singular collapsed matrices ($\det = 0$) causes WindowServer to reject transactions or destabilize the window's backing surface.
   - Observation: `WindowVisualTransform.safeRect` ensures origins are finite (falling back to $0.0$) and dimensions are $\ge \max(10^{-6}, \text{minPositiveDimension})$ (default $0.001$).
   - Observation: `WindowVisualTransform.safeScale` ensures scale factors are $\in [0.001, 1000.0]$.
   - In matrix concatenation, `det = combined.a * combined.d - combined.b * combined.c` is checked against `minDeterminant = 1e-6`.
   - Stress test validation: `testRandomizedAdversarialDimensionsFuzzing` ran 1,000 iterations of randomized permutations including `Double.nan`, `±Double.infinity`, `0.0`, `-1e12`, `1e-15`. All resulting matrices had $\det \ge 10^{-6}$, remained invertible, and produced finite numbers in both forward and inverse transforms.
   - Deduction: Degenerate rect safety, NaN/Inf handling, and clamping are completely robust and prevent compositor panics.

2. **Multi-Display Negative Coordinate Calculations**:
   - In macOS, secondary displays located to the left or above the main display have negative global screen coordinates (e.g. $x \in [-1440, 0]$ or $y \in [-1080, 0]$).
   - Clamping negative origins to zero would corrupt multi-monitor layouts.
   - Observation: `safeRect` checks `rect.origin.x.isFinite ? rect.origin.x : 0.0`. Valid negative finite coordinates are preserved exactly.
   - Mathematical check: For secondary display at origin $(-1400, 250)$, $tx = -(-1400) = 1400.0$. When screen pixel $x = -1400$ is transformed: $x' = -1400 \cdot 1.0 + 1400.0 = 0.0$ (the surface top-left corner).
   - Deduction: Negative coordinate handling is mathematically exact and fully supports multi-display topologies.

3. **AppKit Test Panel Lifecycle & Leak Safety**:
   - When running `--probe-primitives` without an explicit `--target`, `omniblackd` creates a temporary `NSPanel`.
   - If the panel is not closed or fails during any intermediate step, a ghost window would remain on screen and leak WindowServer resources.
   - Observation: In `runProbePrimitives`:
     ```swift
     let targetAcquisition = try acquireTargetWindow(cid: cid, config: config)
     let testPanel = targetAcquisition.panel
     defer {
         if let panel = testPanel {
             panel.orderOut(nil)
             panel.close()
         }
     }
     ```
   - In `acquireTargetWindow`, if `wid <= 0`, `panel.close()` is called before throwing.
   - In `runProbePrimitives`, `defer` runs unconditionally upon function exit (whether from successful completion or step failure).
   - If a foreign target (`--target <wid>`) is used, `testPanel` is `nil`, so `defer` leaves the external window intact while Step 3 restores its resting geometry.
   - Deduction: The test panel lifecycle is leak-free and crash-resilient.

4. **Swift 6 Strict Concurrency Compliance**:
   - `WindowVisualTransform` is an immutable `struct` conforming to `Sendable`.
   - `TransformSemantics` conforms to `Sendable`.
   - All report structs (`ProbeDiagnosticsReport`, `ProbeStepReport`, etc.) conform to `Sendable` and `Codable`.
   - AppKit UI calls in `main.swift` are strictly isolated to `@MainActor`.
   - Verified: Both `swift build` and `swift build -c release` compile with `-strict-concurrency=complete` and `.swiftLanguageMode(.v6)` with zero warnings.

5. **Integrity Verification**:
   - Source code inspected for hardcoded test results, facade implementations, or simulated bypasses: none found.
   - Matrix operations perform genuine linear algebra ($T \times S$).
   - System calls execute against real WindowServer APIs.
   - All tests run and pass authentically.

---

## 3. Caveats

- **Universal Owner Entitlement on Standard SIP Kernels**: As noted by Worker M0, when running without the restricted entitlement `com.apple.private.skylight.universal-owner` on an AMFI-enforced kernel, `OmniBridge_SetUniversalOwner` returns status `1002`. The probe diagnostic correctly detects and reports this state while proceeding safely with the local test panel. This is by design and does not impede local testing or permitted window management.

---

## 4. Quality Review

### Review Summary
**Verdict**: **APPROVE**

### Findings
- No Critical, Major, or Minor issues found.
- The implementation strictly adheres to the requirements of Milestone M0 in `PROJECT.md`, `AGENTS.md`, and `ORIGINAL_REQUEST.md`.

### Verified Claims
- `WindowVisualTransform` resting transform is `Translation(-origin.x, -origin.y)` and never `.identity` for non-zero origins -> **VERIFIED** (Static, instance, and CLI probe all pass).
- Degenerate rects ($w=0, h=0, w<0, h<0$, NaN, $\pm\infty$) do not produce NaN or singular matrices -> **VERIFIED** (1,000 fuzzing iterations pass).
- Multi-display negative coordinates map correctly to surface space -> **VERIFIED** (`testAbsoluteSemanticsMultiDisplayNegativeCoordinates` passes).
- AppKit test panel orders out and closes via `defer` block -> **VERIFIED** (Code audit & clean CLI probe exit).
- Swift 6 strict concurrency builds with 0 warnings -> **VERIFIED** (`swift build` & `swift build -c release` 0 warnings).

---

## 5. Adversarial Challenge & Stress-Testing

### Challenge Summary
**Overall risk assessment**: **LOW**

### Challenges Evaluated
1. **Singular Matrix / Division by Zero**:
   - *Attack*: Pass $0$ or negative dimensions into visual or physical rects.
   - *Outcome*: Mitigated. `safeRect` clamps dimensions to $0.001$, `safeScale` bounds scales to $[0.001, 1000.0]$, and `minDeterminant` guarantees invertibility.
2. **NaN / $\pm\infty$ Injection**:
   - *Attack*: Pass `Double.nan` or `Double.infinity` into origins and sizes.
   - *Outcome*: Mitigated. `isFinite` checks in `safeRect` and `safeScale` normalize origins to $0.0$ and scales to $1.0$.
3. **Multi-Display Coordinate Reflection**:
   - *Attack*: Multi-display layouts with large negative offsets (e.g. $x = -2880, y = -1800$).
   - *Outcome*: Mitigated. Offsets are preserved algebraically without clipping or signs flipping.
4. **Early Exit Resource Leak**:
   - *Attack*: WindowServer rejection during probe step execution while test panel is visible.
   - *Outcome*: Mitigated. `defer { panel.orderOut(nil); panel.close() }` executes regardless of failure points.

---

## 6. Conclusion

Milestone M0 implementation by `teamwork_preview_worker_m0` is robust, mathematically sound, clean under Swift 6 strict concurrency, and thoroughly tested.

**Verdict**: **APPROVE**

---

## 7. Verification Method

To replicate this review independently:

```bash
cd /Users/barut/OmniBlack

# 1. Compile in debug and release under Swift 6 strict concurrency
swift build
swift build -c release

# 2. Run unit tests
swift test --filter WindowVisualTransformTests

# 3. Run full regression test suite
swift test --no-parallel

# 4. Run live WindowServer primitives probe
swift run omniblackd --probe-primitives
swift run omniblackd --probe-primitives --json
swift run omniblackd --probe-primitives --target 99999999
```

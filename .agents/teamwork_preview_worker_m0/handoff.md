# Handoff Report: Milestone M0 (Diagnostic Probes & Transform Semantics Validation)

**Agent**: `teamwork_preview_worker_m0`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m0`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Date**: 2026-09-19T06:42:00Z  
**Type**: Hard Handoff (Task Complete)

---

## 1. Observation

### 1.1 Source Files Created and Modified
1. **`Sources/OmniCore/WindowVisualTransform.swift` (Created)**:
   - Contains `TransformSemantics` (`.absolute`, `.relativeToFrame`).
   - Contains `WindowVisualTransform` (`Sendable`, immutable struct).
   - Core API implementations:
     - `screenTransform(forPresentedRect:physicalRect:physicalSize:semantics:)`
     - `restingTransform(forPhysicalRect:physicalSize:semantics:)`
     - `concat(translation:scale:semantics:)` (enforces $T \times S$ multiplication order for `.absolute`)
     - `concat(translation:scale:)` for CoreGraphics affine pairs
     - Degenerate rect clamping: `safeRect(_:minimumDimension:)`, `safeSize(_:minimumDimension:)`, `safeScale(scaleX:scaleY:minScale:maxScale:)`
     - Bidirectional conversion: `screenToSurface(...)`, `surfaceToScreen(...)`
     - Instance ergonomics: `visualTransform(...)`, `restingTransform(...)`
     - Extension on `WindowTransactionContext`: `setVisualFrame(wid:visual:real:physicalSize:semantics:)` and `setRestingFrame(wid:frame:physicalSize:semantics:)`.

2. **`Sources/omniblackd/main.swift` (Modified)**:
   - Added CLI arguments `--probe-primitives`, `--target <wid>`, `--step-delay <ms>`, and `--probe-delay <ms>` to `CLIConfig` (lines 31–37) and `parseArguments()` (lines 48–66).
   - Added documentation in `printUsage()` (lines 170–173).
   - Implemented Universal Owner validation helper functions (`omniwm_claim_universal_owner`, `omniwm_is_universal_owner`).
   - Implemented probe telemetry data models: `TransformMatrixReport`, `WindowTargetReport`, `ProbeStepReport`, `UniversalOwnerProbeReport`, `ProbeDiagnosticsReport`.
   - Implemented `@MainActor func acquireTargetWindow(cid:config:)` supporting either native purple floating `NSPanel` at `(500, 300, 400, 300)` or foreign `--target <wid>` with `defer` cleanup.
   - Implemented `@MainActor func runProbePrimitives(...)` executing Step 1 (`Translation(-500, -300)`), Step 2 (`Concat(Translation(-500, -300), Scale(2, 2))`), and Step 3 (`RestingTransform Invariant & Baseline Restoration`).
   - Supports both human-readable box-drawing banner output and `--json` structured telemetry.
   - Wired immediate CLI dispatch at line 408 before daemon startup.

3. **`Tests/OmniCoreTests/WindowVisualTransformTests.swift` (Created)**:
   - 17 unit tests under `@Suite("OmniCore Gen6: Window Visual Transform Semantics & Matrix Geometry Suite", .serialized)` covering:
     1. `testAbsoluteSemanticsCoordinateMapping`: screen-to-surface affine mapping ($tx = -250.0, ty = -180.0$).
     2. `testAbsoluteSemanticsMultiDisplayNegativeCoordinates`: negative coordinate display handling ($tx = 1400.0, ty = -250.0$).
     3. `testRelativeSemanticsFallback`: delta offset behavior ($tx = 50.0, ty = 20.0$).
     4. `testRestingTranslationPhysicalRect500_300`: physical rect `(500, 300, 800, 600)` invariant ($tx = -500.0, ty = -300.0$, non-identity).
     5. `testRestingTranslationAtScreenOrigin`: origin `(0, 0)` preserves identity translation.
     6. `testInstanceRestingTransformMatchesStatic`: API parity between static and instance methods.
     7. `testRestingTranslationRelativeSemanticsIsIdentity`: `.relativeToFrame` resting is `.identity`.
     8. `testScaleConcatenationTranslationTimesScale`: $T(-500, -300) \times S(2, 2)$ yields $a=2, d=2, tx=-1000, ty=-600$.
     9. `testScaleConcatenationNonUniform`: non-uniform scaling ($1.5 \times 0.8$).
     10. `testScaleConcatenationPopinScale`: Hyprland popin (0.87) preserves anchor point.
     11. `testDegenerateRectZeroWidth`: 0 width clamps to positive safe minimum without NaN.
     12. `testDegenerateRectNegativeHeight`: negative height clamps to positive safe minimum without reflection.
     13. `testDegenerateRectBothZeroInVisualFrame`: both zero clamps without NaN.
     14. `testDegenerateRectNaNAndInfinity`: NaN and $\pm\infty$ clamped safely.
     15. `testRandomizedAdversarialDimensionsFuzzing`: 1,000 extreme randomized combinations maintain matrix invertibility and $\det \ge 10^{-6}$.
     16. `testBidirectionalCoordinateConversion`: screenToSurface and surfaceToScreen roundtrip.
     17. `testSendableAndConcurrentInvocation`: Sendable concurrent task safety under Swift 6.

### 1.2 Build & Test Verification Results
- **`swift build`**:
  ```
  Building for debugging...
  Build complete! (1.39 secs.)
  ```
  Result: 0 warnings, 0 errors under Swift 6 strict concurrency checks.

- **`swift build -c release`**:
  ```
  Building for production...
  Build complete! (12.87 secs.)
  ```
  Result: 0 warnings, 0 errors.

- **`swift test --filter WindowVisualTransformTests`**:
  ```
  ✔ Test run with 17 tests in 1 suite passed after 0.004 seconds.
  ```

- **`swift test --no-parallel`**:
  ```
  ✔ Test run with 479 tests in 41 suites passed after 25.558 seconds.
  ```
  Result: 100% pass across all 41 test suites in the repository, zero regressions.

- **Live CLI Probe (`swift run omniblackd --probe-primitives`)**:
  ```
  ================================================================================
                  OmniBlack WindowServer Primitives Probe (Gen 6)
  ================================================================================
  Timestamp:        2026-09-19 06:40:43 +0000
  Connection ID:    2117171
  Universal Owner:  UNCLAIMED / UNENTITLED
  SIP / AMFI:       SIP=NO, AMFI_Relaxed=YES
  Notes:            Universal Owner claim rejected or unverified. Status code: 1002
  --------------------------------------------------------------------------------
  Target Window:    ID=21407, PID=91048 (NATIVE TEST PANEL)
  Initial Bounds:   origin=(500.0, 300.0), size=400.0x300.0
  ================================================================================
  [PASS] Step 1: Translation(-500, -300) (90 µs)
         Description: Apply pure screen-to-surface translation transform
         Matrix:      [ a=1.000,  b=0.000  ]
                      [ c=0.000,  d=1.000  ]
                      [ tx=-500.0, ty=-300.0 ]
         Determinant: 1.000000 (Identity: NO)
  [PASS] Step 2: Concat(Translation(-500, -300), Scale(2, 2)) (30 µs)
         Description: Apply concatenated affine translation and 2x scaling transform
         Matrix:      [ a=2.000,  b=0.000  ]
                      [ c=0.000,  d=2.000  ]
                      [ tx=-1000.0, ty=-600.0 ]
         Determinant: 4.000000 (Identity: NO)
  [PASS] Step 3: RestingTransform Invariant & Baseline Restoration (23 µs)
         Description: Assert resting is Translation(-fx, -fy) and never .identity; commit resting
         Matrix:      [ a=1.000,  b=0.000  ]
                      [ c=0.000,  d=1.000  ]
                      [ tx=-500.0, ty=-300.0 ]
         Determinant: 1.000000 (Identity: NO)
  --------------------------------------------------------------------------------
  Resting Invariant Check: PASSED (Translation != .identity)
  Overall Status:          ALL PRIMITIVE TESTS PASSED
  ================================================================================
  ```
  Result: Exit code 0, all primitive steps pass, resting invariant verified, test panel cleanly torn down.

- **JSON Output Validation (`swift run omniblackd --probe-primitives --json`)**:
  Produced valid schema with `"overallSuccess": true`, `"restingInvariantPassed": true`, 3 steps, and target window metadata.

- **Error Handling Validation (`swift run omniblackd --probe-primitives --target 99999999`)**:
  ```
  [-] Target window acquisition failed: OmniError.windowServerRejected: Operation 'OmniBridge_GetWindowBounds(wid: 99999999)' rejected by WindowServer (status: 1000)
  ```
  Result: Exit code 1, graceful diagnostic reporting, zero panics/crashes.

---

## 2. Logic Chain

1. **Resting Invariant**:
   - In macOS WindowServer's compositor path (`SLSTransactionSetWindowTransform`), affine transforms map screen points to backing surface coordinates: $\mathbf{p}_{\text{surface}} = M \cdot \mathbf{p}_{\text{screen}}$.
   - For a resting window with screen frame origin $(x_p, y_p)$, mapping the top-left screen pixel $(x_p, y_p)$ to surface origin $(0, 0)$ requires $0 = 1 \cdot x_p + tx \implies tx = -x_p$ and $0 = 1 \cdot y_p + ty \implies ty = -y_p$.
   - Therefore, the resting transform is $\text{Translation}(-x_p, -y_p)$. Committing $\text{CGAffineTransform.identity}$ ($tx=0, ty=0$) incorrectly samples the surface at $(x_p, y_p)$, which clips or jumps the window.
   - `WindowVisualTransform.restingTransform` implements this derivation and enforces $tx = -x_p, ty = -y_p$, which is explicitly verified in `testRestingTranslationPhysicalRect500_300` and Step 3 of `--probe-primitives`.

2. **Matrix Concatenation Order**:
   - In absolute semantics, screen coordinates must be translated to the window origin first, then scaled to surface dimensions: $[x, y, 1] \times T \times S$.
   - In CoreGraphics row-vector notation, `translation.concatenating(scale)` implements $T \times S$, resulting in $tx = -x_v \cdot sx$ and $ty = -y_v \cdot sy$.
   - If reversed ($S \times T$), the translation offset remains unscaled by $sx$, causing windows to drift across the screen during scaling animations. `WindowVisualTransform.concat` strictly enforces $T \times S$ for `.absolute` semantics, verified by `testScaleConcatenationTranslationTimesScale` and Step 2 of `--probe-primitives`.

3. **Degenerate Rect Protection**:
   - Windows during layout transitions or popin creation may momentarily have $0$, negative, or non-finite dimensions.
   - Unchecked division by zero produces `NaN` or $\pm\infty$, corrupting WindowServer affine transactions.
   - `WindowVisualTransform.safeRect` and `safeScale` clamp dimensions to minimum positive lower bound $0.001$ and enforce finite origins ($0.0$ on NaN/Inf).
   - Verified by 1,000-iteration randomized fuzzing test (`testRandomizedAdversarialDimensionsFuzzing`) confirming $100\%$ invertibility and zero NaN/Inf leakage.

4. **CLI Diagnostics Architecture**:
   - `runProbePrimitives` operates on `@MainActor` to safely manipulate AppKit test panels.
   - It performs atomic batches via `connection.withTransaction(synchronous: true)` to ensure zero-glitch atomic state updates.
   - The test panel lifecycle is protected by `defer { panel.orderOut(nil); panel.close() }` guaranteeing zero resource leaks even on failure.

---

## 3. Caveats

- **Host Universal Owner Entitlement**: In development environments where SIP is enabled or `com.apple.private.skylight.universal-owner` is not kernel-granted to the binary, `omniwm_claim_universal_owner` returns WindowServer status `1002` (`kCGErrorCannotComplete`). `--probe-primitives` detects this state, reports it in the diagnostic notes, and continues execution using the local process test panel where transaction permissions are natively granted. This behavior is intentional and fully resilient.
- **Scope Discipline**: Write ownership was strictly restricted to:
  1. `Sources/OmniCore/WindowVisualTransform.swift`
  2. `Sources/omniblackd/main.swift`
  3. `Tests/OmniCoreTests/WindowVisualTransformTests.swift`
  No other files were modified.

---

## 4. Conclusion

Milestone M0 (Diagnostic Probes & Transform Semantics Validation) is fully implemented, verified, and complete:
1. `WindowVisualTransform.swift` provides robust, production-grade coordinate mapping adhering strictly to WindowServer absolute semantics, enforcing the resting translation invariant ($tx = -x_p, ty = -y_p$) and degenerate rect safety.
2. `omniblackd --probe-primitives [--target <wid>] [--step-delay <ms>]` provides on-hardware empirical validation of WindowServer transforms and Universal Owner claims.
3. `WindowVisualTransformTests.swift` provides a comprehensive 17-test suite with $100\%$ pass rate and zero regressions across the 479 tests in the full test suite.
4. All code builds with zero errors and zero warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).

---

## 5. Verification Method

To independently verify the implementation, execute the following commands in `/Users/barut/OmniBlack`:

1. **Swift 6 Strict Concurrency Compilation**:
   ```bash
   swift build
   swift build -c release
   ```
   *Expected result*: Build succeeds with 0 warnings and 0 errors.

2. **Unit Test Suite**:
   ```bash
   swift test --filter WindowVisualTransformTests
   ```
   *Expected result*: 17/17 tests pass in `WindowVisualTransformTests`.

3. **Full Regression Test Suite**:
   ```bash
   swift test --no-parallel
   ```
   *Expected result*: 479/479 tests pass across 41 suites with 0 failures.

4. **Live CLI Probe Diagnostics**:
   ```bash
   swift run omniblackd --probe-primitives
   swift run omniblackd --probe-primitives --json
   swift run omniblackd --probe-primitives --target 99999999
   ```
   *Expected result*:
   - Default probe prints formatted report with all 3 steps `[PASS]`, `Resting Invariant Check: PASSED`, exit code 0.
   - `--json` outputs structured JSON with `"overallSuccess": true`.
   - Invalid target outputs error message and exits with code 1.

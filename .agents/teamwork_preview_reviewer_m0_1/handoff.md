# Review & Adversarial Audit Report: Milestone M0

**Reviewer**: `teamwork_preview_reviewer_m0_1`  
**Roles**: Reviewer, Adversarial Critic  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m0_1`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Target Milestone**: Milestone M0 (Diagnostic Probes & Transform Semantics Validation)  
**Date**: 2026-09-19T06:48:30Z  
**Verdict**: **APPROVE**

---

## 1. Review Summary

- **Verdict**: **APPROVE**
- **Integrity Assessment**: **PASS** (Zero integrity violations. No hardcoded results, no facade implementations, no bypassed logic, no fabricated outputs).
- **Swift 6 Strict Concurrency**: **PASS** (0 warnings, 0 errors under `.swiftLanguageMode(.v6)` / `-strict-concurrency=complete`).
- **Unit & Stress Tests**: **PASS** (17/17 in `WindowVisualTransformTests`, 486/486 in full serialized test run).
- **On-Hardware Diagnostic Probes**: **PASS** (Step 1, Step 2, Step 3 all `[PASS]` with exit code 0; `--json` and `--target` error paths validated).

---

## 2. Findings

### [Minor] Finding 1: Test Suite Parallel Resource Contention
- **What**: Running unconstrained parallel `swift test` can occasionally fail 5 legacy tests in `OmniCore Milestone 3: Watchdog Supervisor` due to concurrent Mach port and socket binding contention.
- **Where**: Repository-wide test execution (`swift test`).
- **Why**: Legacy watchdog and socket tests bind to local ports and unix domain sockets simultaneously without process isolation.
- **Note**: This does not affect `WindowVisualTransformTests` (which passes 100% in 0.004s), nor does it affect serialized runs (`swift test --no-parallel` passes 486/486 across all 42 suites).
- **Suggestion**: Ensure CI and full validation scripts invoke tests with `--no-parallel` or serialize port-allocating suites.

---

## 3. Verified Claims

| Claim | Source / Requirement | Verification Method | Result |
|---|---|---|---|
| `TransformSemantics` defines `.absolute` and `.relativeToFrame` | ORIGINAL_REQUEST §R0 | Inspected `Sources/OmniCore/WindowVisualTransform.swift:7-28` | **PASS** |
| Resting transform is $T(-\text{origin.x}, -\text{origin.y})$ and never `.identity` for non-zero origin | ORIGINAL_REQUEST §R0 | Inspected math and executed `WindowVisualTransformTests.testRestingTranslationPhysicalRect500_300` ($tx=-500.0, ty=-300.0, \ne \text{.identity}$) | **PASS** |
| Matrix concatenation order is strictly $T \times S$ in `.absolute` semantics | ORIGINAL_REQUEST §R0 | Verified row-vector algebra ($[x, y, 1] \times T \times S \implies (x - x_v) \cdot s_x$) and tested `WindowVisualTransformTests.testScaleConcatenationTranslationTimesScale` ($tx=-1000.0, ty=-600.0$) | **PASS** |
| CLI `--probe-primitives [--target <wid>]` implemented and functional | ORIGINAL_REQUEST §R0 | Executed `swift run omniblackd --probe-primitives`, `--json`, and `--target 99999999` | **PASS** |
| Degenerate rect protection (0 width/height, NaN, $\pm\infty$) | ORIGINAL_REQUEST §Acceptance Criteria | Verified `safeRect`, `safeSize`, `safeScale`, and executed 1,000-iteration randomized fuzzing test | **PASS** |
| Swift 6 Strict Concurrency compliance | AGENTS.md | Executed `swift build` and `swift build -c release` with 0 warnings/errors | **PASS** |

---

## 4. Adversarial Critique & Stress-Test Results

### Challenge 1: Matrix Concatenation Order Failure Mode
- **Assumption Challenged**: CoreGraphics affine concatenation order between translation and scale.
- **Attack Scenario**: If translation and scale were multiplied in reverse order ($S \times T$), the affine matrix for a window moving to $x_v$ and scaling by $s$ would be $[x, y, 1] \times S \times T = [x \cdot s + tx, y \cdot s + ty, 1]$. With $tx = -x_v$, screen coordinate $x = x_v$ would map to surface coordinate $x_v \cdot s - x_v = x_v(s - 1) \ne 0$. During scaling animations, windows would drift across the screen proportionally to their distance from the origin $(0, 0)$.
- **Empirical Verification**: `WindowVisualTransform.concat` explicitly implements $T \times S$ via `CGAffineTransform(translationX: tx, y: ty).concatenating(CGAffineTransform(scaleX: sx, y: sy))`. When evaluated at screen origin $x = x_v$, $(x_v - x_v) \cdot s = 0$, mapping precisely to surface coordinate $(0, 0)$. Verified in test `testScaleConcatenationTranslationTimesScale`.
- **Verdict**: **ROBUST**. Correct formulation confirmed.

### Challenge 2: Degenerate Rect Singularities and Division-by-Zero
- **Assumption Challenged**: Windows during layout transitions or popin creation may have zero, negative, NaN, or infinite dimensions.
- **Attack Scenario**: Calculating scale as $\text{physSize} / \text{visualSize}$ with $\text{visualSize} = 0$ or negative produces `+Inf`, `-Inf`, or `NaN`, crashing WindowServer affine transactions or leaving corrupted window surfaces.
- **Empirical Verification**: `WindowVisualTransform.safeRect` enforces `minPositiveDimension = 0.001` and replaces non-finite values with safe defaults. 1,000 adversarial combinations of NaN, $\pm\infty$, subnormal, and negative values were tested; 100% maintained $\det \ge 10^{-6}$ and remained invertible.
- **Verdict**: **ROBUST**. Clamping and safety guards are mathematically airtight.

### Challenge 3: Negative Screen Space Coordinates in Multi-Display Topologies
- **Assumption Challenged**: Secondary displays positioned to the left or above the primary display have negative Quartz coordinates (e.g. $x \in [-1920, 0]$).
- **Attack Scenario**: Negating a negative origin yields a positive translation offset ($tx = -(-1400) = +1400$). If naive bounding box clamping treats negative coordinates as invalid, multi-display windows clip or jump.
- **Empirical Verification**: `safeRect` checks `rect.origin.x.isFinite` and preserves negative coordinates without truncation. Mapped point at $(-1400, 250)$ translates to surface origin $(0, 0)$ via $tx = +1400.0, ty = -250.0$. Verified in test `testAbsoluteSemanticsMultiDisplayNegativeCoordinates`.
- **Verdict**: **ROBUST**. Multi-display geometry handled correctly.

### Challenge 4: Target Window Resource Leak in CLI Probe
- **Assumption Challenged**: An exception or premature exit during `--probe-primitives` could orphan native test `NSPanel` surfaces in WindowServer.
- **Attack Scenario**: Spawning an `NSPanel` without guaranteed teardown in all exit paths leaves lingering transparent purple panels on screen.
- **Empirical Verification**: `acquireTargetWindow` returns the panel, and `runProbePrimitives` guards it with:
  ```swift
  defer {
      if let panel = testPanel {
          panel.orderOut(nil)
          panel.close()
      }
  }
  ```
  Guaranteed cleanup verified even when steps fail.
- **Verdict**: **ROBUST**. Resource lifecycle properly protected.

---

## 5. Handoff Protocol Report

### 5.1 Observation
1. **Source Code Inspection**:
   - `Sources/OmniCore/WindowVisualTransform.swift`: 380 lines. Contains `TransformSemantics` (`.absolute`, `.relativeToFrame`), `WindowVisualTransform` struct, static and instance coordinate transformers, `screenToSurface`/`surfaceToScreen` projections, and `WindowTransactionContext` extensions (`setVisualFrame`, `setRestingFrame`).
   - `Sources/omniblackd/main.swift`: Added CLI flags (`--probe-primitives`, `--target <wid>`, `--step-delay <ms>`), probe telemetry models, `acquireTargetWindow`, `executeUniversalOwnerClaim`, and `runProbePrimitives`.
   - `Tests/OmniCoreTests/WindowVisualTransformTests.swift`: 447 lines. 17 unit tests covering absolute/relative semantics, multi-display negative coordinates, resting translation, scale concatenation, degenerate rects, fuzzing, coordinate conversions, and Swift 6 concurrency.
2. **Build Execution**:
   - `swift build`: Finished in 0.48s with 0 warnings and 0 errors.
   - `swift build -c release`: Finished in 11.76s with 0 warnings and 0 errors.
3. **Test Execution**:
   - `swift test --filter WindowVisualTransformTests`: 17 tests passed in 0.004s.
   - `swift test --no-parallel`: 486 tests in 42 suites passed in 25.26s. Zero regressions across the workspace.
4. **CLI Probe Execution**:
   - `swift run omniblackd --probe-primitives`: Exited with code 0. Step 1 (`Translation(-500, -300)`: PASS), Step 2 (`Concat(Translation(-500, -300), Scale(2, 2))`: PASS), Step 3 (`RestingTransform Invariant & Baseline Restoration`: PASS). `Resting Invariant Check: PASSED (Translation != .identity)`.
   - `swift run omniblackd --probe-primitives --json`: Output valid JSON with `"overallSuccess": true`.
   - `swift run omniblackd --probe-primitives --target 99999999`: Gracefully reported `Operation 'OmniBridge_GetWindowBounds(wid: 99999999)' rejected by WindowServer (status: 1000)` and exited with code 1.

### 5.2 Logic Chain
1. *Observation*: Native WindowServer `SLSTransactionSetWindowTransform` applies affine transformations mapping screen points to backing surface coordinates: $\mathbf{p}_{\text{surface}} = M \cdot \mathbf{p}_{\text{screen}}$.
2. *Inference*: A window at screen position $(x_p, y_p)$ requires screen coordinate $(x_p, y_p)$ to map to local surface pixel $(0, 0)$. Thus $0 = 1 \cdot x_p + tx \implies tx = -x_p$ and $ty = -y_p$.
3. *Verification*: Setting `CGAffineTransform.identity` ($tx=0, ty=0$) would map screen point $(x_p, y_p)$ to surface point $(x_p, y_p)$, which is out-of-bounds for any window not located at $(0, 0)$, causing surface clipping or jumps.
4. *Conclusion*: Worker M0's derivation and implementation of `restingTransform` as $T(-x_p, -y_p)$ is mathematically sound and matches WindowServer requirements.
5. *Verification*: The $T \times S$ concatenation order ensures $(x - x_v) \cdot sx = x \cdot sx - x_v \cdot sx$, preserving the window anchor during animations.
6. *Conclusion*: The work product strictly satisfies all requirements of Milestone M0 without shortcuts or dummy facades.

### 5.3 Caveats
- Host Universal Owner Entitlement: In development environments without SIP disabled or without `com.apple.private.skylight.universal-owner` entitlement, `omniwm_claim_universal_owner` returns status `1002`. The probe handles this gracefully by operating on a native test panel.
- Full integration into `CompositorAnimationLoop` and `LiveWindowManager` is scoped for Milestone M2.

### 5.4 Conclusion
Milestone M0 is **APPROVED**. The code is mathematically verified, robust against edge cases and degenerate inputs, fully compliant with Swift 6 strict concurrency, and passes all unit and integration tests.

### 5.5 Verification Method
To independently verify:
```bash
# 1. Build under Swift 6 strict concurrency
swift build
swift build -c release

# 2. Run M0 unit tests
swift test --filter WindowVisualTransformTests

# 3. Run full serialized regression suite
swift test --no-parallel

# 4. Run CLI probe
swift run omniblackd --probe-primitives
swift run omniblackd --probe-primitives --json
swift run omniblackd --probe-primitives --target 99999999
```

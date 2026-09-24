# Handoff Report: `WindowVisualTransformTests` Specification (M0)

**Author**: `teamwork_preview_explorer_m0_3`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_3`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Date**: 2026-09-19  
**Type**: Hard Handoff (Task Complete)  

---

## 1. Observation

1. **User Request & Objective**:
   - Specified in `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md:154-209`:
     - Line 170: "Support testing `Translation(-500,-300)` and `Concat(Translation(-500,-300), Scale(2,2))` on a test panel and on foreign windows."
     - Line 172: "Never commit `.identity` transforms for resting windows; resting transform must map screen to window-local coordinates (`Translation(-frame.origin.x, -frame.origin.y)`)."
     - Line 201: Acceptance criteria explicitly requires: "`WindowVisualTransformTests`: absolute semantics mapping, resting translation, scale concatenation, and degenerate rect safety."
   - Dispatched task requirements:
     - "Test absolute semantics coordinate mapping."
     - "Test resting translation: assert restingTransform for physical rect (500, 300, 800, 600) yields tx = -500.0, ty = -300.0 (in absolute semantics)."
     - "Test scale concatenation: Translation * Scale."
     - "Test degenerate rect safety: zero width, negative height, NaN/infinite values clamping to safe positive minimum."
     - "Ensure tests use Swift Testing or XCTest cleanly with Swift 6 strict concurrency checks."

2. **Architectural Surveys**:
   - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_1/survey_report.md:351-405`:
     - Details `WindowVisualTransform.swift` architecture with `TransformSemantics` (`.absolute`, `.relativeToFrame`).
     - Details resting transform mapping $M_{\text{resting}} = \text{Translation}(-frame.origin.x, -frame.origin.y)$.
   - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_2/survey_report.md:110-214`:
     - Proves mathematically that WindowServer compositor transforms under Universal Ownership map **Screen Space to Window-Local Surface Space** ($p_{\text{surface}} = M \cdot p_{\text{screen}}$).
     - Proves that committing `.identity` causes severe texture misalignment / clipping, whereas resting windows must commit $\text{Translation}(-fx, -fy)$.
   - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_3/survey_report.md:534-603`:
     - Outlines the preliminary test suite structure for `WindowVisualTransformTests` under Swift Testing.

3. **Existing Codebase Patterns**:
   - `Tests/OmniCoreTests/` contains 42 test suites, overwhelmingly using Swift Testing (`import Testing`, `@Suite`, `@Test`, `#expect`).
   - `HardwareDownscaleAdversarialTests.swift:200-274` demonstrates established adversarial fuzzing and non-finite clamping verification patterns for matrix transforms in this repository (e.g. `t.a >= 0.001`, `det >= 1e-6`, `!t.a.isNaN`, invertibility checks).
   - `Package.swift:70-76`:
     - Target `OmniCoreTests` depends on `OmniCore`, `OmniUI`, `OmniBridge` with `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.

---

## 2. Logic Chain

1. **Derivation of Resting Invariant**:
   - From Observation 1 & 2: A window resting at screen rect $(fx, fy, fw, fh)$ must map the screen origin pixel $(fx, fy)$ to surface pixel $(0, 0)$.
   - In unscaled state ($a=1, d=1, b=0, c=0$):
     $$0 = fx + tx \implies tx = -fx, \quad 0 = fy + ty \implies ty = -fy$$
   - For physical rect $(500, 300, 800, 600)$, this yields $tx = -500.0, ty = -300.0$.
   - Any commit of `.identity` ($tx = 0, ty = 0$) results in sampling outside the window surface.
   - Therefore, the test suite must assert both $tx = -500.0, ty = -300.0$ and `restingTransform != .identity`.

2. **Derivation of Coordinate Mapping**:
   - When a window is visually presented at $(vx, vy, vw, vh)$, the screen point $(vx, vy)$ must map to surface $(0, 0)$.
   - Under `.absolute` semantics: $tx = -vx, ty = -vy$, mapping the presentation coordinates directly.
   - Under `.relativeToFrame` fallback semantics: $tx = vx - fx, ty = vy - fy$, representing a relative offset from the physical frame.
   - The test suite must test both branches explicitly.

3. **Derivation of Scale Concatenation (`Translation * Scale`)**:
   - From Observation 1: `Concat(Translation(-500, -300), Scale(2, 2))`.
   - CoreGraphics row-vector concatenation (`T.concatenating(S)`) evaluates as $P \cdot (T \cdot S)$:
     $$x' = (x - 500) \cdot 2 = 2x - 1000, \quad y' = (y - 300) \cdot 2 = 2y - 600$$
     Yielding $a = 2.0, d = 2.0, tx = -1000.0, ty = -600.0$.
   - The test suite also tests non-uniform scaling, popin scaling ($0.87$), and invertibility ($M \cdot M^{-1} = I$).

4. **Derivation of Degenerate Rect Safety**:
   - From Observation 3: If width or height is $0$, negative, NaN, or $\pm\infty$, unconstrained math would cause division by zero or NaN poisoning.
   - The test suite asserts that dimensions clamp to a safe positive minimum ($\ge 0.001$), scale factors clamp to $\ge 0.001$, determinant $\det \ge 10^{-6}$, and $M^{-1}$ exists without throwing or producing NaN.

5. **Swift 6 Concurrency Formulation**:
   - From Observation 3: `OmniCoreTests` runs under `-strict-concurrency=complete`.
   - The suite is structured as `struct WindowVisualTransformTests: Sendable` with pure functions, zero mutable shared state, and concurrent task group execution verification.

---

## 3. Caveats

1. **Implementation Delegation**:
   - This task is strictly read-only test suite design. The concrete production implementation of `Sources/OmniCore/WindowVisualTransform.swift` is being authored by worker/explorer agents (e.g. `teamwork_preview_explorer_m0_1`).
2. **API Ergonomics**:
   - Both static dispatch (`WindowVisualTransform.restingTransform(...)`, `WindowVisualTransform.screenTransform(...)`) and instance dispatch (`visualTransform.restingTransform(...)`) are supported and tested to avoid signature brittleness.
3. No caveats remain regarding the mathematical foundations or test assertions.

---

## 4. Conclusion

The test suite specification for `Tests/OmniCoreTests/WindowVisualTransformTests.swift` is fully designed and documented in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_3/spec.md`. It provides 16 exhaustive test cases covering:
1. Absolute semantics coordinate mapping and multi-screen negative bounds.
2. Resting translation invariant ($tx = -500.0, ty = -300.0$ for $(500, 300, 800, 600)$, strictly non-identity).
3. Scale concatenation ($T(-500, -300) \times S(2, 2)$, popin scale $0.87$, invertibility).
4. Degenerate rect clamping (zero, negative, NaN, infinity, 1000-iteration randomized fuzzing).
5. Swift 6 strict concurrency compliance and multi-task safety.

---

## 5. Verification Method

1. **Inspect Specification**:
   View `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_3/spec.md`.
2. **Post-Implementation Compilation & Execution**:
   Once `WindowVisualTransform.swift` and `WindowVisualTransformTests.swift` are committed:
   ```bash
   swift test --filter WindowVisualTransformTests
   ```
3. **Strict Concurrency Build**:
   ```bash
   swift build
   swift test
   ```
4. **Invalidation Condition**:
   Any failure of `restingTransform` to return $tx = -500.0, ty = -300.0$ for $(500, 300, 800, 600)$, any unhandled NaN/infinity division crash, or any Swift 6 concurrency warning invalidates the implementation.

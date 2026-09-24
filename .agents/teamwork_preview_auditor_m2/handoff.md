# Forensic Audit Report: Milestone M2 (Animation Core & Compositor Pipeline)

**Work Product**: Milestone M2 implementation by `teamwork_preview_worker_m2`  
**Profile**: General Project (Integrity Mode: development)  
**Verdict**: **CLEAN**  

---

## 1. Observation

Direct empirical observations and code inspections conducted by the auditor:

### 1.1 Static Source Code Analysis for Zero Stubs
1. **Timebase Implementation (`Sources/OmniBridge/OmniBridge.c:1481–1536`)**:
   - `s_init_host_timebase`: Uses `mach_timebase_info(&s_host_timebase_info)`. Computes `s_host_timebase_scale = ((double)s_host_timebase_info.numer) / (((double)s_host_timebase_info.denom) * 1000000000.0)`.
   - `OmniBridge_HostTimeToSeconds(uint64_t hostTime)`: Invokes `pthread_once(&s_host_timebase_once, s_init_host_timebase)` and multiplies `(double)hostTime * s_host_timebase_scale`.
   - `OmniDisplayLink_OutputCallback`: Converts both `inNow->hostTime` and `inOutputTime->hostTime` via `OmniBridge_HostTimeToSeconds`, completely fixing the 41.67x time distortion bug on Apple Silicon.
   - Dynamic SPI bindings for `s_fn_SLSTransactionMoveWindowWithGroup` and `s_fn_SLSTransactionClearWindowLockedBounds` (with zero-rect fallback).
2. **Cubic Bezier Analytical Solver (`Sources/OmniCore/AnimationCurve.swift:46–150`)**:
   - `CubicBezierSolver`: Derives analytical polynomial coefficients ($ax, bx, cx, ay, by, cy$).
   - Implements `solveU(forX:epsilon:maxIterations:)` using Newton-Raphson iteration with bisection fallback when $|x'(u)| \le 10^{-12}$. Clamps $x_1, x_2 \in [0, 1]$ while permitting $y_1, y_2 \notin [0, 1]$ for overshoot ($y > 1.0$) and anticipation ($y < 0.0$).
   - Zero table lookups or piecewise linear approximations.
3. **Harmonic Spring Parameterization (`Sources/OmniCore/AnimationCurve.swift:159–281`)**:
   - `SpringConfiguration`: Implements bi-directional round-trip formulas between physical constants $(k, c, m)$ and modal parameters $(\zeta, \omega_n)$: $\omega_n = \sqrt{k/m}$, $\zeta = c / (2 m \omega_n)$, $k = m \omega_n^2$, $c = 2 m \zeta \omega_n$.
   - Standard presets defined: `.hyprlandSnappy`, `.hyprlandEasy`, `.criticallyDamped`, `.missionControl`.
4. **5D Physics State Integration (`Sources/OmniCore/PhysicsEngine.swift:8–149`)**:
   - `SpringState1D`: Analytical closed-form solutions for critically damped ($\zeta = 1$), underdamped ($\zeta < 1$), and overdamped ($\zeta > 1$) harmonic oscillators.
   - `WindowPhysicsFrame`: Tracks 5 independent degrees of freedom: $(x, y, \text{width}, \text{height}, \alpha)$.
   - Settle condition checks both spatial displacement/velocity thresholds and fine-grained alpha threshold ($|\Delta\alpha| < 0.005, |v_\alpha| < 0.01$).
   - `HyprlandPhysicsEngine`: Thread-safe via `NSLock`; crucially dispatches settle callbacks `onWindowSettled` and `onSettle` outside the lock to prevent re-entrancy deadlocks.
5. **Lockstep Atomic Border Batching (`Sources/OmniCore/CompositorAnimationLoop.swift:293–354`)**:
   - In `step(dt:)`, for active tiled windows, `txn.setVisualFrame` and `txn.setAlpha` are batched.
   - For the focused window, `BorderGeometry.resolve(windowFrame:targetVisualRect, rimWidth:border.rimWidth, scale:border.backingScale)` is computed and `txn.setVisualFrame` for `border.borderWindowID` is committed within the **exact same** `SLSTransaction`.
   - On-demand display link start (`startIfNeeded()`) and automatic 250ms idle shutdown (`idleGracePeriod`).
6. **Zero-Snap 4-Stage Pipeline (`Sources/OmniCore/LiveWindowManager.swift:1334–1411`)**:
   - Stage 1: Atomically pre-commits visual frame matching current position to hold screen steady.
   - Stage 2: Performs single non-blocking AX write for physical geometry.
   - Stage 3: Registers physics spring goal without committing `setTile(final)`.
   - Stage 4: On settle, hook finalizes with `setRestingFrame` and alpha 1.0.
   - Window creation popin: Lines 752–770 implement `windowsIn` starting from 87% scale anchored at center and alpha 0 -> 1.
7. **Deterministic Motion Policy (`Sources/OmniCore/MotionPolicy.swift:33–78`)**:
   - `shouldAnimate(settings:)`: Evaluates `configEnabled && !noAnimationsFlag && isUniversalOwner && !reduceMotion`.
   - Queries `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` and CFPreferences `reduceMotion`.

### 1.2 Anti-Cheating & Test Integrity Verification
- `Tests/OmniCoreTests/DisplayLinkTimebaseTests.swift`: 11 tests verifying conversion exactness against `mach_timebase_info`, monotonicity, linearity ($f(2t) = 2f(t)$), 30-day uptime ticks, and 120Hz spring settling benchmarks.
- `Tests/OmniCoreTests/AnimationCurveTests.swift`: 13 tests verifying boundary conditions, linear identity, CSS curve monotonicity, positive overshoot (> 1.08), negative anticipation (< -0.05), zero-derivative bisection fallback, analytical velocity vs symmetric finite differences, and spring parameter round-tripping.
- `Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift`: 6 tests checking all 16 permutations of the motion policy truth table, lockstep border and window transform batching in `CompositorCommitRecord`, on-demand display link start/stop, 87% popin geometry, animation cancellation, and overview controller visual transforms.
- Searches for dummy returns, `#expect(true)` tautologies, or placeholder constants returned zero violations.

### 1.3 Compilation & Execution Output
1. `swift build`:
   ```
   Building for debugging...
   Build complete! (0.49 secs.)
   ```
   Zero warnings, zero errors under `.swiftLanguageMode(.v6)`.
2. `swift build -c release`:
   ```
   Building for production...
   Build complete! (14.20 secs.)
   ```
   Zero warnings, zero errors under release optimization.
3. `swift test --filter DisplayLinkTimebaseTests`:
   ```
   ✔ Suite "OmniCore Gen6: DisplayLink Timebase & 120Hz Oscillator Suite" passed after 0.001 seconds (11/11 passed).
   ```
4. `swift test --filter AnimationCurveTests`:
   ```
   ✔ Suite "OmniCore Gen6: Animation Curve & Physics Parameter Suite" passed after 0.005 seconds (13/13 passed).
   ```
5. `swift test --filter AnimatedLayoutCommitTests`:
   ```
   ✔ Suite "OmniCore Gen6: Animated Layout Commit, Lockstep Border & Motion Policy Suite" passed after 0.024 seconds (6/6 passed).
   ```
6. `swift test --no-parallel` (Full suite):
   ```
   ✔ Test run with 564 tests in 53 suites passed after 25.081 seconds (564/564 passed, 0 failures).
   ```

---

## 2. Logic Chain

1. **Premise 1 (Zero Stubs)**: Production code in `Sources/` must contain real implementations without dummy constants, empty placeholders, or simulated bypasses.
   - Direct inspection of `Sources/OmniBridge/OmniBridge.c`, `Sources/OmniCore/AnimationCurve.swift`, `Sources/OmniCore/PhysicsEngine.swift`, `Sources/OmniCore/CompositorAnimationLoop.swift`, `Sources/OmniCore/LiveWindowManager.swift`, and `Sources/OmniCore/MotionPolicy.swift` shows full analytical and hardware-backed algorithms (closed-form differential equations, Newton-Raphson + bisection root finding, atomic `SLSTransaction` batching, and 4-stage zero-snap AX transitions).
2. **Premise 2 (Test Authenticity & Rigor)**: Tests must assert concrete mathematical properties and runtime invariants rather than hardcoded outputs or trivial self-certifications.
   - Direct inspection of the three test suites confirms rigorous assertions (e.g. comparing `OmniBridge_HostTimeToSeconds` against raw `mach_timebase_info` calculations, verifying overshoot $> 1.08$ on cubic bezier curves, comparing analytical derivatives with finite differences, validating 16-entry truth tables, and asserting single-transaction batching).
3. **Premise 3 (Build & Concurrency Compliance)**: OmniBlack requires Swift 6 strict concurrency checks (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with zero warnings.
   - Debug and release builds compiled with zero warnings and zero errors. All 564 tests passed with 0 failures and 0 regressions.
4. **Conclusion**: Milestone M2 fully complies with all requirements from `ORIGINAL_REQUEST.md`, `PROJECT.md`, and `AGENTS.md`. No integrity violations exist.

---

## 3. Caveats

- Universal Ownership is required at runtime to commit hardware window affine transforms via private SkyLight SPIs. On systems without Universal Ownership entitlements, `MotionPolicy` deterministically disables animations and falls back to immediate AX positioning.
- Hardware ProMotion dynamic refresh rate variation (e.g. switching between 60Hz and 120Hz dynamically) was tested across fixed 120Hz and synthetic dt steps; live dynamic display link callbacks with physical displays require a live WindowServer session.

---

## 4. Conclusion

**Verdict: CLEAN**

Milestone M2 (Animation Core & Compositor Pipeline) is an authentic, robust, and mathematically sound implementation:
- The 41.67x timebase distortion bug has been completely eliminated using `mach_timebase_info` and `pthread_once`.
- The cubic-bezier solver and 5D physics engine use genuine analytical equations with proper numerical fallback and C1 continuity.
- Window visual transforms and active focused borders are batched in lockstep in a single atomic `SLSTransaction`.
- The 4-stage zero-snap layout pipeline and `windowsIn` popin transitions are fully implemented and verified.
- 564/564 tests pass across the entire codebase with zero warnings under Swift 6 strict concurrency checks.

---

## 5. Verification Method

To independently verify the auditor's findings from the workspace root `/Users/barut/OmniBlack`:

1. **Verify Swift 6 Strict Build**:
   ```bash
   swift build
   swift build -c release
   ```
   *Expected:* Compiles with 0 warnings and 0 errors.

2. **Verify Milestone M2 Test Suites**:
   ```bash
   swift test --filter DisplayLinkTimebaseTests
   swift test --filter AnimationCurveTests
   swift test --filter AnimatedLayoutCommitTests
   ```
   *Expected:* 30/30 tests pass across 3 suites.

3. **Verify Full Project Regression Suite**:
   ```bash
   swift test --no-parallel
   ```
   *Expected:* 564/564 tests pass across 53 suites with zero failures.

4. **Verify Static Implementations**:
   - `Sources/OmniBridge/OmniBridge.c`: Lines 1481–1536 (`OmniBridge_HostTimeToSeconds`).
   - `Sources/OmniCore/AnimationCurve.swift`: Lines 46–150 (`CubicBezierSolver`).
   - `Sources/OmniCore/CompositorAnimationLoop.swift`: Lines 331–354 (lockstep border batching in `step(dt:)`).
   - `Sources/OmniCore/LiveWindowManager.swift`: Lines 1334–1411 (4-stage zero-snap) and 752–770 (popin).

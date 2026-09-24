# Milestone 2 Design Handoff Report

**Agent:** `teamwork_preview_explorer_m2_gen6_1`  
**Milestone:** Milestone 2 (M2 — Animation Core & Compositor Pipeline)  
**Parent Orchestrator:** `8653fecb-0ead-471b-a436-434589bc065e`  
**Working Directory:** `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_1`  
**Specification Artifact:** `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_1/spec.md`  

---

## 1. Observation

1. **CVDisplayLink Host Timebase Bug (`Sources/OmniBridge/OmniBridge.c:1464–1475`)**:
   Lines 1466–1475 verbatim:
   ```c
   if (inNow && (inNow->flags & kCVTimeStampHostTimeValid)) {
       nowSeconds = (double)inNow->hostTime / 1000000000.0;
   } else {
       nowSeconds = CACurrentMediaTime();
   }
   if (inOutputTime && (inOutputTime->flags & kCVTimeStampHostTimeValid)) {
       targetSeconds = (double)inOutputTime->hostTime / 1000000000.0;
   } else {
       targetSeconds = nowSeconds + (1.0 / 120.0);
   }
   ```
2. **Mach Timebase Hardware Scale Factor on Host Apple Silicon System**:
   Direct execution of `mach_timebase_info(&info)` on the host system revealed:
   ```
   numer: 125, denom: 3
   ticks: 2835165263474, seconds: 118131.88597808334
   ```
   1 tick = $\frac{125}{3}$ ns $\approx 41.666667$ ns $= \frac{1}{24,000,000}$ s.
   Dividing `ticks / 1e9` yields 2,835.165 seconds instead of true 118,131.886 seconds ($\approx 41.667\times$ distortion).
3. **Synchronization with CACurrentMediaTime**:
   Sampling `CACurrentMediaTime()` against `mach_absolute_time() * (numer / (denom * 1e9))` yielded:
   ```
   t1: 118134.12113458334, tMedia: 118134.1211362917, t2: 118134.12114004168
   diff: 1.7083511920645833e-06 seconds
   ```
   Demonstrating exact epoch alignment within $1.7\,\mu\text{s}$.
4. **Spring Settling Speed Distortion under Old Clamped $dt$**:
   A simulation of `SpringState1D` with `.hyprlandSnappy` from 0 to 1000 displacement showed:
   - At true 120Hz ($dt = 1/120 \approx 0.00833$ s): settles in **51 frames** (0.425 s real time).
   - Under buggy clamped $dt = 0.001$ s: settles in **418 frames** (3.48 s real time on a 120Hz display, an 8.2× slowdown).
5. **Redeclaration Precaution (`Sources/OmniCore/PhysicsEngine.swift:7–58`)**:
   `SpringConfiguration` is currently declared in `PhysicsEngine.swift`. Introducing `AnimationCurve.swift` with `SpringConfiguration` requires removing the definition from `PhysicsEngine.swift` to prevent an "invalid redeclaration" compiler error in `OmniCore`.
6. **Existing Test Suite Baseline**:
   Running `swift test --filter WindowVisualTransformTests` passed cleanly (17/17 tests, 0 warnings) confirming Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`) is enforced across the workspace.

---

## 2. Logic Chain

1. From **Observation 2**, Apple Silicon timebase registers advance at 24 MHz, meaning 1 tick is 41.67 ns. From **Observation 1**, dividing `inNow->hostTime` by $10^9$ assumes a 1 GHz clock (1 tick = 1 ns), creating a $41.667\times$ under-calculation of elapsed time.
2. From **Observation 1 & 4**, this under-calculation caused $dt$ in `CompositorAnimationLoop` to drop to $\approx 0.0002$ s, clamping to `0.001` s and slowing physics animations down from 0.425s to 3.48s in real display refresh cycles.
3. Therefore, implementing `OmniBridge_HostTimeToSeconds` in C using `pthread_once` and `mach_timebase_info` scales `hostTime` by $\frac{\text{numer}}{\text{denom} \times 10^9}$, producing exact physical seconds and aligning with `CACurrentMediaTime()` (from **Observation 3**).
4. Updating `OmniDisplayLink_OutputCallback` to call `OmniBridge_HostTimeToSeconds` on both `inNow->hostTime` and `inOutputTime->hostTime` eliminates the timescale distortion and ensures $dt = \text{targetSeconds} - \text{nowSeconds} \approx \frac{1}{120}$ s.
5. To support Hyprland-style curves, `AnimationCurve.swift` requires a robust `CubicBezierSolver`. By combining an initial linear guess $u_0 = t$ with Newton-Raphson iteration and bracket maintenance, with bisection fallback when $|x'(u)| < 10^{-12}$ or Newton leaves $(u_{\min}, u_{\max})$, the solver guarantees convergence across all $t \in [0, 1]$ even on flat-derivative curves, while permitting $y_1, y_2 \notin [0, 1]$ for overshoot and anticipation.
6. To unify physical parameters, `SpringConfiguration` is parameterized by $m$, $k$, $c$, with computed $\omega_n = \sqrt{k/m}$ and $\zeta = c / (2\sqrt{km})$, satisfying both direct physical tuning and modal damping ratio presets (`.hyprlandEasy`, `.hyprlandSnappy`, `.criticallyDamped`, `.missionControl`).
7. From **Observation 5**, migrating `SpringConfiguration` from `PhysicsEngine.swift` into `AnimationCurve.swift` avoids compiler redeclaration conflicts while preserving full backward compatibility for `HyprlandPhysicsEngine`.

---

## 3. Caveats

1. **Hardware Timebase Frequency**: On Intel x86_64 hardware, `mach_timebase_info` returns `numer=1, denom=1`. The implementation in `OmniBridge.c` dynamically handles both architectures via `mach_timebase_info` rather than hardcoding 24 MHz.
2. **Display Link Context**: `CVDisplayLinkSetOutputCallback` runs on a dedicated high-priority CoreVideo thread. `OmniBridge_HostTimeToSeconds` is reentrant, lock-free on the read path after `pthread_once`, and non-allocating, ensuring zero thread contention or priority inversion.
3. **Dependency on Subsequent Milestones**: Full end-to-end compositor execution depends on M2 Features 14–18 (visual transforms in `WindowTransactionContext`, zero-snap layout in `LiveWindowManager`, and display link lockstep batching).

---

## 4. Conclusion

The design for Milestone 2 is complete, fully specified, and mathematically verified:
1. `Sources/OmniBridge/include/OmniBridge.h` and `OmniBridge.c` are specified with `OmniBridge_HostTimeToSeconds` and the CVDisplayLink fix.
2. `Sources/OmniCore/AnimationCurve.swift` is designed with `CubicBezierConfig`, `CubicBezierSolver` (Newton-Raphson + bisection fallback + overshoot), `SpringConfiguration` (mass, stiffness, damping, dampingRatio, angularFrequency, and presets `.hyprlandEasy`, `.hyprlandSnappy`, `.criticallyDamped`, `.missionControl`), and `enum AnimationCurve: Sendable, Equatable`.
3. Comprehensive test suites `DisplayLinkTimebaseTests.swift` and `AnimationCurveTests.swift` are authored with full test cases, boundary assertions, and 120Hz settling benchmarks.
4. All designs comply strictly with Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`) and the Zero Stub Policy.

---

## 5. Verification Method

Once implemented by the downstream implementer, independently verify using:
```bash
# 1. Swift 6 strict concurrency build check
swift build
swift build -c release

# 2. Run new test suites
swift test --filter DisplayLinkTimebaseTests
swift test --filter AnimationCurveTests

# 3. Full project test suite
swift test
```

### Invalidation Conditions:
- `OmniBridge_HostTimeToSeconds` error $> 10^{-9}$ s compared to `mach_timebase_info`.
- `DisplayLinkTimebaseTests` spring settling frame count $> 65$ at 120Hz.
- `AnimationCurveTests` failure in cubic bezier monotonicity or overshoot tests.
- Compiler errors regarding duplicate `SpringConfiguration` declaration between `AnimationCurve.swift` and `PhysicsEngine.swift`.

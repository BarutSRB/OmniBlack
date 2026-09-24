# Technical Specification: Milestone 2 — Animation Core, Timebase & Curves

**Document ID:** `OMNIBLACK-M2-SPEC-GEN6-1`  
**Author:** `teamwork_preview_explorer_m2_gen6_1`  
**Date:** 2026-09-19  
**Target Milestone:** Milestone 2 (M2 — Animation Core & Compositor Pipeline)  
**Parent Orchestrator:** `8653fecb-0ead-471b-a436-434589bc065e`  
**Working Directory:** `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_1`  

---

## 1. Executive Summary & Design Scope

Milestone 2 establishes the physical and mathematical foundation for OmniBlack's 120Hz ProMotion window animations, eliminating the animation stutter, timescale collapse, and frame snapping identified during the Phase 0 audit.

This specification details the architecture, mathematical formulations, exact function signatures, implementation code, and comprehensive unit test suites for:
1. **Host Timebase & DisplayLink Synchronization (`OmniBridge`)**:
   - `OmniBridge_HostTimeToSeconds(uint64_t hostTime)` implemented in C using cached `mach_timebase_info` via `pthread_once`.
   - Resolution of the critical Mach ticks timebase bug at line 1428 in `Sources/OmniBridge/OmniBridge.c`, converting `inNow->hostTime` and `inOutputTime->hostTime` to physical seconds aligned with `CACurrentMediaTime()`.
2. **Animation Curves & Physical Oscillators (`OmniCore/AnimationCurve.swift`)**:
   - `enum AnimationCurve: Sendable, Equatable` supporting `.spring(SpringConfiguration)` and `.bezier(CubicBezierConfig)`.
   - `CubicBezierSolver`: high-precision root finding on unit interval $[0, 1]$ using Newton-Raphson iteration with bisection fallback, explicitly supporting overshoot ($y < 0$ and $y > 1$).
   - `SpringConfiguration`: unified 2nd-order damped harmonic oscillator configuration exposing `mass`, `stiffness`, `damping`, `dampingRatio`, and `angularFrequency`.
   - Presets: `.hyprlandEasy`, `.hyprlandSnappy`, `.criticallyDamped`, and `.missionControl`.
3. **Unit Test Suites (`Tests/OmniCoreTests`)**:
   - `DisplayLinkTimebaseTests.swift`: verifying `OmniBridge_HostTimeToSeconds` accuracy, epoch consistency, and 120Hz spring settling benchmarks.
   - `AnimationCurveTests.swift`: verifying cubic bezier monotonicity, positive overshoot, negative anticipation, zero-derivative stability, spring parameter round-tripping, and Swift 6 concurrency.

---

## 2. Component 1: Host Timebase & CVDisplayLink Fix (`OmniBridge`)

### 2.1 Root Cause & Physical Analysis

In `Sources/OmniBridge/OmniBridge.c` (lines 1464–1475), the `CVDisplayLink` output callback previously contained:
```c
if (inNow && (inNow->flags & kCVTimeStampHostTimeValid)) {
    nowSeconds = (double)inNow->hostTime / 1000000000.0; // BUG: Assumed 1 tick == 1 ns
} else {
    nowSeconds = CACurrentMediaTime();
}
if (inOutputTime && (inOutputTime->flags & kCVTimeStampHostTimeValid)) {
    targetSeconds = (double)inOutputTime->hostTime / 1000000000.0; // BUG: Assumed 1 tick == 1 ns
}
```

#### The Hardware Mechanism on Apple Silicon:
- `inNow->hostTime` represents CPU timebase counter ticks from `mach_absolute_time()`.
- On all Apple Silicon architectures (M1, M2, M3, M4), the CPU timebase register frequency is fixed at **24.0 MHz** (24,000,000 cycles per second).
- Querying `mach_timebase_info(&info)` yields:
  $$\text{numer} = 125, \quad \text{denom} = 3$$
  $$1 \text{ tick} = \frac{125}{3} \text{ ns} \approx 41.666667 \text{ ns} = \frac{1}{24,000,000} \text{ s}$$
- Dividing raw ticks by $10^9$ treats 1 tick as 1 ns (1.0 GHz frequency). Consequently:
  - 1 real second produces 24,000,000 ticks.
  - Divided by $10^9$, this evaluates to **0.024 seconds** — a **41.667× time distortion**!
- When `CompositorAnimationLoop.handleDisplayLinkTick` calculates:
  $$dt = \min(0.05, \max(0.001, nowSeconds - lastTimestamp))$$
  a 120Hz VBlank interval ($\approx 8.333$ ms) yields:
  $$dt_{\text{buggy}} \approx 8.333 \times 10^{-3} \times 0.024 \approx 0.0002 \text{ s}$$
  This collides with the lower clamp `0.001` s. As an empirical consequence, a spring oscillator requiring 51 frames (0.425 s) to settle at 120Hz instead required **418 frames (3.48 s)** — an 8.3× wall-clock slowdown.
- Furthermore, if `inNow` ever lacked `kCVTimeStampHostTimeValid`, the fallback `CACurrentMediaTime()` returns true seconds since boot ($\approx 120,000$ s), creating a 117,000-second epoch discontinuity against the 2,800-second buggy `nowSeconds`.

### 2.2 API Specification (`Sources/OmniBridge/include/OmniBridge.h`)

Add the following declaration in `OmniBridge.h` within the section `/* System Gestures & DisplayLink / VBlank Synchronization */` (around line 364):

```c
/**
 * Converts a Mach absolute host time tick count (e.g. from mach_absolute_time()
 * or CVTimeStamp.hostTime) to floating-point seconds referenced to system boot.
 *
 * Utilizes a cached mach_timebase_info scale factor initialized once via pthread_once.
 * Thread-safe, non-allocating, and lock-free on the steady-state fast path.
 *
 * @param hostTime Mach absolute host time counter ticks.
 * @return Physical time elapsed in seconds since system boot (matching CACurrentMediaTime epoch).
 */
double OmniBridge_HostTimeToSeconds(uint64_t hostTime);

#define DockBridge_HostTimeToSeconds OmniBridge_HostTimeToSeconds
```

### 2.3 Implementation Specification (`Sources/OmniBridge/OmniBridge.c`)

#### Include Requirements:
Ensure `<mach/mach_time.h>` is included at the top of `OmniBridge.c`.

#### Timebase Caching Logic:
```c
#include <mach/mach_time.h>
#include <pthread.h>

/* ========================================================================= */
/* Mach Timebase Info & Host Time Conversion                                 */
/* ========================================================================= */

static mach_timebase_info_data_t s_host_timebase_info = {0, 0};
static double s_host_timebase_scale = 0.0;
static pthread_once_t s_host_timebase_once = PTHREAD_ONCE_INIT;

static void s_init_host_timebase(void) {
    if (mach_timebase_info(&s_host_timebase_info) == KERN_SUCCESS && s_host_timebase_info.denom != 0) {
        // scale = (numer / denom) / 1e9 = numer / (denom * 1,000,000,000.0)
        s_host_timebase_scale = ((double)s_host_timebase_info.numer) /
                                (((double)s_host_timebase_info.denom) * 1000000000.0);
    } else {
        // Fallback to 1 tick = 1 ns
        s_host_timebase_scale = 1.0 / 1000000000.0;
    }
}

double OmniBridge_HostTimeToSeconds(uint64_t hostTime) {
    pthread_once(&s_host_timebase_once, s_init_host_timebase);
    return (double)hostTime * s_host_timebase_scale;
}
```

#### Fixed CVDisplayLink Callback:
In `OmniBridge.c`, replace lines 1464–1476 with:

```c
static CVReturn OmniDisplayLink_OutputCallback(
    CVDisplayLinkRef displayLink,
    const CVTimeStamp *inNow,
    const CVTimeStamp *inOutputTime,
    CVOptionFlags flagsIn,
    CVOptionFlags *flagsOut,
    void *displayLinkContext
) {
    OmniDisplayLinkWrapper *wrapper = (OmniDisplayLinkWrapper *)displayLinkContext;
    if (!wrapper || !wrapper->callback) return kCVReturnSuccess;

    double nowSeconds = 0.0;
    double targetSeconds = 0.0;

    if (inNow && (inNow->flags & kCVTimeStampHostTimeValid)) {
        nowSeconds = OmniBridge_HostTimeToSeconds(inNow->hostTime);
    } else {
        nowSeconds = CACurrentMediaTime();
    }

    if (inOutputTime && (inOutputTime->flags & kCVTimeStampHostTimeValid)) {
        targetSeconds = OmniBridge_HostTimeToSeconds(inOutputTime->hostTime);
    } else {
        targetSeconds = nowSeconds + (1.0 / 120.0);
    }

    wrapper->callback(wrapper->userData, nowSeconds, targetSeconds);
    return kCVReturnSuccess;
}
```

---

## 3. Component 2: `Sources/OmniCore/AnimationCurve.swift`

### 3.1 Architectural Overview

`AnimationCurve.swift` encapsulates timing curves and physics configurations in `OmniCore`. It provides two distinct timing mechanisms:
1. **Parametric Cubic Bezier Curves (`CubicBezierSolver`)**:
   Time-normalized progression on $t \in [0, 1]$ solved analytically via Bernstein polynomials, supporting overshoot ($y > 1.0$) and anticipation ($y < 0.0$).
2. **Harmonic Spring Oscillators (`SpringConfiguration`)**:
   Physical 2nd-order differential equations characterized by mass, stiffness, and damping, providing exact dynamic motion without fixed durations.

### 3.2 Cubic Bezier Mathematical Derivation

A cubic Bezier timing curve is defined by four control points:
$$P_0 = (0, 0), \quad P_1 = (x_1, y_1), \quad P_2 = (x_2, y_2), \quad P_3 = (1, 1)$$
where $x_1, x_2 \in [0, 1]$ are clamped to ensure monotonicity in the time domain, while $y_1, y_2 \in \mathbb{R}$ are unconstrained.

The Bernstein polynomial representation is:
$$\mathbf{B}(u) = (1 - u)^3 P_0 + 3(1 - u)^2 u P_1 + 3(1 - u) u^2 P_2 + u^3 P_3, \quad u \in [0, 1]$$

Expanding $x(u)$:
$$x(u) = 3(1 - u)^2 u x_1 + 3(1 - u) u^2 x_2 + u^3$$
$$x(u) = (1 - 3x_2 + 3x_1) u^3 + (3x_2 - 6x_1) u^2 + 3x_1 u$$

Define polynomial coefficients:
$$c_x = 3x_1, \quad b_x = 3(x_2 - x_1) - c_x = 3x_2 - 6x_1, \quad a_x = 1 - c_x - b_x = 1 - 3x_2 + 3x_1$$
$$x(u) = ((a_x u + b_x) u + c_x) u$$
$$x'(u) = 3 a_x u^2 + 2 b_x u + c_x$$

Similarly for $y(u)$:
$$c_y = 3y_1, \quad b_y = 3(y_2 - y_1) - c_y = 3y_2 - 6y_1, \quad a_y = 1 - c_y - b_y = 1 - 3y_2 + 3y_1$$
$$y(u) = ((a_y u + b_y) u + c_y) u$$
$$y'(u) = 3 a_y u^2 + 2 b_y u + c_y$$

#### Root Finding Strategy ($x(u) = t$):
For any normalized time $t \in [0, 1]$:
1. Boundary checks: $t \le 0 \implies u = 0, y = 0$; $t \ge 1 \implies u = 1, y = 1$.
2. Maintain search bracket $[u_{\min}, u_{\max}] = [0.0, 1.0]$.
3. Initial estimate: $u_0 = t$.
4. At each iteration (up to 16 iterations):
   - Evaluate $x(u)$ and residual $e = x(u) - t$. If $|e| < 10^{-7}$, return $u$.
   - Update bracket: if $e > 0$, $u_{\max} = u$; else $u_{\min} = u$.
   - Evaluate derivative $x'(u)$.
   - If $|x'(u)| > 10^{-12}$:
     $$u_{\text{next}} = u - \frac{e}{x'(u)}$$
     If $u_{\text{next}} \in (u_{\min}, u_{\max})$, accept $u = u_{\text{next}}$.
   - Otherwise (derivative near zero or step exceeds bracket):
     $$u = \frac{u_{\min} + u_{\max}}{2} \quad \text{(Bisection)}$$
5. Return $y(u) = ((a_y u + b_y) u + c_y) u$.

Because $y_1$ and $y_2$ are unconstrained, $y(u)$ naturally exceeds $1.0$ for curves like $(0.34, 1.56, 0.64, 1.0)$ and dips below $0.0$ for curves like $(0.36, 0.0, 0.66, -0.56)$.

### 3.3 Spring Physics Mathematical Derivation

The 2nd-order linear differential equation governing a damped harmonic oscillator is:
$$m \ddot{x}(t) + c \dot{x}(t) + k (x(t) - x_{\text{target}}) = 0$$

Dividing by mass $m > 0$:
$$\ddot{x}(t) + 2 \zeta \omega_n \dot{x}(t) + \omega_n^2 (x(t) - x_{\text{target}}) = 0$$

Where:
- Natural undamped angular frequency:
  $$\omega_n = \sqrt{\frac{k}{m}} \implies k = m \omega_n^2$$
- Damping ratio (dimensionless):
  $$\zeta = \frac{c}{2 \sqrt{k m}} = \frac{c}{2 m \omega_n} \implies c = 2 m \zeta \omega_n$$
- Critical damping coefficient:
  $$c_{\text{crit}} = 2 \sqrt{k m} = 2 m \omega_n$$

#### Regimes of Motion:
1. **Critically Damped ($\zeta = 1.0$)**:
   $c = 2 \sqrt{km}$. Fastest approach to equilibrium with zero overshoot.
   $$x(t) = x_{\text{target}} - (c_1 + c_2 t) e^{-\omega_n t}$$
2. **Underdamped ($\zeta < 1.0$)**:
   $c < 2 \sqrt{km}$. Oscillatory motion with exponential decay envelope.
   $$\omega_d = \omega_n \sqrt{1 - \zeta^2}$$
   $$x(t) = x_{\text{target}} - e^{-\zeta \omega_n t} [c_1 \cos(\omega_d t) + c_2 \sin(\omega_d t)]$$
3. **Overdamped ($\zeta > 1.0$)**:
   $c > 2 \sqrt{km}$. Non-oscillatory sluggish approach dominated by slow decay root.

### 3.4 Swift Implementation (`Sources/OmniCore/AnimationCurve.swift`)

Here is the complete source code to be placed in `Sources/OmniCore/AnimationCurve.swift`:

```swift
import Foundation
import CoreGraphics

// =============================================================================
// MARK: - 1. Cubic Bezier Configuration & Presets
// =============================================================================

/// Configuration defining a cubic Bezier timing curve with control points P1 and P2.
/// P0 is fixed at (0, 0) and P3 is fixed at (1, 1).
/// x1 and x2 are clamped to [0, 1] to ensure monotonic progression through time.
/// y1 and y2 support values outside [0, 1] to allow overshoot and anticipation.
public struct CubicBezierConfig: Sendable, Equatable, Codable {
    public var x1: Double
    public var y1: Double
    public var x2: Double
    public var y2: Double

    public init(x1: Double, y1: Double, x2: Double, y2: Double) {
        // Clamp x coordinates to [0, 1] to guarantee time monotonicity
        self.x1 = min(1.0, max(0.0, x1))
        self.y1 = y1
        self.x2 = min(1.0, max(0.0, x2))
        self.y2 = y2
    }

    // --- Standard CSS / CoreAnimation Presets ---
    public static let linear = CubicBezierConfig(x1: 0.0, y1: 0.0, x2: 1.0, y2: 1.0)
    public static let ease = CubicBezierConfig(x1: 0.25, y1: 0.1, x2: 0.25, y2: 1.0)
    public static let easeIn = CubicBezierConfig(x1: 0.42, y1: 0.0, x2: 1.0, y2: 1.0)
    public static let easeOut = CubicBezierConfig(x1: 0.0, y1: 0.0, x2: 0.58, y2: 1.0)
    public static let easeInOut = CubicBezierConfig(x1: 0.42, y1: 0.0, x2: 0.58, y2: 1.0)

    // --- Hyprland & Overshoot Presets ---
    /// Snappy curve with distinct spring-like overshoot (peaks at ~1.10).
    public static let overshoot = CubicBezierConfig(x1: 0.34, y1: 1.56, x2: 0.64, y2: 1.0)
    /// Canonical Hyprland default bezier curve (bezier = myBezier, 0.05, 0.9, 0.1, 1.05).
    public static let hyprlandBezier = CubicBezierConfig(x1: 0.05, y1: 0.9, x2: 0.1, y2: 1.05)
}

// =============================================================================
// MARK: - 2. Cubic Bezier Solver (Newton-Raphson + Bisection)
// =============================================================================

/// Evaluates cubic Bezier curves using Newton-Raphson root finding on [0, 1]
/// with a bisection fallback for robustness near zero-derivative inflection points.
public struct CubicBezierSolver: Sendable {
    public let config: CubicBezierConfig

    // Polynomial coefficients for x(u) = ax*u^3 + bx*u^2 + cx*u
    private let ax: Double
    private let bx: Double
    private let cx: Double

    // Polynomial coefficients for y(u) = ay*u^3 + by*u^2 + cy*u
    private let ay: Double
    private let by: Double
    private let cy: Double

    public init(config: CubicBezierConfig) {
        self.config = config

        self.cx = 3.0 * config.x1
        self.bx = 3.0 * (config.x2 - config.x1) - self.cx
        self.ax = 1.0 - self.cx - self.bx

        self.cy = 3.0 * config.y1
        self.by = 3.0 * (config.y2 - config.y1) - self.cy
        self.ay = 1.0 - self.cy - self.by
    }

    public init(x1: Double, y1: Double, x2: Double, y2: Double) {
        self.init(config: CubicBezierConfig(x1: x1, y1: y1, x2: x2, y2: y2))
    }

    /// Evaluates coordinate x at curve parameter u.
    public func sampleX(_ u: Double) -> Double {
        ((ax * u + bx) * u + cx) * u
    }

    /// Evaluates coordinate y at curve parameter u.
    public func sampleY(_ u: Double) -> Double {
        ((ay * u + by) * u + cy) * u
    }

    /// First derivative dx/du at curve parameter u.
    public func derivativeX(_ u: Double) -> Double {
        (3.0 * ax * u + 2.0 * bx) * u + cx
    }

    /// First derivative dy/du at curve parameter u.
    public func derivativeY(_ u: Double) -> Double {
        (3.0 * ay * u + 2.0 * by) * u + cy
    }

    /// Solves for curve parameter u in [0, 1] such that sampleX(u) == t.
    public func solveU(forX t: Double, epsilon: Double = 1e-7, maxIterations: Int = 16) -> Double {
        if t <= 0.0 { return 0.0 }
        if t >= 1.0 { return 1.0 }

        var uMin: Double = 0.0
        var uMax: Double = 1.0
        var u: Double = t // Initial estimate

        for _ in 0..<maxIterations {
            let currentX = sampleX(u)
            let error = currentX - t
            if abs(error) < epsilon {
                return u
            }

            // Update bracket
            if error > 0.0 {
                uMax = u
            } else {
                uMin = u
            }

            let dx = derivativeX(u)
            if abs(dx) > 1e-12 {
                let nextU = u - error / dx
                if nextU > uMin && nextU < uMax {
                    u = nextU
                    continue
                }
            }

            // Fallback to bisection
            u = 0.5 * (uMin + uMax)
        }
        return u
    }

    /// Evaluates curve value y(t) given normalized time t in [0, 1].
    /// Supports overshoot: return value can be < 0.0 or > 1.0.
    public func evaluate(at t: Double) -> Double {
        if t <= 0.0 { return 0.0 }
        if t >= 1.0 { return 1.0 }
        let u = solveU(forX: t)
        return sampleY(u)
    }

    /// Analytical instantaneous velocity (dy / dx) at normalized time t.
    public func velocity(at t: Double) -> Double {
        let clamped = min(1.0, max(0.0, t))
        let u = solveU(forX: clamped)
        let dx = derivativeX(u)
        guard abs(dx) > 1e-12 else { return 0.0 }
        return derivativeY(u) / dx
    }
}

// =============================================================================
// MARK: - 3. Spring Configuration & Presets
// =============================================================================

/// Configures second-order damped harmonic spring dynamics for window animations.
/// Exposes mass, stiffness, damping, dampingRatio, and angularFrequency with
/// exact bi-directional mathematical conversions.
public struct SpringConfiguration: Sendable, Equatable, Codable {
    /// Physical mass of the window oscillator (kg). Default is 1.0.
    public var mass: Double

    /// Spring stiffness constant (k, N/m). Governs oscillation speed.
    public var stiffness: Double

    /// Damping coefficient (c, N·s/m). Governs energy dissipation.
    public var damping: Double

    /// Settling velocity threshold below which spring is deemed stationary.
    public var velocityThreshold: Double

    /// Settling position threshold below which displacement is deemed zero.
    public var displacementThreshold: Double

    /// Undamped natural angular frequency (omega_n = sqrt(k / m), rad/s).
    public var angularFrequency: Double {
        get {
            guard mass > 0.0 else { return 0.0 }
            return sqrt(stiffness / mass)
        }
        set {
            let zeta = dampingRatio
            stiffness = mass * newValue * newValue
            damping = 2.0 * mass * zeta * newValue
        }
    }

    /// Damping ratio (zeta = c / (2 * sqrt(k * m))).
    /// - zeta = 1.0: Critically damped (fastest convergence with zero overshoot).
    /// - zeta < 1.0: Underdamped (spring bounce / overshoot, Hyprland feel).
    /// - zeta > 1.0: Overdamped (sluggish non-oscillatory approach).
    public var dampingRatio: Double {
        get {
            let w = angularFrequency
            guard mass > 0.0, w > 0.0 else { return 0.0 }
            return damping / (2.0 * mass * w)
        }
        set {
            let w = angularFrequency
            damping = 2.0 * mass * newValue * w
        }
    }

    /// Construct directly from physical parameters (stiffness, damping, mass).
    public init(
        stiffness: Double,
        damping: Double,
        mass: Double = 1.0,
        velocityThreshold: Double = 0.5,
        displacementThreshold: Double = 0.1
    ) {
        precondition(mass > 0.0, "Spring mass must be strictly positive.")
        precondition(stiffness > 0.0, "Spring stiffness must be strictly positive.")
        precondition(damping >= 0.0, "Spring damping must be non-negative.")
        self.mass = mass
        self.stiffness = stiffness
        self.damping = damping
        self.velocityThreshold = velocityThreshold
        self.displacementThreshold = displacementThreshold
    }

    /// Construct from modal parameters (dampingRatio, angularFrequency, mass).
    public init(
        dampingRatio: Double = 0.85,
        angularFrequency: Double = 32.0,
        mass: Double = 1.0,
        velocityThreshold: Double = 0.5,
        displacementThreshold: Double = 0.1
    ) {
        precondition(mass > 0.0, "Spring mass must be strictly positive.")
        precondition(angularFrequency > 0.0, "Angular frequency must be strictly positive.")
        precondition(dampingRatio >= 0.0, "Damping ratio must be non-negative.")
        self.mass = mass
        self.stiffness = mass * angularFrequency * angularFrequency
        self.damping = 2.0 * mass * dampingRatio * angularFrequency
        self.velocityThreshold = velocityThreshold
        self.displacementThreshold = displacementThreshold
    }

    // --- Standard Spring Presets ---

    /// Snappy, slightly bouncy spring matching Hyprland's iconic feel.
    /// zeta = 0.82, omega_n = 34.0 rad/s (k = 1156.0 N/m, c = 55.76 N·s/m).
    public static let hyprlandSnappy = SpringConfiguration(
        dampingRatio: 0.82,
        angularFrequency: 34.0,
        mass: 1.0,
        velocityThreshold: 0.5,
        displacementThreshold: 0.1
    )

    /// Gentle, smooth non-jarring spring approach.
    /// zeta = 0.90, omega_n = 26.0 rad/s (k = 676.0 N/m, c = 46.80 N·s/m).
    public static let hyprlandEasy = SpringConfiguration(
        dampingRatio: 0.90,
        angularFrequency: 26.0,
        mass: 1.0,
        velocityThreshold: 0.5,
        displacementThreshold: 0.1
    )

    /// Perfectly critically damped spring with zero overshoot.
    /// zeta = 1.0, omega_n = 28.0 rad/s (k = 784.0 N/m, c = 56.0 N·s/m).
    public static let criticallyDamped = SpringConfiguration(
        dampingRatio: 1.0,
        angularFrequency: 28.0,
        mass: 1.0,
        velocityThreshold: 0.2,
        displacementThreshold: 0.05
    )

    /// Canonical Apple Mission Control profile (response = 0.25s, zeta = 1.0).
    /// zeta = 1.0, omega_n = 8*pi ≈ 25.1327 rad/s (k = 64*pi^2 ≈ 631.65 N/m, c = 16*pi ≈ 50.27 N·s/m).
    public static let missionControl = SpringConfiguration(
        dampingRatio: 1.0,
        angularFrequency: (2.0 * .pi) / 0.25,
        mass: 1.0,
        velocityThreshold: 0.1,
        displacementThreshold: 0.05
    )
}

// =============================================================================
// MARK: - 4. Unified Animation Curve Enum
// =============================================================================

/// Unified animation curve enumeration supporting both physics-based springs
/// and parametric cubic Bezier curves under Swift 6 strict concurrency.
public enum AnimationCurve: Sendable, Equatable {
    case spring(SpringConfiguration)
    case bezier(CubicBezierConfig)

    public var isSpring: Bool {
        if case .spring = self { return true }
        return false
    }

    public var isBezier: Bool {
        if case .bezier = self { return true }
        return false
    }

    public var springConfiguration: SpringConfiguration? {
        if case .spring(let config) = self { return config }
        return nil
    }

    public var bezierConfiguration: CubicBezierConfig? {
        if case .bezier(let config) = self { return config }
        return nil
    }

    // --- Static Presets ---
    public static let hyprlandEasy = AnimationCurve.spring(.hyprlandEasy)
    public static let hyprlandSnappy = AnimationCurve.spring(.hyprlandSnappy)
    public static let criticallyDamped = AnimationCurve.spring(.criticallyDamped)
    public static let missionControl = AnimationCurve.spring(.missionControl)

    public static let linear = AnimationCurve.bezier(.linear)
    public static let ease = AnimationCurve.bezier(.ease)
    public static let easeIn = AnimationCurve.bezier(.easeIn)
    public static let easeOut = AnimationCurve.bezier(.easeOut)
    public static let easeInOut = AnimationCurve.bezier(.easeInOut)
    public static let overshoot = AnimationCurve.bezier(.overshoot)
    public static let hyprlandBezier = AnimationCurve.bezier(.hyprlandBezier)

    /// Evaluates curve progress given normalized time t in [0, 1] for Bezier curves,
    /// or returns nil if this curve is a continuous spring oscillator.
    public func evaluateBezier(at t: Double) -> Double? {
        guard case .bezier(let config) = self else { return nil }
        return CubicBezierSolver(config: config).evaluate(at: t)
    }
}
```

### 3.5 Migration Coordination with `PhysicsEngine.swift`

Currently, `Sources/OmniCore/PhysicsEngine.swift` contains an initial definition of `SpringConfiguration` (lines 7–58).
When `AnimationCurve.swift` is added to the `OmniCore` module, having `SpringConfiguration` defined in both files will cause a compiler error:
`invalid redeclaration of 'SpringConfiguration'`.

**Implementer Action for Milestone 2:**
1. Place the full, enriched `SpringConfiguration` definition in `Sources/OmniCore/AnimationCurve.swift`.
2. In `Sources/OmniCore/PhysicsEngine.swift`, delete lines 4–58 (`// MARK: - SpringConfiguration` and `public struct SpringConfiguration`).
3. `PhysicsEngine.swift` will automatically resolve `SpringConfiguration` from `AnimationCurve.swift` with 100% source and binary compatibility, gaining access to `mass`, `stiffness`, `damping`, and the `.hyprlandEasy` preset.

---

## 4. Component 3: Unit Test Suite Specifications

### 4.1 Suite 1: `DisplayLinkTimebaseTests.swift`

**File Location:** `Tests/OmniCoreTests/DisplayLinkTimebaseTests.swift`  
**Purpose:** Verifies `OmniBridge_HostTimeToSeconds` accuracy, monotonicity, scale linearity, uptime limits, epoch alignment with `CACurrentMediaTime()`, and verifies that 120Hz ProMotion spring settling resolves within 0.2s–0.6s ($\le 55$ frames) instead of the buggy 400+ frames.

```swift
import Testing
import Foundation
import CoreGraphics
import QuartzCore
import Darwin
import OmniBridge
@testable import OmniCore

@Suite("OmniCore Gen6: DisplayLink Timebase & 120Hz Oscillator Suite", .serialized)
struct DisplayLinkTimebaseTests: Sendable {

    // =========================================================================
    // MARK: - 1. OmniBridge_HostTimeToSeconds Accuracy & Math
    // =========================================================================

    @Test("HostTime to Seconds: Zero ticks produces exactly 0.0 seconds")
    func testHostTimeToSecondsZero() {
        let seconds = OmniBridge_HostTimeToSeconds(0)
        #expect(seconds == 0.0)
    }

    @Test("HostTime to Seconds: Accurate against mach_timebase_info across known tick intervals")
    func testHostTimeToSecondsKnownTicks() {
        var info = mach_timebase_info_data_t()
        let kernRet = mach_timebase_info(&info)
        #expect(kernRet == KERN_SUCCESS)
        #expect(info.denom != 0)

        let expectedScale = Double(info.numer) / (Double(info.denom) * 1_000_000_000.0)

        let testTicks: [uint64_t] = [
            1,
            1_000,
            200_000,        // ~1/120s on Apple Silicon (24MHz)
            1_000_000,
            24_000_000,     // Exactly 1.0s on Apple Silicon
            100_000_000,
            1_000_000_000
        ]

        for ticks in testTicks {
            let actualSeconds = OmniBridge_HostTimeToSeconds(ticks)
            let expectedSeconds = Double(ticks) * expectedScale
            let error = abs(actualSeconds - expectedSeconds)
            #expect(error < 1e-12, "Mismatch at \(ticks) ticks: actual \(actualSeconds) vs expected \(expectedSeconds)")
        }
    }

    @Test("HostTime to Seconds: Strict monotonicity across increasing ticks")
    func testHostTimeToSecondsMonotonicity() {
        let ticks: [uint64_t] = [
            100,
            5_000,
            200_000,
            24_000_000,
            48_000_000,
            1_000_000_000,
            10_000_000_000
        ]

        var previousSeconds = -1.0
        for tick in ticks {
            let currentSeconds = OmniBridge_HostTimeToSeconds(tick)
            #expect(currentSeconds > previousSeconds)
            previousSeconds = currentSeconds
        }
    }

    @Test("HostTime to Seconds: Exact scale linearity (f(2t) == 2 * f(t))")
    func testHostTimeToSecondsLinearity() {
        let baseTicks: uint64_t = 12_000_000
        let s1 = OmniBridge_HostTimeToSeconds(baseTicks)
        let s2 = OmniBridge_HostTimeToSeconds(baseTicks * 2)
        #expect(abs(s2 - (2.0 * s1)) < 1e-12)
    }

    @Test("HostTime to Seconds: Handles large 30-day uptime values without overflow")
    func testHostTimeToSecondsLargeUptime() {
        var info = mach_timebase_info_data_t()
        _ = mach_timebase_info(&info)
        let scale = Double(info.numer) / (Double(info.denom) * 1e9)

        // 30 days = 30 * 86400 seconds = 2,592,000 seconds
        let thirtyDaysSeconds = 30.0 * 86400.0
        let thirtyDaysTicks = uint64_t(thirtyDaysSeconds / scale)

        let calculatedSeconds = OmniBridge_HostTimeToSeconds(thirtyDaysTicks)
        #expect(abs(calculatedSeconds - thirtyDaysSeconds) < 1e-3)
    }

    @Test("HostTime to Seconds: Synchronous alignment with CACurrentMediaTime epoch")
    func testHostTimeToSecondsMatchesMediaTimeEpoch() {
        // Sample mach_absolute_time and CACurrentMediaTime in close succession
        let tick1 = mach_absolute_time()
        let mediaTime = CACurrentMediaTime()
        let tick2 = mach_absolute_time()

        let s1 = OmniBridge_HostTimeToSeconds(tick1)
        let s2 = OmniBridge_HostTimeToSeconds(tick2)

        #expect(mediaTime >= s1 - 0.005)
        #expect(mediaTime <= s2 + 0.005)
    }

    // =========================================================================
    // MARK: - 2. 120Hz ProMotion Spring Settling Benchmarks
    // =========================================================================

    @Test("120Hz Spring Settling: .hyprlandSnappy settles within 0.2s - 0.5s (24 to 60 frames)")
    func testHyprlandSnappySettlingAt120Hz() {
        var state = SpringState1D(current: 0.0, target: 1000.0, velocity: 0.0)
        let config = SpringConfiguration.hyprlandSnappy
        let dt = 1.0 / 120.0

        var frames = 0
        while !state.isSettled(config: config) && frames < 1000 {
            state.step(dt: dt, config: config)
            frames += 1
        }

        // At 120Hz, snappy spring must settle between 35 and 60 frames (~0.3s to 0.5s)
        #expect(frames >= 35, "Settled too fast: \(frames) frames")
        #expect(frames <= 60, "Settled too slowly: \(frames) frames")
        #expect(state.current == state.target)
        #expect(state.velocity == 0.0)
    }

    @Test("120Hz Spring Settling: .hyprlandEasy settles within 0.3s - 0.6s (36 to 72 frames)")
    func testHyprlandEasySettlingAt120Hz() {
        var state = SpringState1D(current: 0.0, target: 1000.0, velocity: 0.0)
        let config = SpringConfiguration.hyprlandEasy
        let dt = 1.0 / 120.0

        var frames = 0
        while !state.isSettled(config: config) && frames < 1000 {
            state.step(dt: dt, config: config)
            frames += 1
        }

        #expect(frames >= 40, "Settled too fast: \(frames) frames")
        #expect(frames <= 70, "Settled too slowly: \(frames) frames")
        #expect(state.current == state.target)
    }

    @Test("120Hz Spring Settling: .criticallyDamped exhibits zero overshoot during settling")
    func testCriticallyDampedZeroOvershootAt120Hz() {
        var state = SpringState1D(current: 0.0, target: 1000.0, velocity: 0.0)
        let config = SpringConfiguration.criticallyDamped
        let dt = 1.0 / 120.0

        var frames = 0
        var maxObserved: Double = 0.0

        while !state.isSettled(config: config) && frames < 1000 {
            state.step(dt: dt, config: config)
            if state.current > maxObserved {
                maxObserved = state.current
            }
            // In critical damping from 0 to 1000, current must NEVER exceed target + threshold
            #expect(state.current <= 1000.0 + config.displacementThreshold, "Overshot target: \(state.current)")
            frames += 1
        }

        #expect(frames >= 30 && frames <= 65)
        #expect(maxObserved <= 1000.0)
    }

    @Test("120Hz Spring Settling: .missionControl settles in <= 50 frames (<= 0.42s)")
    func testMissionControlSettlingAt120Hz() {
        var state = SpringState1D(current: 0.0, target: 1000.0, velocity: 0.0)
        let config = SpringConfiguration.missionControl
        let dt = 1.0 / 120.0

        var frames = 0
        while !state.isSettled(config: config) && frames < 1000 {
            state.step(dt: dt, config: config)
            frames += 1
        }

        #expect(frames <= 50, "Mission Control spring took too long: \(frames) frames")
    }

    @Test("Regression Defense: Demonstrates that buggy dt=0.001 takes > 7x more frames than true 120Hz")
    func testTimebaseBugSlowdownRegression() {
        let config = SpringConfiguration.hyprlandSnappy

        // 1. True 120Hz step (dt = 1/120 ≈ 0.00833s)
        var state120 = SpringState1D(current: 0.0, target: 1000.0)
        var frames120 = 0
        while !state120.isSettled(config: config) && frames120 < 1000 {
            state120.step(dt: 1.0 / 120.0, config: config)
            frames120 += 1
        }

        // 2. Buggy clamped step (dt = 0.001s)
        var stateBuggy = SpringState1D(current: 0.0, target: 1000.0)
        var framesBuggy = 0
        while !stateBuggy.isSettled(config: config) && framesBuggy < 1000 {
            stateBuggy.step(dt: 0.001, config: config)
            framesBuggy += 1
        }

        // The buggy step must take > 7x more frames to settle, proving why the timebase fix is required
        #expect(framesBuggy >= frames120 * 7, "Buggy step should take >= 7x frames: \(framesBuggy) vs \(frames120)")
    }
}
```

---

### 4.2 Suite 2: `AnimationCurveTests.swift`

**File Location:** `Tests/OmniCoreTests/AnimationCurveTests.swift`  
**Purpose:** Verifies cubic bezier boundary exactness, monotonicity of standard curves, positive overshoot and negative anticipation, zero-derivative bisection fallback, analytical velocity accuracy, spring configuration damping and frequency invariants, and Swift 6 Sendable safety.

```swift
import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Gen6: Animation Curve & Physics Parameter Suite", .serialized)
struct AnimationCurveTests: Sendable {

    // =========================================================================
    // MARK: - 1. Cubic Bezier Boundaries & Monotonicity
    // =========================================================================

    @Test("Cubic Bezier: Boundary exactness at t = 0.0 and t = 1.0")
    func testCubicBezierBoundaries() {
        let presets: [CubicBezierConfig] = [
            .linear, .ease, .easeIn, .easeOut, .easeInOut, .overshoot, .hyprlandBezier
        ]

        for config in presets {
            let solver = CubicBezierSolver(config: config)
            #expect(solver.evaluate(at: 0.0) == 0.0)
            #expect(solver.evaluate(at: 1.0) == 1.0)
            // Out of range clamping
            #expect(solver.evaluate(at: -0.5) == 0.0)
            #expect(solver.evaluate(at: 1.5) == 1.0)
        }
    }

    @Test("Cubic Bezier: .linear evaluates to identity f(t) == t across [0, 1]")
    func testCubicBezierLinearIdentity() {
        let solver = CubicBezierSolver(config: .linear)
        for i in 0...100 {
            let t = Double(i) / 100.0
            let y = solver.evaluate(at: t)
            #expect(abs(y - t) < 1e-7)
        }
    }

    @Test("Cubic Bezier: Standard CSS curves are strictly monotonic on [0, 1]")
    func testCubicBezierMonotonicity() {
        let standardCurves: [CubicBezierConfig] = [
            .linear, .ease, .easeIn, .easeOut, .easeInOut
        ]

        for config in standardCurves {
            let solver = CubicBezierSolver(config: config)
            var previousY = -1.0
            for i in 0...1000 {
                let t = Double(i) / 1000.0
                let y = solver.evaluate(at: t)
                #expect(y >= previousY - 1e-9, "Curve decreased at t=\(t): y=\(y), prev=\(previousY)")
                previousY = y
            }
        }
    }

    // =========================================================================
    // MARK: - 2. Cubic Bezier Overshoot & Anticipation
    // =========================================================================

    @Test("Cubic Bezier: .overshoot curve peaks above 1.0 and settles to 1.0")
    func testCubicBezierPositiveOvershoot() {
        let solver = CubicBezierSolver(config: .overshoot)
        var maxObservedY = 0.0
        var maxObservedT = 0.0

        for i in 0...200 {
            let t = Double(i) / 200.0
            let y = solver.evaluate(at: t)
            if y > maxObservedY {
                maxObservedY = y
                maxObservedT = t
            }
        }

        // Overshoot curve must exceed 1.08 (iconic spring popin feel)
        #expect(maxObservedY > 1.08, "Peak overshoot was insufficient: \(maxObservedY)")
        #expect(maxObservedT > 0.4 && maxObservedT < 0.8)
        #expect(solver.evaluate(at: 1.0) == 1.0)
    }

    @Test("Cubic Bezier: Anticipate curve dips below 0.0 and settles to 1.0")
    func testCubicBezierNegativeAnticipation() {
        // Anticipate curve: P1 = (0.36, 0.0), P2 = (0.66, -0.56)
        let config = CubicBezierConfig(x1: 0.36, y1: 0.0, x2: 0.66, y2: -0.56)
        let solver = CubicBezierSolver(config: config)

        var minObservedY = 0.0
        for i in 0...200 {
            let t = Double(i) / 200.0
            let y = solver.evaluate(at: t)
            if y < minObservedY {
                minObservedY = y
            }
        }

        #expect(minObservedY < -0.05, "Did not anticipate below zero: \(minObservedY)")
        #expect(solver.evaluate(at: 1.0) == 1.0)
    }

    @Test("Cubic Bezier: .hyprlandBezier has gentle terminal overshoot")
    func testCubicBezierHyprlandDefault() {
        let solver = CubicBezierSolver(config: .hyprlandBezier)
        var maxObservedY = 0.0

        for i in 0...100 {
            let t = Double(i) / 100.0
            let y = solver.evaluate(at: t)
            if y > maxObservedY {
                maxObservedY = y
            }
        }

        // Hyprland bezier has y2 = 1.05, peaking slightly above 1.0
        #expect(maxObservedY > 1.001 && maxObservedY < 1.06)
        #expect(solver.evaluate(at: 1.0) == 1.0)
    }

    @Test("Cubic Bezier: Robust bisection fallback when derivative dx/du is zero")
    func testCubicBezierZeroDerivativeBisection() {
        // Extreme curve with flat derivative at u = 0.5: x1 = 1.0, x2 = 0.0
        let flatCurve = CubicBezierConfig(x1: 1.0, y1: 0.0, x2: 0.0, y2: 1.0)
        let solver = CubicBezierSolver(config: flatCurve)

        let uSolved = solver.solveU(forX: 0.5)
        #expect(abs(uSolved - 0.5) < 1e-5)
        #expect(abs(solver.sampleX(uSolved) - 0.5) < 1e-5)
        #expect(abs(solver.evaluate(at: 0.5) - 0.5) < 1e-5)
    }

    @Test("Cubic Bezier: Analytical velocity matches finite differences")
    func testCubicBezierVelocityAccuracy() {
        let solver = CubicBezierSolver(config: .easeInOut)
        let dt = 1e-5

        for i in 1...9 {
            let t = Double(i) / 10.0
            let vAnalytical = solver.velocity(at: t)
            let vFD = (solver.evaluate(at: t + dt) - solver.evaluate(at: t - dt)) / (2.0 * dt)
            #expect(abs(vAnalytical - vFD) < 1e-3, "Mismatch at t=\(t): analytical \(vAnalytical) vs finite diff \(vFD)")
        }
    }

    // =========================================================================
    // MARK: - 3. Spring Configuration Invariants & Formulas
    // =========================================================================

    @Test("SpringConfiguration: Preset values verify expected physical constants")
    func testSpringPresetsConstants() {
        // 1. .hyprlandSnappy
        let snappy = SpringConfiguration.hyprlandSnappy
        #expect(abs(snappy.dampingRatio - 0.82) < 1e-12)
        #expect(abs(snappy.angularFrequency - 34.0) < 1e-12)
        #expect(abs(snappy.stiffness - 1156.0) < 1e-12) // 34^2
        #expect(abs(snappy.damping - 55.76) < 1e-12)   // 2 * 0.82 * 34

        // 2. .hyprlandEasy
        let easy = SpringConfiguration.hyprlandEasy
        #expect(abs(easy.dampingRatio - 0.90) < 1e-12)
        #expect(abs(easy.angularFrequency - 26.0) < 1e-12)
        #expect(abs(easy.stiffness - 676.0) < 1e-12)   // 26^2
        #expect(abs(easy.damping - 46.80) < 1e-12)    // 2 * 0.9 * 26

        // 3. .criticallyDamped
        let cd = SpringConfiguration.criticallyDamped
        #expect(abs(cd.dampingRatio - 1.0) < 1e-12)
        #expect(abs(cd.angularFrequency - 28.0) < 1e-12)
        #expect(abs(cd.stiffness - 784.0) < 1e-12)     // 28^2
        #expect(abs(cd.damping - 56.0) < 1e-12)       // 2 * 1.0 * 28

        // 4. .missionControl
        let mc = SpringConfiguration.missionControl
        #expect(abs(mc.dampingRatio - 1.0) < 1e-12)
        #expect(abs(mc.angularFrequency - (8.0 * .pi)) < 1e-12)
        #expect(abs(mc.stiffness - (64.0 * .pi * .pi)) < 1e-6)
        #expect(abs(mc.damping - (16.0 * .pi)) < 1e-6)
    }

    @Test("SpringConfiguration: Bi-directional conversion round-trip")
    func testSpringFormulasRoundTrip() {
        // Construct via stiffness and damping
        let k = 500.0
        let c = 40.0
        let m = 2.0
        let config1 = SpringConfiguration(stiffness: k, damping: c, mass: m)

        let expectedOmega = sqrt(k / m) // sqrt(250) ≈ 15.811388
        let expectedZeta = c / (2.0 * m * expectedOmega) // 40 / (4 * 15.811388) ≈ 0.6324555

        #expect(abs(config1.angularFrequency - expectedOmega) < 1e-10)
        #expect(abs(config1.dampingRatio - expectedZeta) < 1e-10)

        // Construct via dampingRatio and angularFrequency
        let config2 = SpringConfiguration(dampingRatio: expectedZeta, angularFrequency: expectedOmega, mass: m)
        #expect(abs(config2.stiffness - k) < 1e-10)
        #expect(abs(config2.damping - c) < 1e-10)
    }

    @Test("SpringConfiguration: Mass scaling laws hold correctly")
    func testSpringMassScaling() {
        var spring = SpringConfiguration(stiffness: 1000.0, damping: 50.0, mass: 1.0)
        let initialOmega = spring.angularFrequency
        let initialZeta = spring.dampingRatio

        // Quadrupling mass from 1.0 to 4.0 should halve omega_n and halve zeta
        spring.mass = 4.0
        #expect(abs(spring.angularFrequency - (initialOmega / 2.0)) < 1e-10)
        #expect(abs(spring.dampingRatio - (initialZeta / 2.0)) < 1e-10)
    }

    // =========================================================================
    // MARK: - 4. AnimationCurve Enum & Concurrency
    // =========================================================================

    @Test("AnimationCurve: Equality and case discrimination")
    func testAnimationCurveEquality() {
        let c1 = AnimationCurve.hyprlandSnappy
        let c2 = AnimationCurve.spring(.hyprlandSnappy)
        let c3 = AnimationCurve.ease
        let c4 = AnimationCurve.bezier(.ease)

        #expect(c1 == c2)
        #expect(c3 == c4)
        #expect(c1 != c3)
        #expect(c1.isSpring)
        #expect(!c1.isBezier)
        #expect(c3.isBezier)
        #expect(!c3.isSpring)
    }

    @Test("Swift 6 Concurrency: AnimationCurve is Sendable across Task boundaries")
    func testAnimationCurveSendableConcurrency() async {
        let curve = AnimationCurve.hyprlandEasy

        let result = await Task { () -> Bool in
            guard case .spring(let config) = curve else { return false }
            return config.dampingRatio == 0.90
        }.value

        #expect(result)
    }
}
```

---

## 5. Verification, Build & Integration Checklist

### 5.1 Compilation Verification Commands
```bash
# Verify debug build with zero warnings under Swift 6 strict concurrency
swift build

# Verify release build optimization
swift build -c release

# Run the new and existing unit test suites
swift test --filter DisplayLinkTimebaseTests
swift test --filter AnimationCurveTests
swift test
```

### 5.2 Acceptance Criteria Mapping

| Acceptance Criterion | Verification Method | Expected Result |
|---|---|---|
| `OmniBridge_HostTimeToSeconds` Accuracy | `DisplayLinkTimebaseTests.testHostTimeToSecondsKnownTicks` | Precision error $< 10^{-12}$ against `mach_timebase_info` |
| `CVDisplayLink` Timebase Epoch Alignment | `DisplayLinkTimebaseTests.testHostTimeToSecondsMatchesMediaTimeEpoch` | Diff $< 5$ ms against `CACurrentMediaTime()` |
| 120Hz ProMotion Spring Settling Speed | `DisplayLinkTimebaseTests.testHyprlandSnappySettlingAt120Hz` | Settles in 35–60 frames (0.3s–0.5s) at 120Hz |
| Regression Defense vs Buggy $dt=0.001$ | `DisplayLinkTimebaseTests.testTimebaseBugSlowdownRegression` | Proves buggy clamp took $\ge 7\times$ more frames |
| Cubic Bezier Monotonicity | `AnimationCurveTests.testCubicBezierMonotonicity` | 1000 sampled points verify strict $y_{k+1} \ge y_k$ |
| Cubic Bezier Overshoot & Anticipation | `AnimationCurveTests.testCubicBezierPositiveOvershoot` & `testCubicBezierNegativeAnticipation` | Peak $y > 1.08$, dip $y < -0.05$, settles to $1.0$ |
| Zero-Derivative Bisection Robustness | `AnimationCurveTests.testCubicBezierZeroDerivativeBisection` | Extreme $x'(0.5)=0$ resolves without NaN or divide-by-zero |
| Spring Parameter Round-Trip Invariants | `AnimationCurveTests.testSpringFormulasRoundTrip` & `testSpringPresetsConstants` | $k = m \omega_n^2$, $c = 2 m \zeta \omega_n$ exact within $10^{-10}$ |
| Swift 6 Strict Concurrency | `AnimationCurveTests.testAnimationCurveSendableConcurrency` & `swift build` | Zero warnings and zero errors under `.swiftLanguageMode(.v6)` |

---

## 6. Implementation Sequence for Subsequent Milestones

1. **Apply OmniBridge Changes**:
   - Add `OmniBridge_HostTimeToSeconds` to `Sources/OmniBridge/include/OmniBridge.h`.
   - Update `Sources/OmniBridge/OmniBridge.c` with `<mach/mach_time.h>`, `pthread_once` caching, and fix lines 1467/1472.
2. **Implement AnimationCurve**:
   - Create `Sources/OmniCore/AnimationCurve.swift`.
   - In `Sources/OmniCore/PhysicsEngine.swift`, remove lines 4–58 to prevent redeclaration of `SpringConfiguration`.
3. **Add Test Suites**:
   - Create `Tests/OmniCoreTests/DisplayLinkTimebaseTests.swift`.
   - Create `Tests/OmniCoreTests/AnimationCurveTests.swift`.
4. **Execute Verification**:
   - Run `swift test --filter DisplayLinkTimebaseTests`.
   - Run `swift test --filter AnimationCurveTests`.
   - Run full `swift test` to ensure zero regressions across all suites.

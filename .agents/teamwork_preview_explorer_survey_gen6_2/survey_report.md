# Exhaustive Architectural Survey & Blueprint: R0 (Transforms) & R2 (Animation Core, Compositor & Physics)

**Author:** teamwork_preview_explorer_survey_gen6_2  
**Date:** 2026-09-19  
**Target Milestone:** Gen6 (R0 & R2 Implementation)  
**Parent Orchestrator:** 8653fecb-0ead-471b-a436-434589bc065e  

---

## 1. Executive Summary & Problem Diagnosis

OmniBlack's window management architecture relies on a hybrid execution model: real application windows are owned by foreign processes, while OmniBlack acts as the compositor coordinator and Universal Owner via private WindowServer (`SkyLight.framework`) routines and Mach IPC.

During the audit of the current codebase against the requirements in `ORIGINAL_REQUEST.md` (specifically `## 2026-09-19T06:25:36Z`), **four critical failure modes** were identified that prevent smooth, Hyprland-style 120Hz window animations and cause window jumping / freezing:

1. **Mach Ticks Timebase Skew (`OmniBridge.c:1428`)**:
   `OmniDisplayLink_OutputCallback` treats `inNow->hostTime` and `inOutputTime->hostTime` (which are Mach absolute CPU clock ticks) as raw nanoseconds by dividing by `1,000,000,000.0`. On Apple Silicon (24 MHz counter), 1 host tick = 41.67 ns. This causes a ~41.7× timescale distortion, collapsing delta time `dt` into clamped sub-millisecond values, stalling physics oscillators, and creating epoch mismatches against `CACurrentMediaTime()`.
2. **WindowServer Absolute Transform Inversion & Resting Identity Bug**:
   In macOS WindowServer's default compositor coordinate system (`.absolute`), the affine transform set via `SLSTransactionSetWindowTransform` maps **Screen Space to Window-Local Surface Space** ($p_{\text{surface}} = M \cdot p_{\text{screen}}$). Committing `.identity` ($tx=0, ty=0$) forces screen point $(0,0)$ to map to window surface $(0,0)$, snapping or offsetting the window to the top-left of the display. A resting window at screen frame $(fx, fy)$ must commit the resting transform `Translation(-fx, -fy)`.
3. **Unconditional Snapping in `LiveWindowManager.swift:1272`**:
   When `applyLayoutToDisplay` runs with `animated: true`, it registers spring goals in `PhysicsEngine`, but immediately follows with synchronous Accessibility (AX) writes (`applyPhysicalFrame`) and commits `txn.setTile(targetRect)` in the same turn. Because `setTile` locks bounds to `targetRect` and applies an identity or scale transform, the window visually snaps to the destination on frame 0, nullifying the physics loop.
4. **Decoupled Border & Window Animation**:
   The hardware border window (`HardwareBorderWindow`) currently animates independently via AppKit (`NSAnimationContext.runAnimationGroup` with 0.15s ease-out) while the window is simulated in `CompositorAnimationLoop` via spring physics. Furthermore, `applyPhysicalFrame` is invoked synchronously on every window during overview mode (`DaemonOverviewController`), blocking the runloop and breaking pure visual overview transformations.

Below is the complete, source-grounded survey and implementation blueprint to resolve these defects across R0 and R2.

---

## 2. Deep Dive: The 10 Architectural Points

---

### Point 1: Mach Ticks Timebase Bug in `OmniBridge.c:1428` & `OmniBridge.h`

#### Current Code Inspection (`Sources/OmniBridge/OmniBridge.c:1415–1441`)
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
        nowSeconds = (double)inNow->hostTime / 1000000000.0; // <--- SEVERE BUG: Treats Mach ticks as nanoseconds
    } else {
        nowSeconds = CACurrentMediaTime();
    }
    if (inOutputTime && (inOutputTime->flags & kCVTimeStampHostTimeValid)) {
        targetSeconds = (double)inOutputTime->hostTime / 1000000000.0; // <--- SEVERE BUG: Treats Mach ticks as nanoseconds
    } else {
        targetSeconds = nowSeconds + (1.0 / 120.0);
    }

    wrapper->callback(wrapper->userData, nowSeconds, targetSeconds);
    return kCVReturnSuccess;
}
```

#### Physical Mechanism & Root Cause
- `CVTimeStamp.hostTime` is populated with the value of the CPU timebase register (`mach_absolute_time()`).
- On macOS ARM64 (Apple Silicon: M1 through M4), the hardware timebase frequency is fixed at **24 MHz** (24,000,000 cycles/sec).
- Calling `mach_timebase_info(&info)` on Apple Silicon returns:
  $$\text{numer} = 125, \quad \text{denom} = 3 \implies 1 \text{ tick} = \frac{125}{3} \text{ ns} \approx 41.666667 \text{ ns}$$
- By computing `hostTime / 1e9`, `nowSeconds` is computed as if 1 tick = 1 ns (1 GHz). Thus, 1 second of real physical time produces only 24,000,000 ticks, which divided by $10^9$ yields **0.024 seconds**!
- In `CompositorAnimationLoop.swift:118–127`:
  ```swift
  dt = min(0.05, max(0.001, nowSeconds - lastTimestamp))
  ```
  Because the time elapsed appears to be $0.024 \times$ actual time, a 120Hz frame interval (8.33 ms) computes as $dt \approx 0.0002$ seconds, which hits the lower clamp of `0.001` seconds. The physics oscillator moves at a crawl. Worse, if the fallback branch (`CACurrentMediaTime()`) executes for any frame, `CACurrentMediaTime()` returns true seconds ($~50,000.0$ s), while `nowSeconds` was $\approx 1,200.0$ s. The resulting $\Delta t$ difference causes huge discontinuities or crashes.

#### Solution Architecture & Implementation
1. Cache `mach_timebase_info` once using `pthread_once` in `OmniBridge.c`.
2. Compute the exact scale factor:
   $$\text{scale} = \frac{\text{numer}}{\text{denom} \times 10^9}$$
3. Expose `OmniBridge_HostTimeToSeconds(uint64_t hostTime)` in `OmniBridge.h`.
4. In `OmniDisplayLink_OutputCallback`, convert both `inNow->hostTime` and `inOutputTime->hostTime` using `OmniBridge_HostTimeToSeconds`.

```c
// In Sources/OmniBridge/OmniBridge.c
#include <mach/mach_time.h>
#include <pthread.h>

static mach_timebase_info_data_t s_timebase_info = {0, 0};
static double s_timebase_scale = 0.0;
static pthread_once_t s_timebase_once = PTHREAD_ONCE_INIT;

static void s_init_timebase(void) {
    if (mach_timebase_info(&s_timebase_info) == KERN_SUCCESS && s_timebase_info.denom != 0) {
        s_timebase_scale = ((double)s_timebase_info.numer) / ((double)s_timebase_info.denom * 1000000000.0);
    } else {
        s_timebase_scale = 1.0 / 1000000000.0;
    }
}

double OmniBridge_HostTimeToSeconds(uint64_t hostTime) {
    pthread_once(&s_host_timebase_once, s_init_timebase);
    return (double)hostTime * s_timebase_scale;
}
```

---

### Point 2 & 3: Transform Semantics & Resting Window Invariant (R0)

#### Coordinate Spaces in WindowServer (`SLSTransactionSetWindowTransform`)
When WindowServer composites a window surface, it applies the 2D affine transform matrix $M$ associated with that window. The crucial question is: **Which direction does $M$ map?**

In WindowServer's default compositing path (`.absolute`):
$$\mathbf{p}_{\text{surface}} = M \times \mathbf{p}_{\text{screen}}$$

Where:
- $\mathbf{p}_{\text{screen}} = (x, y)$ is a coordinate on the global display screen.
- $\mathbf{p}_{\text{surface}} = (u, v)$ is a coordinate within the window's backing store surface ($0 \le u \le \text{width}$, $0 \le v \le \text{height}$).

#### The Resting Window Proof
Suppose a window rests at screen frame $F = (fx, fy, fw, fh)$.
The top-left corner of the window on screen is $(fx, fy)$. This point must display the top-left corner of the backing surface, which is $(0, 0)$.

Substitute $(fx, fy)$ into the affine mapping:
$$\begin{bmatrix} 0 \\ 0 \\ 1 \end{bmatrix} = \begin{bmatrix} a & c & tx \\ b & d & ty \\ 0 & 0 & 1 \end{bmatrix} \begin{bmatrix} fx \\ fy \\ 1 \end{bmatrix} = \begin{bmatrix} a \cdot fx + c \cdot fy + tx \\ b \cdot fx + d \cdot fy + ty \\ 1 \end{bmatrix}$$

For unscaled rendering ($a = 1, d = 1, b = 0, c = 0$):
$$fx + tx = 0 \implies tx = -fx$$
$$fy + ty = 0 \implies ty = -fy$$

Therefore, the resting transform matrix **must** be:
$$M_{\text{resting}} = \begin{bmatrix} 1 & 0 & -fx \\ 0 & 1 & -fy \\ 0 & 0 & 1 \end{bmatrix} = \text{Translation}(-fx, -fy)$$

#### The Fatal Identity Transform Error
If a caller commits $M = \mathbf{I} = \text{Translation}(0, 0)$:
$$\mathbf{p}_{\text{surface}} = \mathbf{I} \times \begin{bmatrix} fx \\ fy \end{bmatrix} = \begin{bmatrix} fx \\ fy \end{bmatrix}$$
WindowServer samples the window surface at offset $(fx, fy)$! If the window is located at $(800, 400)$ and has surface dimensions $600 \times 500$, coordinate $(800, 400)$ lies entirely outside the surface boundary, resulting in either a blank surface or the window clipping to screen $(0, 0)$.

**Rule:** In `.absolute` semantics, resting windows must **never** commit `.identity`. They must always commit `Translation(-frame.origin.x, -frame.origin.y)`.

#### `WindowVisualTransform` & `TransformSemantics`
To support both the native `.absolute` semantics and any `.relativeToFrame` fallback environments, encapsulate all transform generation in `WindowVisualTransform`:

```swift
public enum TransformSemantics: Sendable, Equatable {
    /// Screen-to-surface mapping where resting is Translation(-frame.origin.x, -frame.origin.y)
    case absolute
    /// Frame-relative mapping where resting is .identity
    case relativeToFrame
}

public struct WindowVisualTransform: Sendable {
    public let semantics: TransformSemantics

    public init(semantics: TransformSemantics = .absolute) {
        self.semantics = semantics
    }

    /// Computes the resting transform for a window at physicalFrame with optional physical backing size.
    public func restingTransform(frame: CGRect, physicalSize: CGSize? = nil) -> CGAffineTransform {
        let physW = max(1.0, physicalSize?.width ?? frame.width)
        let physH = max(1.0, physicalSize?.height ?? frame.height)
        let scaleX = min(1.0, frame.width / physW)
        let scaleY = min(1.0, frame.height / physH)

        switch semantics {
        case .absolute:
            var tx = CGAffineTransform(translationX: -frame.origin.x, y: -frame.origin.y)
            if scaleX < 1.0 || scaleY < 1.0 {
                // Invert scale because screen-to-surface expands when window shrinks
                tx = tx.concatenating(CGAffineTransform(scaleX: physW / frame.width, y: physH / frame.height))
            }
            return tx

        case .relativeToFrame:
            if scaleX < 1.0 || scaleY < 1.0 {
                return CGAffineTransform(scaleX: scaleX, y: scaleY)
            }
            return .identity
        }
    }

    /// Computes the affine transform to visually render a window whose real physical frame
    /// is `real` at `visual`.
    public func visualTransform(
        visual: CGRect,
        real: CGRect,
        physicalSize: CGSize? = nil
    ) -> CGAffineTransform {
        let physW = max(1.0, physicalSize?.width ?? real.width)
        let physH = max(1.0, physicalSize?.height ?? real.height)
        let safeVW = max(1.0, visual.width)
        let safeVH = max(1.0, visual.height)

        switch semantics {
        case .absolute:
            let sx = physW / safeVW
            let sy = physH / safeVH
            return CGAffineTransform(translationX: -visual.origin.x, y: -visual.origin.y)
                .concatenating(CGAffineTransform(scaleX: sx, y: sy))

        case .relativeToFrame:
            let sx = safeVW / physW
            let sy = safeVH / physH
            let dx = visual.origin.x - real.origin.x
            let dy = visual.origin.y - real.origin.y
            return CGAffineTransform(scaleX: sx, y: sy)
                .concatenating(CGAffineTransform(translationX: dx, y: dy))
        }
    }
}
```

#### Diagnostic Probe: `omniblackd --probe-primitives [--target <wid>]`
To prove transform semantics empirically on running hardware without guessing:
1. Initialize `WindowServerConnection`.
2. Verify Universal Owner claims (`authenticator.claimUniversalOwner()`).
3. If `--target <wid>` is supplied, use that window; otherwise spawn an `NSPanel` test window at `(500, 300, 400, 300)`.
4. Test Case A: Commit `Translation(-500, -300)`. Verify the window content renders exactly at `(500, 300)`.
5. Test Case B: Commit `Concat(Translation(-500, -300), Scale(2, 2))`. Verify the window content scales cleanly by $2\times$ anchored to `(500, 300)`.
6. Test Case C: Reset to resting transform.

---

### Point 4: `Sources/OmniCore/AnimationCurve.swift`

Create `Sources/OmniCore/AnimationCurve.swift` to unify spring physics and cubic-bezier solvers:

#### 1. Cubic-Bezier Solver (Unit Interval Newton-Raphson + Bisection Fallback)
A cubic Bezier curve is defined by control points $P_0 = (0, 0)$, $P_1 = (x_1, y_1)$, $P_2 = (x_2, y_2)$, $P_3 = (1, 1)$, with $x_1, x_2 \in [0, 1]$.
For any time $t \in [0, 1]$, we solve $x(u) = t$ for $u \in [0, 1]$ and then compute $y(u)$:

$$x(u) = 3(1-u)^2 u x_1 + 3(1-u) u^2 x_2 + u^3 = c_x u^3 + b_x u^2 + a_x u$$
where:
$$a_x = 3 x_1, \quad b_x = 3(x_2 - x_1) - a_x = 3x_2 - 6x_1, \quad c_x = 1 - a_x - b_x = 1 - 3x_2 + 3x_1$$
Derivative:
$$x'(u) = 3 c_x u^2 + 2 b_x u + a_x$$

**Root Finding Strategy:**
1. Initial guess: $u_0 = t$.
2. Up to 8 iterations of Newton-Raphson:
   $$u_{k+1} = u_k - \frac{x(u_k) - t}{x'(u_k)}$$
3. If $|x'(u_k)| < 10^{-6}$ or $u_{k+1} \notin [0, 1]$, fall back to binary bisection search within the active interval $[u_{\min}, u_{\max}]$ (up to 12 iterations).
4. Evaluate $y(u)$ using the solved $u$:
   $$y(u) = c_y u^3 + b_y u^2 + a_y u$$
   Notice that while $x_1, x_2 \in [0, 1]$ guarantees monotonicity in time, $y_1, y_2$ can lie outside $[0, 1]$, permitting bounce/overshoot.

#### 2. SpringConfiguration Presets
Extend `SpringConfiguration` with the required presets:
- `.hyprlandSnappy`: damping $\zeta = 0.82$, angular frequency $\omega_n = 34.0$ rad/s (responsive, iconic slight bounce).
- `.hyprlandEasy`: damping $\zeta = 0.90$, angular frequency $\omega_n = 26.0$ rad/s (smooth, gentle non-jarring approach).
- `.criticallyDamped`: $\zeta = 1.0$, $\omega_n = 28.0$ rad/s (zero overshoot, fastest convergence).
- `.missionControl`: $\zeta = 1.0$, $\omega_n = 2\pi / 0.25 \approx 25.1327$ rad/s (exact macOS Mission Control response).

---

### Point 5: Physics Engine Enhancements (`PhysicsEngine.swift`)

The existing `HyprlandPhysicsEngine` tracks only spatial 4D coordinates ($x, y, w, h$). To support window popin (`windowsIn`), live queries, and clean settle lifecycles:

1. **Alpha Channel Track**:
   Add `alpha: SpringState1D` to `WindowPhysicsFrame`:
   ```swift
   public struct WindowPhysicsFrame: Sendable, Equatable {
       public var x: SpringState1D
       public var y: SpringState1D
       public var width: SpringState1D
       public var height: SpringState1D
       public var alpha: SpringState1D

       public var currentAlpha: Float {
           Float(max(0.0, min(1.0, alpha.current)))
       }
   }
   ```
2. **Presented Frame Tracking**:
   Expose methods allowing the border manager, layout engine, or overview controller to read the live in-flight geometry of an animating window:
   ```swift
   public func presentedRect(for wid: UInt32) -> CGRect?
   public func presentedAlpha(for wid: UInt32) -> Float?
   public func presentedFrame(for wid: UInt32) -> (rect: CGRect, alpha: Float)?
   ```
3. **Settle Hooks**:
   Provide a callback invoked when a window's oscillator settles:
   ```swift
   public var onWindowSettled: (@Sendable (UInt32, CGRect, Float) -> Void)?
   ```
   When a window settles, `LiveWindowManager` uses this hook to commit the resting geometry (`setRestingFrame`) and finalize tracking.
4. **Cancellation**:
   Add `cancelAnimation(wid: UInt32) -> CGRect?` (freezes at current presented rect) and `cancelAllAnimations() -> [UInt32: CGRect]`.

---

### Point 6: Window Transaction Context Additions (`WindowTransaction.swift`)

Extend `WindowTransactionContext` with high-level compositor operations:

```swift
extension WindowTransactionContext {
    /// Applies an in-flight visual transform to render the window at `visual`
    /// given its real physical frame `real`.
    public mutating func setVisualFrame(
        wid: UInt32,
        visual: CGRect,
        real: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) {
        let tx = WindowVisualTransform(semantics: semantics)
            .visualTransform(visual: visual, real: real, physicalSize: physicalSize)
        setTransform(wid: wid, transform: tx)
    }

    /// Sets the resting frame of a window, locking bounds and applying the
    /// resting coordinate transform.
    public mutating func setRestingFrame(
        wid: UInt32,
        frame: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) {
        setLockedBounds(wid: wid, bounds: frame)
        let tx = WindowVisualTransform(semantics: semantics)
            .restingTransform(frame: frame, physicalSize: physicalSize)
        setTransform(wid: wid, transform: tx)
    }

    /// Moves a child window in lockstep with a parent window using WindowServer movement groups.
    public mutating func moveWindowWithGroup(parentWID: UInt32, childWID: UInt32) {
        let cid = OmniBridge_GetConnectionID()
        _ = OmniBridge_AddWindowToWindowMovementGroup(cid, parentWID, childWID)
    }

    /// Clears locked bounds on a window to allow free application sizing.
    public mutating func clearLockedBounds(wid: UInt32) {
        // Fallback or explicit SPI
        setLockedBounds(wid: wid, bounds: .zero)
    }
}
```

---

### Point 7: Snapping Elimination Pipeline (`LiveWindowManager.swift`)

#### The Current Bug in `LiveWindowManager.swift:1272`
```swift
// BUG: Immediately updates physical AX frame and commits setTile(final)
for (wid, pid, rect) in toPosition {
    applyPhysicalFrame(wid: wid, pid: pid, targetBounds: rect) // Line 1273
}
if connection.isActive && ... {
    _ = try? connection.withTransaction(synchronous: false) { txn in
        for (wid, _, targetRect) in toPosition {
            txn.setTile(wid: wid, targetBounds: targetRect, ...) // Line 1281: Snaps window immediately!
        }
    }
}
```

#### The New 5-Stage Zero-Snap Pipeline
When layout changes with `animated: true`:

```
[ Layout Solved ] ───► Target Bounds (targetRect)
        │
        ▼
[ 1. Pre-commit Visual Frame ] ───► txn.setVisualFrame(wid, visual: currentRect, real: targetRect)
        │                            (Locks visual appearance at start position; prevents jump)
        ▼
[ 2. Single AX Geometry Write ] ───► Set AX Position & Size to targetRect (Single non-blocking call)
        │
        ▼
[ 3. Register Physics Goal ]    ───► physicsEngine.animateWindow(wid, from: currentRect, to: targetRect)
        │                            (DO NOT commit setTile(final) here!)
        ▼
[ 4. 120Hz VBlank Ticks ]       ───► CompositorAnimationLoop commits txn.setVisualFrame on each tick
        │
        ▼
[ 5. Settle Hook Triggered ]    ───► txn.setRestingFrame(wid, frame: targetRect)
```

1. **Pre-commit Visual Frame**: In the transaction before or simultaneous with AX write, commit `txn.setVisualFrame(wid, visual: currentRect, real: targetRect)`. Because the window's physical frame changes to `targetRect`, but the visual transform maps it right back to `currentRect`, the user sees **zero movement** on frame 0.
2. **Single AX Write**: Update the target process's AX frame once.
3. **Register Spring Goal**: Tell `PhysicsEngine` to animate from `currentRect` to `targetRect`. Do **not** commit `setTile(final)`.
4. **Display Link Loop**: On each VBlank, `CompositorAnimationLoop` evaluates the spring at time $t$ and commits `txn.setVisualFrame(wid, visual: springRect, real: targetRect)`.
5. **Settle Finalization**: When the spring settles, commit `txn.setRestingFrame(wid, frame: targetRect)` and clear the animation track.
6. **Startup & Shutdown Integrity**: Add `commitRestingGeometry()` to ensure all managed windows have clean resting transforms applied upon daemon start and shutdown.

---

### Point 8: Compositor Display Link & Border Lockstep Batching (`CompositorAnimationLoop.swift`)

#### The Border-Window Disconnect
Currently, `HardwareBorderWindow` glides with `NSAnimationContext` (0.15s ease-out), while the window moves via physics. They desynchronize, causing the rim to lead or trail the window.

#### Lockstep Batching Architecture
1. **Single Atomic `SLSTransaction`**:
   In `CompositorAnimationLoop.step(dt:)`:
   - Calculate `visualRect` for every animating window.
   - If the actively focused window `focusedWID` is among the animated windows:
     - Compute the border window's target surface frame using `BorderGeometry.resolve(windowFrame: visualRect, rimWidth: rimWidth, scale: scale)`.
     - In the **very same** `SLSTransaction`, apply the border window's transform!
   - Commit the transaction atomically:
     ```swift
     conn.withTransaction(synchronous: false) { txn in
         for (wid, visualRect) in animatingWindows {
             let realRect = realFrames[wid] ?? visualRect
             txn.setVisualFrame(wid: wid, visual: visualRect, real: realRect, physicalSize: sizes[wid])
         }
         if let borderWID = activeBorderWID, let borderVisualRect = activeBorderVisualRect {
             txn.setVisualFrame(wid: borderWID, visual: borderVisualRect, real: borderRealRect)
         }
     }
     ```
   WindowServer presents both surfaces on the exact same display refresh cycle. There is zero latency and zero AppKit main thread work per tick.

2. **On-Demand Start & Idle-Stop (~250ms)**:
   - When any animation starts (`animateWindow`, overview open, or swipe), call `displayLink.start()`.
   - In `handleDisplayLinkTick`:
     If `isIdle` (all springs settled, overview static, swipe offset < 0.1):
     Accumulate idle time. If idle time exceeds **0.250 seconds** (250 ms), call `displayLink.stop()`.
   - This achieves true 0% CPU/GPU compositor overhead when the desktop is resting.

---

### Point 9: `DaemonOverviewController` and `windowsIn` Popin

#### 1. Refactor `DaemonOverviewController` (`Sources/omniblackd/main.swift`)
Remove all calls to `windowManager?.applyPhysicalFrame(wid: targetBounds:)` from `toggle()`, `dismiss()`, `confirmSelection()`, and `handleMouseDown()`.
- Mission Control overview is a **pure visual transformation**. Windows retain their real desktop geometry throughout the overview session.
- `overviewEngine.openOverview()` sets the target grid.
- `CompositorAnimationLoop` steps `overviewEngine` and commits `txn.setVisualFrame(wid, visual: overviewRect, real: desktopRect)`.
- Upon selection/exit, windows visually interpolate back to `desktopRect`. Only after settling is the selected window focused.

#### 2. `windowsIn` Popin Animation (`LiveWindowManager.handleWindowCreated`)
When a new window is created and managed:
- Target bounds: `targetRect = solved[window.id]`.
- Initial scale: **87%** ($0.87$).
  $$\text{startW} = 0.87 \times \text{targetRect.width}, \quad \text{startH} = 0.87 \times \text{targetRect.height}$$
  $$\text{startX} = \text{targetRect.midX} - \frac{\text{startW}}{2}, \quad \text{startY} = \text{targetRect.midY} - \frac{\text{startH}}{2}$$
- Initial alpha: **0.0**, animating to **1.0**.
- Pre-commit `txn.setVisualFrame(startRect)` and `txn.setAlpha(0.0)` so the window never flashes at full size.
- Register spring animation:
  `physicsEngine.animateWindow(wid, from: startRect, to: targetRect)`
  `physicsEngine.animateAlpha(wid, from: 0.0, to: 1.0)`
- The window smoothly scales up and fades in over ~200 ms with the Hyprland curve.

---

### Point 10: MotionPolicy / AnimationPolicy

Create `Sources/OmniCore/MotionPolicy.swift` to govern animation enablement with strict deterministic precedence.

#### Decision Truth Table

| Config `[animations] enabled` | CLI `--no-animations` | Universal Owner Claimed | System `reduceMotion` Active | **Final `shouldAnimate`** |
|:---:|:---:|:---:|:---:|:---:|
| `true` | `false` | `true` | `false` | **`true`** |
| `false` | *any* | *any* | *any* | **`false`** |
| *any* | `true` | *any* | *any* | **`false`** |
| *any* | *any* | `false` | *any* | **`false`** (Fallback to instant AX layout) |
| *any* | *any* | *any* | `true` | **`false`** (Honor accessibility preference) |

#### Implementation Structure
```swift
public final class MotionPolicy: Sendable {
    public struct Settings: Sendable, Equatable {
        public var configEnabled: Bool
        public var noAnimationsFlag: Bool
        public var isUniversalOwner: Bool
        public var reduceMotion: Bool

        public init(
            configEnabled: Bool = true,
            noAnimationsFlag: Bool = false,
            isUniversalOwner: Bool = true,
            reduceMotion: Bool = false
        ) {
            self.configEnabled = configEnabled
            self.noAnimationsFlag = noAnimationsFlag
            self.isUniversalOwner = isUniversalOwner
            self.reduceMotion = reduceMotion
        }
    }

    public static func shouldAnimate(settings: Settings) -> Bool {
        guard settings.configEnabled else { return false }
        guard !settings.noAnimationsFlag else { return false }
        guard settings.isUniversalOwner else { return false }
        guard !settings.reduceMotion else { return false }
        return true
    }

    public static var isSystemReduceMotionActive: Bool {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return true
        }
        return CFPreferencesGetAppBooleanValue(
            "reduceMotion" as CFString,
            "com.apple.universalaccess" as CFString,
            nil
        )
    }
}
```

---

## 3. Concrete Implementation Blueprint for Gen6 Implementers

### File Modification / Creation Map

| Target File | Component | Action | Key Responsibilities |
|---|---|---|---|
| `Sources/OmniBridge/OmniBridge.c` | Core FFI | Edit | Implement `OmniBridge_HostTimeToSeconds` with cached `mach_timebase_info`; fix `OmniDisplayLink_OutputCallback`. |
| `Sources/OmniBridge/include/OmniBridge.h` | Header | Edit | Declare `OmniBridge_HostTimeToSeconds`. |
| `Sources/OmniCore/WindowVisualTransform.swift` | Transforms (R0) | Create | Implement `TransformSemantics` (`.absolute`, `.relativeToFrame`), `restingTransform`, `visualTransform`, degenerate rect clamping. |
| `Sources/OmniCore/AnimationCurve.swift` | Curves (R2) | Create | Implement Newton-Raphson/bisection cubic Bezier solver; define `SpringConfiguration` presets (`.hyprlandEasy`, `.hyprlandSnappy`). |
| `Sources/OmniCore/PhysicsEngine.swift` | Physics (R2) | Edit | Add alpha track to `WindowPhysicsFrame`; add presented rect tracking; add `onWindowSettled` hook; add cancellation methods. |
| `Sources/OmniCore/WindowTransaction.swift` | Compositor (R2) | Edit | Add `setVisualFrame`, `setRestingFrame`, `moveWindowWithGroup`, `clearLockedBounds`. |
| `Sources/OmniCore/LiveWindowManager.swift` | Window Manager (R2) | Edit | Eliminate snapping in `applyLayoutToDisplay`; implement pre-commit + single AX + spring goal; implement `windowsIn` popin; add `commitRestingGeometry`. |
| `Sources/OmniCore/CompositorAnimationLoop.swift` | Compositor (R2) | Edit | Batch window visual transforms and focused border transform in same `SLSTransaction`; on-demand start + ~250ms idle stop. |
| `Sources/OmniCore/MotionPolicy.swift` | Policy (R2) | Create | Implement animation enablement truth table (config, CLI flag, Universal Owner, reduceMotion). |
| `Sources/omniblackd/main.swift` | Daemon (R0, R2) | Edit | Add `--probe-primitives`; refactor `DaemonOverviewController` to use `setVisualFrame` without `applyPhysicalFrame`. |

---

### New Test Suites Required

1. **`WindowVisualTransformTests.swift`**:
   - Verify `.absolute` resting transform produces `Translation(-x, -y)` and never `.identity`.
   - Verify `.relativeToFrame` resting transform produces `.identity`.
   - Verify visual transform calculates correct scale downscaling and translation.
   - Verify zero and negative rects do not produce NaN or divide-by-zero crashes.
2. **`DisplayLinkTimebaseTests.swift`**:
   - Verify `OmniBridge_HostTimeToSeconds` accuracy against `mach_timebase_info`.
   - Verify spring oscillation timing at 120Hz resolves within expected physical duration.
3. **`AnimationCurveTests.swift`**:
   - Test cubic-bezier solver with standard CSS curves (`ease`, `ease-in-out`, linear).
   - Test overshoot curves ($y > 1.0$) for bounce correctness.
   - Test `SpringConfiguration` damping ratios and angular frequency invariants.
4. **`AnimatedLayoutCommitTests.swift`**:
   - Verify layout animation records visual transform before AX write.
   - Verify single resting commit on settle.
   - Test cancellation behavior.
   - Validate `MotionPolicy` truth table across all 16 input permutations.

---

## 4. Verification & Validation Checklist

- [ ] Swift 6 Strict Concurrency: Clean build with 0 warnings (`swift build`).
- [ ] Test Suite Execution: All existing tests and new suites pass cleanly (`swift test`).
- [ ] No regression in single-border enforcement or IPC socket commands.
- [ ] Hardware probe command: `omniblackd --probe-primitives` successfully verifies Universal Owner and applies test transforms without WindowServer rejection.

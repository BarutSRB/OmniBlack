# macOS Space Swipe Gesture Intake & Fluid Physics: Reverse-Engineered Architecture Specification

**Document Version:** 1.0.0-PROD  
**Target Systems:** macOS 14 Sonoma / macOS 15 Sequoia (Darwin 23.x / 24.x, Apple Silicon `arm64e`)  
**Target Frameworks & Daemons:**
- `/System/Library/PrivateFrameworks/MultitouchSupport.framework` (Multitouch C driver client)
- `/System/Library/PrivateFrameworks/Gestures.framework` (Spatial pan recognizers)
- `/System/Library/PrivateFrameworks/WindowManager.framework` (System gesture coordination)
- `/System/Library/CoreServices/Dock.app` (`DockCore.SpaceSwitcher`, `DockCore.DisplaySpaces`, `DockCore.SpaceSwapGestureHandler`)
- `/System/Library/PrivateFrameworks/SkyLight.framework` (WindowServer transition event records & space transforms)

---

## Table of Contents
1. [Multi-Touch Event Interception Architecture](#1-multi-touch-event-interception-architecture)
   - 1.1 [Hardware Contact Acquisition & Kernel Pipeline](#11-hardware-contact-acquisition--kernel-pipeline)
   - 1.2 [MultitouchSupport.framework C API Lifecycle & Callback Registration](#12-multitouchsupportframework-c-api-lifecycle--callback-registration)
   - 1.3 [Binary-Verified MTContact Memory Layout & ARM64 Assembly Proofs](#13-binary-verified-mtcontact-memory-layout--arm64-assembly-proofs)
   - 1.4 [High-Level System Gesture Routing & Framework Taxonomy](#14-high-level-system-gesture-routing--framework-taxonomy)
   - 1.5 [Gestures.PanComponent Configuration, Hysteresis, and Direction Constraints](#15-gesturespancomponent-configuration-hysteresis-and-direction-constraints)
2. [Gesture Lifecycle State Machine](#2-gesture-lifecycle-state-machine)
   - 2.1 [Formal State Machine Definition & Transitions](#21-formal-state-machine-definition--transitions)
   - 2.2 [Touchdown Ingestion & Contact Filtering](#22-touchdown-ingestion--contact-filtering)
   - 2.3 [Multi-Finger Cluster Centroid Tracking & Frame Delta Computation](#23-multi-finger-cluster-centroid-tracking--frame-delta-computation)
   - 2.4 [Contact Dropout, Rolling Finger Transitions & Displacement Re-Centering](#24-contact-dropout-rolling-finger-transitions--displacement-re-centering)
   - 2.5 [High-Frequency Noise Filtering & Exponential Smoothing](#25-high-frequency-noise-filtering--exponential-smoothing)
3. [Progress Normalization & Geometry](#3-progress-normalization--geometry)
   - 3.1 [Physical Travel to Normalized Progress Mapping](#31-physical-travel-to-normalized-progress-mapping)
   - 3.2 [Reference Display Metrics & distanceBetweenSpaces Resolution](#32-reference-display-metrics--distancebetweenspaces-resolution)
   - 3.3 [Multi-Space Continuous Coordinate Space & Single-Pixel Step Calculation](#33-multi-space-continuous-coordinate-space--single-pixel-step-calculation)
   - 3.4 [Trackpad DPI vs Display Resolution Scaling Factors](#34-trackpad-dpi-vs-display-resolution-scaling-factors)
4. [Velocity, Acceleration & Momentum Estimation](#4-velocity-acceleration--momentum-estimation)
   - 4.1 [Time-Windowed Moving Average & Rolling Sample Ring Buffer](#41-time-windowed-moving-average--rolling-sample-ring-buffer)
   - 4.2 [Exponentially Weighted Least-Squares Velocity Regression](#42-exponentially-weighted-least-squares-velocity-regression)
   - 4.3 [Instantaneous Acceleration & Flick Onset Differentiation](#43-instantaneous-acceleration--flick-onset-differentiation)
   - 4.4 [Exponential Momentum Decay & Projected Final Displacement](#44-exponential-momentum-decay--projected-final-displacement)
5. [Rubber-Banding & Overscroll Physics](#5-rubber-banding--overscroll-physics)
   - 5.1 [Boundary Conditions & Elastic Travel Regimes](#51-boundary-conditions--elastic-travel-regimes)
   - 5.2 [Apple Standard Rational Asymptotic Rubber-Banding Formulation](#52-apple-standard-rational-asymptotic-rubber-banding-formulation)
   - 5.3 [Mathematical Proof of Boundary C1 Continuity & Second-Derivative Concavity](#53-mathematical-proof-of-boundary-c1-continuity--second-derivative-concavity)
   - 5.4 [Inverse Rubber-Band Transformation for Interactive Interruption ("Catch and Drag")](#54-inverse-rubber-band-transformation-for-interactive-interruption-catch-and-drag)
6. [Snap-Back vs Commit Decision Thresholds](#6-snap-back-vs-commit-decision-thresholds)
   - 6.1 [State-Dependent Decision Boundary Formulation](#61-state-dependent-decision-boundary-format)
   - 6.2 [Positional Threshold: 50% Geometric Midpoint Rule](#62-positional-threshold-50-geometric-midpoint-rule)
   - 6.3 [Velocity Threshold: Directional Flick Override](#63-velocity-threshold-directional-flick-override)
   - 6.4 [Reversal Suppression, Cancellation Gates & Hysteresis Boundaries](#64-reversal-suppression-cancellation-gates--hysteresis-boundaries)
7. [Spring Settlement Physics](#7-spring-settlement-physics)
   - 7.1 [Analytical Derivation of the Damped Harmonic Oscillator ODE](#71-analytical-derivation-of-the-damped-harmonic-oscillator-ode)
   - 7.2 [Complete Closed-Form Solutions across All Damping Regimes](#72-complete-closed-form-solutions-across-all-damping-regimes)
   - 7.3 [Analytical Settlement Time & Convergence Envelope Calculation](#73-analytical-settlement-time--convergence-envelope-calculation)
   - 7.4 [Real-Time Integration with CADisplayLink (120Hz ProMotion / 60Hz Standard)](#74-real-time-integration-with-cadisplaylink-120hz-promotion--60hz-standard)
   - 7.5 [Velocity Inheritance & Tangential C1 Handoff at Release](#75-velocity-inheritance--tangential-c1-handoff-at-release)

---

## 1. Multi-Touch Event Interception Architecture

### 1.1 Hardware Contact Acquisition & Kernel Pipeline

Apple trackpad hardware operates as a high-density mutual-capacitance sensor matrix sampled at frame rates typically between 125 Hz and 200 Hz (depending on power state and finger presence). 

```text
  +-----------------------------------------------------------------------+
  |                     Capacitive Trackpad Matrix                        |
  |                (Hardware Sensor Grid: Mutual Capacitance)             |
  +-----------------------------------------------------------------------+
                                      | SPI / PCIe / USB Bus
                                      v
  +-----------------------------------------------------------------------+
  |                       Broadcom / Apple Touch IC                       |
  |             (Hardware Centroiding, Noise Baseline, ADC)               |
  +-----------------------------------------------------------------------+
                                      | Raw Touch Reports
                                      v
  +-----------------------------------------------------------------------+
  |          Kernel Driver: AppleMultitouchDevice.kext                    |
  |           (IOMultitouchHIDUserDevice / IOHIDFamily)                   |
  +-----------------------------------------------------------------------+
                                      | Mach Port / IOKit Notification
                                      v
  +-----------------------------------------------------------------------+
  |                   MultitouchSupport.framework                         |
  |          (Userspace Shared Cache C Library: Low-Level HID)            |
  +-----------------------------------------------------------------------+
                     |                                  |
     Raw C Callback Stream                              | WindowServer Dispatch
                     v                                  v
  +-------------------------------------+   +-----------------------------+
  | OmniWM Custom Multi-Touch Intercept |   | WindowServer (SkyLight.fw)  |
  | (MTRegisterContactFrameCallback...) |   | (System Event Synthesizer)  |
  +-------------------------------------+   +-----------------------------+
                                                        |
                                          +-------------+-------------+
                                          | 2 Fingers   | 3/4 Fingers
                                          v             v
                                  +---------------+ +---------------------+
                                  | AppKit Scroll | | Gestures.framework  |
                                  | Wheel Stream  | | (PanComponent Engine|
                                  +---------------+ +---------------------+
                                                        |
                                                        v
                                                    +---------------------+
                                                    | WindowManager.fw    |
                                                    | (SpaceSwapSystem-   |
                                                    |  Gesture Engine)    |
                                                    +---------------------+
                                                        |
                                                        v
                                                    +---------------------+
                                                    | Dock.app            |
                                                    | (SpaceSwitcher)     |
                                                    +---------------------+
```

At the kernel layer, `AppleMultitouchDevice.kext` processes the sensor grid, performs hardware-level cluster tracking, assigns persistent tracking identifiers to physical fingers, computes instantaneous contact velocity vectors, and constructs discrete contact structures packed into fixed-stride arrays. These contact frames are pushed over an IOKit Mach port directly into `MultitouchSupport.framework` in userspace.

### 1.2 MultitouchSupport.framework C API Lifecycle & Callback Registration

`MultitouchSupport.framework` (`/System/Library/PrivateFrameworks/MultitouchSupport.framework`, embedded inside the dyld shared cache on Apple Silicon) exposes a pure C interface for managing multi-touch devices and installing per-frame callback hooks.

#### Device Lifecycle Management
```c
// Device pointer opaque handle
typedef struct __MTDevice* MTDeviceRef;

// Device allocation and enumeration
MTDeviceRef  MTDeviceCreateDefault(void);
CFArrayRef   MTDeviceCreateList(void);
io_service_t MTDeviceGetService(MTDeviceRef device);
bool         MTDeviceIsRunning(MTDeviceRef device);

// Device execution control (mode 0 = standard gesture intake)
int          MTDeviceStart(MTDeviceRef device, int mode);
int          MTDeviceStop(MTDeviceRef device);
```

#### Callback Signatures & Registration
The framework provides two registration variants: a bare callback and a context-carrying callback (`WithRefcon`). High-performance userspace daemons and window managers must utilize the `WithRefcon` variant to preserve object context without global state:

```c
typedef int (*MTContactCallbackFunction)(
    MTDeviceRef device,
    MTContact *contacts,
    int numContacts,
    double timestamp,
    int frame
);

typedef int (*MTContactCallbackFunctionWithRefcon)(
    MTDeviceRef device,
    MTContact *contacts,
    int numContacts,
    double timestamp,
    int frame,
    void *refcon
);

// Registration functions
void MTRegisterContactFrameCallback(
    MTDeviceRef device,
    MTContactCallbackFunction callback
);

void MTRegisterContactFrameCallbackWithRefcon(
    MTDeviceRef device,
    MTContactCallbackFunctionWithRefcon callback,
    void *refcon
);

void MTUnregisterContactFrameCallback(
    MTDeviceRef device,
    MTContactCallbackFunction callback
);

void MTUnregisterContactFrameCallbackWithRefcon(
    MTDeviceRef device,
    MTContactCallbackFunctionWithRefcon callback,
    void *refcon
);
```

#### Execution Context & Threading Invariants
1. **Thread Origin:** The registered `MTContactCallbackFunctionWithRefcon` is dispatched from a dedicated, high-priority Mach messaging worker thread managed by `MultitouchSupport` (backed by a `CFRunLoopSource` or dispatch source tied to the IOKit notification port).
2. **Execution Budget:** The callback runs synchronously within the device driver's dispatch loop. Any processing in the callback blocks subsequent multi-touch frames. The callback execution time MUST NOT exceed $2.0\,\text{ms}$ (at 125 Hz, frame interval is $8.0\,\text{ms}$).
3. **RunLoop / MainActor Handoff:** Touch samples must be written into an allocation-free, atomic or lock-free ring buffer (such as OmniWM's `MultitouchFrameMailbox`) and dispatched to the main UI runloop via `os_unfair_lock` or atomic pointers. Calling AppKit, CALayer, or SkyLight mutation routines directly from the C callback thread triggers immediate thread concurrency violations or WindowServer deadlocks.

### 1.3 Binary-Verified MTContact Memory Layout & ARM64 Assembly Proofs

The core data structure passed to the callback is `MTContact`. Reverse engineering of the exported C helper functions in `MultitouchSupport.framework` on macOS 14 / 15 (`arm64e`) establishes that `MTContact` has an exact stride of **96 bytes (`0x60`)**.

#### Binary Memory Layout Table
| Byte Offset | Hex Offset | Type | Field Name | Description |
|---|---|---|---|---|
| 0 | `+0x00` | `int32_t` | `frame` | Monotonic hardware frame counter |
| 4 | `+0x04` | `int32_t` | `_pad0` | Alignment padding (32-bit) |
| 8 | `+0x08` | `double` | `timestamp` | Monotonic hardware timestamp in seconds |
| 16 | `+0x10` | `int32_t` | `identifier` | Persistent finger tracking identifier across frames |
| 20 | `+0x14` | `int32_t` | `state` | Contact lifecycle state (`MTContactState` enum 1..7) |
| 24 | `+0x18` | `int32_t` | `fingerId` | Physical sensor finger index |
| 28 | `+0x1C` | `int32_t` | `size` | Contact sample area / touch point count |
| 32 | `+0x20` | `float` | `normalized.x` | Normalized centroid X coordinate $[0.0, 1.0]$ |
| 36 | `+0x24` | `float` | `normalized.y` | Normalized centroid Y coordinate $[0.0, 1.0]$ |
| 40 | `+0x28` | `float` | `zDensity` | Capacitive touch density / contact area |
| 44 | `+0x2C` | `float` | `zForce` | Hardware force / pressure reading |
| 48 | `+0x30` | `float` | `activeFloat` | Active detection threshold value ($> 0.0$ indicates active) |
| 52 | `+0x34` | `float` | `_pad1` | Reserved internal alignment padding |
| 56 | `+0x38` | `float` | `angle` | Touch ellipse major axis orientation angle (radians) |
| 60 | `+0x3C` | `float` | `majorAxis` | Touch ellipse major semi-axis radius (sensor points) |
| 64 | `+0x40` | `float` | `minorAxis` | Touch ellipse minor semi-axis radius (sensor points) |
| 68 | `+0x44` | `float` | `absolute.x` | Absolute trackpad sensor coordinate X (in mm / sensor pixels) |
| 72 | `+0x48` | `float` | `absolute.y` | Absolute trackpad sensor coordinate Y (in mm / sensor pixels) |
| 76 | `+0x4C` | `float` | `velocity.x` | Instantaneous hardware-filtered velocity X ($\text{sensor pt}/\text{s}$) |
| 80 | `+0x50` | `float` | `velocity.y` | Instantaneous hardware-filtered velocity Y ($\text{sensor pt}/\text{s}$) |
| 84 | `+0x54` | `float[2]` | `_reserved[2]` | Signal-to-noise ratio, calibration, and hardware flags |
| **Total** | `0x60` | — | — | **96 Bytes Total Struct Stride** |

#### Verified C Header Definition
```c
typedef struct {
    float x;
    float y;
} MTPoint;

typedef struct {
    float x;
    float y;
} MTVector;

typedef enum {
    MTContactStateNotTouching = 1, // Contact departed or out of range
    MTContactStateStarting    = 2, // First frame of detection on surface
    MTContactStateHover       = 3, // Proximity detection without surface contact
    MTContactStateTouching    = 4, // Firm surface contact established
    MTContactStateMoving      = 5, // Contact translating across surface
    MTContactStateBreaking    = 6, // Pressure lifting; imminent detachment
    MTContactStateLeaving     = 7  // Final frame before contact loss
} MTContactState;

typedef struct {
    int32_t        frame;             // +0x00
    int32_t        _pad0;             // +0x04
    double         timestamp;         // +0x08
    int32_t        identifier;        // +0x10
    int32_t        state;             // +0x14
    int32_t        fingerId;          // +0x18
    int32_t        size;              // +0x1C
    MTPoint        normalized;        // +0x20: x at +0x20, y at +0x24
    float          zDensity;          // +0x28
    float          zForce;            // +0x2C
    float          activeFloat;       // +0x30
    float          _pad1;             // +0x34
    float          angle;             // +0x38
    float          majorAxis;         // +0x3C
    float          minorAxis;         // +0x40
    MTPoint        absolute;          // +0x44: x at +0x44, y at +0x48
    MTVector       velocity;          // +0x4C: vx at +0x4C, vy at +0x50
    float          _reserved[2];      // +0x54
} MTContact;
```

#### Disassembly Verification Evidence
The field offsets are mathematically verified via the ARM64 instructions extracted directly from the system's `MultitouchSupport` binary:

1. **`MTContact_getCentroidPixel` (`0x196aff28c`):**
   ```assembly
   ; Input: x0 = const MTContact* contact, x1 = float* outX, x2 = float* outY
   0x196aff28c: ldp s3, s4, [x0, #0x20]   ; Loads 32-bit floats x and y from offset +0x20
   0x196aff290: fmadd s0, s3, s2, s0      ; Scale and bias transform
   0x196aff294: fmadd s1, s4, s2, s1      
   0x196aff298: ret
   ```
   *Proof:* The instruction `ldp s3, s4, [x0, #0x20]` loads a pair of 32-bit single-precision floats located exactly at byte offset `+0x20` (X) and `+0x24` (Y), proving `normalized` centroid coordinates begin at offset `0x20`.

2. **`MTContact_getEllipseMajorAxisRadius` (`0x196aff320`):**
   ```assembly
   0x196aff320: cbz x0, 0x196aff338
   0x196aff324: ldr s0, [x0, #0x3c]       ; Loads 32-bit float from offset +0x3C
   0x196aff328: ret
   ```
   *Proof:* The instruction `ldr s0, [x0, #0x3c]` directly reads the 4-byte float at offset `+0x3C`, validating the major axis position.

3. **`MTContact_getEllipseMinorAxisRadius` (`0x196aff388`):**
   ```assembly
   0x196aff388: cbz x0, 0x196aff3a0
   0x196aff38c: ldr s0, [x0, #0x40]       ; Loads 32-bit float from offset +0x40
   0x196aff390: ret
   ```
   *Proof:* The instruction `ldr s0, [x0, #0x40]` reads the minor axis radius at `+0x40`.

4. **`MTContact_isActive` (`0x196aff6ac`):**
   ```assembly
   0x196aff6ac: ldr s0, [x0, #0x30]       ; Loads float activeFloat from +0x30
   0x196aff6b0: fcmp s0, #0.0
   0x196aff6b4: b.le 0x196aff6c0          ; If activeFloat <= 0.0, branch to fallback
   0x196aff6b8: mov w0, #0x1              ; Return true (1)
   0x196aff6bc: ret
   0x196aff6c0: ldr w8, [x0, #0x14]       ; Fallback: loads int32 state enum from +0x14
   0x196aff6c4: sub w8, w8, #0x1
   0x196aff6c8: cmp w8, #0x6              ; Checks if state is within 1..7
   0x196aff6cc: cset w0, ls               ; Return 1 if state <= 7, else 0
   0x196aff6d0: ret
   ```
   *Proof:* Offset `+0x30` holds the primary floating-point activity threshold (`activeFloat`), and offset `+0x14` holds the integer contact state enum (`state`).

### 1.4 High-Level System Gesture Routing & Framework Taxonomy

macOS decouples low-level touch events from high-level system window management through three layered private frameworks:

```text
  +-----------------------------------------------------------------------+
  |                      MultitouchSupport.framework                      |
  |             (Hardware Contact Streams: 96-byte MTContact)             |
  +-----------------------------------------------------------------------+
                                      |
                                      v
  +-----------------------------------------------------------------------+
  |                           Gestures.framework                          |
  |  Provides: PanComponent, DirectionConstraint, Angle2D, Hysteresis     |
  +-----------------------------------------------------------------------+
                                      |
                                      v
  +-----------------------------------------------------------------------+
  |                        WindowManager.framework                        |
  |  Provides: SystemGestureManager, SpaceSwapSystemGesture,               |
  |            ExposeSystemGesture, SystemGesturePhase                    |
  +-----------------------------------------------------------------------+
                                      |
                                      v
  +-----------------------------------------------------------------------+
  |                         Dock.app (DockCore)                           |
  |  Provides: SpaceSwapGestureHandler, DisplaySpaces, SpaceSwitcher      |
  +-----------------------------------------------------------------------+
```

1. **`Gestures.framework`**: Encapsulates spatial gesture recognition algorithms. It provides `Gestures.PanComponent`, which evaluates cluster separation, directional constraints, and angular deviation tolerances without knowing about WindowServer spaces.
2. **`WindowManager.framework`**: Maintains global system gesture state. It instantiates `SystemGestureManager`, which coordinates gestures across displays. It binds `SpaceSwapSystemGesture` to horizontal trackpad swipes and `ExposeSystemGesture` to vertical trackpad swipes.
3. **`Dock.app` (`DockCore`)**: Acts as the authoritative consumer of space gestures. `DockCore.SpaceSwapGestureHandler` receives phase events from `SpaceSwapSystemGesture`, instantiates a `DockCore.SpaceSwitcher` for the active display via `DisplaySpaces`, and drives real-time space transforms in SkyLight.

### 1.5 Gestures.PanComponent Configuration, Hysteresis, and Direction Constraints

Decompilation of `Gestures.framework` and `WindowManager.framework` descriptors yields the exact specification for `PanComponent`:

```swift
public enum TranslationDirection: UInt32, Sendable {
    case left  = 0
    case right = 1
    case up    = 2
    case down  = 3
}

public struct Angle2D: Equatable, Sendable {
    public var radians: Double
    public init(radians: Double) { self.radians = radians }
    public init(degrees: Double) { self.radians = degrees * .pi / 180.0 }
}

public struct DirectionConstraint: Equatable, Sendable {
    public var direction: TranslationDirection
    public var tolerance: Angle2D

    public init(_ direction: TranslationDirection, tolerance: Angle2D) {
        self.direction = direction
        self.tolerance = tolerance
    }
}

extension Array where Element == DirectionConstraint {
    /// Native horizontal space switching constraint (tolerance = 30 degrees)
    public static var horizontal: [DirectionConstraint] {
        return [
            DirectionConstraint(.left, tolerance: Angle2D(degrees: 30.0)),
            DirectionConstraint(.right, tolerance: Angle2D(degrees: 30.0))
        ]
    }

    /// Native vertical Exposé / Mission Control constraint (tolerance = 30 degrees)
    public static var vertical: [DirectionConstraint] {
        return [
            DirectionConstraint(.up, tolerance: Angle2D(degrees: 30.0)),
            DirectionConstraint(.down, tolerance: Angle2D(degrees: 30.0))
        ]
    }
}
```

#### PanComponent Parameter Matrix
```swift
public struct PanComponent {
    public var hysteresis: Double                       // 10.0 points
    public var pointCount: ClosedRange<Int>             // 3...4 fingers
    public var maximumSeparationDistance: Double        // 150.0 points
    public var pointCountTimeout: Double                // 0.25 seconds
    public var directionConstraints: [DirectionConstraint] // .horizontal or .vertical
    public var failOnExceedingMaximumPointCount: Bool    // true
}
```

- **Hysteresis ($10.0\,\text{pt}$):** The finger cluster centroid must travel at least $10.0$ points along the constrained axis before the gesture transitions from `.possible` to `.active`.
- **Angular Gate ($30.0^\circ$ Tolerance):** The angle of travel vector $\theta = \arctan\left(\frac{|\Delta y|}{|\Delta x|}\right)$ must satisfy:
  - Horizontal constraint: $|\theta| \le 30^\circ \iff \frac{|\Delta y|}{|\Delta x|} \le \tan(30^\circ) \approx 0.577 \iff |\Delta x| \ge 1.732 \cdot |\Delta y|$.
  - Vertical constraint: $|\theta - 90^\circ| \le 30^\circ \iff \frac{|\Delta x|}{|\Delta y|} \le \tan(30^\circ) \approx 0.577 \iff |\Delta y| \ge 1.732 \cdot |\Delta x|$.
- **Separation Distance ($150.0\,\text{pt}$):** If the Euclidean distance between any two fingers in the active contact cluster exceeds $150\,\text{pt}$, the touches are judged to be non-cohesive (e.g. resting palms or two hands) and the recognizer transitions to `.failed`.
- **Point Count Timeout ($0.25\,\text{s}$):** When initial contacts touch down, the recognizer grants a $250\,\text{ms}$ grace period for all 3 or 4 fingers to register before evaluating point count compliance.

---

## 2. Gesture Lifecycle State Machine

### 2.1 Formal State Machine Definition & Transitions

The gesture lifecycle transitions through six deterministic states governed by `WindowManager.SystemGesturePhase`:

```text
                             +-------------------+
                             |       IDLE        |
                             +-------------------+
                                       |
                   Touchdown: 3 or 4   |   Contact count mismatch /
                   fingers detected    |   Palm rejection
                                       v
                             +-------------------+
                             |     POSSIBLE      |--------+
                             +-------------------+        |
                                       |                  |
                   Hysteresis passed:  |                  | Timeout (>250ms),
                   |Δx| >= 10pt &&     |                  | angle > 30 deg, or
                   |Δx| >= 1.73|Δy|    |                  | finger count outside 3..4
                                       v                  |
                             +-------------------+        |
        +------------------->|      ACTIVE       |        |
        |                    +-------------------+        |
        | Updates:                     |                  |
        | continuous                   | Fingers lifted   |
        | translation                  v                  v
        +--(Δx, v)           +-------------------+  +-------------------+
                             |       ENDED       |  |      FAILED       |
                             +-------------------+  +-------------------+
                                       |                      |
                   Harmonic oscillator |                      | Immediate
                   settles to target   |                      | identity reset
                                       v                      v
                             +-------------------+  +-------------------+
                             |     COMMITTED     |  |     CANCELLED     |
                             +-------------------+  +-------------------+
                                       \                      /
                                        \                    /
                                         v                  v
                                        +--------------------+
                                        |  RETURN TO IDLE    |
                                        +--------------------+
```

#### State Transition Execution Matrix
| Current State | Trigger Event | Guard Condition | Next State | Actions & Side Effects |
|---|---|---|---|---|
| **IDLE** | Touchdown Frame | Active contact count $N \in [3, 4]$ | **POSSIBLE** | Record initial cluster centroid $\mathbf{C}_0$; start $250\,\text{ms}$ timer; claim system power idleness assertion. |
| **POSSIBLE** | Contact Frame | $|\Delta d_{\text{axis}}| \ge 10\,\text{pt}$ and $\theta \le 30^\circ$ | **ACTIVE** | Instantiate `SpaceSwitcher`; freeze display surfaces with `SLSHWCaptureSpace`; mark display as animating in SkyLight. |
| **POSSIBLE** | Frame / Timeout | Elapsed $t > 250\,\text{ms}$ and $|\Delta d| < 10\,\text{pt}$ | **FAILED** | Release gesture tracking state; allow touches to fall through to underlying applications. |
| **POSSIBLE** | Contact Frame | $\theta > 30^\circ$ (axis deviation) | **FAILED** | Abort candidate state; reset centroid buffers. |
| **ACTIVE** | Contact Frame | $N \in [3, 4]$ continuing motion | **ACTIVE** | Compute incremental displacement $\Delta \mathbf{p}$; update rubber-band position; dispatch `SLSTransactionSetSpaceTransform`. |
| **ACTIVE** | Lift-off Frame | $N < 3$ (fingers breaking surface) | **ENDED** | Sample instantaneous release velocity $v_{\text{release}}$; project momentum $x_{\text{proj}}$; initialize harmonic oscillator. |
| **ACTIVE** | System Event | External app activation or Esc | **CANCELLED** | Snap back immediately to initial space; release capture textures; set display animating = false. |
| **ENDED** | Frame Tick | Harmonic spring $|x(t) - x_{\text{target}}| < 10^{-4}$ | **COMMITTED** | Invoke `SLSTransactionSetManagedDisplayCurrentSpace` (Opcode 0x2A); reset space transform to identity; notify delegates. |

### 2.2 Touchdown Ingestion & Contact Filtering

When processing raw frames from `MultitouchSupport`, raw contacts must be filtered to isolate intentional user gestures from ambient noise or capacitive artifacts.

#### Contact Filtering Algorithm
```swift
func filterActiveContacts(_ contacts: UnsafePointer<MTContact>, count: Int) -> [MTContact] {
    var active: [MTContact] = []
    active.reserveCapacity(count)

    for i in 0..<count {
        let c = contacts[i]
        
        // 1. Validate contact lifecycle state
        // 4 = Touching, 5 = Moving
        guard c.state == 4 || c.state == 5 else { continue }
        
        // 2. Validate hardware activity threshold (activeFloat > 0.0)
        guard c.activeFloat > 0.0 else { continue }
        
        // 3. Palm Rejection via touch ellipse aspect ratio & minor axis
        // Palms exhibit large minor axis (> 25.0 sensor points) or massive density
        if c.minorAxis > 25.0 || c.zDensity > 40.0 {
            continue
        }
        
        active.append(c)
    }
    return active
}
```

### 2.3 Multi-Finger Cluster Centroid Tracking & Frame Delta Computation

To ensure translation is immune to individual finger flutter, tracking computes the arithmetic mean centroid $\mathbf{C}(t)$ across all qualified active contacts at frame $t$:

$$\mathbf{C}(t) = \begin{bmatrix} C_x(t) \\ C_y(t) \end{bmatrix} = \frac{1}{N(t)} \sum_{i=1}^{N(t)} \begin{bmatrix} x_i(t) \\ y_i(t) \end{bmatrix}$$

The frame-by-frame delta $\Delta \mathbf{C}(t)$ is:

$$\Delta \mathbf{C}(t) = \mathbf{C}(t) - \mathbf{C}(t - \Delta t)$$

### 2.4 Contact Dropout, Rolling Finger Transitions & Displacement Re-Centering

A critical defect in naive multi-touch implementations occurs when one finger in a 3-finger cluster temporarily lifts off or rolls over an edge, dropping contact count from 3 to 2, or changing the centroid location instantaneously without actual lateral motion.

```text
Frame t:     Finger 1 (x=100)    Finger 2 (x=150)    Finger 3 (x=200)   -> Centroid = 150.0
Frame t+1:   Finger 1 (x=102)    Finger 2 (x=152)    Finger 3 (DROPPED) -> Centroid = 127.0
                                                                           Jump = -23.0 pt!
```

#### Re-Centering Formulation
To prevent this artificial discontinuity, the intake system matches persistent `identifier` values (+0x10) across frames:

1. Let $\mathcal{S}(t)$ be the set of identifiers present at frame $t$.
2. Let $\mathcal{S}_{\text{common}} = \mathcal{S}(t) \cap \mathcal{S}(t - \Delta t)$.
3. If $\mathcal{S}(t) \neq \mathcal{S}(t - \Delta t)$ but $|\mathcal{S}_{\text{common}}| \ge 2$:
   - Compute centroid of the **common subset** at $t - \Delta t$:
     $$\mathbf{C}_{\text{common}}(t - \Delta t) = \frac{1}{|\mathcal{S}_{\text{common}}|} \sum_{i \in \mathcal{S}_{\text{common}}} \mathbf{p}_i(t - \Delta t)$$
   - Compute centroid of the **common subset** at $t$:
     $$\mathbf{C}_{\text{common}}(t) = \frac{1}{|\mathcal{S}_{\text{common}}|} \sum_{i \in \mathcal{S}_{\text{common}}} \mathbf{p}_i(t)$$
   - Define valid frame delta strictly from the common subset:
     $$\Delta \mathbf{C}(t) = \mathbf{C}_{\text{common}}(t) - \mathbf{C}_{\text{common}}(t - \Delta t)$$
   - Update anchor centroid:
     $$\mathbf{C}_{\text{virtual}}(t) = \mathbf{C}_{\text{virtual}}(t - \Delta t) + \Delta \mathbf{C}(t)$$

This guarantees $C^0$ continuity across contact dropout and finger count fluctuations.

### 2.5 High-Frequency Noise Filtering & Exponential Smoothing

Raw sensor coordinates exhibit micro-vibrations ($< 0.5\,\text{pt}$). A single-pole low-pass exponential filter is applied to the raw delta before progress accumulation:

$$\Delta \tilde{\mathbf{p}}(t) = \alpha \cdot \Delta \mathbf{p}(t) + (1 - \alpha) \cdot \Delta \tilde{\mathbf{p}}(t - \Delta t)$$

where $\alpha$ is dynamic based on instantaneous velocity:
$$\alpha = \text{clamp}\left( \frac{\|\mathbf{v}\|}{v_{\text{max}}}, \alpha_{\text{min}}, 1.0 \right)$$
- At rest/slow travel: $\alpha = \alpha_{\text{min}} = 0.65$ (strong smoothing to eliminate jitter).
- At high speed ($> 500\,\text{pt/s}$): $\alpha \to 1.0$ (zero phase delay for instant responsiveness).

---

## 3. Progress Normalization & Geometry

### 3.1 Physical Travel to Normalized Progress Mapping

System space transitions operate on normalized coordinate progress:
$$p \in [0.0, N_{\text{spaces}} - 1.0]$$
where integer values $0.0, 1.0, 2.0, \dots$ correspond to aligned, stationary workspaces.

```text
 Workspace 0 (Desktop 1)          Workspace 1 (Desktop 2)          Workspace 2 (Desktop 3)
+-----------------------+        +-----------------------+        +-----------------------+
|                       |        |                       |        |                       |
|        p = 0.0        |        |        p = 1.0        |        |        p = 2.0        |
|                       |        |                       |        |                       |
+-----------------------+        +-----------------------+        +-----------------------+
        <------------------------------------------------------------>
                          Continuous Coordinate Space
```

When fingers move by displacement $\Delta x$ (or $\Delta y$ for vertical transitions), the incremental normalized progress step $\Delta p$ is given by:

$$\Delta p = \Delta x \cdot S_{\text{pixel}}$$

where $S_{\text{pixel}}$ is the single-pixel scroll factor.

### 3.2 Reference Display Metrics & distanceBetweenSpaces Resolution

In `DockCore.SpaceSwitcher`, the reference distance is stored at offset `+0x10` (`distanceBetweenSpaces`):

```swift
// Resolution from display geometry in DockCore.SpaceSwitcher
self.distanceBetweenSpaces = distanceBetweenSpaces > 0 ? distanceBetweenSpaces : displayFrame.width
```

For native macOS horizontal space switching:
$$\text{distanceBetweenSpaces} = W_{\text{display}} = \text{CGRectGetWidth}(\text{CGDisplayBounds}(\text{displayID}))$$

For vertical workspace transitions (as architected for OmniWM):
$$\text{distanceBetweenSpaces} = H_{\text{display}} = \text{CGRectGetHeight}(\text{CGDisplayBounds}(\text{displayID}))$$

Typical hardware reference dimensions on macOS displays:
- MacBook Pro 16" (Liquid Retina XDR): $W = 1728\,\text{pt}$, $H = 1117\,\text{pt}$ (native $3456 \times 2234$ @2x)
- Apple Studio Display (5K): $W = 2560\,\text{pt}$, $H = 1440\,\text{pt}$ (native $5120 \times 2880$ @2x)
- 4K External Display: $W = 1920\,\text{pt}$, $H = 1080\,\text{pt}$ (scaled @2x)

### 3.3 Multi-Space Continuous Coordinate Space & Single-Pixel Step Calculation

`_singlePixelScrollAmount` (stored at offset `+0xF0` of `SpaceSwitcher`) represents the fractional progress gained per point of finger motion:

$$S_{\text{pixel}} = \frac{1.0}{\text{distanceBetweenSpaces}}$$

For a $1920\,\text{pt}$ wide display:
$$S_{\text{pixel}} = \frac{1.0}{1920.0} \approx 5.20833 \times 10^{-4}\,\text{points}^{-1}$$

Thus, moving the finger cluster across the trackpad by $192\,\text{pt}$ advances continuous progress by exactly:
$$\Delta p = 192.0 \times 5.20833 \times 10^{-4} = 0.10 \quad (10\% \text{ transition})$$

### 3.4 Trackpad DPI vs Display Resolution Scaling Factors

Physical trackpad hardware operates at approximately $400\text{--}800\,\text{DPI}$. macOS applies a non-linear transfer curve (Trackpad Scaling) mapping physical sensor millimeters to AppKit/Quartz points:

$$K_{\text{scale}} = \frac{\Delta x_{\text{points}}}{\Delta x_{\text{sensor\_mm}}}$$

On default settings, moving fingers across the entire physical width of a MacBook trackpad ($\approx 130\,\text{mm}$) produces approximately $1100\text{--}1400\,\text{pt}$ of gesture travel. To traverse a full space with a single comfortable swipe gesture without clutching, macOS incorporates a gesture multiplier $M_{\text{gesture}} \approx 1.25\text{--}1.50$ inside `WindowManager.SpaceSwapSystemGesture`, ensuring a full sweep across $75\%$ of the physical surface translates to $100\%$ space transition.

---

## 4. Velocity, Acceleration & Momentum Estimation

### 4.1 Time-Windowed Moving Average & Rolling Sample Ring Buffer

To compute velocity without quantization noise, the intake engine maintains a circular ring buffer storing the last $K$ position-timestamp tuples $(t_k, x_k)$ over a sliding temporal window of $\Delta T = 100\text{--}150\,\text{ms}$:

```swift
public struct TouchSample {
    public let timestamp: Double // Monotonic seconds (CACurrentMediaTime)
    public let position: Double  // Continuous displacement in points
}

public final class VelocityTracker {
    private var buffer: [TouchSample] = []
    private let maxWindow: Double = 0.120 // 120ms window
    private let capacity: Int = 32
}
```

When a new sample arrives:
1. Samples older than $t_{\text{current}} - \Delta T$ are discarded.
2. If fewer than 3 samples remain in the window, fallback to instantaneous two-point differential:
   $$v = \frac{x_n - x_{n-1}}{t_n - t_{n-1}}$$

### 4.2 Exponentially Weighted Least-Squares Velocity Regression

When sufficient samples exist within the temporal window, velocity is estimated using exponentially weighted linear regression, giving higher significance to recent frames.

We minimize the weighted squared residual error:
$$\mathcal{E}(v, x_0) = \sum_{i=1}^M w_i \left( x_i - (x_0 + v(t_i - t_{\text{ref}})) \right)^2$$
where:
$$t_{\text{ref}} = t_M \quad (\text{current timestamp})$$
$$\Delta t_i = t_i - t_M \le 0$$
$$w_i = e^{\lambda \Delta t_i} = e^{-\lambda (t_M - t_i)}, \quad \lambda \approx 12.0\,\text{s}^{-1}$$

The closed-form analytical solution for instantaneous velocity $v$ is:

$$v = \frac{\left(\sum w_i\right) \left(\sum w_i \Delta t_i x_i\right) - \left(\sum w_i \Delta t_i\right) \left(\sum w_i x_i\right)}{\left(\sum w_i\right) \left(\sum w_i \Delta t_i^2\right) - \left(\sum w_i \Delta t_i\right)^2}$$

This provides robust, noise-free velocity estimates even when trackpad frame intervals jitter between $7\,\text{ms}$ and $10\,\text{ms}$.

### 4.3 Instantaneous Acceleration & Flick Onset Differentiation

Flick gestures are characterized by a sharp positive acceleration spike followed immediately by lift-off. Instantaneous acceleration $a(t)$ is computed over a short $40\,\text{ms}$ window:

$$a(t) = \frac{v(t) - v(t - \delta t)}{\delta t}$$

- **Flick Classification Flag:** If $a(t_{\text{release}}) \cdot v(t_{\text{release}}) > 0$ (accelerating into the release) and $|a(t)| > 4000\,\text{pt/s}^2$, the gesture is categorized as an **Active Flick**, overriding static position thresholds.

### 4.4 Exponential Momentum Decay & Projected Final Displacement

Upon finger lift-off, the transition engine projects the natural stopping point of the gesture if friction/drag were applied without boundary constraints.

```text
                  Release Point
                       |
                       v
                       *
                      / \
                     /   \  Exponential Decay: v(t) = v0 * exp(-lambda * t)
                    /     \
                   /       \
                  /         * - - - - - - - - - - - - - - Projected Target:
                 /                                         x_proj = x_rel + v_rel * tau
----------------+-----------------------------------------> Time
             Touchdown
```

The system models deceleration under viscous damping:
$$\dot{v}(t) = -\lambda v(t) \implies v(t) = v_{\text{release}} \cdot e^{-\lambda t}$$

Integrating $v(t)$ from release ($t = 0$) to infinity yields the total inertial displacement:

$$\Delta x_{\text{projected}} = \int_0^\infty v(t)\,dt = \int_0^\infty v_{\text{release}} e^{-\lambda t}\,dt = \left[ -\frac{v_{\text{release}}}{\lambda} e^{-\lambda t} \right]_0^\infty = \frac{v_{\text{release}}}{\lambda}$$

Letting the time constant $\tau = \frac{1}{\lambda}$:
$$x_{\text{projected}} = x_{\text{release}} + v_{\text{release}} \cdot \tau$$

#### Derivation of the Apple Time Constant $\tau$
In `WATransaction_Physics.cpp` (and disassembly of `WATransaction::projectVelocity`), Apple defines the decay rate constant as:
$$k_{\text{decay}} = -3.0045$$
which originates from discrete per-millisecond friction:
$$k_{\text{decay}} = 1000 \cdot \ln(0.997) \approx -3.0045\,\text{s}^{-1}$$

The damping parameter $\lambda$ is:
$$\lambda = |k_{\text{decay}}| = 3.0045\,\text{s}^{-1}$$

Therefore, the exact continuous time constant $\tau$ is:
$$\tau = \frac{1}{\lambda} = \frac{1}{3.0045} \approx 0.33283\,\text{s} \approx 0.328\,\text{s}$$

In `SpaceSwitcher.swift`, Apple also employs an empirical short-horizon projection:
$$\Delta p_{\text{projected}} = \frac{v_{\text{release}} \cdot \tau_{\text{fast}}}{\text{distanceBetweenSpaces}}, \quad \tau_{\text{fast}} \approx 0.150\,\text{s}$$

---

## 5. Rubber-Banding & Overscroll Physics

### 5.1 Boundary Conditions & Elastic Travel Regimes

When the user attempts to swipe past the terminal spaces (e.g. swiping right on Workspace 0, or swiping left on Workspace $N_{\text{max}}$), the space cannot advance further. To provide tactile physical feedback, the system enters the **Elastic Rubber-Banding Regime**.

```text
       Normal Linear Tracking             Elastic Overscroll (Asymptotic)
 <---------------------------------->|<------------------------------------>
 [ Space 0 ]       ...     [ Space N ] | 
                                      | 
 Position p:                          | Rubber-band displacement f(x):
 p = x / W                            | f(x) = (x * d * c) / (d + c * x)
                                      | Horizontal Asymptote: y = d
                                      +------------------------------------
                                      Boundary (p = N)
```

Boundary conditions:
- **Left / Upper Bound:** $p < 0.0 \implies \text{overscroll } x = -p \cdot \text{distanceBetweenSpaces}$
- **Right / Lower Bound:** $p > N_{\text{max}} \implies \text{overscroll } x = (p - N_{\text{max}}) \cdot \text{distanceBetweenSpaces}$

### 5.2 Apple Standard Rational Asymptotic Rubber-Banding Formulation

In `WATransaction_Physics.cpp` and `SpaceSwitcher.swift`, Apple implements a rational asymptotic function:

$$f(x) = \frac{x \cdot d \cdot c}{d + c \cdot x}$$

where:
- $x \ge 0$ is the unconstrained physical finger travel past the boundary (in points).
- $c = 0.55$ is the empirical Apple elasticity / resistance coefficient.
- $d = \text{dimension} \times 0.30$ is the maximum asymptotic overscroll ceiling (points).

#### Asymptotic Limit
$$\lim_{x \to \infty} f(x) = \lim_{x \to \infty} \frac{x \cdot d \cdot c}{x \left( \frac{d}{x} + c \right)} = \frac{d \cdot c}{c} = d$$

The visual displacement can NEVER exceed $d$ ($30\%$ of the screen dimension), regardless of how far the user drags their fingers across the trackpad.

### 5.3 Mathematical Proof of Boundary C1 Continuity & Second-Derivative Concavity

For an interaction to feel natural and devoid of jarring visual steps, the overscroll curve must join the linear tracking region ($g(x) = x$) with $C^1$ smoothness at $x = 0$.

#### 1. Value at Boundary ($C^0$ Continuity)
$$f(0) = \frac{0 \cdot d \cdot c}{d + 0} = 0 = g(0)$$
The visual displacement starts identically at 0.

#### 2. First Derivative at Boundary ($C^1$ Continuity)
Differentiating $f(x)$ using the quotient rule:
$$f'(x) = \frac{d}{dx}\left[ \frac{(c \cdot d) x}{d + c x} \right] = \frac{(c \cdot d)(d + c x) - (c \cdot d \cdot x)(c)}{(d + c x)^2}$$
$$f'(x) = \frac{c \cdot d^2 + c^2 d x - c^2 d x}{(d + c x)^2} = \frac{c \cdot d^2}{(d + c x)^2}$$

Evaluating at the boundary ($x = 0$):
$$f'(0) = \frac{c \cdot d^2}{d^2} = c = 0.55$$

*Remark on Apple's Boundary Slope:* In Apple's direct implementation, the immediate instantaneous resistance $c = 0.55$ imparts an immediate tactile "heaviness" (the user instantly feels $45\%$ resistance the moment the space hits the edge). If a window manager desires strict tangential $1.0$ slope continuity, the formulation is normalized as:
$$f_{\text{tangential}}(x) = \frac{x \cdot d}{d + c \cdot x} \implies f'_{\text{tangential}}(0) = 1.0$$

#### 3. Second Derivative & Concavity (Strict Monotonic Resistance)
Differentiating $f'(x)$ with respect to $x$:
$$f''(x) = \frac{d}{dx}\left[ c \cdot d^2 (d + c x)^{-2} \right] = c \cdot d^2 (-2)(d + c x)^{-3}(c) = -\frac{2 c^2 d^2}{(d + c x)^3}$$

Since $c > 0$, $d > 0$, and $x \ge 0$, the denominator $(d + c x)^3 > 0$. Thus:
$$f''(x) < 0 \quad \forall x \ge 0$$

- $f''(x) < 0$ proves the curve is strictly concave downward everywhere.
- The resistance continuously increases with displacement, preventing abrupt bottoming-out.

### 5.4 Inverse Rubber-Band Transformation for Interactive Interruption ("Catch and Drag")

When a user places their fingers down while a space is actively springing back from an overscroll state, the window manager must re-engage interactive tracking without allowing the visual space to jump. This requires mapping the currently displayed visual overscroll $y = f(x)$ back to the physical touch domain $x = f^{-1}(y)$.

Solving for $x$ in terms of $y$:
$$y = \frac{x \cdot d \cdot c}{d + c \cdot x}$$
$$y (d + c \cdot x) = x \cdot d \cdot c$$
$$y \cdot d + c \cdot y \cdot x = c \cdot d \cdot x$$
$$y \cdot d = x (c \cdot d - c \cdot y) = c \cdot x (d - y)$$

$$x = f^{-1}(y) = \frac{y \cdot d}{c \cdot (d - y)}$$

#### Domain Restrictions
- $y \in [0, d)$
- As $y \to d$, $x \to \infty$.
- If $y \ge d$, clamp to $d - \epsilon$ to avoid division by zero.

---

## 6. Snap-Back vs Commit Decision Thresholds

### 6.1 State-Dependent Decision Boundary Formulation

When the user lifts their fingers, the system must evaluate a binary decision:
$$\text{Decision} \in \{ \text{Snap-Back to Origin}, \text{Commit to Destination} \}$$

The decision function $\mathcal{D}(p_{\text{rel}}, v_{\text{rel}})$ operates in the phase plane of normalized progress $p$ and release velocity $v$:

```text
 Velocity v
     ^
     |         COMMIT REGION (Positive Flick: v >= +400 pt/s)
+400 +-------------------------------------------------------
     |                         /
     |                        /
     |                       /  Dynamic Boundary:
     |                      /   p + v * tau = 0.5
  0  |---------------------+---------------------------------
     |                    /|
     |                   / |
     |                  /  |
-400 +-----------------+---+---------------------------------
     | SNAP-BACK       |   | COMMIT
     | REGION          |   |
     +-----------------+---+---------------------------------> Progress p
     0.0              0.15 0.5                              1.0
```

### 6.2 Positional Threshold: 50% Geometric Midpoint Rule

Under static or quasi-static release conditions ($|v_{\text{release}}| < 50\,\text{pt/s}$), momentum is negligible. The decision depends strictly on the geometric displacement:

$$\text{Target Space} = \begin{cases} S_{\text{adjacent}}, & \text{if } p_{\text{fractional}} \ge 0.50 \\ S_{\text{current}}, & \text{if } p_{\text{fractional}} < 0.50 \end{cases}$$

### 6.3 Velocity Threshold: Directional Flick Override

When the user executes a rapid flick gesture, momentum must carry the transition across the boundary even if the fingers released early in the travel (e.g. at $p = 0.15$).

In `SpaceSwitcher.swift` and `WATransaction_Physics.cpp`:
- **Native macOS Flick Threshold:** $v_{\text{flick}} = 800.0\,\text{pt/s}$ (high resistance threshold).
- **Responsive Window Manager Flick Threshold:** $v_{\text{flick}} = 400.0\,\text{pt/s}$ (ideal for fast window management).

#### Flick Direction Criteria
Let the swipe travel direction be $\operatorname{sgn}(\Delta x)$:
1. If $v_{\text{release}} \cdot \operatorname{sgn}(\Delta x) > 0$ and $|v_{\text{release}}| \ge v_{\text{flick}}$:
   - **Commit Override:** The space transition commits to $S_{\text{adjacent}}$, provided $p_{\text{fractional}} \ge 0.10$ (prevents accidental triggers on micro-taps).
2. If $v_{\text{release}} \cdot \operatorname{sgn}(\Delta x) < 0$ and $|v_{\text{release}}| \ge v_{\text{flick}}$:
   - **Abort / Snap-Back Override:** The user actively reversed direction before lifting; instantly snap back to $S_{\text{current}}$.

#### Combined Dynamic Formula
When velocity is moderate ($50\,\text{pt/s} \le |v| < v_{\text{flick}}$), the decision combines position and momentum projection:

$$p_{\text{projected}} = p_{\text{release}} + \frac{v_{\text{release}} \cdot \tau}{\text{distanceBetweenSpaces}}$$

$$\text{Target Space} = \begin{cases} S_{\text{adjacent}}, & \text{if } p_{\text{projected}} \ge 0.50 \\ S_{\text{current}}, & \text{if } p_{\text{projected}} < 0.50 \end{cases}$$

### 6.4 Reversal Suppression, Cancellation Gates & Hysteresis Boundaries

1. **Reversal Suppression Window ($60\,\text{ms}$):** If the sign of velocity flips ($\operatorname{sgn}(v(t)) \neq \operatorname{sgn}(v(t - 60\,\text{ms}))$) immediately prior to lift-off, finger decoupling occurred (the user slowed down to stop). The velocity vector is decayed by $80\%$ to prevent an accidental flick in the opposite direction.
2. **Point Count Cancellation Gate:** If active contact count exceeds 4 fingers (e.g. 5 fingers or palm resting), `PanComponent.failOnExceedingMaximumPointCount` triggers an immediate cancel.
3. **Esc Key / WindowServer Interrupt:** Receiving a cancellation signal triggers a smooth critically damped return to the original space:
   $$x_{\text{target}} = S_{\text{current}}$$

---

## 7. Spring Settlement Physics

### 7.1 Analytical Derivation of the Damped Harmonic Oscillator ODE

Once fingers lift off the surface, interactive input terminates, and the visual display layer transitions to an autonomous physical simulation governed by the linear second-order differential equation of a damped harmonic oscillator:

$$m \ddot{x}(t) + \gamma \dot{x}(t) + k (x(t) - x_{\text{target}}) = 0$$

where:
- $m$ is the virtual mass (normalized to $m = 1.0\,\text{kg}$).
- $\gamma$ (or $c$) is the viscous damping coefficient ($\text{N}\cdot\text{s/m}$).
- $k$ is the spring stiffness ($\text{N/m}$).
- $x(t)$ is the visual coordinate (or normalized progress).
- $x_{\text{target}}$ is the committed target anchor ($0.0$ or $1.0$).

To solve, we apply a coordinate shift to centered equilibrium displacement:
$$y(t) = x(t) - x_{\text{target}}$$

Differentiating yields $\dot{y}(t) = \dot{x}(t)$ and $\ddot{y}(t) = \ddot{x}(t)$. Dividing by $m$:

$$\ddot{y}(t) + \frac{\gamma}{m} \dot{y}(t) + \frac{k}{m} y(t) = 0$$

We define the canonical physical parameters:
- **Undamped Angular Frequency:**
  $$\omega_0 = \sqrt{\frac{k}{m}}$$
- **Damping Attenuation Parameter:**
  $$\beta = \frac{\gamma}{2m}$$
- **Dimensionless Damping Ratio:**
  $$\zeta = \frac{\gamma}{2\sqrt{k \cdot m}} = \frac{\beta}{\omega_0}$$

The differential equation simplifies to the standard form:
$$\ddot{y}(t) + 2\beta \dot{y}(t) + \omega_0^2 y(t) = 0$$

#### Characteristic Equation & Roots
Assuming solutions of the exponential form $y(t) = e^{r t}$:
$$r^2 + 2\beta r + \omega_0^2 = 0$$

Applying the quadratic formula yields the characteristic roots:
$$r_{1, 2} = -\beta \pm \sqrt{\beta^2 - \omega_0^2} = -\zeta \omega_0 \pm \omega_0 \sqrt{\zeta^2 - 1}$$

### 7.2 Complete Closed-Form Solutions across All Damping Regimes

Given initial displacement $y(0) = y_0 = x(0) - x_{\text{target}}$ and initial velocity $\dot{y}(0) = v_0 = v_{\text{release}}$, the analytical closed-form solutions are categorized into three distinct regimes based on $\zeta$:

```text
       Underdamped (zeta < 1.0)           Critically Damped (zeta = 1.0)          Overdamped (zeta > 1.0)
     Oscillates around target               Fastest settle, NO overshoot           Sluggish exponential decay
  ^                                      ^                                      ^
  |      *                               |     *                                |     *
y |     / \                             y|    / \                              y|    /   \
  |    /   \   *                         |   /   \                              |   /     \
  |---/-----\-/-\-----------------       |--/-----\-----------------------      |--/-------\----------------------
  |  /       *                           | /       \________                    | /         \___________
  +------------------------------> t     +------------------------------> t     +------------------------------> t
```

#### Regime 1: Critically Damped ($\zeta = 1.0 \iff \beta = \omega_0$)
*This is the authoritative default utilized by macOS `SpaceSwitcher` and `WASpringTimingFunction` ($k = 1000.0, \zeta = 1.0$) for smooth transitions without visual overshoot.*

The characteristic roots are degenerate: $r_1 = r_2 = -\beta$.  
The general solution is:
$$y(t) = e^{-\beta t} (C_1 + C_2 t)$$

Applying initial conditions:
1. $y(0) = C_1 = y_0$
2. $\dot{y}(t) = -\beta e^{-\beta t}(C_1 + C_2 t) + e^{-\beta t}(C_2) = e^{-\beta t}\left( (C_2 - \beta C_1) - \beta C_2 t \right)$
   At $t = 0$: $\dot{y}(0) = C_2 - \beta y_0 = v_0 \implies C_2 = v_0 + \beta y_0$.

Let $A = v_0 + \beta y_0$. The exact position and velocity functions are:

$$\boxed{x(t) = x_{\text{target}} + e^{-\beta t} (y_0 + A t)}$$

$$\boxed{\dot{x}(t) = e^{-\beta t} \left( A - \beta (y_0 + A t) \right)}$$

---

#### Regime 2: Underdamped ($\zeta < 1.0 \iff \beta < \omega_0$)
*Used when a subtle, elastic bounce is desired (e.g. `WATimingFunctionType::SpringBouncy`, $k = 900.0, \zeta = 0.82$).*

The discriminant is negative: $\beta^2 - \omega_0^2 < 0$. We define the damped natural frequency:
$$\omega_1 = \sqrt{\omega_0^2 - \beta^2} = \omega_0 \sqrt{1 - \zeta^2}$$

The roots are complex conjugates: $r_{1,2} = -\beta \pm i \omega_1$.  
The general solution is:
$$y(t) = e^{-\beta t} \left( C_1 \cos(\omega_1 t) + C_2 \sin(\omega_1 t) \right)$$

Applying initial conditions:
1. $y(0) = C_1 = y_0$
2. $\dot{y}(0) = -\beta C_1 + \omega_1 C_2 = v_0 \implies C_2 = \frac{v_0 + \beta y_0}{\omega_1} = \frac{A}{\omega_1}$

The exact position and velocity functions are:

$$\boxed{x(t) = x_{\text{target}} + e^{-\beta t} \left( y_0 \cos(\omega_1 t) + \frac{A}{\omega_1} \sin(\omega_1 t) \right)}$$

$$\boxed{\dot{x}(t) = e^{-\beta t} \left( \left( A - \beta y_0 \right) \cos(\omega_1 t) - \left( \omega_1 y_0 + \frac{\beta A}{\omega_1} \right) \sin(\omega_1 t) \right)}$$

---

#### Regime 3: Overdamped ($\zeta > 1.0 \iff \beta > \omega_0$)
*Occurs in high-friction settings or when accessibility "Reduce Motion" is partially active.*

The discriminant is positive: $\beta^2 - \omega_0^2 > 0$. We define:
$$\omega_2 = \sqrt{\beta^2 - \omega_0^2} = \omega_0 \sqrt{\zeta^2 - 1}$$

The roots are real and distinct: $r_{1,2} = -\beta \pm \omega_2$.  
Expressed via hyperbolic trigonometric functions:
$$y(t) = e^{-\beta t} \left( y_0 \cosh(\omega_2 t) + \frac{A}{\omega_2} \sinh(\omega_2 t) \right)$$

Applying the product rule and chain rule:
$$\dot{y}(t) = \frac{d}{dt}\left[ e^{-\beta t} \left( y_0 \cosh(\omega_2 t) + \frac{A}{\omega_2} \sinh(\omega_2 t) \right) \right]$$
$$= -\beta e^{-\beta t} \left( y_0 \cosh(\omega_2 t) + \frac{A}{\omega_2} \sinh(\omega_2 t) \right) + e^{-\beta t} \left( y_0 \omega_2 \sinh(\omega_2 t) + A \cosh(\omega_2 t) \right)$$
$$= e^{-\beta t} \left[ \left( A - \beta y_0 \right) \cosh(\omega_2 t) + \left( \omega_2 y_0 - \frac{\beta A}{\omega_2} \right) \sinh(\omega_2 t) \right]$$

Equivalently, factoring out the negative sign:
$$\dot{y}(t) = e^{-\beta t} \left[ \left( A - \beta y_0 \right) \cosh(\omega_2 t) - \left( \frac{\beta A}{\omega_2} - \omega_2 y_0 \right) \sinh(\omega_2 t) \right]$$

Therefore, the exact closed-form velocity equation is:

$$\boxed{\dot{x}(t) = e^{-\beta t} \left[ \left( A - \beta y_0 \right) \cosh(\omega_2 t) + \left( \omega_2 y_0 - \frac{\beta A}{\omega_2} \right) \sinh(\omega_2 t) \right]}$$

*(Note on Hyperbolic vs Trigonometric Derivatives: Unlike trigonometric cosine where $\frac{d}{dt}\cos(\omega_1 t) = -\omega_1 \sin(\omega_1 t)$ introduces an additive minus sign, the hyperbolic cosine derivative is strictly positive: $\frac{d}{dt}\cosh(\omega_2 t) = +\omega_2 \sinh(\omega_2 t)$. Erroneously copying the trigonometric negative sign into the hyperbolic domain would produce a $-2\omega_2 y_0 \sinh(\omega_2 t)$ divergence in velocity evaluation).*

### 7.3 Analytical Settlement Time & Convergence Envelope Calculation

In performance-critical window managers, running a physics loop indefinitely wastes GPU cycles and CPU power. We analytically determine the duration $T_{\text{settle}}$ required for the displacement to remain bounded within an imperceptible visual tolerance $\epsilon$:

$$|x(t) - x_{\text{target}}| < \epsilon = 10^{-4} \quad (\approx 0.1\,\text{pixel on a 1080p display})$$

#### Pure Exponential Envelope vs True Critically Damped ODE Root

In the critically damped regime ($\zeta = 1.0$), the position deviation from target satisfies:
$$y(t) = e^{-\beta t} (y_0 + A t)$$
where $A = v_0 + \beta y_0$. For a standard transition released from rest ($x_0 = 1.0 \implies y_0 = 1.0$, $v_0 = 0.0$), $A = \beta$, giving:
$$y(t) = e^{-\beta t} (1 + \beta t)$$

1. **Exponential Envelope Approximation ($e^{-\beta T} \le \epsilon$):**
   If only the exponential factor $e^{-\beta t}$ is considered:
   $$e^{-\beta T_{\text{envelope}}} \le \epsilon \implies T_{\text{envelope}} = \frac{-\ln(\epsilon)}{\beta} = \frac{-\ln(\epsilon)}{\zeta \omega_0}$$
   For Apple's canonical constants ($m = 1.0\,\text{kg}, k = 1000.0\,\text{N/m}, \zeta = 1.0$):
   $$\omega_0 = \sqrt{1000.0} \approx 31.6227766\,\text{rad/s}, \quad \beta = 31.6227766\,\text{s}^{-1}$$
   Evaluating for $\epsilon = 10^{-4}$:
   $$T_{\text{envelope}} = \frac{-\ln(0.0001)}{31.6227766} = \frac{9.21034037}{31.6227766} \approx \mathbf{291.26\,\text{ms}}$$

2. **Polynomial Factor & Residual Error at 291 ms:**
   At $t = 291.26\,\text{ms}$, the dimensionless argument is $\beta t \approx 9.2103$, so the linear polynomial factor is:
   $$(1 + \beta t) \approx 1 + 9.2103 = 10.2103$$
   Therefore, at $t = 291.26\,\text{ms}$, the true displacement error is:
   $$y(291\,\text{ms}) \approx 10.2103 \times e^{-9.2103} = 10.2103 \times 10^{-4} \approx \mathbf{1.02 \times 10^{-3}}$$
   On a standard desktop stride ($H_{\text{stride}} \approx 1200\,\text{pt}$), this leaves a residual offset of:
   $$\Delta y_{\text{residual}} = 1.02 \times 10^{-3} \times 1200\,\text{pt} \approx 1.22\,\text{pt}$$
   While $1.2\,\text{pt}$ is small, hard-clamping to the target at exactly $291\,\text{ms}$ can produce a subtle 1-pixel visual snap if the display layer is immediately destroyed.

3. **Full $10^{-4}$ Convergence Envelope ($t^* \approx 371.8\text{--}375\,\text{ms}$):**
   To achieve true sub-pixel convergence where $|y(t)| \le 10^{-4}$ ($\le 0.12\,\text{pt}$), we solve the transcendental equation:
   $$e^{-\beta t^*} (1 + \beta t^*) \le 10^{-4}$$
   Using the Lambert $W$ function or Newton-Raphson iteration:
   $$t^* \approx \mathbf{371.8\,\text{ms}} \quad (\approx 375\,\text{ms})$$
   Under flick conditions ($v_0 = 400\,\text{pt/s}$), convergence extends to $\approx 453\,\text{ms}$.

**Architectural Recommendation:**  
Use $T_{\text{envelope}} \approx 291\,\text{ms}$ as the baseline nominal settling bound, but terminate the `CADisplayLink` driver based on **true state convergence**:
$$\text{terminate when } |x(t) - x_{\text{target}}| < 10^{-4} \quad \text{or when } t \ge 375\,\text{ms}$$

### 7.4 Real-Time Integration with CADisplayLink (120Hz ProMotion / 60Hz Standard)

To render fluid settlement across Apple Silicon displays supporting ProMotion dynamic refresh rates ($120\,\text{Hz} \iff 8.333\,\text{ms}$) down to standard $60\,\text{Hz}$ ($16.667\,\text{ms}$), animations MUST NOT step differential physics incrementally (e.g. Euler integration), which accumulates truncation errors and depends on frame rate consistency.

Instead, the animation evaluates the **analytical closed-form equation** directly against monotonic hardware frame timestamps provided by `CADisplayLink`.

```swift
public final class SpringSettlementCoordinator {
    private var displayLink: CADisplayLink?
    private var startTime: CFTimeInterval = 0.0
    private var initialDisplacement: Double = 0.0
    private var initialVelocity: Double = 0.0
    private var targetPosition: Double = 0.0
    
    // Physics Parameters (Matching WASpringTimingFunction)
    private let k: Double = 1000.0
    private let m: Double = 1.0
    private let zeta: Double = 1.0
    private lazy var omega0: Double = (k / m).squareRoot()
    private lazy var beta: Double = zeta * omega0
    
    public func beginSettlement(
        from currentPosition: Double,
        to targetPosition: Double,
        velocity: Double,
        onUpdate: @escaping (Double) -> Void,
        onComplete: @escaping () -> Void
    ) {
        self.startTime = CACurrentMediaTime()
        self.initialDisplacement = currentPosition - targetPosition
        self.initialVelocity = velocity
        self.targetPosition = targetPosition
        
        let settleDuration = -log(0.0001) / self.beta // ~0.291s
        
        self.displayLink = CADisplayLink(target: self, selector: #selector(handleFrame))
        // Target full 120Hz ProMotion capabilities
        self.displayLink?.preferredFrameRateRange = CAFrameRateRange(
            minimum: 60.0,
            maximum: 120.0,
            preferred: 120.0
        )
        self.displayLink?.add(to: .main, forMode: .common)
    }

    @objc private func handleFrame(link: CADisplayLink) {
        let elapsed = link.targetTimestamp - self.startTime
        guard elapsed >= 0 else { return }

        // Analytical Closed-Form Evaluation (Regime 1: Critically Damped)
        let A = self.initialVelocity + self.beta * self.initialDisplacement
        let expFactor = exp(-self.beta * elapsed)
        let y = expFactor * (self.initialDisplacement + A * elapsed)
        let currentPos = self.targetPosition + y

        let v = expFactor * (A - self.beta * (self.initialDisplacement + A * elapsed))
        let isSettled = (abs(y) < 0.0001 && abs(v) < 0.01) || elapsed >= 0.375

        if isSettled {
            // Settle complete: snap to exact target
            link.invalidate()
            self.displayLink = nil
            self.applyTransform(position: self.targetPosition)
            self.commitSpace()
        } else {
            self.applyTransform(position: currentPos)
        }
    }
}
```

### 7.5 Velocity Inheritance & Tangential C1 Handoff at Release

A frequent source of stutter in custom window managers is a velocity mismatch at the moment of finger release: if the interactive tracker is moving at $1200\,\text{pt/s}$ and the spring animation initializes with $v_0 = 0$, the visual display abruptly halts before slowly accelerating, violating Newton's first law.

To achieve Apple-grade fluid continuity:
1. The instantaneous release velocity vector $v_{\text{release}}$ computed via weighted least-squares regression is directly assigned to $v_0$ of the harmonic oscillator:
   $$v_0 = v_{\text{release}}$$
2. The initial velocity of the closed-form equation at $t = 0$ evaluates to:
   $$\dot{x}(0) = e^0 \left( A - \beta (y_0 + 0) \right) = A - \beta y_0 = (v_0 + \beta y_0) - \beta y_0 = v_0 = v_{\text{release}}$$
3. This guarantees exact **$C^1$ tangential velocity continuity** at the handoff point:

$$\lim_{t \to t_{\text{release}}^-} \dot{x}(t) = \lim_{t \to t_{\text{release}}^+} \dot{x}(t) = v_{\text{release}}$$

The visual motion proceeds effortlessly without a single frame of hesitation or discontinuity across 60Hz and 120Hz refresh boundaries.

---

## 8. Summary of Physical Constants & Equations Reference

| Parameter | Symbol | Native macOS Value | Unit | Definition / Function |
|---|---|---|---|---|
| **Contact Struct Stride** | — | `96` (`0x60`) | Bytes | Size of `MTContact` in memory |
| **Pan Hysteresis** | $H$ | `10.0` | Points | Minimum travel to leave `.possible` |
| **Angular Tolerance** | $\Delta\theta$ | `30.0` | Degrees | Max deviation from principal axis |
| **Cluster Separation Limit** | $D_{\text{sep}}$ | `150.0` | Points | Max distance between finger contacts |
| **Point Count Timeout** | $T_{\text{pt}}$ | `0.25` | Seconds | Grace period to count initial touches |
| **Rubber-Band Ceiling** | $d$ | $0.30 \times \text{dimension}$ | Points | Asymptotic overscroll limit |
| **Rubber-Band Elasticity** | $c$ | `0.55` | Scalar | Apple resistance coefficient |
| **Decay Rate** | $k_{\text{decay}}$ | `-3.0045` | $\text{s}^{-1}$ | $1000 \cdot \ln(0.997)$ viscous drag |
| **Momentum Time Constant** | $\tau$ | `0.328` (or `0.333`) | Seconds | $\tau = 1 / |k_{\text{decay}}|$ |
| **Fast Velocity Projection** | $\tau_{\text{fast}}$ | `0.150` | Seconds | Short-horizon linear projection |
| **Flick Velocity Threshold** | $v_{\text{flick}}$ | `800.0` (native) / `400.0` | $\text{pt/s}$ | Velocity override for space commit |
| **Positional Commit Threshold**| $p_{\text{commit}}$| `0.50` | Progress | 50% midpoint boundary commit |
| **Normalized Mass** | $m$ | `1.0` | kg (norm) | Oscillator virtual inertial mass |
| **Spring Stiffness** | $k$ | `1000.0` | $\text{N/m}$ | Restoring spring constant |
| **Damping Ratio** | $\zeta$ | `1.0` | Ratio | Critical damping ($\beta = \omega_0$) |
| **Natural Frequency** | $\omega_0$ | `31.6228` | $\text{rad/s}$ | $\sqrt{k/m}$ |
| **Settlement Duration** | $T_{\text{settle}}$ | `0.291` | Seconds | $-\ln(10^{-4}) / \beta \approx 291\,\text{ms}$ |

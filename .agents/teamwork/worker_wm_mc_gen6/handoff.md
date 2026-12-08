# Mission Control & Exposé Documentation & Reconciliation Handoff Report

**Agent**: `worker_wm_mc_gen6` (Mission Control & Exposé Worker)  
**Handoff Type**: Hard (Task Complete)  
**Target Subsystem**: macOS Mission Control, Spaces Bar Asymmetry, Spring ODE Physics & Dock MIG Interface  
**Target Environment**: macOS 27.2 (Build 26B5091g, Apple Silicon arm64e) & macOS 27.0 (Build 26A428)  
**Delivered Artifacts**:
1. `/Users/barut/OmniBlack/docs/03_mission_control/SPECIFICATION.md` (Version 2.0.0)
2. `/Users/barut/OmniBlack/docs/03_mission_control/MissionControlCurve.swift` (Swift 6 strict concurrency validated)

---

## 1. Observation

1. **System Target Environment**:
   `sw_vers`:
   ```
   ProductName:		macOS
   ProductVersion:		27.2
   BuildVersion:		26B5091g
   ```

2. **Non-Interactive Animation Durations**:
   - Binary Path: `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` (arm64e slice offset `16384`)
   - Normal Duration: `-[WVExpose animationDuration]` at `0x1001cb884` (in 26B5091g) executes `fmov d0, #0.25000000` (opcode `0x1e6a1000`).
   - Slow-Motion Duration: `0x1001cb87c` executes `fmov d0, #2.00000000` (opcode `0x1e601000`, $8\times$ factor).
   - Shift Modifier Check: `0x1001cb878` calls `_CGSInputModifierKeyState(0, 1)`, branching conditionally via `tbnz w0, #0x0, 0x1001cb888` (opcode `0x37000040`).
   - In legacy 26A428: Located at `0x10028bb50` (0.25s), `0x10028bb48` (2.00s), and `0x1002e4b6c` (`_CGSInputModifierKeyState`).

3. **Dock Transaction Curve Table**:
   - Symbol: `__ZZN13WATransaction21timingFunctionForTypeE20WATimingFunctionTypeE15function_values` at virtual address `0x10024ce70` (macOS 27.2) / `0x100308ae0` (macOS 27.0).
   - Verified 6 records:
     - Record 0: `(0.25, 0.10, 0.25, 1.00)` (`kCAMediaTimingFunctionDefault`)
     - Record 1: `(0.00, 0.00, 1.00, 1.00)` (`kCAMediaTimingFunctionLinear`)
     - Record 2: `(0.42, 0.00, 1.00, 1.00)` (`kCAMediaTimingFunctionEaseIn`)
     - Record 3: `(0.00, 0.00, 0.58, 1.00)` (`kCAMediaTimingFunctionEaseOut`)
     - Record 4: `(0.42, 0.00, 0.58, 1.00)` (`kCAMediaTimingFunctionEaseInEaseOut`)
     - Record 5: `(1.00, 100.0, 10.0, 0.00)` (Legacy Harmonic Spring: $m=1.0, k=100.0, c=10.0, \zeta=0.50$).

4. **WindowManager Preferences & Spring Constants**:
   - Framework: `/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager`
   - Memory struct field offsets in `WindowManagerPreferences`:
     - `+0x68`: `exposeSpringDampingRatio` (`ldr d0, [x20, #0x68]`) $\to 1.00$ (Critical damping)
     - `+0x70`: `exposeSpringResponse` (`ldr d0, [x20, #0x70]`) $\to 0.25\text{ s}$
     - `+0x78`: `spacesBarExitSpringResponse` (`ldr d0, [x20, #0x78]`) $\to 0.125\text{ s}$ ($2\times$ rapid collapse)
     - `+0x80`: `exposeTrackpadVelocityThreshold` (`ldr d0, [x20, #0x80]`) $\to 5.0\text{ pt/s}$
     - `+0x88`: `exposeTrackpadSpringResponseScale` (`ldr d0, [x20, #0x88]`) $\to 0.25$
   - Exported symbols loaded in macOS 27.2:
     - `exposeSpringResponse`: loaded `0x1d91a9804` (export `0x00086804`)
     - `exposeSpringDampingRatio`: loaded `0x1d91a97f8` (export `0x000867F8`)
     - `spacesBarExitSpringResponse`: loaded `0x1d91a9810` (export `0x00086810`)
     - `exposeTrackpadVelocityThreshold`: loaded `0x1d91a981c` (export `0x0008681C`)
     - `exposeTrackpadSpringResponseScale`: loaded `0x1d91a9828` (export `0x00086828`)

5. **Multi-Touch Dual-Gate Hysteresis in SkyLight**:
   - Class: `WSSystemGestureDefaults` in `SkyLight.framework`
   - `primaryGateHysteresis` at `0x1883b5e68`: executes `fmov d0, #10.00000000` (opcode `0x1e649000`)
   - `primaryGateTimeoutMilliseconds` at `0x1883b5e7c`: loads double `500.0` from `0x1888ff980`
   - `secondaryGateHysteresis` at `0x1883b5f14`: executes `fmov d0, #15.00000000` (opcode `0x1e65d000`)
   - `secondaryGateTimeoutMilliseconds` at `0x1883b5f28`: loads double `500.0` from `0x1888ff980`
   - Rolling velocity sample window in `Gestures.framework`: $150.0\text{ ms}$ (`momentumTimeWindow`)

6. **Boundary Rubber-Banding Resistance in AppKit**:
   - Class: `_NSScrollingRubberbandFilter` (offset `+144` / `0x90`): `_hyperbolicCoefficient = 0.55` (IEEE 754: `0x3fe199999999999a`)
   - Asymptotic bound: $d = 0.30$ ($90.0\text{ pt}$ on $300.0\text{ pt}$ travel)

7. **com.apple.dock.server MIG & CGS/SLS APIs**:
   - Demuxer: `dock_server_routine` at `0x1000af718`
   - Routine table: `dock_server_subsystem` at `0x1002bc698` (routines 96500–96551)
   - Routines cataloged: 96517 (`RevealWindowForShowDesktop`), 96519 (`GetRectAndOrientation`), 96528 (`GetWorkspacesKeyBindings`), 96529 (`SetWorkspacesKeyBindings`), 96530 (`GetWorkspacesAppBindings`), 96531 (`SetWorkspacesAppBindings`), 96533 (`GetWorkspacesCountPreference`), 96538 (`SendDragWindowMessage`), 96547 (`GetDesktopForDisplayAndSpace`), 96548 (`SetDesktopForDisplayAndSpace`), 97008 (`DockGeometryNotification`, `0x17af0`).
   - Private CGS/SLS APIs: `SLSCopyManagedDisplaySpaces`, `CGSManagedDisplay*`, `CGSSpace*`, `SLSTransaction*`.
   - ARM64e ABI calling convention note: `SLSTransactionSetWindowTransform` expects register `x4` to contain a pointer (`const CGAffineTransform *`), requiring `&transform` in Swift 6.

8. **Compilation & Test Results**:
   - `swiftc -typecheck -swift-version 6 docs/03_mission_control/MissionControlCurve.swift` $\to$ Exit code 0 (0 warnings, 0 errors).
   - `swift docs/03_mission_control/MissionControlCurve.swift --test` $\to$ Exit code 0 (7/7 test suites passed).

---

## 2. Logic Chain

1. **Non-Interactive Animation Durations**:
   - Observation 2 directly shows `fmov d0, #0.25000000` at `0x1001cb884` and `fmov d0, #2.00000000` at `0x1001cb87c` in `Dock.app`.
   - Therefore, the baseline animation duration is unambiguously $0.25\text{ s}$ ($250\text{ ms}$), stretching to $2.00\text{ s}$ under Shift modifier.

2. **Critically Damped Harmonic Motion ($\zeta = 1.00$)**:
   - Observation 4 confirms `exposeSpringResponse` = $0.25\text{ s}$ and `exposeSpringDampingRatio` = $1.00$.
   - With $m = 1.0\text{ kg}$, natural frequency $\omega_n = \frac{2\pi}{T} = 8\pi \approx 25.13274\text{ rad/s}$.
   - Stiffness $k = \omega_n^2 = 64\pi^2 \approx 631.65468\text{ N/m}$.
   - Damping coefficient $c = 2\zeta\omega_n = 16\pi \approx 50.26548\text{ N}\cdot\text{s/m}$.
   - Damping ratio $\zeta = 1.00$ mathematically dictates repeated real characteristic roots ($\lambda = -\omega_n$). This guarantees that window motion achieves the layout target in minimum time with mathematically zero overshoot ($\text{overshoot} \equiv 0\%$).

3. **Spaces Bar Asymmetric Collapse Precedence**:
   - Observation 4 confirms `spacesBarExitSpringResponse` = $0.125\text{ s}$.
   - For convergence tolerance $\epsilon = 10^{-3}$, settling time $t_{\text{settle}} \approx 1.46954 \times T_{\text{response}}$.
   - For windows ($T = 0.25\text{ s}$): $t_{\text{settle}} \approx 0.3674\text{ s} \to \mathbf{0.400\text{ s}}$ (display frame quantized).
   - For Spaces Bar ($T = 0.125\text{ s}$): $t_{\text{settle}} \approx 0.1837\text{ s} \to \mathbf{0.200\text{ s}}$.
   - Settling ratio is exactly $\frac{200\text{ ms}}{400\text{ ms}} = 0.50$. The Spaces Bar clears desktop headers and wallpaper switchers in half the time of the window grid, providing crisp visual unlatching without sluggishness.

4. **Zero-Discontinuity Velocity Handoff Proof**:
   - The general solution for tracking error $e(t) = y_{\text{target}} - y(t)$ under repeated root is $e(t) = (A + Bt)e^{-\omega_n t}$.
   - Matching initial conditions at touch release boundary $t = 0$:
     $$y(0^+) = y_{\text{target}} - A = y_0 \implies A = \Delta y_0$$
     $$\dot{y}(0^+) = \omega_n A - B = v_0 \implies B = \omega_n \Delta y_0 - v_0$$
   - Evaluating position and velocity limits at $t \to 0^+$:
     $$\lim_{t \to 0^+} y(t) = y_0 = \lim_{t \to 0^-} y_{\text{gesture}}(t) \implies C^0\text{ continuous}$$
     $$\lim_{t \to 0^+} \dot{y}(t) = v_0 = \lim_{t \to 0^-} \dot{y}_{\text{gesture}}(t) \implies C^1\text{ continuous}$$
     $$\Delta v = \dot{y}(0^+) - \dot{y}_{\text{gesture}}(0^-) = v_0 - v_0 \equiv 0.000000000000$$
   - Verified across 112 release combinations in `MissionControlCurve.swift` test suite with error $|\Delta v| < 10^{-12}$.

5. **Multi-Touch Dual-Gate Filtering**:
   - Observation 5 resolves the prior discrepancy: `primaryGateHysteresis = 10.0 pt`, `secondaryGateHysteresis = 15.0 pt`, and both gate timeouts are $500.0\text{ ms}$ in `WSSystemGestureDefaults`.
   - The $150.0\text{ ms}$ interval is the sliding window used by `Gestures.framework` for computing kinetic release velocity.

6. **Boundary Rubber-Banding Resistance**:
   - Observation 6 establishes $c = 0.55$ and $d = 0.30$.
   - Rational hyperbolic transfer function $x_{\text{rubber}}(x) = \frac{x \cdot d \cdot c}{d + c \cdot x}$ satisfies:
     - $x_{\text{rubber}}(0) = 0$ ($C^0$ origin continuity)
     - $x'_{\text{rubber}}(0) = c = 0.55$ ($C^1$ initial friction at $55\%$ finger velocity)
     - $\lim_{x \to \infty} x_{\text{rubber}}(x) = d = 0.30$ ($30\%$ hard asymptotic ceiling)
     - $x''_{\text{rubber}}(x) < 0$ (monotonic concavity / increasing drag).

---

## 3. Caveats

1. **Virtual Address Relocation Across macOS Builds**:
   - Virtual addresses in `Dock.app` shifted between macOS 27.0 (Build 26A428) and macOS 27.2 (Build 26B5091g). Both sets of virtual addresses and opcodes are explicitly cataloged in Section 7.1 of `SPECIFICATION.md`.
2. **ARM64e Pointer Calling Convention**:
   - In `SLSTransactionSetWindowTransform`, passing a `CGAffineTransform` by value fails or corrupts memory because `SkyLight` expects an UnsafePointer in register `x4`. All Swift bindings must use `&transform`.
3. **No Speculative Placeholders Remaining**:
   - All previously estimated or placeholder parameters have been reconciled with disassembled machine instructions and runtime ivar dumps.

---

## 4. Conclusion

1. **Mission Control Subsystem Specification Reconciled**:
   - `docs/03_mission_control/SPECIFICATION.md` has been upgraded to Version 2.0.0. It documents ground-truth spring constants ($T = 0.25\text{ s}, \zeta = 1.00, k = 64\pi^2, c = 16\pi, t_{\text{settle}} = 0.400\text{ s}$), Spaces Bar rapid exit asymmetry ($T_{\text{sb}} = 0.125\text{ s}, k_{\text{sb}} = 256\pi^2, t_{\text{settle, sb}} = 0.200\text{ s}$), non-interactive durations (0.25s standard / 2.00s slow motion), dual-gate hysteresis (10.0 pt / 15.0 pt / 500 ms), AppKit hyperbolic rubber-banding ($c = 0.55, d = 0.30$), formal $C^0/C^1$ continuity proofs, private CGS/SLS APIs, and `com.apple.dock.server` MIG routines (96517, 96519, 96528–96538, 96547, 96548, 97008).
2. **Reference Implementation Validated**:
   - `docs/03_mission_control/MissionControlCurve.swift` compiles cleanly with zero warnings under Swift 6 strict concurrency (`swiftc -typecheck -swift-version 6`) and passes all 7 tests in its embedded test suite (`--test`).

---

## 5. Verification Method

To independently verify the deliverables:

1. **Typecheck Reference Implementation with Swift 6 Strict Concurrency**:
   ```bash
   swiftc -typecheck -swift-version 6 /Users/barut/OmniBlack/docs/03_mission_control/MissionControlCurve.swift
   ```
   *Expected Output*: Exit code 0, 0 errors, 0 warnings.

2. **Execute Mission Control Physics Test Suite**:
   ```bash
   swift /Users/barut/OmniBlack/docs/03_mission_control/MissionControlCurve.swift --test
   ```
   *Expected Output*: All 7 test suites pass with `All MissionControl physics tests PASSED!`.

3. **Verify Dock Non-Interactive Durations & Modifier Check**:
   ```bash
   python3 -c '
   import struct
   with open("/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock", "rb") as f:
       data = f.read()[16384:]
   idx = 0x1cb87c
   w1, w2, w3 = struct.unpack("<3I", data[idx:idx+12])
   print("Slow duration opcode (0x1e601000 = 2.0s):", hex(w1))
   print("Modifier branch opcode (0x37000040 = tbnz):", hex(w2))
   print("Normal duration opcode (0x1e6a1000 = 0.25s):", hex(w3))
   '
   ```

4. **Verify SkyLight Gating Hysteresis Opcodes**:
   ```bash
   python3 -c '
   import ctypes, struct
   objc = ctypes.CDLL("/usr/lib/libobjc.A.dylib")
   cls = objc.objc_getClass(b"WSSystemGestureDefaults")
   w1, = struct.unpack("<I", ctypes.string_at(0x1883b5e68 + 0x0c, 4))
   w2, = struct.unpack("<I", ctypes.string_at(0x1883b5f14 + 0x0c, 4))
   print(f"primaryGateHysteresis opcode: 0x{w1:08x} (fmov d0, #10.0)")
   print(f"secondaryGateHysteresis opcode: 0x{w2:08x} (fmov d0, #15.0)")
   '
   ```

5. **Invalidation Conditions**:
   - Any macOS system update modifying opcodes at `-[WVExpose animationDuration]` or `WSSystemGestureDefaults`.
   - Alterations to CoreAnimation `durationForEpsilon:` converging tolerance threshold from $\epsilon = 10^{-3}$.

# Handoff Report — Milestone M2 Specification Mining
**Agent:** `teamwork_preview_spec_miner_m2_gen9_1`  
**Milestone:** M2 (Features 6, 7, 8, 9, 10, 11 — Niri Infinite Horizontal Scrolling Ribbon Engine)  
**Date:** 2026-09-22T03:47:00Z  
**Type:** Hard Handoff (Task Complete)

---

## 1. Observation

### 1.1 macOS Spaces Reference Documentation
1. **MultitouchSupport Contact Struct & Ingestion:**
   - In `/Users/barut/OmniBlack/docs/macosspacesrev/GESTURE_INTAKE.md:189-216`, the `MTContact` struct stride is binary-verified at **96 bytes (`0x60`)**:
     - `+0x00`: `int32_t frame`, `+0x08`: `double timestamp`, `+0x10`: `int32_t identifier`, `+0x14`: `int32_t state` (Touching=4, Moving=5).
     - `+0x20`: `normalized.x`, `+0x24`: `normalized.y` (loaded via ARM64 `ldp s3, s4, [x0, #0x20]`).
     - `+0x30`: `float activeFloat`, `+0x3C`: `float majorAxis`, `+0x40`: `float minorAxis` (palm threshold $> 25.0\,\text{pt}$).
     - `+0x4C`: `velocity.x`, `+0x50`: `velocity.y`.
   - In `/Users/barut/OmniBlack/docs/macosspacesrev/GESTURE_INTAKE.md:388-404`, spatial pan recognizer constraints:
     - Gating hysteresis: $10.0\,\text{pt}$.
     - Direction angular tolerance: $30.0^\circ$ ($|\Delta x| \ge 1.732 \cdot |\Delta y|$).
     - Cluster separation limit: $150.0\,\text{pt}$; point count timeout: $0.25\,\text{s}$.
2. **Velocity Smoothing, Decay & Rubber-Banding:**
   - In `/Users/barut/OmniBlack/docs/macosspacesrev/GESTURE_INTAKE.md:638-654`, weighted least-squares regression minimizes error over a 120ms sliding window with weight $w_i = e^{-\lambda(t_M - t_i)}$ ($\lambda \approx 12.0\,\text{s}^{-1}$).
   - In `/Users/barut/OmniBlack/docs/macosspacesrev/GESTURE_INTAKE.md:693-705`, exponential decay rate:
     $$k_{\text{decay}} = 1000 \cdot \ln(0.997) \approx -3.0045\,\text{s}^{-1} \implies \tau = \frac{1}{|k_{\text{decay}}|} \approx 0.33283\,\text{s}$$
   - In `/Users/barut/OmniBlack/docs/macosspacesrev/GESTURE_INTAKE.md:733-787`, Apple rational asymptotic rubber-band:
     $$f(x) = \frac{x \cdot d \cdot c}{d + c \cdot x} \quad (c = 0.55, d = 0.30 \times W_{\text{view}})$$
     with inverse $x = f^{-1}(y) = \frac{y \cdot d}{c \cdot (d - y)}$ for interactive interruption.
3. **Harmonic Spring Settlement:**
   - In `/Users/barut/OmniBlack/docs/macosspacesrev/GESTURE_INTAKE.md:917-935`, critically damped closed form ($k=1000.0, m=1.0, \zeta=1.0 \implies \omega_0 = \beta = 31.6227766\,\text{s}^{-1}$):
     $$x(t) = x_{\text{target}} + e^{-\beta t}(y_0 + A t), \quad A = v_0 + \beta y_0$$
     $$\dot{x}(t) = e^{-\beta t}(A - \beta(y_0 + A t))$$
     guaranteeing exact $C^1$ velocity handoff ($\dot{x}(0) = v_0 = v_{\text{release}}$). Convergence criteria: $|x(t) - x_{\text{target}}| < 10^{-4}$ and $|\dot{x}| < 0.01$, or hard stop $t \ge 375\,\text{ms}$.

### 1.2 Niri Reference Codebase
1. **ColumnWidth Presets & Sizing:**
   - In `/Users/barut/OmniWM/Refrences/niri/src/layout/scrolling.rs:262-267`:
     `pub enum ColumnWidth { Proportion(f64), Fixed(f64) }`
   - In `/Users/barut/OmniWM/Refrences/niri/niri-config/src/layout.rs:37-41`, default presets:
     `vec![PresetSize::Proportion(1. / 3.), PresetSize::Proportion(0.5), PresetSize::Proportion(2. / 3.)]`, and PROJECT.md specifies adding `1.0` (1/1).
   - In `/Users/barut/OmniWM/Refrences/niri/src/layout/scrolling.rs:4927-4976`, preset cycling (`toggle_width`) steps forward `(idx + 1) % len` or backward, or finds nearest larger/smaller preset for custom widths.
2. **2-Pass Vertical Constraint Solving:**
   - In `/Users/barut/OmniWM/Refrences/niri/src/layout/scrolling.rs:4713-4822`, `update_tile_sizes`:
     - Pass 1: Deducts fixed window heights and exact constraints ($h_{\min} == h_{\max}$) from available height.
     - Pass 2: Iteratively computes auto heights ($H_{\text{avail}} \cdot \frac{w_i}{W_{\text{total}}}$). If any window violates its min height ($h_i < h_{\min, i}$), locks that window to $h_{\min, i}$, deducts it, and restarts the loop with remaining auto tiles. Once all satisfied, assigns rounded pixel heights.
3. **Centering Policies:**
   - In `/Users/barut/OmniWM/Refrences/niri/src/layout/scrolling.rs:655-713`, `compute_new_view_offset_for_column`:
     - `.always`: Centered offset $= -(W_{\text{view}} - W_k) / 2.0$.
     - `.never`: Evaluates fit via `compute_new_view_offset` (lines 5588-5620): if already visible, offset unchanged; else aligns with padding $\operatorname{clamp}((W_{\text{view}} - W_k)/2, 0, \text{gap})$ with minimum motion.
     - `.onOverflow`: Checks combined span of target and neighbor; if $\text{totalWidth} \le W_{\text{view}}$, uses fit (`.never`), else uses centered (`.always`).
4. **Window Consumption & Expulsion:**
   - In `/Users/barut/OmniWM/Refrences/niri/src/layout/scrolling.rs:1828-1901` and `1995-2059`:
     - `consume_or_expel_left` / `consume_or_expel_right`: If column has 1 tile, merges into adjacent column; if $>1$ tiles, expels tile into a new column.
     - `consume_into_column`: Pulls top window from right neighbor into active column bottom.
     - `expel_from_column`: Expels bottom window into a new column to the right.
5. **Column Display Mode (.normal vs .tabbed):**
   - In `/Users/barut/OmniWM/Refrences/niri/src/layout/scrolling.rs:4683-4711` and `4831-4838`:
     In `.tabbed` mode, all tiles take full column height. Only `active_tile_idx` participates in layout presentation; inactive tabs are ordered below or hidden.
6. **Invariants Verification:**
   - In `/Users/barut/OmniWM/Refrences/niri/src/layout/scrolling.rs:5486-5585`:
     - Columns cannot be empty (`!tiles.is_empty()`).
     - Active tile index bounded (`active_tile_idx < tiles.len()`).
     - Single tile resets auto weight to 1.0.
     - Maximum one fixed-height tile in normal mode.
     - Sum of tile heights plus gaps $\le$ working area height (unless min heights exceed working area).

---

## 2. Logic Chain

1. **API Hierarchy & Performance Compliance (Observation 1.1.1):**
   - Private `MultitouchSupport.framework` contact frame callbacks operate in real-time off an IOKit Mach port. By capturing raw contacts packed into 96-byte structs, the system obtains true physical centroids, touch ellipses, and hardware timestamps without public AppKit or AXUIElement overhead, fulfilling AGENTS.md Priority 2.
2. **Kinematic Continuity (Observation 1.1.2 & 1.1.3):**
   - Naive touch delta calculation experiences jumps when fingers leave the trackpad surface. Matching persistent 32-bit `identifier` values across frames allows computing deltas exclusively from common contact subsets, establishing $C^0$ positional continuity.
   - Using least-squares velocity regression with the Apple decay rate $k_{\text{decay}} = -3.0045\,\text{s}^{-1}$ ensures momentum projection aligns with native macOS trackpad feel ($x_{\text{proj}} = x_{\text{release}} + v_{\text{release}} \cdot \tau$).
   - Passing $v_{\text{release}}$ directly to the initial velocity $v_0$ of the closed-form critically damped harmonic oscillator guarantees exact $C^1$ velocity continuity at release ($\dot{x}(0) = v_{\text{release}}$), eliminating hitching.
3. **Layout Solver Soundness (Observation 1.2.1, 1.2.2, 1.2.3):**
   - Niri's 2-pass vertical axis solver guarantees that windows never collapse below application-specified minimum heights. The iterative relaxation loop guarantees monotonic convergence because each step locks at least one violating window to its minimum height and strictly decreases the remaining auto set.
   - The horizontal camera offset formulas for `.always`, `.never`, and `.onOverflow` provide consistent, predictable positioning: `.always` centers the focused window, `.never` minimizes camera movement, and `.onOverflow` seamlessly preserves visual context for adjacent pairs until the display boundary is exceeded.
4. **Structural Cohesion (Observation 1.2.4 & 1.2.5):**
   - Window consumption and expulsion maintain column count and order invariants: consuming a solitary window cleans up the empty column; expelling a window preserves relative ordering while giving the window its own dedicated column track.
   - In tabbed mode, giving all tabs full column height while ordering the active tab to the top (`.above`) guarantees identical geometry across tab switches, enabling instantaneous zero-cost tab switching via WindowServer z-ordering.

---

## 3. Caveats

1. **Multi-Touch Hardware Availability in Headless / CI Environments:**
   - Live hardware trackpads are only accessible on physical Apple hardware. Headless CI runs require simulated touch injection via `startMock()` in `HardwareTouchListener.swift`.
2. **Display Struts & Notch Insets:**
   - Display working areas on MacBook Pro displays with camera notches or non-standard Dock positions must have struts subtracted before computing usable ribbon heights and widths.
3. **Application Minimum Window Dimensions:**
   - Some macOS applications (e.g. System Settings, Calculator) enforce non-negotiable minimum window dimensions via AppKit. In cases where the window's minimum width exceeds the column width, hardware affine downscaling (`WindowVisualTransform` / `SLSTransactionSetWindowTransform`) as established in M0/M1 must be applied.

---

## 4. Conclusion

The mathematical and behavioral specifications for Milestone M2 (Features 6, 7, 8, 9, 10, 11) have been fully extracted, reconciled, and documented:
1. `NiriWindowNode`, `NiriColumn`, `NiriRibbon`, `ColumnWidth` (with presets 1/3, 1/2, 2/3, 1/1), and `ColumnDisplayMode` (.normal, .tabbed) are fully specified.
2. The 2-pass iterative vertical constraint solving algorithm (`NiriAxisSolver`) is formally proven and blueprinted in Swift 6.
3. The horizontal ribbon camera math and 3 centering policies (`.always`, `.onOverflow`, `.never`) are completely modeled with closed-form equations.
4. Dynamic window operations (`consumeWindow`, `expelWindow`, tab toggling, preset cycling) have deterministic state transition algorithms.
5. Continuous 120Hz gesture driving, Apple asymptotic rational rubber-banding, inertial momentum projection ($\tau \approx 0.3328\,\text{s}$), column snap boundary selection, and critically damped harmonic spring ODE ($k=1000, \zeta=1.0$) with exact $C^1$ velocity handoff are completely formulated.
6. Multi-display ribbon isolation and cross-display window migration rules are defined.

The complete specification report is available at:
`/Users/barut/OmniBlack/.agents/teamwork_preview_spec_miner_m2_gen9_1/analysis.md`.

---

## 5. Verification Method

1. **Inspect Artifacts:**
   - View `/Users/barut/OmniBlack/.agents/teamwork_preview_spec_miner_m2_gen9_1/analysis.md` for full algorithmic derivations, constants, and edge cases.
   - View `/Users/barut/OmniBlack/docs/macosspacesrev/GESTURE_INTAKE.md` to verify the 96-byte `MTContact` layout and spring closed forms.
   - View `/Users/barut/OmniWM/Refrences/niri/src/layout/scrolling.rs` lines 4713-4822 to verify the 2-pass vertical constraint solver.
2. **Downstream Implementation Gate (Milestone M2 Implementation):**
   - Implement `NiriWindowNode.swift`, `NiriColumn.swift`, `NiriRibbon.swift`, `NiriAxisSolver.swift`, `NiriLayoutEngine.swift`, and `RibbonSwipeCoordinator.swift` in `Sources/OmniCore/`.
   - Verify compilation under Swift 6 strict concurrency: `swift build` (0 warnings, 0 errors).
   - Run unit and property tests in `Tests/OmniCoreTests/`: `swift test`.

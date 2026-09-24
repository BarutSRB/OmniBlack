# Milestone M2 Specification & Algorithmic Models
## Niri Infinite Horizontal Scrolling Ribbon Engine & 120Hz Trackpad Ingestion
**Document Version:** 1.0.0-PROD  
**Author:** `teamwork_preview_spec_miner_m2_gen9_1`  
**Milestone:** M2 (Features 6, 7, 8, 9, 10, 11)  
**Primary Sources:**
- `/Users/barut/OmniBlack/docs/macosspacesrev/GESTURE_INTAKE.md`
- `/Users/barut/OmniBlack/docs/macosspacesrev/SPACES_TRANSITION_APIS.md`
- `/Users/barut/OmniWM/Refrences/niri` (`src/layout/scrolling.rs`, `src/layout/workspace.rs`, `src/layout/tile.rs`, `src/animation/spring.rs`, `src/input/swipe_tracker.rs`, `niri-config/src/layout.rs`)
- `/Users/barut/OmniBlack/PROJECT.md` & `AGENTS.md`

---

## 1. Executive Summary & Architectural Overview

Milestone M2 transitions OmniBlack from a single-screen BSP/Dwindle compositor to a dual-mode compositor supporting Niri's infinite horizontal scrolling column ribbon. In this model:
- Virtual workspaces are organized as **infinite horizontal ribbons** of variable-width columns.
- Each column contains one or more window tiles arranged vertically (either tiled in normal mode or stacked in tabbed mode).
- Horizontal navigation across the ribbon is continuous, 1:1 displacement-driven, and supports 120Hz ProMotion gesture driving via private `MultitouchSupport.framework` contact frames.
- When gestures release, inertial momentum projects target travel under viscous friction ($k_{\text{decay}} = 1000 \ln(0.997) \approx -3.0045\,\text{s}^{-1}$), snapping to discrete column boundary positions using a critically damped harmonic oscillator spring ($k = 1000.0, \zeta = 1.0$) with exact $C^1$ velocity continuity at lift-off.
- All window coordinate mutations, transforms, and layer ordering are committed atomically via `SLSTransaction` batches without public Accessibility (`AXUIElement`) calls.

---

## 2. Exhaustive Feature Specifications

### 2.1 Feature 6: Niri Data Models (`ColumnWidth`, `ColumnDisplayMode`, `NiriWindowNode`, `NiriColumn`, `NiriRibbon`)

#### Model 1: `ColumnWidth`
Defines the horizontal dimension of a column.
```swift
public enum ColumnWidth: Sendable, Hashable, Equatable, Codable {
    /// Proportion of the usable display working area width in range (0.0, 1.0].
    case proportion(CGFloat)
    /// Fixed width in logical points, clamped to [1.0, 100000.0].
    case fixed(CGFloat)

    /// Standard preset widths
    public static let presetOneThird: ColumnWidth   = .proportion(1.0 / 3.0)
    public static let presetOneHalf: ColumnWidth    = .proportion(0.5)
    public static let presetTwoThirds: ColumnWidth  = .proportion(2.0 / 3.0)
    public static let presetFull: ColumnWidth       = .proportion(1.0)
    
    public static let defaultPresets: [ColumnWidth] = [
        .presetOneThird,
        .presetOneHalf,
        .presetTwoThirds,
        .presetFull
    ]
}
```

#### Model 2: `ColumnDisplayMode`
Controls internal vertical arrangement of windows inside a column.
```swift
public enum ColumnDisplayMode: String, Sendable, Hashable, Equatable, Codable {
    /// Windows are vertically tiled with gaps between them according to the 2-pass axis solver.
    case normal
    /// Windows share the full column bounds as tabs. Exactly one tab is active/visible,
    /// with inactive tabs ordered below or hidden.
    case tabbed
}
```

#### Model 3: `NiriWindowNode`
Encapsulates an individual window's layout identity, sizing mode, and geometric constraints.
```swift
public enum WindowHeightMode: Sendable, Hashable, Equatable, Codable {
    case auto(weight: CGFloat)
    case fixed(CGFloat)
}

public struct NiriWindowConstraints: Sendable, Hashable, Equatable, Codable {
    public var minHeight: CGFloat
    public var maxHeight: CGFloat
    public var minWidth: CGFloat
    public var maxWidth: CGFloat
    
    public init(
        minHeight: CGFloat = 1.0,
        maxHeight: CGFloat = .infinity,
        minWidth: CGFloat = 1.0,
        maxWidth: CGFloat = .infinity
    ) {
        self.minHeight = max(1.0, minHeight)
        self.maxHeight = max(self.minHeight, maxHeight)
        self.minWidth = max(1.0, minWidth)
        self.maxWidth = max(self.minWidth, maxWidth)
    }
}

public final class NiriWindowNode: @unchecked Sendable, Identifiable {
    public let id: UInt32 // WindowID (CGSWindowID)
    public var heightMode: WindowHeightMode
    public var constraints: NiriWindowConstraints
    public var currentFrame: CGRect
    public var isFullscreen: Bool
    
    public init(
        id: UInt32,
        heightMode: WindowHeightMode = .auto(weight: 1.0),
        constraints: NiriWindowConstraints = NiriWindowConstraints(),
        currentFrame: CGRect = .zero,
        isFullscreen: Bool = false
    ) {
        self.id = id
        self.heightMode = heightMode
        self.constraints = constraints
        self.currentFrame = currentFrame
        self.isFullscreen = isFullscreen
    }
}
```

#### Model 4: `NiriColumn`
Represents a single vertical strip in the ribbon containing one or more window nodes.
```swift
public final class NiriColumn: @unchecked Sendable, Identifiable {
    public let id: UUID
    public var displayMode: ColumnDisplayMode
    public var width: ColumnWidth
    public var presetWidthIndex: Int?
    public var windows: [NiriWindowNode]
    public var activeTileIndex: Int
    
    public var activeWindow: NiriWindowNode? {
        guard !windows.isEmpty, activeTileIndex < windows.count else { return nil }
        return windows[activeTileIndex]
    }
    
    public init(
        id: UUID = UUID(),
        displayMode: ColumnDisplayMode = .normal,
        width: ColumnWidth = .proportion(0.5),
        presetWidthIndex: Int? = 1,
        windows: [NiriWindowNode] = [],
        activeTileIndex: Int = 0
    ) {
        self.id = id
        self.displayMode = displayMode
        self.width = width
        self.presetWidthIndex = presetWidthIndex
        self.windows = windows
        self.activeTileIndex = activeTileIndex
    }
}
```

#### Model 5: `NiriRibbon`
Represents the infinite horizontal track of columns for a specific workspace.
```swift
public enum CenterFocusedColumn: String, Sendable, Hashable, Equatable, Codable {
    case always
    case onOverflow
    case never
}

public final class NiriRibbon: @unchecked Sendable {
    public let workspaceID: UInt64
    public var columns: [NiriColumn]
    public var activeColumnIndex: Int
    public var viewOffset: Double // Camera X offset relative to active column
    public var centerMode: CenterFocusedColumn
    
    public var activeColumn: NiriColumn? {
        guard !columns.isEmpty, activeColumnIndex < columns.count else { return nil }
        return columns[activeColumnIndex]
    }
    
    public init(
        workspaceID: UInt64,
        columns: [NiriColumn] = [],
        activeColumnIndex: Int = 0,
        viewOffset: Double = 0.0,
        centerMode: CenterFocusedColumn = .onOverflow
    ) {
        self.workspaceID = workspaceID
        self.columns = columns
        self.activeColumnIndex = activeColumnIndex
        self.viewOffset = viewOffset
        self.centerMode = centerMode
    }
}
```

---

### 2.2 Feature 7: Niri 2-Pass Vertical Constraint Solver (`NiriAxisSolver`)

#### Mathematical Problem Statement
Given:
- A column of width $W_{\text{col}}$ and available height $H_{\text{working}}$.
- Vertical gap $\text{gap} \ge 0$.
- $N$ windows in the column ($N \ge 1$).
- Each window $i \in \{0, \dots, N-1\}$ has:
  - Height mode: $\text{Fixed}(h_i)$ or $\text{Auto}(w_i)$ with weight $w_i > 0$.
  - Minimum height bound: $h_{\min, i} \ge 1.0$.
  - Maximum height bound: $h_{\max, i} \ge h_{\min, i}$.

Total available height for window tiles after reserving inter-window gaps is:
$$H_{\text{avail}} = H_{\text{working}} - (N - 1) \cdot \text{gap}$$

#### Tabbed Mode Rule
If `column.displayMode == .tabbed`:
- Each window occupies the **entire available height**:
  $$h_i = H_{\text{working}} \quad \forall i \in \{0, \dots, N-1\}$$
- Only the active tab `windows[activeTileIndex]` has visual origin at top ($y = 0$). Inactive tabs are positioned behind (`.below`) or unmapped.

#### Normal Tiling 2-Pass Relaxation Algorithm
1. **Pass 1: Fixed Height Reservation & Exact Constraints**
   - For any window where $h_{\min, i} == h_{\max, i}$, coerce its mode to $\text{Fixed}(h_{\min, i})$.
   - For all windows with $\text{Fixed}(h_i)$:
     - Clamp to bounds: $h_i^* = \operatorname{clamp}(h_i, h_{\min, i}, h_{\max, i})$.
     - Deduct from pool: $H_{\text{avail}} \leftarrow H_{\text{avail}} - h_i^*$.
     - Mark window $i$ as resolved.
   - Let $\mathcal{A} = \{ i \mid \text{window } i \text{ is } \text{Auto} \}$ be the set of unresolved auto windows.
   - If $\mathcal{A} = \emptyset$, check total height and proceed to layout assignment.

2. **Pass 2: Iterative Proportional Relaxation with Min-Height Saturation**
   - Loop while $\mathcal{A} \neq \emptyset$:
     a. Compute total active weight:
        $$W_{\text{total}} = \sum_{i \in \mathcal{A}} w_i$$
     b. Check each candidate $i \in \mathcal{A}$:
        $$h_i^{\text{ideal}} = H_{\text{avail}} \cdot \frac{w_i}{W_{\text{total}}}$$
     c. Find the candidate that violates its minimum height:
        $$\mathcal{V} = \{ i \in \mathcal{A} \mid h_i^{\text{ideal}} < h_{\min, i} \}$$
     d. If $\mathcal{V} \neq \emptyset$:
        - Select candidate $k \in \mathcal{V}$.
        - Saturate candidate $k$: $h_k^* = h_{\min, k}$.
        - Deduct from pool: $H_{\text{avail}} \leftarrow H_{\text{avail}} - h_k^*$.
        - Remove $k$ from $\mathcal{A}$: $\mathcal{A} \leftarrow \mathcal{A} \setminus \{k\}$.
        - **Restart iteration** with remaining $\mathcal{A}$ (dedicating height to $k$ reduces available height for remaining tiles, requiring redistribution).
     e. If $\mathcal{V} == \emptyset$:
        - All minimum bounds are satisfied!
        - Commit heights:
          $$h_i^* = \operatorname{round}\left(H_{\text{avail}} \cdot \frac{w_i}{W_{\text{total}}}\right) \quad \forall i \in \mathcal{A}$$
        - Ensure $h_i^* \ge 1.0$.
        - Set $\mathcal{A} = \emptyset$. Break loop.

3. **Pixel Rounding & Coordinate Alignment**
   - Assign vertical origins:
     $$y_0 = \text{workingArea.origin.y}$$
     $$y_i = y_{i-1} + h_{i-1}^* + \text{gap}$$
   - For each window $i$, frame is:
     $$\text{frame}_i = \operatorname{CGRect}(x: X_{\text{col}}, y: y_i, \text{width}: W_{\text{col}}, \text{height}: h_i^*)$$

---

### 2.3 Feature 8: Horizontal Ribbon Geometry & Centering Policies (`NiriLayoutEngine`)

#### World Coordinate System
Along the ribbon:
- $X_0 = 0.0$
- $X_i = X_{i-1} + W_{i-1} + \text{gap}$
- Total ribbon width $W_{\text{ribbon}} = X_{N-1} + W_{N-1}$.

#### Viewport Transformation
Let:
- $X_{\text{camera}} = X_{\text{active}} + \text{viewOffset}$ be the world camera position.
- $W_{\text{view}}$ be the display working area width.
- $X_{\text{screen}}(i) = X_i - X_{\text{camera}} + \text{workingArea.origin.x}$ be the screen-space X coordinate of column $i$.

#### Centering Policies (`CenterFocusedColumn`)
When focus changes to column $k$ (with width $W_k$ and world coordinate $X_k$):

##### Policy 1: `.always`
The active column is always centered horizontally within the working area:
- If $W_k \ge W_{\text{view}}$: Left-align (fallback to fit) $\implies \text{viewOffset} = 0.0$.
- Else:
  $$\text{viewOffset}_{\text{centered}} = -\frac{W_{\text{view}} - W_k}{2.0}$$
  such that $X_{\text{screen}}(k) = \text{workingArea.origin.x} + \frac{W_{\text{view}} - W_k}{2.0}$.

##### Policy 2: `.never`
The camera moves the minimal possible distance to keep column $k$ fully visible on screen with padding:
$$\text{padding} = \operatorname{clamp}\left(\frac{W_{\text{view}} - W_k}{2.0}, 0.0, \text{gap}\right)$$
- If column $k$ is already fully visible ($X_{\text{screen}}(k) \ge \text{padding}$ and $X_{\text{screen}}(k) + W_k \le W_{\text{view}} - \text{padding}$):
  $$\text{viewOffset}_{\text{new}} = \text{viewOffset}_{\text{current}} + (X_{\text{prev}} - X_k)$$
  (i.e. world camera remains stationary).
- Else:
  $$\text{dist}_{\text{left}} = |X_k - \text{padding} - X_{\text{camera}}|$$
  $$\text{dist}_{\text{right}} = |(X_k + W_k + \text{padding}) - (X_{\text{camera}} + W_{\text{view}})|$$
  - If $\text{dist}_{\text{left}} \le \text{dist}_{\text{right}}$:
    $$\text{viewOffset}_{\text{new}} = -\text{padding}$$
  - Else:
    $$\text{viewOffset}_{\text{new}} = -(W_{\text{view}} - \text{padding} - W_k)$$

##### Policy 3: `.onOverflow` (Default)
Determines whether the newly focused column and its previous neighbor fit simultaneously:
- Let $s$ be the previous active column index.
- If $s == k$ or $s$ is nil: evaluate as `.never`.
- Let $\text{neighbor} = (s < k) ? (k - 1) : (k + 1)$.
- Compute combined bounding width of $k$ and $\text{neighbor}$:
  $$\text{totalWidth} = |X_k - X_{\text{neighbor}}| + W_{\max(k, \text{neighbor})} + 2 \cdot \text{gap}$$
- If $\text{totalWidth} \le W_{\text{view}}$:
  Columns fit on screen together $\implies$ evaluate using `.never` (fit).
- Else:
  Columns overflow screen $\implies$ evaluate using `.always` (centered).

---

### 2.4 Feature 9: Dynamic Column Operations

#### Operation 1: Dynamic Preset Width Cycling (`switchPresetWidth`)
Presets: $P = [1/3, 1/2, 2/3, 1/1]$.
- Forward (`forward == true`):
  - If current column has a preset index $i \in [0, |P|-1]$:
    $$i_{\text{next}} = (i + 1) \pmod{|P|}$$
  - If column has a custom width $W_{\text{cur}}$:
    $$i_{\text{next}} = \min \{ j \mid P_j \cdot W_{\text{view}} > W_{\text{cur}} + 1.0 \} \quad (\text{defaults to } 0)$$
- Backward (`forward == false`):
  - If current column has a preset index $i$:
    $$i_{\text{prev}} = (i + |P| - 1) \pmod{|P|}$$
  - If column has a custom width:
    $$i_{\text{prev}} = \max \{ j \mid P_j \cdot W_{\text{view}} < W_{\text{cur}} - 1.0 \} \quad (\text{defaults to } |P|-1)$$
- Apply: `col.width = P[i_next]`, `col.presetWidthIndex = i_next`, re-solve layout.

#### Operation 2: Window Consumption (`consumeWindow`)
Direction: Left or Right.
- **Case A: Single-Window Column (Merge into Neighbor)**
  - If `sourceCol.windows.count == 1`:
    - Let `targetColIndex = (direction == .left) ? (sourceIndex - 1) : (sourceIndex + 1)`.
    - If `targetColIndex` is out of bounds, no-op.
    - Remove the single window from `sourceCol`.
    - Append window to `columns[targetColIndex].windows`.
    - Remove `sourceCol` from ribbon.
    - Focus follows the moved window into `targetColIndex`.
- **Case B: Multi-Window Column (`consume_window_into_column`)**
  - Consumes top window (`windows[0]`) from `sourceIndex = activeColumnIndex + 1` into `activeColumn` at bottom (`windows.append`).
  - If right neighbor becomes empty, delete that column.

#### Operation 3: Window Expulsion (`expelWindow`)
- Precondition: `currentColumn.windows.count > 1`. (If count == 1, no-op).
- Remove target window $w$ (the active window or bottom window) from `currentColumn`.
- Create a new column $C_{\text{new}}$ containing $w$ with default width (e.g. $1/2$).
- Insert $C_{\text{new}}$ into ribbon at:
  - If direction is Right: `activeColumnIndex + 1`.
  - If direction is Left: `activeColumnIndex`.
- Focus follows $w$ in $C_{\text{new}}$.

#### Operation 4: Column Tab Mode Toggling (`toggleTabbedMode`)
- If `displayMode == .normal`:
  - Switch to `.tabbed`.
  - Active window remains `windows[activeTileIndex]`.
  - Re-solve: all windows receive full column height; active tab ordered front (`.above`), others ordered behind (`.below`) or hidden.
- If `displayMode == .tabbed`:
  - Switch to `.normal`.
  - Re-solve: 2-pass solver distributes vertical heights among all windows; all windows made visible.

---

### 2.5 Feature 10: 120Hz Trackpad Gesture Intake & `RibbonSwipeCoordinator`

#### Physical & Mathematical Parameters
Derived from `GESTURE_INTAKE.md` and Niri's `swipe_tracker.rs`:

| Parameter | Symbol | Value | Unit | Definition |
|---|---|---|---|---|
| **Contact Struct Stride** | — | `96` (`0x60`) | Bytes | Exact memory size of `MTContact` |
| **Gating Hysteresis** | $H$ | `10.0` | Points | Minimum travel to leave `.possible` |
| **Angular Gate** | $\theta_{\max}$ | `30.0` | Degrees | $|\Delta x| \ge 1.732 \cdot |\Delta y|$ |
| **Cluster Separation Limit** | $D_{\text{sep}}$ | `150.0` | Points | Max inter-finger distance for cohesion |
| **Point Count Timeout** | $T_{\text{pt}}$ | `0.25` | Seconds | Grace period to count initial touches |
| **Rubber-Band Elasticity** | $c$ | `0.55` | Scalar | Apple resistance coefficient |
| **Rubber-Band Ceiling** | $d$ | $0.30 \times W_{\text{view}}$ | Points | Asymptotic overscroll limit |
| **Decay Rate** | $k_{\text{decay}}$ | `-3.0045` | $\text{s}^{-1}$ | $1000 \cdot \ln(0.997)$ viscous friction |
| **Momentum Time Constant** | $\tau$ | `0.3328` | Seconds | $\tau = 1 / \|k_{\text{decay}}\|$ |
| **Fast Flick Threshold** | $v_{\text{flick}}$ | `400.0` | $\text{pt/s}$ | Velocity override for column snapping |
| **Spring Mass** | $m$ | `1.0` | kg | Virtual oscillator mass |
| **Spring Stiffness** | $k$ | `1000.0` | $\text{N/m}$ | Restoring spring constant |
| **Damping Ratio** | $\zeta$ | `1.0` | Ratio | Critical damping ($\beta = \omega_0 = \sqrt{k} \approx 31.6228\,\text{s}^{-1}$) |
| **Settlement Epsilon** | $\epsilon$ | $10^{-4}$ | Progress/pt | Sub-pixel convergence bound |
| **Nominal Settle Duration** | $T_{\text{settle}}$ | `0.291` | Seconds | $-\ln(\epsilon) / \beta \approx 291\,\text{ms}$ |
| **Hard Settle Cutoff** | $T_{\max}$ | `0.375` | Seconds | Analytical upper bound for convergence |

#### 1:1 Continuous Displacement Tracking
During interactive tracking (fingers on trackpad):
$$\text{viewOffset}(t) = \text{viewOffset}_0 + \Delta x(t)$$
Subject to rubber-banding if the ribbon reaches terminal bounds.

#### Apple Rational Asymptotic Rubber-Banding
When displaced past ribbon left boundary ($x_{\text{overscroll}} < 0$) or right boundary ($x_{\text{overscroll}} > 0$):
$$f(x) = \frac{x \cdot d \cdot c}{d + c \cdot x}$$
Where $x = |x_{\text{overscroll}}|$.
- $f(0) = 0$ ($C^0$ continuity)
- $f'(0) = c = 0.55$ ($C^1$ initial resistance)
- $f''(x) = -\frac{2 c^2 d^2}{(d + c x)^3} < 0$ (strictly concave diminishing returns)
- $\lim_{x \to \infty} f(x) = d = 0.30 \times W_{\text{view}}$ (firm asymptotic ceiling)

#### Inverse Rubber-Band Transformation (Catch & Drag Interruption)
If a new gesture touches down while spring is returning from rubber-band overscroll $y$:
$$x = f^{-1}(y) = \frac{y \cdot d}{c \cdot (d - y)}$$

#### Inertial Momentum Projection
At lift-off:
$$x_{\text{proj}} = X_{\text{camera}}(t_{\text{release}}) + v_{\text{release}} \cdot \tau$$
Where $\tau = \frac{1}{3.0045} \approx 0.3328\,\text{s}$.

#### Column Snapping Selection
Compute snapping points $\{ S_j \}$ across all columns:
- If centered: $S_j = X_j - \frac{W_{\text{view}} - W_j}{2.0} - X_{\text{strut}}$
- If fit: $S_j^{\text{left}} = X_j - \text{padding}$, $S_j^{\text{right}} = X_j + W_j + \text{padding} - W_{\text{view}}$
Select snapping point $S^*$ minimizing $|S_j - x_{\text{proj}}|$:
$$S^* = \arg\min_{S_j} |S_j - x_{\text{proj}}|$$
Set destination column $k^* = \text{col}(S^*)$.

#### Critically Damped Harmonic Oscillator Closed Form
With initial conditions:
- $y_0 = X_{\text{camera}}(t_{\text{release}}) - S^*$
- $v_0 = v_{\text{release}}$
- $\beta = \omega_0 = \sqrt{1000.0} \approx 31.6227766\,\text{s}^{-1}$
- $A = v_0 + \beta y_0$

At any elapsed time $t \ge 0$:
$$x(t) = S^* + e^{-\beta t} (y_0 + A t)$$
$$\dot{x}(t) = e^{-\beta t} (A - \beta (y_0 + A t))$$

**Proof of $C^1$ Velocity Continuity:**
$$\dot{x}(0) = e^0 (A - \beta y_0) = (v_0 + \beta y_0) - \beta y_0 = v_0 = v_{\text{release}}$$
Velocity is identically continuous across the release handoff point without a single frame of hitch or acceleration spike.

#### Settle Detection
The spring is declared settled and terminated when:
$$(|x(t) - S^*| < 10^{-4} \text{ and } |\dot{x}(t)| < 0.01) \quad \text{or} \quad t \ge 0.375\,\text{s}$$
Upon settle, camera is clamped to exact $S^*$, `activeColumnIndex = k^*`, and transaction committed.

---

### 2.6 Feature 11: Multi-Display Ribbon Coordination & Window Migration

#### Multi-Display Tiling Architecture
- Each active `CGDirectDisplayID` manages its own independent `NiriRibbon`.
- Usable bounds per display:
  $$\text{usableBounds} = \operatorname{CGRectInset}(\text{displayBounds}, \text{struts})$$
  Accounting for Menu Bar ($24\text{--}37\,\text{pt}$), Dock ($0\text{--}80\,\text{pt}$), and gaps.
- Each display tracks its own independent active column and viewport camera offset.

#### Cross-Display Window Migration
When moving a window $w$ from Display $A$ to Display $B$:
1. Remove $w$ from Display $A$'s ribbon.
2. Re-solve Display $A$'s axis solver and ribbon bounds.
3. Migrate window space/display in WindowServer via private SPI (`SLSMoveWindowWithGroup` / `SLSAddWindowToWindowMovementGroup`).
4. Insert $w$ into Display $B$'s ribbon adjacent to active column or at ribbon tail.
5. Apply Display $B$'s scale and working bounds:
   - Proportional column widths adapt automatically to Display $B$'s width ($W = \text{prop} \times W_{B}$).
   - Fixed heights/widths clamped to Display $B$'s maximum dimensions.
6. Re-solve Display $B$'s axis solver.
7. Atomically commit both displays' updated geometries in a single `SLSTransaction`.

---

## 3. Algorithmic Models & Swift 6 Implementation Blueprints

### 3.1 `RibbonSwipeCoordinator` Protocol & State Machine

```swift
public enum RibbonSwipeState: Sendable, Equatable {
    case idle
    case tracking(startOffset: Double, currentOffset: Double, velocity: Double)
    case settling(startOffset: Double, targetOffset: Double, initialVelocity: Double, elapsed: Double)
}

public final class RibbonSwipeCoordinator: @unchecked Sendable {
    private let lock = NSLock()
    
    // Physics constants
    private let k: Double = 1000.0
    private let m: Double = 1.0
    private let zeta: Double = 1.0
    private let beta: Double = 31.622776601683793 // sqrt(1000.0)
    private let tau: Double = 0.33283 // 1 / 3.0045
    private let rubberBandCoefficient: Double = 0.55
    
    public private(set) var state: RibbonSwipeState = .idle
    public private(set) var currentOffset: Double = 0.0
    
    public init() {}
    
    public func gestureBegan(initialOffset: Double) {
        lock.lock()
        defer { lock.unlock() }
        currentOffset = initialOffset
        state = .tracking(startOffset: initialOffset, currentOffset: initialOffset, velocity: 0.0)
    }
    
    public func gestureChanged(deltaX: Double, velocityX: Double) {
        lock.lock()
        defer { lock.unlock() }
        guard case .tracking(let start, _, _) = state else { return }
        currentOffset += deltaX
        state = .tracking(startOffset: start, currentOffset: currentOffset, velocity: velocityX)
    }
    
    public func gestureEnded(releaseVelocityX: Double, snappingPoints: [Double]) {
        lock.lock()
        defer { lock.unlock() }
        guard case .tracking(_, let cur, _) = state else { return }
        
        let projected = cur + releaseVelocityX * tau
        let target = snappingPoints.min(by: { abs($0 - projected) < abs($1 - projected) }) ?? cur
        
        state = .settling(startOffset: cur, targetOffset: target, initialVelocity: releaseVelocityX, elapsed: 0.0)
    }
    
    public func step(dt: Double) -> (offset: Double, isSettled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        
        guard case .settling(let x0, let target, let v0, let elapsed) = state else {
            return (currentOffset, true)
        }
        
        let newElapsed = elapsed + dt
        let y0 = x0 - target
        let A = v0 + beta * y0
        let expFactor = exp(-beta * newElapsed)
        
        let y = expFactor * (y0 + A * newElapsed)
        let v = expFactor * (A - beta * (y0 + A * newElapsed))
        let pos = target + y
        currentOffset = pos
        
        let settled = (abs(y) < 1e-4 && abs(v) < 0.01) || newElapsed >= 0.375
        if settled {
            currentOffset = target
            state = .idle
            return (target, true)
        } else {
            state = .settling(startOffset: x0, targetOffset: target, initialVelocity: v0, elapsed: newElapsed)
            return (pos, false)
        }
    }
}
```

### 3.2 `NiriAxisSolver` 2-Pass Implementation

```swift
public struct NiriAxisSolver {
    public static func solveColumn(
        windows: [NiriWindowNode],
        columnWidth: CGFloat,
        columnX: CGFloat,
        workingArea: CGRect,
        gaps: CGFloat,
        isTabbed: Bool
    ) -> [UInt32: CGRect] {
        guard !windows.isEmpty else { return [:] }
        
        var results: [UInt32: CGRect] = [:]
        
        if isTabbed {
            // Tabbed mode: all tabs occupy full height
            let fullRect = CGRect(x: columnX, y: workingArea.origin.y, width: columnWidth, height: workingArea.height)
            for window in windows {
                results[window.id] = fullRect
            }
            return results
        }
        
        let count = windows.count
        let totalGaps = gaps * CGFloat(count - 1)
        var heightLeft = max(1.0, workingArea.height - totalGaps)
        
        var heights: [CGFloat?] = Array(repeating: nil, count: count)
        var autoIndices: Set<Int> = []
        var totalAutoWeight: CGFloat = 0.0
        
        // Pass 1: Deduct fixed windows & exact constraints
        for (i, win) in windows.enumerated() {
            if win.constraints.minHeight == win.constraints.maxHeight {
                let h = win.constraints.minHeight
                heights[i] = h
                heightLeft -= h
            } else if case .fixed(let fixedH) = win.heightMode {
                let clamped = min(win.constraints.maxHeight, max(win.constraints.minHeight, fixedH))
                heights[i] = clamped
                heightLeft -= clamped
            } else if case .auto(let weight) = win.heightMode {
                autoIndices.insert(i)
                totalAutoWeight += max(0.001, weight)
            }
        }
        
        // Pass 2: Iterative relaxation for auto windows
        var relaxed = false
        while !relaxed && !autoIndices.isEmpty {
            relaxed = true
            for i in autoIndices {
                guard case .auto(let weight) = windows[i].heightMode else { continue }
                let ideal = max(1.0, heightLeft * (weight / totalAutoWeight))
                if ideal < windows[i].constraints.minHeight {
                    let clamped = windows[i].constraints.minHeight
                    heights[i] = clamped
                    heightLeft -= clamped
                    totalAutoWeight -= weight
                    autoIndices.remove(i)
                    relaxed = false
                    break // Restart loop with remaining auto tiles
                }
            }
        }
        
        // Distribute remaining height
        if !autoIndices.isEmpty && totalAutoWeight > 0 {
            for i in autoIndices {
                guard case .auto(let weight) = windows[i].heightMode else { continue }
                let h = max(1.0, (heightLeft * (weight / totalAutoWeight)).rounded())
                heights[i] = h
            }
        }
        
        // Assign coordinates
        var curY = workingArea.origin.y
        for (i, win) in windows.enumerated() {
            let h = heights[i] ?? 100.0
            results[win.id] = CGRect(x: columnX, y: curY, width: columnWidth, height: h)
            curY += h + gaps
        }
        
        return results
    }
}
```

---

## 4. Features Discovered

| # | Category | Feature | Description | Inputs | Outputs | Error Behavior | Discovered Via |
|---|----------|---------|-------------|--------|---------|----------------|----------------|
| 1 | Layout | `ColumnWidth` Presets | 4 discrete proportion presets (1/3, 1/2, 2/3, 1/1) and fixed points | Preset index or points | Solved column width | Clamped to `[1.0, 100000.0]` | `niri/src/layout/scrolling.rs:262` |
| 2 | Layout | Dynamic Preset Width Cycling | Cycles column width forward/backward through presets or finds nearest greater/lesser preset | `forward: Bool` | Updated `ColumnWidth` & layout re-solve | Wraps around modulo preset count | `niri/src/layout/scrolling.rs:4927` |
| 3 | Layout | 2-Pass Vertical Constraint Solver | Distributes available height under min/max constraints and weights | Window nodes, available height, gaps | Exact window bounding rects | Min height floor guarantees $\ge 1.0$ | `niri/src/layout/scrolling.rs:4746` |
| 4 | Layout | Centering Policy `.always` | Forces active column to be centered on screen | Active column index | View offset centered | Fallback to fit if column wider than view | `niri/src/layout/scrolling.rs:606` |
| 5 | Layout | Centering Policy `.never` | Minimal camera motion to ensure active column is visible with padding | Active column index | View offset fit | Unchanged if already visible | `niri/src/layout/scrolling.rs:5588` |
| 6 | Layout | Centering Policy `.onOverflow` | Evaluates if neighbor and active column fit together; if yes, fit; if no, center | Prev & current active columns | View offset | Fallback to fit on single column | `niri/src/layout/scrolling.rs:669` |
| 7 | Layout | Column Tabbed Display Mode | Active tab takes full column height; inactive tabs ordered behind | `activeTileIndex` | Layer stack & geometry | Tab index clamped to `[0, count-1]` | `niri/src/layout/scrolling.rs:4683` |
| 8 | Dynamic | Window Consumption (`consumeWindow`) | Consumes single window column into neighbor or consumes neighbor's top window | Direction (Left/Right) | Merged column | No-op at ribbon boundaries | `niri/src/layout/scrolling.rs:1828` |
| 9 | Dynamic | Window Expulsion (`expelWindow`) | Expels a window from a multi-window column into a newly created adjacent column | Target window | New column inserted | No-op if column has only 1 window | `niri/src/layout/scrolling.rs:1869` |
| 10 | Kinematics | 120Hz Contact Centroid Tracking | Computes centroid across 3-4 fingers with persistent identifier matching | 96-byte `MTContact` array | Cluster centroid $\mathbf{C}(t)$ | Discard palm touches (minorAxis > 25) | `GESTURE_INTAKE.md §2.3` |
| 11 | Kinematics | Dropout Re-Centering | Prevents jump when finger lifts by matching common identifier subset | Contact list $t$ and $t-\Delta t$ | $\Delta \mathbf{C}_{\text{common}}(t)$ | Guarantees $C^0$ continuity across liftoff | `GESTURE_INTAKE.md §2.4` |
| 12 | Kinematics | Exponential Velocity Regression | Sliding window (120ms) weighted least-squares regression | History ring buffer | Instantaneous velocity vector | Fallback to 2-point delta if $<3$ samples | `GESTURE_INTAKE.md §4.2` |
| 13 | Kinematics | Rational Asymptotic Rubber-Banding | Attenuates overscroll beyond ribbon ends via $f(x) = \frac{x d c}{d + c x}$ | Overshoot displacement $x$ | Resisted displacement $y$ | Clamped to $d = 0.30 \times W_{\text{view}}$ | `GESTURE_INTAKE.md §5.2` |
| 14 | Kinematics | Inverse Rubber-Banding | Inverts resisted progress to raw displacement for interactive catch-and-drag | Resisted displacement $y$ | Physical touch displacement $x$ | Guard against asymptote division by 0 | `GESTURE_INTAKE.md §5.4` |
| 15 | Kinematics | Inertial Momentum Decay | Decelerates swipe under viscous friction ($k_{\text{decay}} = -3.0045\,\text{s}^{-1}$) | $v_{\text{release}}$ | $x_{\text{proj}} = x_{\text{rel}} + v_{\text{rel}} \cdot \tau$ | Negligible below noise threshold | `GESTURE_INTAKE.md §4.4`, `niri/src/input/swipe_tracker.rs:71` |
| 16 | Kinematics | Snapping Point Selection | Computes discrete alignment points along ribbon for nearest projected stop | $x_{\text{proj}}$, column geometry | Target snap point $S^*$ & column | Bounded within first & last column | `niri/src/layout/scrolling.rs:3248` |
| 17 | Kinematics | Critically Damped Spring Settlement | Closed-form ODE ($k=1000, m=1, \zeta=1.0$) evaluated per display link frame | Elapsed time $t$, initial $y_0, v_0$ | Instantaneous position & velocity | Settle at $|y| < 10^{-4}$ or $t \ge 375\,\text{ms}$ | `GESTURE_INTAKE.md §7.2`, `niri/src/animation/spring.rs:160` |
| 18 | Kinematics | $C^1$ Velocity Handoff | Springs initialize with exact instantaneous gesture release velocity ($v_0 = v_{\text{rel}}$) | $v_{\text{rel}}$ | Harmonic initial velocity $v_0$ | Zero acceleration spike at release | `GESTURE_INTAKE.md §7.5` |
| 19 | MultiDisplay| Per-Display Ribbon Registry | Tracks independent ribbons, usable tiling bounds, and camera offsets per monitor | Display ID | `NiriRibbon` instance | Auto-initializes on display plug | `niri/src/layout/monitor.rs:50` |
| 20 | MultiDisplay| Cross-Display Window Migration | Migrates window node across display ribbons with geometry scaling | Window ID, Target Display | Updated ribbons on both displays | Bounds clamped to target display | `niri/src/layout/monitor.rs:150` |

---

## 5. Edge Cases

| # | Feature | Input / Condition | Observed & Documented Behavior |
|---|---------|-------------------|--------------------------------|
| 1 | `NiriAxisSolver` | Single window in column | Window height resets weight to 1.0 and occupies 100% of working area height. |
| 2 | `NiriAxisSolver` | Window minimum heights exceed total available height | Sum of min heights $> H_{\text{avail}}$. Windows are allocated their min heights, expanding beyond working area without collapsing or panicking. |
| 3 | `NiriAxisSolver` | Degenerate zero or negative available height | Clamped to minimum positive height (1.0 pt), preventing zero or negative window frames. |
| 4 | `NiriAxisSolver` | Exact fixed constraint ($h_{\min} == h_{\max}$) | Window is treated as `Fixed(minHeight)` regardless of specified auto weight. |
| 5 | Centering Policy | Column width greater than viewport width ($W_k \ge W_{\text{view}}$) | `.always` and `.onOverflow` fall back to left-alignment (`viewOffset = 0.0`) so the left content is visible rather than clipped offscreen. |
| 6 | Centering Policy | Single column on ribbon | `is_centering_focused_column` forces single column to be centered on screen even if mode is `.never`. |
| 7 | Preset Cycling | Column is full-width or maximized | `preset_width_idx` is cleared (`None`); cycling begins from current pixel width. |
| 8 | Window Consumption | Attempt to consume leftmost column to the left ($i = 0$) | No adjacent column exists; operation returns immediately with zero mutations. |
| 9 | Window Consumption | Attempt to consume rightmost column to the right ($i = N-1$) | No adjacent column exists; operation returns immediately with zero mutations. |
| 10 | Window Expulsion | Column contains only 1 window | Window cannot be expelled into a new column; operation is a no-op. |
| 11 | Tabbed Mode | Window creation in tabbed column | Newly created window is added to tabs; existing active tab remains visible, new tab is stacked behind. |
| 12 | Gesture Intake | One finger in 3-finger cluster lifts off edge | Identifier matching identifies 2 remaining fingers; computes centroid delta solely from common subset, preventing artificial $\sim 20\,\text{pt}$ teleportation jump. |
| 13 | Gesture Intake | User drags past ribbon boundary | Enters rational asymptotic rubber-band regime; resistance increases continuously ($f''(x) < 0$), asymptotically stopping at $0.30 \times W_{\text{view}}$. |
| 14 | Gesture Intake | User taps during spring settlement ("Catch & Drag") | Evaluates $f^{-1}(y)$ to map visual resisted displacement back to physical touch domain, resuming continuous drag without visual jump. |
| 15 | Gesture Release | Directional flick with $v_{\text{release}} \ge 400\,\text{pt/s}$ and $p \ge 0.10$ | Velocity override commits transition to adjacent column even if physical position is far from midpoint. |
| 16 | Gesture Release | Abrupt direction reversal within 60ms of liftoff | Velocity is attenuated by 80% to suppress accidental flick in reverse direction. |
| 17 | Multi-Display | Window moved to display with smaller resolution | Window geometry is re-evaluated by target display's axis solver; clamped to target display's usable height. |

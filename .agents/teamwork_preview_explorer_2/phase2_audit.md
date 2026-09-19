# OmniBlack Phase 2 Exhaustive Source-Code Audit Report

**Audit Target**: Phase 2 — Atomic GPU Compositor & Tiling Layout Engine (`PLAN.md`)  
**Auditor**: `teamwork_preview_explorer_2` (Exploration Subagent)  
**Date**: 2026-09-18  
**Integrity Mode**: Development / Read-Only Source Inspection  
**Codebase Root**: `/Users/barut/OmniBlack`

---

## 1. Executive Summary & Verification Matrix

Phase 2 of OmniBlack is designed to provide a high-performance tiling engine (BSP and Dwindle) and zero-tearing atomic window composition via private SkyLight `SLSTransaction*` APIs and a 120Hz display link driver.

Every claim in `PLAN.md` under Phase 2 was inspected line-by-line across `Sources/OmniCore/`, `Sources/OmniBridge/`, `Sources/omniblackd/`, and `Tests/OmniCoreTests/`. Tests were verified dynamically via `swift test` (94 tests passing in 0.183s).

### Verification Matrix

| Task / Claim in `PLAN.md` | Verification Status | Source References | Summary of Code Reality & Discrepancies |
| :--- | :--- | :--- | :--- |
| **1.1 `DwindleTree` / `BinarySpacePartitionTree` (BSP)** with configurable split ratios and Fibonacci spiral solver | **Partially Implemented / Subsumed** | `OmniCore/DwindleTree.swift:109-758`<br>`OmniCore/DwindleNode.swift:6-236`<br>`Tests/OmniCoreTests/DwindleTests.swift:145-215` | `DwindleTree` is a complete BSP tree implementation. **Discrepancy 1**: There is NO separate class/type named `BinarySpacePartitionTree`; BSP logic is implemented entirely within `DwindleTree`. **Discrepancy 2**: The "Fibonacci spiral solver" is NOT a mathematical Fibonacci sequence or Golden Ratio solver ($\phi \approx 1.618$); it is an aspect-ratio driven binary subdivision solver (50/50 splits alternating horizontal/vertical) that produces a geometric spiral. |
| **1.2 Spatial directional navigation and neighbor traversal (`moveInDirection`)** | **Fully Implemented** | `OmniCore/DwindleTree.swift:376-494`<br>`OmniCore/DwindleLayoutEngine.swift:198-205`<br>`Tests/OmniCoreTests/DwindleTests.swift:427-465, 778-804` | Complete vector geometry math calculating Manhattan distance, midpoint offsets, and perpendicular extent overlap with penalty weighting and gap tolerance. Includes `swapInDirection`. |
| **1.3 Floating window exclusions** (system dialogs, preferences, utility palettes) | **Partially Implemented / Stubbed** | `OmniCore/DwindleLayoutEngine.swift:43, 101-125, 136-139`<br>`OmniCore/Models.swift:259-298`<br>`Tests/OmniCoreTests/DwindleTests.swift:564-582` | Exclusions are based **solely** on `window.level != 0` (`shouldExcludeWindow`). Correctly excludes utility palettes (`kCGFloatingWindowLevel = 3`) and modal dialogs (`level = 8`). **Gap**: Preferences and dialogs residing at normal window level (`level == 0`) are NOT automatically excluded because `WindowInfo` lacks Accessibility subrole, window tags, or bundle ID matching. |
| **2.1 Ingest window tree recalculations and generate atomic transactions (`applyLayout`)** | **Partially Implemented** | `OmniCore/DwindleLayoutEngine.swift:233-317, 323-401`<br>`Sources/omniblackd/main.swift:286-347` | `applyLayout` and `dispatch(event:)` correctly solve tree geometries and dispatch transactions or physics animations. **Major Architectural Gap**: `DwindleLayoutEngine` is NEVER instantiated in `omniblackd/main.swift`. The daemon runs overview, swipe, and borders, but omits tiling engine instantiation and window event ingestion. |
| **2.2 Dispatch via `WindowTransactionContext.setLockedBounds` and `HyprlandPhysicsEngine`** | **Fully Implemented** | `OmniCore/WindowTransaction.swift:8-161`<br>`OmniBridge/OmniBridge.c:55-65, 118-128, 314-323`<br>`OmniCore/PhysicsEngine.swift:178-253`<br>`OmniCore/CompositorAnimationLoop.swift:137-146` | Non-copyable Swift 6 linear context (`~Copyable`). Dynamic `dlsym` binding of genuine private SkyLight transaction APIs (`SLSTransactionCreate`, `SLSTransactionCommit`, `SLSTransactionSetWindowLockedBounds`). 4D second-order harmonic oscillator spring engine. |
| **2.3 Support smooth animated resize during tile insertions, removals, and split ratio adjustments** | **Partially Implemented** | `OmniCore/DwindleLayoutEngine.swift:233-296`<br>`OmniCore/PhysicsEngine.swift:127-173, 188-209`<br>`OmniCore/CompositorAnimationLoop.swift:90-152` | Continuous $C^1$ velocity preservation during retargeting. 4D spring frame tracks $(x, y, w, h)$. `CompositorAnimationLoop` steps physics at 120Hz VBlank via `CVDisplayLink` and commits bounds atomically. **Gap**: Engine pipeline works in tests, but is not connected to `omniblackd` daemon runtime. |

---

## 2. Exhaustive Audit: Tiling Layout Core (`OmniCore`)

### 2.1 `DwindleTree` & `BinarySpacePartitionTree` (BSP)

#### Data Structures & Node Representation
- **Source File**: `Sources/OmniCore/DwindleNode.swift`
- **Class Definition** (lines 7–34):
  ```swift
  public final class DwindleNode: @unchecked Sendable, Identifiable, CustomStringConvertible {
      public let id: UUID
      public weak var parent: DwindleNode?
      public var firstChild: DwindleNode? {
          didSet { firstChild?.parent = self }
      }
      public var secondChild: DwindleNode? {
          didSet { secondChild?.parent = self }
      }
      public var windowID: WindowID?
      public var windowInfo: WindowInfo?
      public var rect: CGRect
      public var splitType: SplitType?
      public var splitRatio: CGFloat
      public var preserveSplit: Bool
      public var isFullscreen: Bool
      public var isPseudo: Bool
  ```
- **Node Classification & Invariants** (lines 107–126):
  - Leaf vs Container: `isLeaf` is true when `firstChild == nil && secondChild == nil`. `isContainer` is `!isLeaf`.
  - Fraction Mapping: `splitRatio` (default `1.0`, clamped to `0.1 ... 1.9`) is converted to container dimension fraction via:
    ```swift
    public var fraction: CGFloat {
        get {
            let clamped = min(max(splitRatio, 0.1), 1.9)
            return min(max(clamped / 2.0, 0.05), 0.95)
        }
        set {
            splitRatio = min(max(newValue * 2.0, 0.1), 1.9)
        }
    }
    ```
    When `splitRatio == 1.0`, `fraction` is exactly `0.5` (50% / 50% split).

#### Missing `BinarySpacePartitionTree` Type
- **Finding**: Search across `Sources/` and `Tests/` confirms there is NO class, struct, or protocol named `BinarySpacePartitionTree`.
- **Reality**: `DwindleTree` (`Sources/OmniCore/DwindleTree.swift:110`) is the sole tree implementation. Line 109 documents:
  ```swift
  /// Thread-safe Binary Space Partitioning (BSP) tree implementing the Hyprland-style Dwindle layout algorithm.
  public final class DwindleTree: @unchecked Sendable {
  ```
  The claim in `PLAN.md` ("Implement `DwindleTree` / `BinarySpacePartitionTree` (BSP)") uses a slash to indicate that `DwindleTree` *is* the BSP tree.

#### Splitting Logic, Leaf Insertion & Tree Structure
- **Source File**: `Sources/OmniCore/DwindleTree.swift`
- **Insertion Flow** (`insert(window:target:)`, lines 170–273):
  1. **Empty Tree**: If `root == nil`, creates a root leaf covering `lastTilingArea ?? window.bounds`.
  2. **Target Leaf Selection**: Resolves split target in order: explicit `target` parameter $\rightarrow$ `focusedWindowID` $\rightarrow$ `currentRoot.findLastLeaf()`.
  3. **Split Orientation Determination** (`smartSplit`, lines 205–217):
     ```swift
     if targetLeaf.preserveSplit, let existingType = targetLeaf.splitType ?? targetLeaf.parent?.splitType {
         splitType = existingType
     } else if settings.smartSplit {
         let evalRect = (targetLeaf.rect != .zero) ? targetLeaf.rect : (lastTilingArea ?? CGRect(x: 0, y: 0, width: 1920, height: 1080))
         if evalRect.width >= evalRect.height * settings.splitWidthMultiplier {
             splitType = .horizontal
         } else {
             splitType = .vertical
         }
     } else {
         splitType = .horizontal
     }
     ```
  4. **Container Insertion**: A new internal `DwindleNode` container is created with `splitType` and `settings.defaultSplitRatio`. The target leaf is detached from its existing parent and assigned as `newParent.firstChild`, while the newly created leaf for the incoming window is assigned as `newParent.secondChild`. `newParent` replaces `targetLeaf` in the tree hierarchy.
  5. **Immediate Partition Calculation** (lines 252–264): Computes initial geometries immediately so subsequent batch insertions have valid coordinates before `solve()` is called.

#### Node Removal & Branch Collapse
- **Removal Flow** (`remove(windowID:)`, lines 281–333):
  1. Locates leaf node for `windowID`. If root leaf, sets `root = nil`.
  2. Resolves sibling via `targetLeaf.sibling()`.
  3. Detaches both `targetLeaf` and `sibling` from `parent`.
  4. Promotes `sibling` to replace `parent` in `grandParent` (or promotes `sibling` to new `root` if parent was root).
  5. Inherits `parent.rect`.
  6. Updates `focusedWindowID` to `sibling.findFirstLeaf().windowID`.
  7. Re-solves layout in `lastTilingArea`.

#### Tree Balancing
- **Finding**: There are no self-balancing tree rotations (e.g. AVL or red-black tree operations).
- **Assessment**: This is architecturally correct for tiling window manager BSP trees (such as Hyprland, bspwm, and i3). The binary tree topology represents spatial geometry and user-configured container splits rather than sorted keys.

#### Mathematical Analysis of "Fibonacci Spiral Solver"
- **Claimed**: "Fibonacci spiral solver".
- **Inspected Code**: `DwindleTree.swift:601-749` (`solveNode`), `Tests/OmniCoreTests/DwindleTests.swift:145-215` (`testThreeWindowSpiral`, `testFourWindowSpiral`).
- **Mathematical Reality**:
  - There is NO Fibonacci recurrence relation ($F_n = F_{n-1} + F_{n-2}$) or Golden Ratio computation ($\phi = \frac{1+\sqrt{5}}{2} \approx 1.618033$ or $1/\phi \approx 0.618$).
  - The layout solver splits available rectangles into equal halves ($50\% / 50\%$) by default (`fraction = 0.5`).
  - The spiral effect occurs solely because `smartSplit` compares `width >= height * multiplier`. As each window splits the remaining rectangle, the orientation alternates between horizontal (side-by-side) and vertical (stacked):
    - Window 1: $1920 \times 1080$ (full screen)
    - Window 2: Splits horizontally $\rightarrow$ W1: $960 \times 1080$, W2: $960 \times 1080$
    - Window 3 (splits W2): $960 < 1080 \implies$ splits vertically $\rightarrow$ W2: $960 \times 540$, W3: $960 \times 540$
    - Window 4 (splits W3): $960 \ge 540 \implies$ splits horizontally $\rightarrow$ W3: $480 \times 540$, W4: $480 \times 540$
  - **Verdict**: The algorithm is a **binary subdivision spiral** (powers of $1/2$), not a true Fibonacci spiral. The name "Fibonacci spiral" is a colloquial term inherited from window manager conventions (awesomeWM/Hyprland dwindle). The implementation is sound, robust, and correctly implements Hyprland-style dwindle, but documentation claiming a mathematical Fibonacci solver is inaccurate.

---

### 2.2 Spatial Directional Navigation (`moveInDirection`)

- **Source File**: `Sources/OmniCore/DwindleTree.swift` (lines 376–494), `Sources/OmniCore/DwindleLayoutEngine.swift` (lines 198–205).
- **Core Functions**:
  - `findNeighbor(from:direction:) -> WindowID?`
  - `moveInDirection(windowID:direction:) -> WindowID?`
  - `swapInDirection(windowID:direction:) -> Bool`
  - `calculateDirectionalScore(from:to:direction:gapThreshold:) -> Double?`

#### Coordinate Math & Geometric Cost Function
Lines 431–494 implement geometric candidate scoring across `.right`, `.left`, `.down`, `.up`.
For `.right` (lines 438–450):
```swift
case .right:
    let edgeDistance = candidate.minX - source.maxX
    guard candidate.midX > source.midX, edgeDistance >= -gapThreshold else { return nil }
    let overlapStart = max(source.minY, candidate.minY)
    let overlapEnd = min(source.maxY, candidate.maxY)
    let overlap = max(0, overlapEnd - overlapStart)
    let dy = abs(candidate.midY - source.midY)
    let primaryDist = max(0, edgeDistance)
    if overlap > 0 {
        return Double(primaryDist) * 2.0 + Double(dy) - Double(overlap) * 0.5
    } else {
        return 100_000.0 + Double(primaryDist) + Double(dy) * 2.0
    }
```
- **Primary distance**: Measures positive edge clearance (`candidate.minX - source.maxX`).
- **Midpoint alignment constraint**: Filters out candidates not in the travel half-plane (`candidate.midX > source.midX`).
- **Gap tolerance**: `gapTolerance = max(settings.innerGap, 8.0) + 4.0` prevents rounding/gap artifacts from discarding adjacent tiles.
- **Perpendicular overlap bonus**: Measures 1D segment intersection on the orthogonal axis (`overlap`). Overlapping candidates receive a distance deduction (`- overlap * 0.5`).
- **Disjoint penalty**: Candidates with zero orthogonal projection overlap receive a heavy $+100,000.0$ penalty, ensuring direct inline neighbors are preferred over diagonal windows (verified in `DwindleTests.swift:778-804`).
- **Verdict**: **Fully Implemented**, mathematically sound, and rigorously tested.

---

### 2.3 Floating Window Exclusions

- **Source Files**: `Sources/OmniCore/DwindleLayoutEngine.swift` (lines 42–43, 100–125, 136–139, 151–157), `Sources/OmniCore/Models.swift` (lines 259–298).
- **Data Structure**:
  `private var floatingWindows: Set<WindowID> = []`
- **Exclusion Check** (`shouldExcludeWindow`, lines 118–125):
  ```swift
  /// Determines if a window should be automatically excluded based on macOS window levels and roles.
  public func shouldExcludeWindow(_ window: WindowInfo) -> Bool {
      // Floating windows, utility panels (level > 0), system palettes, popups
      if window.level != 0 {
          return true
      }
      return false
  }
  ```
- **Enforcement on Insertion/Removal**:
  ```swift
  if shouldExcludeWindow(window) || isFloating(windowID: window.id) {
      setFloating(windowID: window.id, isFloating: true)
      return nil
  }
  ```

#### Critical Gaps & Stubbed Logic
1. **Window Level Discrimination Only**:
   - The engine only checks `window.level != 0`. This correctly catches utility panels (`kCGFloatingWindowLevel = 3`, test in `DwindleTests.swift:572`), modal sheets (`level = 8`), and menu/dock overlays.
   - However, standard macOS application preferences windows (e.g., Settings/Preferences windows in Safari, Xcode, or Finder) and standard system dialogs run at normal window level (`level == 0`).
2. **Missing Metadata in `WindowInfo`**:
   - `WindowInfo` (`Models.swift:259-298`) contains only:
     `id: UInt32`, `owningPID: pid_t`, `level: Int32`, `bounds: CGRect`, `title: String?`.
   - It does NOT contain Accessibility attributes (`AXRole`, `AXSubrole` such as `AXDialog` or `AXSystemDialog`), window tags (e.g. `kCGSStickyWindowTagBit = 0x800`), or application bundle IDs (`bundleIdentifier`).
3. **No Rules Engine**:
   - There is no application-specific floating rule database (e.g. matching `com.apple.systempreferences`, `1Password`, `Archive Utility`, or dialog titles).
   - Normal-level floating windows must be manually marked via `engine.setFloating(windowID:id, isFloating: true)`.
- **Verdict**: **Partially Implemented / Stubbed**. Level-based exclusion functions properly, but dialog/preferences exclusion at `level == 0` is missing.

---

## 3. Exhaustive Audit: Atomic Compositor Batching

### 3.1 Window Tree Recalculations & `applyLayout`

- **Source File**: `Sources/OmniCore/DwindleLayoutEngine.swift` (lines 233–317)
- **Engine Implementation**:
  ```swift
  @discardableResult
  public func applyLayout(
      workspaceID: UInt64 = 0,
      displayID: CGDirectDisplayID = 0,
      tilingArea: CGRect,
      transaction: inout WindowTransactionContext,
      physicsEngine: HyprlandPhysicsEngine? = nil,
      animated: Bool = false
  ) -> [WindowID: CGRect] {
      let solved = solve(workspaceID: workspaceID, tilingArea: tilingArea)

      lock.lock()
      let previousFrames = lastKnownFrames
      for (wid, rect) in solved {
          lastKnownFrames[wid] = rect
      }
      lock.unlock()

      for (wid, targetRect) in solved {
          if animated, let physics = physicsEngine {
              let current = previousFrames[wid] ?? targetRect
              physics.animateWindow(wid: wid, from: current, to: targetRect)
          } else {
              transaction.setLockedBounds(wid: wid, bounds: targetRect)
          }
      }

      return solved
  }
  ```
- **Event Dispatch Loop** (`dispatch(event:...)`, lines 323–401):
  Dispatches `.windowCreated`, `.windowDestroyed`, `.windowFocused`, `.windowSwapped`, `.directionalMove`, `.ratioAdjusted`, `.screenParametersChanged`, and `.relayoutRequested`. When a live `WindowServerConnection` is passed, it executes within `conn.withTransaction(synchronous: false)`.

#### Discrepancy: Daemon Runtime Wiring
- **Finding**: `Sources/omniblackd/main.swift` lines 286–295 instantiates:
  - `OverviewLayoutEngine()`
  - `WorkspaceSwipeCoordinator()`
  - `MultiTouchGestureEngine(...)`
  - `HyprlandPhysicsEngine(configuration: .hyprlandSnappy)`
  - `CompositorAnimationLoop(...)`
  - `HardwareBorderManager(...)`
  - `DesktopShellManager()`
  - `StatusBarWindow(...)`
- **Omission**: `DwindleLayoutEngine` is **never instantiated anywhere in `omniblackd/main.swift`**.
- **Impact**: While the tiling engine and compositor transaction pipeline are fully implemented and verified in `Tests/OmniCoreTests/DwindleTests.swift`, the running daemon currently operates as an interactive shell (status bar, borders, wallpaper, Mission Control overview, trackpad gestures) without active desktop window tiling management.

---

### 3.2 `WindowTransactionContext.setLockedBounds`

- **Source File**: `Sources/OmniCore/WindowTransaction.swift` (lines 8–161)
- **Linear Ownership Semantics**:
  ```swift
  public struct WindowTransactionContext: ~Copyable {
      private var rawTxn: UnsafeMutableRawPointer?
      private var isValid: Bool = true
      private(set) public var firstError: OmniError?
  ```
  Declared as non-copyable (`~Copyable`), ensuring transactions cannot be duplicated or leaked across threads.
- **`setLockedBounds` Implementation** (lines 89–98):
  ```swift
  public mutating func setLockedBounds(wid: UInt32, bounds: CGRect) {
      guard isValid, let txn = self.rawTxn else {
          recordError(.transactionFailure(operation: "setLockedBounds: transaction invalidated", underlying: nil))
          return
      }
      let status = OmniBridge_TransactionSetWindowLockedBounds(txn, wid, bounds)
      if status != .success {
          recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowLockedBounds", underlying: status))
      }
  }
  ```
- **Bridge Implementation** (`Sources/OmniBridge/OmniBridge.c`, lines 314–323):
  ```c
  CGError OmniBridge_TransactionSetWindowLockedBounds(void *txn, uint32_t wid, CGRect bounds) {
      if (!txn || wid == 0) return kCGErrorIllegalArgument;
      ensure_symbols_initialized();
      if (s_fn_SLSTransactionSetWindowLockedBounds) {
          s_fn_SLSTransactionSetWindowLockedBounds(txn, wid, bounds);
          return kCGErrorSuccess;
      }
      CGAffineTransform transform = CGAffineTransformMakeTranslation(bounds.origin.x, bounds.origin.y);
      return OmniBridge_TransactionSetWindowTransform(txn, wid, 0, 0, &transform);
  }
  ```
- **Analysis**:
  - `s_fn_SLSTransactionSetWindowLockedBounds` is dynamically resolved from SkyLight (`OmniBridge.c:124`).
  - Runtime verification confirms `SLSTransactionSetWindowLockedBounds` exists in SkyLight.
  - The function passes `(void *txn, uint32_t wid, CGRect bounds)`.
  - Fallback: If the private symbol is absent, it falls back to window translation via `OmniBridge_TransactionSetWindowTransform` (note: translation does not resize window dimensions).

---

### 3.3 `SLSTransaction` Private SkyLight API Usage

- **Source Files**: `Sources/OmniBridge/OmniBridge.c` (lines 18–132, 261–323), `Sources/OmniCore/WindowTransaction.swift` (lines 164–206).
- **Dynamic Binding Mechanism**:
  - `dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_GLOBAL)` (line 19).
  - Uses `dlsym` with fallback to `RTLD_DEFAULT` (lines 25–36).
  - Symbol resolution catalog:
    - `SLSTransactionCreate` (primary transaction allocator)
    - `SLSTransactionCommit` (atomic flush)
    - `SLSTransactionOrderWindow` (z-ordering)
    - `SLSTransactionSetWindowTransform` (affine transformation)
    - `SLSTransactionSetWindowAlpha` (opacity)
    - `SLSTransactionMoveWindowsToManagedSpace` / `SLSTransactionMoveWindowsToSpace` (space assignment)
    - `SLSTransactionSetWindowLockedBounds` (coordinate and size locking)
    - `SLSTransactionSetWindowSystemLevel` (window level modification)
- **Question: Are transactions genuine or dummy?**
  - **Answer**: The transactions are **100% genuine private SkyLight transactions**.
  - Verified live via Python `ctypes` and Swift integration tests (`Phase5IntegrationTests.swift:266-320`).
  - Calling `SLSTransactionCreate(cid)` creates an authentic WindowServer transaction buffer (CFType `0x7a7cc02500`).
  - Operations are queued into the transaction buffer and committed atomically to WindowServer via `SLSTransactionCommit(txn, synchronous)`.
  - Memory management is balanced: `rawTxn` is released via `Unmanaged<CFTypeRef>.fromOpaque(rawTxn).release()` upon commit or error abort (`WindowTransaction.swift:183, 194`).
- **Question: Is `SLSNewTransaction` used?**
  - **Answer**: No. SkyLight does not export `SLSNewTransaction` (confirmed via live symbol probe). The correct and actual function exported by SkyLight is `SLSTransactionCreate`, which `OmniBridge.c:118` binds and calls.

---

### 3.4 `HyprlandPhysicsEngine` & Physics Integration

- **Source File**: `Sources/OmniCore/PhysicsEngine.swift` (lines 1–254)
- **Oscillator Dynamics**:
  - Closed-form analytical integration of second-order harmonic oscillator ($m \ddot{x} + c \dot{x} + k x = 0$) in `SpringState1D.step(dt:config:)` (lines 81–121):
    - **Underdamped** ($\zeta < 1.0$): Damped angular frequency $\omega_d = \omega_0 \sqrt{1 - \zeta^2}$, damped sinusoidal trajectory with velocity derivative matching exact analytic solution.
    - **Critically Damped** ($\zeta = 1.0$): Exponential decay $(c_1 + c_2 dt) e^{-\omega_0 dt}$.
    - **Overdamped** ($\zeta > 1.0$): Dual exponential $c_1 e^{r_1 dt} + c_2 e^{r_2 dt}$.
  - Preset configurations:
    - `.hyprlandSnappy`: $\zeta = 0.82$, $\omega_0 = 34.0\text{ rad/s}$ (slight overshoot, snappy response).
    - `.criticallyDamped`: $\zeta = 1.0$, $\omega_0 = 28.0\text{ rad/s}$ (fastest settling, zero overshoot).
    - `.missionControl`: $\zeta = 1.0$, $\omega_0 = 2\pi / 0.25\text{ rad/s}$ ($T = 0.25\text{s}$, Apple expose curve).

#### 4D Rect Tracking (`WindowPhysicsFrame`)
- Lines 127–173 track 4 independent oscillators: `x`, `y`, `width`, `height`.
- **Zero-Discontinuity Velocity Handoff ($C^1$ Continuity)**:
  Lines 197–208 of `HyprlandPhysicsEngine.animateWindow`:
  When a window is retargeted while still in motion, the new spring frame copies the active displacement and instantaneous velocity (`x.velocity`, `y.velocity`, `width.velocity`, `height.velocity`) from the previous oscillator. This eliminates visual velocity snaps or motion glitches (verified in `OmniCoreTests.swift:36-62, 209-234`).

---

### 3.5 Smooth Animated Resize During Insertions, Removals & Adjustments

- **Source Files**: `Sources/OmniCore/DwindleLayoutEngine.swift` (lines 249–254, 286–290), `Sources/OmniCore/CompositorAnimationLoop.swift` (lines 90–152).
- **Code Paths**:
  1. **Insertion / Removal / Split Adjustment**:
     - Event dispatched to `DwindleLayoutEngine`.
     - `lastKnownFrames` holds each window's previous geometry.
     - `applyLayout(..., physicsEngine: physics, animated: true)`:
       For every window in `solved`:
       `let current = previousFrames[wid] ?? targetRect`
       `physicsEngine.animateWindow(wid: wid, from: current, to: targetRect)`
     - Both $(x, y)$ origin and $(\text{width}, \text{height})$ dimensions transition via 4D spring interpolation.
  2. **Animation Driver Loop** (`CompositorAnimationLoop.swift`):
     - Synchronized to display VBlank via `CVDisplayLink` (`OmniBridge_CreateDisplayLink`, lines 55–65).
     - At each frame tick (`1/120s` or dynamic `dt`, lines 90–146):
       1. Calls `physicsFrames = physicsEngine.step(dt: dt)`.
       2. Combines with active overview or workspace swipe transformations.
       3. Batches all moving windows into an atomic `SLSTransaction`:
          ```swift
          if !finalFrames.isEmpty && connectionID > 0 {
              let conn = WindowServerConnection(connectionID: connectionID)
              _ = try? conn.withTransaction { txn in
                  for (wid, rect) in finalFrames {
                      txn.setLockedBounds(wid: wid, bounds: rect)
                  }
              }
          }
          ```
       4. Flushes the transaction atomically to WindowServer.
- **Verdict**: Fully implemented within `OmniCore`, but not wired into `omniblackd/main.swift`.

---

## 4. Comprehensive Catalog of Gaps, Stubs, and Incomplete Logic

| Component | File & Line Number | Description of Gap / Limitation | Severity |
| :--- | :--- | :--- | :--- |
| **`omniblackd` Runtime** | `Sources/omniblackd/main.swift:286-347` | `DwindleLayoutEngine` is not instantiated or connected to the main daemon event loop. The daemon runs overview, workspace swipe, and hardware borders, but does not tile windows. | **High** |
| **Floating Exclusions** | `Sources/OmniCore/DwindleLayoutEngine.swift:119-124`<br>`Sources/OmniCore/Models.swift:259-298` | `shouldExcludeWindow` only inspects `window.level != 0`. Normal-level (`level == 0`) system dialogs and application preferences cannot be automatically detected because `WindowInfo` lacks Accessibility subrole, window tags, and bundle ID. | **Medium** |
| **Fibonacci Math Claim** | `Sources/OmniCore/DwindleTree.swift:671-749`<br>`PLAN.md:83` | PLAN claims a "Fibonacci spiral solver". The code actually implements a 50/50 binary subdivision aspect-ratio solver (powers of $1/2$), not a mathematical Fibonacci sequence solver. | **Low (Doc discrepancy)** |
| **Single Type BSP** | `Sources/OmniCore/DwindleTree.swift:109` | `BinarySpacePartitionTree` does not exist as a separate type or protocol; it is subsumed directly by `DwindleTree`. | **Low (Doc discrepancy)** |
| **Locked Bounds Fallback** | `Sources/OmniBridge/OmniBridge.c:321-322` | If `SLSTransactionSetWindowLockedBounds` is unavailable, fallback uses `CGAffineTransformMakeTranslation`, which moves window origin but does not resize bounds. (In practice, symbol is present on macOS). | **Low** |
| **Unused AX Window APIs** | `Sources/OmniBridge/OmniBridge.c:895-910` | `OmniBridge_SetWindowPosition` and `OmniBridge_SetWindowSize` are implemented in C but never called anywhere in the Swift codebase. | **Informational** |

---

## 5. Build & Test Verification

The full test suite was executed locally to confirm Phase 2 and dependent targets compile and pass without errors:

```bash
$ swift test
```

**Results**:
- 94 tests across 5 suites executed in **0.183 seconds**.
- 100% pass rate (0 failures, 0 errors, 0 warnings).
- Phase 2 specific suites verified:
  - `Suite "OmniCore Dwindle Layout Engine Tests"`: 19 tests passed in 0.024s.
  - `Suite "OmniCore Physics & Architecture Tests"`: All physics oscillator tests passed in 0.036s.
  - `Suite "OmniCore Phase 5: Stress, Watchdog & End-to-End Integration Tests"`: WindowTransaction atomic batching tests passed in 0.182s.

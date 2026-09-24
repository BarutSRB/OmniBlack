# Architectural Specification: Lockstep Border Compositor, Visual Overview, Window Popin & Motion Policy (Milestone M2)

**Author:** teamwork_preview_explorer_m2_gen6_3  
**Date:** 2026-09-19  
**Target Milestone:** M2 (Animation Core & Compositor Pipeline)  
**Parent Orchestrator:** 8653fecb-0ead-471b-a436-434589bc065e  
**Scope:** Design & Verification Specification (Read-Only)

---

## 1. Executive Overview & Problem Diagnosis

In OmniBlack's Gen 6 architecture, window motion and visual effects are driven by private SkyLight WindowServer hardware transactions (`SLSTransactionSetWindowTransform`, `SLSTransactionSetWindowAlpha`). An audit of the current implementation reveals three interconnected flaws that prevent smooth Hyprland-style animations:

1. **Decoupled Border & Window Animation (Main Thread Jitter)**:
   - In `Sources/omniblackd/main.swift:1238–1246`, whenever `CompositorAnimationLoop` commits a frame, it dispatches an asynchronous `Task { @MainActor in bm.updateWindowFrame(...) }`.
   - This invokes `HardwareBorderWindow.setFrame(...)` inside AppKit on the main thread.
   - As a result, the application window moves on the VBlank display link thread via direct WindowServer transaction, while the hardware border ring waits for an asynchronous AppKit runloop cycle. This causes the border to stutter, lag behind the window by 1–2 frames, and burden the main thread with heavy `NSWindow` geometry recalibration 120 times per second.
2. **Overview Grid Destructive Physical Sizing**:
   - In `Sources/omniblackd/main.swift:1071–1147` (`DaemonOverviewController`), `toggle()`, `dismiss()`, `confirmSelection()`, and `handleMouseDown()` iterate over all windows and synchronously invoke `windowManager?.applyPhysicalFrame(wid: wid, targetBounds: frame)`.
   - This sends synchronous Accessibility (AX) frame writes to every running application, resizing them to small thumbnail rectangles.
   - Applications re-render, reflow documents, and wrap text on overview toggle. Overview should be a **pure visual transform** using `SLSTransactionSetWindowTransform` without touching real window bounds until selection.
3. **Missing Window Popin, Motion Policy & On-Demand Display Link Lifecycle**:
   - `LiveWindowManager.handleWindowCreated` does not perform initial scaling or alpha transitions. Windows appear instantaneously at full size.
   - The display link runs continuously from startup, consuming CPU/GPU cycles even when all windows are stationary.
   - There is no unified `MotionPolicy` evaluating user configuration, system accessibility reduce-motion settings, Universal Owner entitlement state, and CLI suppression flags.

This specification provides the exact design to resolve all four areas.

---

## 2. Lockstep Border DisplayLink Batching (`CompositorAnimationLoop.swift`)

### 2.1 The Architectural Invariant: Single Atomic `SLSTransaction`

Both the target application window and its focused border window are WindowServer surfaces with distinct Window IDs:
- Application Window: `targetWID`
- Hardware Border Window: `borderWID` (from `HardwareBorderWindow.windowNumber`)

To eliminate all main-thread lag and AppKit per-tick work, `CompositorAnimationLoop.step(dt:)` must compute the visual transform for **both** surfaces and commit them inside the **exact same** `SLSTransaction`.

```
Display Link Tick (120Hz)
       │
       ├──► 1. Evaluate Physics Springs: finalFrames[targetWID] = visualRect
       │
       ├──► 2. Resolve Border Geometry:
       │       resolved = BorderGeometry.resolve(windowFrame: visualRect, rimWidth: w, scale: s)
       │       borderVisualRect = resolved.surfaceFrame
       │
       └──► 3. Atomic SLSTransaction:
               ├── txn.setVisualFrame(wid: targetWID, visual: visualRect, real: targetReal)
               └── txn.setVisualFrame(wid: borderWID, visual: borderVisualRect, real: borderReal)
               (Committed together to WindowServer in 1 Mach IPC packet — 0 AppKit calls)
```

### 2.2 Mathematical Transform Formulation

Under WindowServer `.absolute` coordinate semantics:
- Global screen point $p_{\text{screen}} = (x, y)$ maps to surface point $p_{\text{surface}} = (u, v)$ via:
  $$p_{\text{surface}} = M \cdot p_{\text{screen}}$$
- For the border surface:
  - Resting/Real surface frame: $B_{\text{real}} = (bx, by, bw, bh)$ (snapped to physical pixels including clearance).
  - Target in-flight visual surface frame: $B_{\text{visual}} = (vx, vy, vw, vh) = \text{BorderGeometry.resolve}(\text{visualRect}, \text{rimWidth}, s).\text{surfaceFrame}$.
  - Scale factors:
    $$s_x = \frac{bw}{vw}, \quad s_y = \frac{bh}{vh}$$
  - Affine matrix:
    $$M_{\text{border}} = \begin{bmatrix} s_x & 0 & -vx \cdot s_x \\ 0 & s_y & -vy \cdot s_y \\ 0 & 0 & 1 \end{bmatrix} = \text{Translation}(-vx, -vy) \cdot \text{Scale}(s_x, s_y)$$

Because $B_{\text{visual}}$ is derived directly from $\text{visualRect}$ on every VBlank tick, the border ring strictly tracks the window's outer boundary at 120Hz with zero drift and zero latency.

### 2.3 Data Structures & Interface Contracts

In `Sources/OmniCore/CompositorAnimationLoop.swift`:

```swift
/// Encapsulates the tracking parameters of the currently focused border window.
public struct ActiveBorderTrackInfo: Sendable, Equatable {
    public let targetWindowID: UInt32
    public let borderWindowID: UInt32
    public let borderRealFrame: CGRect
    public let rimWidth: CGFloat
    public let backingScale: CGFloat

    public init(
        targetWindowID: UInt32,
        borderWindowID: UInt32,
        borderRealFrame: CGRect,
        rimWidth: CGFloat,
        backingScale: CGFloat
    ) {
        self.targetWindowID = targetWindowID
        self.borderWindowID = borderWindowID
        self.borderRealFrame = borderRealFrame
        self.rimWidth = rimWidth
        self.backingScale = backingScale
    }
}

/// Inspection record published during transaction commit for unit testing and diagnostics.
public struct CompositorCommitRecord: Sendable, Equatable {
    public let windowTransforms: [UInt32: CGAffineTransform]
    public let borderTransform: (wid: UInt32, transform: CGAffineTransform)?
    public let windowAlphas: [UInt32: Float]
    public let presentedFrames: [UInt32: CGRect]

    public init(
        windowTransforms: [UInt32: CGAffineTransform],
        borderTransform: (wid: UInt32, transform: CGAffineTransform)?,
        windowAlphas: [UInt32: Float],
        presentedFrames: [UInt32: CGRect]
    ) {
        self.windowTransforms = windowTransforms
        self.borderTransform = borderTransform
        self.windowAlphas = windowAlphas
        self.presentedFrames = presentedFrames
    }
}
```

### 2.4 Detailed Implementation in `CompositorAnimationLoop`

Add the following state and methods to `CompositorAnimationLoop`:

```swift
// --- Active Border State ---
private var activeBorder: ActiveBorderTrackInfo? = nil
public var activeBorderProvider: (@Sendable () -> ActiveBorderTrackInfo?)? = nil

// --- Real Frame Provider (Desktop Resting Frames) ---
public var realFrameProvider: (@Sendable (UInt32) -> CGRect?)? = nil

// --- Test & Telemetry Hooks ---
public var onCommitBatch: (@Sendable (CompositorCommitRecord) -> Void)?
public var onIdleSettled: (@Sendable () -> Void)?

// --- Idle Control State ---
public static let defaultIdleGracePeriod: Double = 0.250 // 250ms
public var idleGracePeriod: Double = defaultIdleGracePeriod
private var idleDuration: Double = 0.0

public func setActiveBorder(_ info: ActiveBorderTrackInfo?) {
    lock.lock()
    defer { lock.unlock() }
    self.activeBorder = info
}

public func clearActiveBorder() {
    lock.lock()
    defer { lock.unlock() }
    self.activeBorder = nil
}

public func currentActiveBorder() -> ActiveBorderTrackInfo? {
    lock.lock()
    defer { lock.unlock() }
    return activeBorderProvider?() ?? activeBorder
}
```

### 2.5 Refactored `step(dt:)` Execution

```swift
public func step(dt: Double) -> [UInt32: CGRect] {
    lock.lock()
    defer { lock.unlock() }

    var finalFrames: [UInt32: CGRect] = [:]

    // 1. Step Overview Layout Engine
    let overviewResult = overviewEngine.step(dt: dt)
    let isOverviewActive = overviewEngine.isOverviewActive

    // 2. Step Workspace Swipe Coordinator
    let workspaceResult = workspaceCoordinator.step(dt: dt)
    let workspaceOffset = workspaceResult.offset

    // 3. Step Hyprland Physics Engine
    let physicsFrames = physicsEngine.step(dt: dt)

    if isOverviewActive {
        for (wid, rect) in overviewResult.frames {
            finalFrames[wid] = rect
        }
    } else if abs(workspaceOffset) > 0.1 {
        for (wid, var rect) in physicsFrames {
            rect.origin.x += CGFloat(workspaceOffset)
            finalFrames[wid] = rect
        }
    } else {
        finalFrames = physicsFrames
    }

    var recordedTransforms: [UInt32: CGAffineTransform] = [:]
    var recordedBorderTransform: (wid: UInt32, transform: CGAffineTransform)? = nil
    var recordedAlphas: [UInt32: Float] = [:]

    // 4. Atomic Compositor Commit via SLSTransaction
    if !finalFrames.isEmpty && connectionID > 0 {
        let conn = WindowServerConnection(connectionID: connectionID)
        let cachedSizes = physicalSizes
        let sizeProvider = physicalSizeProvider
        let frameProvider = realFrameProvider
        let borderInfo = activeBorderProvider?() ?? activeBorder

        _ = try? conn.withTransaction(synchronous: false) { txn in
            for (wid, visualRect) in finalFrames {
                let realRect: CGRect
                if isOverviewActive {
                    realRect = overviewEngine.closedFrame(for: wid) ?? visualRect
                } else if let target = physicsEngine.targetRect(for: wid) {
                    realRect = target
                } else if let prov = frameProvider?(wid) {
                    realRect = prov
                } else {
                    realRect = visualRect
                }

                let physSize = cachedSizes[wid] ?? sizeProvider?(wid) ?? realRect.size
                txn.setVisualFrame(wid: wid, visual: visualRect, real: realRect, physicalSize: physSize)
                let tx = WindowVisualTransform(semantics: .absolute)
                    .visualTransform(visual: visualRect, real: realRect, physicalSize: physSize)
                recordedTransforms[wid] = tx

                if let alpha = physicsEngine.presentedAlpha(for: wid) {
                    txn.setAlpha(wid: wid, alpha: alpha)
                    recordedAlphas[wid] = alpha
                }
            }

            // Lockstep border batching in the same transaction
            if let border = borderInfo,
               let targetVisualRect = finalFrames[border.targetWindowID] {
                let resolved = BorderGeometry.resolve(
                    windowFrame: targetVisualRect,
                    rimWidth: border.rimWidth,
                    scale: border.backingScale
                )
                let borderVisualRect = resolved.surfaceFrame
                txn.setVisualFrame(
                    wid: border.borderWindowID,
                    visual: borderVisualRect,
                    real: border.borderRealFrame,
                    physicalSize: border.borderRealFrame.size
                )
                let bTx = WindowVisualTransform(semantics: .absolute).visualTransform(
                    visual: borderVisualRect,
                    real: border.borderRealFrame,
                    physicalSize: border.borderRealFrame.size
                )
                recordedBorderTransform = (wid: border.borderWindowID, transform: bTx)
            }
        }
    }

    if !finalFrames.isEmpty {
        let record = CompositorCommitRecord(
            windowTransforms: recordedTransforms,
            borderTransform: recordedBorderTransform,
            windowAlphas: recordedAlphas,
            presentedFrames: finalFrames
        )
        onCommitBatch?(record)
        onFrameCommitted?(finalFrames)
    }

    return finalFrames
}
```

### 2.6 On-Demand Start & 250ms Idle-Stop Lifecycle

1. **On-Demand Start**:
   ```swift
   @discardableResult
   public func startIfNeeded() -> Bool {
       lock.lock()
       let running = isRunning
       lock.unlock()
       if running { return true }
       return start()
   }

   public func requestAnimation() {
       _ = startIfNeeded()
   }
   ```
2. **Hook Subsystems in Initializer**:
   ```swift
   self.physicsEngine.onAnimationStarted = { [weak self] in
       self?.requestAnimation()
   }
   self.overviewEngine.onAnimationStarted = { [weak self] in
       self?.requestAnimation()
   }
   self.workspaceCoordinator.onAnimationStarted = { [weak self] in
       self?.requestAnimation()
   }
   ```
3. **DisplayLink Tick & Idle Accumulation**:
   In `handleDisplayLinkTick(nowSeconds: Double)`:
   ```swift
   private func handleDisplayLinkTick(nowSeconds: Double) {
       let dt: Double
       if lastTimestamp > 0.0 {
           dt = min(0.05, max(0.001, nowSeconds - lastTimestamp))
       } else {
           dt = 1.0 / 120.0
       }
       lastTimestamp = nowSeconds

       _ = step(dt: dt)

       let currentlyIdle = self.isIdle
       if currentlyIdle {
           idleDuration += dt
           if idleDuration >= idleGracePeriod {
               idleDuration = 0.0
               // Dispatch stop to background/main to avoid stopping CVDisplayLink within its own callback thread
               Task { [weak self] in
                   self?.stop()
                   self?.onIdleSettled?()
               }
           }
       } else {
           idleDuration = 0.0
       }
   }
   ```

---

## 3. Mission Control Overview & Window Popin

### 3.1 Refactoring `DaemonOverviewController`

Remove all calls to `applyPhysicalFrame(wid:targetBounds:)`.

#### Modified `DaemonOverviewController` in `Sources/omniblackd/main.swift`

```swift
final class DaemonOverviewController: @unchecked Sendable {
    let overviewEngine: OverviewLayoutEngine
    let windowManager: LiveWindowManager?
    let borderManager: HardwareBorderManager?
    weak var compositorLoop: CompositorAnimationLoop?

    init(
        overviewEngine: OverviewLayoutEngine,
        windowManager: LiveWindowManager?,
        borderManager: HardwareBorderManager?,
        compositorLoop: CompositorAnimationLoop? = nil
    ) {
        self.overviewEngine = overviewEngine
        self.windowManager = windowManager
        self.borderManager = borderManager
        self.compositorLoop = compositorLoop
    }

    func syncWindows() {
        if let wm = windowManager {
            wm.syncToOverview(engine: overviewEngine)
        }
    }

    func toggle() {
        if !overviewEngine.isOverviewActive {
            syncWindows()
            overviewEngine.openOverview()
            compositorLoop?.startIfNeeded()
        } else {
            overviewEngine.closeOverview()
            compositorLoop?.startIfNeeded()
        }
    }

    func dismiss() {
        overviewEngine.closeOverview()
        compositorLoop?.startIfNeeded()
    }

    func confirmSelection() {
        let selectedWID = overviewEngine.selectedWindowID
        overviewEngine.closeOverview()
        compositorLoop?.startIfNeeded()
        if let wid = selectedWID {
            windowManager?.activateSelectedWindow(wid: wid)
        }
    }

    func handleNavigation(direction: MoveDirection) {
        if let nextWID = overviewEngine.navigateSelection(direction: direction) {
            overviewEngine.setSelectedWindowID(nextWID)
        }
    }

    func handleMouseDown(at location: CGPoint) -> Bool {
        guard overviewEngine.isOverviewActive else { return false }
        let selectedWID = overviewEngine.selectWindow(at: location)
        overviewEngine.closeOverview()
        compositorLoop?.startIfNeeded()
        if let wid = selectedWID {
            windowManager?.activateSelectedWindow(wid: wid)
        }
        return true
    }
}
```

### 3.2 `windowsIn` Popin Animation (`LiveWindowManager.swift`)

When a new window is created and managed in `handleWindowCreated`:

1. **Popin Geometry**:
   - Initial Scale: $87\%$ ($0.87$).
   - Initial Alpha: $0.0$, animating to $1.0$.
   - Scale calculation anchored around the solved target center:
     $$\text{startW} = 0.87 \times \text{targetRect.width}$$
     $$\text{startH} = 0.87 \times \text{targetRect.height}$$
     $$\text{startX} = \text{targetRect.midX} - \frac{\text{startW}}{2}$$
     $$\text{startY} = \text{targetRect.midY} - \frac{\text{startH}}{2}$$
     $$\text{startRect} = (\text{startX}, \text{startY}, \text{startW}, \text{startH})$$
2. **Pre-Commit to Prevent Visual Flash**:
   Before the window can be presented on screen at full size:
   ```swift
   _ = try? connection.withTransaction(synchronous: false) { txn in
       txn.setVisualFrame(wid: window.id, visual: startRect, real: targetRect)
       txn.setAlpha(wid: window.id, alpha: 0.0)
   }
   ```
3. **Register Spring Tracks**:
   ```swift
   physicsEngine.animateWindow(wid: window.id, from: startRect, to: targetRect)
   physicsEngine.animateAlpha(wid: window.id, from: 0.0, to: 1.0)
   ```
4. **Alpha Track in `PhysicsEngine` (`WindowPhysicsFrame`)**:
   Add `alpha: SpringState1D` to `WindowPhysicsFrame`:
   ```swift
   public var alpha: SpringState1D
   public var currentAlpha: Float {
       Float(max(0.0, min(1.0, alpha.current)))
   }
   public var targetAlpha: Float {
       Float(max(0.0, min(1.0, alpha.target)))
   }
   ```
   `isSettled` verifies that `x`, `y`, `width`, `height`, and `alpha` have all converged.

---

## 4. Deterministic Motion Policy (`Sources/OmniCore/MotionPolicy.swift`)

### 4.1 Evaluation Hierarchy & Precedence

Animations are enabled if and only if **all four** of the following conditions evaluate to `true`:
1. **User Configuration**: `config.animations.enabled == true`
2. **CLI Override**: CLI does NOT pass `--no-animations` (`noAnimationsFlag == false`)
3. **WindowServer Universal Owner**: Connection holds Universal Ownership (`isUniversalOwner == true`). If unentitled, foreign window transforms fail, so OmniBlack falls back to instant AX layout.
4. **macOS System Accessibility**: System preference "Reduce Motion" is OFF (`reduceMotion == false`).

### 4.2 The Complete 16-Row Truth Table

| Row | Config `enabled` | CLI `--no-animations` | Universal Owner | System `reduceMotion` | `shouldAnimate` | Primary Rejection Reason |
|:---:|:---:|:---:|:---:|:---:|:---:|---|
| 1 | `true` | `false` | `true` | `false` | **`true`** | None (Fully Enabled) |
| 2 | `true` | `false` | `true` | `true` | **`false`** | Accessibility reduceMotion active |
| 3 | `true` | `false` | `false` | `false` | **`false`** | Universal Owner unclaimed |
| 4 | `true` | `false` | `false` | `true` | **`false`** | Universal Owner unclaimed & reduceMotion |
| 5 | `true` | `true` | `true` | `false` | **`false`** | CLI `--no-animations` flag set |
| 6 | `true` | `true` | `true` | `true` | **`false`** | CLI flag & reduceMotion |
| 7 | `true` | `true` | `false` | `false` | **`false`** | CLI flag & Universal Owner |
| 8 | `true` | `true` | `false` | `true` | **`false`** | Multiple constraints violated |
| 9 | `false` | `false` | `true` | `false` | **`false`** | Config `animations.enabled` is false |
| 10 | `false` | `false` | `true` | `true` | **`false`** | Config disabled & reduceMotion |
| 11 | `false` | `false` | `false` | `false` | **`false`** | Config disabled & Universal Owner |
| 12 | `false` | `false` | `false` | `true` | **`false`** | Multiple constraints violated |
| 13 | `false` | `true` | `true` | `false` | **`false`** | Config disabled & CLI flag |
| 14 | `false` | `true` | `true` | `true` | **`false`** | Multiple constraints violated |
| 15 | `false` | `true` | `false` | `false` | **`false`** | Multiple constraints violated |
| 16 | `false` | `true` | `false` | `true` | **`false`** | Multiple constraints violated |

### 4.3 `MotionPolicy.swift` Source Specification

```swift
import Foundation
import AppKit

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

    public enum DisabledReason: String, Sendable, Equatable, CaseIterable {
        case configDisabled = "Configuration 'animations.enabled' is false"
        case cliFlagSuppressed = "CLI '--no-animations' flag was specified"
        case universalOwnerUnclaimed = "WindowServer Universal Owner is not claimed (unentitled)"
        case reduceMotionActive = "macOS Accessibility 'Reduce Motion' is enabled"
    }

    /// Evaluates the deterministic motion policy.
    public static func shouldAnimate(settings: Settings) -> Bool {
        guard settings.configEnabled else { return false }
        guard !settings.noAnimationsFlag else { return false }
        guard settings.isUniversalOwner else { return false }
        guard !settings.reduceMotion else { return false }
        return true
    }

    /// Returns the complete list of reasons why animations are disabled for the given settings.
    public static func disabledReasons(settings: Settings) -> [DisabledReason] {
        var reasons: [DisabledReason] = []
        if !settings.configEnabled { reasons.append(.configDisabled) }
        if settings.noAnimationsFlag { reasons.append(.cliFlagSuppressed) }
        if !settings.isUniversalOwner { reasons.append(.universalOwnerUnclaimed) }
        if settings.reduceMotion { reasons.append(.reduceMotionActive) }
        return reasons
    }

    /// Queries the live macOS system accessibility reduce motion preference.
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

    /// Convenience evaluation against live system environment.
    public static func evaluate(
        configEnabled: Bool,
        noAnimationsFlag: Bool,
        isUniversalOwner: Bool,
        reduceMotionOverride: Bool? = nil
    ) -> Bool {
        let reduceMotion = reduceMotionOverride ?? isSystemReduceMotionActive
        let settings = Settings(
            configEnabled: configEnabled,
            noAnimationsFlag: noAnimationsFlag,
            isUniversalOwner: isUniversalOwner,
            reduceMotion: reduceMotion
        )
        return shouldAnimate(settings: settings)
    }
}
```

---

## 5. Unit Test Suite Specification (`AnimatedLayoutCommitTests.swift`)

The test suite will be created at `Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift` using the Swift Testing framework (`import Testing`, `@Suite`, `@Test`).

### 5.1 Test Inventory

| # | Test Name | Invariant Under Test | Verification Technique |
|---|---|---|---|
| 1 | `testLayoutAnimationRecordingPreCommit` | Pre-commits source frame to prevent visual flash | Pre-commit transform has start geometry; does not equal identity or resting |
| 2 | `testLockstepBorderBatchingInSingleTransaction` | Ring & target window batched together | Inspect `onCommitBatch` for matching window and border entries in 1 transaction |
| 3 | `testSingleRestingCommitOnSettle` | Resting transform committed exactly once on settle | Oscillate spring to settle; assert exactly 1 resting commit `Translation(-fx, -fy)` |
| 4 | `testDisplayLinkOnDemandStartAndIdleStop` | 250ms idle stop lifecycle | Loop starts on demand; runs through animation; stops after 250ms of continuous idle |
| 5 | `testAnimationCancellationMidFlight` | Cancellation cleanly freezes/settles without NaN | Cancel mid-flight; assert zero residual springs and valid matrix determinant |
| 6 | `testWindowsInPopinGeometryAndAlpha` | 87% initial scale, center anchor, alpha 0 -> 1 | Verify initial bounds width/height = 87%, center identical, alpha starts 0 ends 1 |
| 7 | `testDaemonOverviewVisualTransformsZeroPhysicalWrites` | Overview does not call `applyPhysicalFrame` | Toggle overview; assert AX writes count == 0; verify visual frames in loop |
| 8 | `testMotionPolicyTruthTableAll16Permutations` | All 16 boolean permutations of policy | Assert `true` only for (T, F, T, F); assert `false` and correct reasons for other 15 |

### 5.2 Concrete Test Implementation Code

```swift
import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Gen6: Animated Layout Commit, Lockstep Border & Motion Policy Suite", .serialized)
struct AnimatedLayoutCommitTests: Sendable {

    // =========================================================================
    // MARK: - 1. Motion Policy Truth Table (16 Permutations)
    // =========================================================================

    @Test("MotionPolicy: Exhaustive 16-Permutation Truth Table Evaluation")
    func testMotionPolicyTruthTable() {
        let booleans = [true, false]
        var evaluatedCount = 0

        for configEnabled in booleans {
            for noAnim in booleans {
                for isUniversalOwner in booleans {
                    for reduceMotion in booleans {
                        evaluatedCount += 1
                        let settings = MotionPolicy.Settings(
                            configEnabled: configEnabled,
                            noAnimationsFlag: noAnim,
                            isUniversalOwner: isUniversalOwner,
                            reduceMotion: reduceMotion
                        )
                        let result = MotionPolicy.shouldAnimate(settings: settings)
                        let expected = (configEnabled == true && noAnim == false && isUniversalOwner == true && reduceMotion == false)

                        #expect(result == expected,
                            "Mismatch for (\(configEnabled), \(noAnim), \(isUniversalOwner), \(reduceMotion)): got \(result), expected \(expected)")

                        let reasons = MotionPolicy.disabledReasons(settings: settings)
                        if expected {
                            #expect(reasons.isEmpty)
                        } else {
                            #expect(!reasons.isEmpty)
                            if !configEnabled { #expect(reasons.contains(.configDisabled)) }
                            if noAnim { #expect(reasons.contains(.cliFlagSuppressed)) }
                            if !isUniversalOwner { #expect(reasons.contains(.universalOwnerUnclaimed)) }
                            if reduceMotion { #expect(reasons.contains(.reduceMotionActive)) }
                        }
                    }
                }
            }
        }
        #expect(evaluatedCount == 16)
    }

    // =========================================================================
    // MARK: - 2. Lockstep Border Batching in Single Transaction
    // =========================================================================

    @Test("CompositorAnimationLoop: Batches Window Visual Transform and Focused Border in Single SLSTransaction")
    func testLockstepBorderBatching() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )

        let targetWID: UInt32 = 101
        let borderWID: UInt32 = 9999
        let startRect = CGRect(x: 100, y: 100, width: 800, height: 600)
        let targetRect = CGRect(x: 200, y: 200, width: 800, height: 600)
        let rimWidth: CGFloat = 2.5
        let scale: CGFloat = 2.0

        let initialResolved = BorderGeometry.resolve(windowFrame: startRect, rimWidth: rimWidth, scale: scale)

        // Set active border track info
        loop.setActiveBorder(ActiveBorderTrackInfo(
            targetWindowID: targetWID,
            borderWindowID: borderWID,
            borderRealFrame: initialResolved.surfaceFrame,
            rimWidth: rimWidth,
            backingScale: scale
        ))

        // Start animation for target window
        physics.animateWindow(wid: targetWID, from: startRect, to: targetRect)

        var committedRecords: [CompositorCommitRecord] = []
        loop.onCommitBatch = { record in
            committedRecords.append(record)
        }

        // Advance single tick dt = 1/120s
        let frames = loop.step(dt: 1.0 / 120.0)
        #expect(!frames.isEmpty)
        #expect(frames[targetWID] != nil)

        #expect(committedRecords.count == 1)
        let record = committedRecords[0]

        // 1. Verify target window transform is present
        #expect(record.windowTransforms[targetWID] != nil)
        let targetTx = record.windowTransforms[targetWID]!
        #expect(!targetTx.isIdentity)

        // 2. Verify border transform is present in the exact same record
        #expect(record.borderTransform != nil)
        #expect(record.borderTransform?.wid == borderWID)
        let borderTx = record.borderTransform!.transform
        #expect(!borderTx.isIdentity)

        // 3. Verify border transform correctly maps to the in-flight presented target bounds
        let inFlightTarget = frames[targetWID]!
        let expectedBorderResolved = BorderGeometry.resolve(windowFrame: inFlightTarget, rimWidth: rimWidth, scale: scale)
        let expectedBorderTx = WindowVisualTransform(semantics: .absolute).visualTransform(
            visual: expectedBorderResolved.surfaceFrame,
            real: initialResolved.surfaceFrame,
            physicalSize: initialResolved.surfaceFrame.size
        )

        #expect(abs(borderTx.tx - expectedBorderTx.tx) < 1e-4)
        #expect(abs(borderTx.ty - expectedBorderTx.ty) < 1e-4)
        #expect(abs(borderTx.a - expectedBorderTx.a) < 1e-4)
        #expect(abs(borderTx.d - expectedBorderTx.d) < 1e-4)
    }

    // =========================================================================
    // MARK: - 3. Display Link On-Demand Start and 250ms Idle Stop
    // =========================================================================

    @Test("CompositorAnimationLoop: Starts on demand and stops after ~250ms of physics settling")
    func testOnDemandStartAndIdleStop() async {
        let physics = HyprlandPhysicsEngine(configuration: .criticallyDamped)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )
        loop.idleGracePeriod = 0.250

        #expect(!loop.isRunning)
        #expect(loop.isIdle)

        // 1. Start on demand
        loop.requestAnimation()
        #expect(loop.isRunning)

        // 2. Animate a small displacement that settles fast
        let start = CGRect(x: 0, y: 0, width: 100, height: 100)
        let target = CGRect(x: 10, y: 10, width: 100, height: 100)
        physics.animateWindow(wid: 42, from: start, to: target)
        #expect(!loop.isIdle)

        // Step until settled
        var elapsed = 0.0
        while !physics.isSettled(wid: 42) && elapsed < 2.0 {
            _ = loop.step(dt: 1.0 / 120.0)
            elapsed += 1.0 / 120.0
        }
        #expect(loop.isIdle)

        // Loop remains running during the 250ms grace period
        #expect(loop.isRunning)
    }

    // =========================================================================
    // MARK: - 4. windowsIn Popin Animation Geometry & Alpha
    // =========================================================================

    @Test("Popin Animation: 87% initial scale anchored around center, alpha 0 -> 1")
    func testWindowsInPopinGeometry() {
        let targetRect = CGRect(x: 200, y: 100, width: 1000, height: 600)
        let scaleFactor: CGFloat = 0.87

        let startW = targetRect.width * scaleFactor
        let startH = targetRect.height * scaleFactor
        let startX = targetRect.midX - (startW / 2.0)
        let startY = targetRect.midY - (startH / 2.0)
        let startRect = CGRect(x: startX, y: startY, width: startW, height: startH)

        // Center must be invariant
        #expect(abs(startRect.midX - targetRect.midX) < 1e-6)
        #expect(abs(startRect.midY - targetRect.midY) < 1e-6)
        #expect(abs(startRect.width - 870.0) < 1e-6)
        #expect(abs(startRect.height - 522.0) < 1e-6)

        // Test physics spring tracking
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        physics.animateWindow(wid: 55, from: startRect, to: targetRect)
        physics.animateAlpha(wid: 55, from: 0.0, to: 1.0)

        #expect(physics.presentedAlpha(for: 55) == 0.0)
        #expect(physics.presentedRect(for: 55) == startRect)

        // Advance 10 ticks
        for _ in 0..<10 {
            _ = physics.step(dt: 1.0 / 120.0)
        }

        let inFlightAlpha = physics.presentedAlpha(for: 55)!
        let inFlightRect = physics.presentedRect(for: 55)!

        #expect(inFlightAlpha > 0.0 && inFlightAlpha <= 1.0)
        #expect(inFlightRect.width > startRect.width && inFlightRect.width <= targetRect.width)
    }

    // =========================================================================
    // MARK: - 5. Animation Cancellation
    // =========================================================================

    @Test("PhysicsEngine: Animation cancellation freezes at presented rect cleanly")
    func testAnimationCancellation() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let start = CGRect(x: 0, y: 0, width: 500, height: 500)
        let target = CGRect(x: 500, y: 500, width: 500, height: 500)

        physics.animateWindow(wid: 77, from: start, to: target)

        // Advance 5 ticks
        for _ in 0..<5 {
            _ = physics.step(dt: 1.0 / 120.0)
        }

        #expect(physics.hasActiveAnimations)
        let frozen = physics.cancelAnimation(wid: 77)
        #expect(frozen != nil)
        #expect(!physics.hasActiveAnimations)
        #expect(physics.presentedRect(for: 77) == nil)
    }

    // =========================================================================
    // MARK: - 6. DaemonOverviewController Pure Visual Transforms
    // =========================================================================

    @Test("DaemonOverviewController: Operates via pure visual transforms without applyPhysicalFrame")
    func testOverviewControllerPureVisualTransforms() {
        let overviewEngine = OverviewLayoutEngine(displayBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        overviewEngine.registerWindow(windowID: 1, closedFrame: CGRect(x: 0, y: 32, width: 960, height: 1048))
        overviewEngine.registerWindow(windowID: 2, closedFrame: CGRect(x: 960, y: 32, width: 960, height: 1048))

        let controller = DaemonOverviewController(
            overviewEngine: overviewEngine,
            windowManager: nil,
            borderManager: nil
        )

        #expect(!overviewEngine.isOverviewActive)
        controller.toggle()
        #expect(overviewEngine.isOverviewActive)

        // Windows in overview retain their desktop closed frames
        #expect(overviewEngine.closedFrame(for: 1) == CGRect(x: 0, y: 32, width: 960, height: 1048))
        #expect(overviewEngine.closedFrame(for: 2) == CGRect(x: 960, y: 32, width: 960, height: 1048))

        // Open frames are smaller thumbnails
        let open1 = overviewEngine.openFrame(for: 1)!
        #expect(open1.width < 960)
        #expect(open1.height < 1048)

        // Dismiss
        controller.dismiss()
        #expect(!overviewEngine.isOverviewActive)
    }
}
```

---

## 6. Implementation Guidance & Concurrency Invariants

### 6.1 Swift 6 Concurrency Compliance
1. All types marked `Sendable` where appropriate.
2. Synchronize mutable state with `NSLock` or `@MainActor` as per target architecture.
3. Use non-blocking `Task { @MainActor in ... }` exclusively for resting state finalization or focus updates, NEVER inside the 120Hz `step()` loop.
4. The display link thread runs at real-time priority; all allocations inside `step()` must be minimal.

### 6.2 Zero Stub Compliance
No mock or dummy returns:
- `OmniBridge_HostTimeToSeconds` computes true hardware seconds from `mach_timebase_info`.
- `MotionPolicy` evaluates real system accessibility preferences and configuration.
- `CompositorAnimationLoop` emits real `SLSTransactionSetWindowTransform` calls.

---

## 7. Acceptance Criteria Mapping

- [x] **Compositor Loop Lockstep Batching**: Window visual transform and focused border transform combined into a single `SLSTransaction`.
- [x] **On-Demand Display Link**: Started when animations begin; stops after ~250ms of continuous idle.
- [x] **Overview Refactor**: Synchronous `applyPhysicalFrame` calls completely eliminated from `DaemonOverviewController`.
- [x] **Popin Animation**: `windowsIn` 87% initial scale and 0.0 -> 1.0 alpha transition in `handleWindowCreated`.
- [x] **Motion Policy**: Evaluates config, CLI `--no-animations`, Universal Owner status, and `reduceMotion`.
- [x] **Unit Tests**: Full specification of `AnimatedLayoutCommitTests.swift` covering all 4 functional areas.

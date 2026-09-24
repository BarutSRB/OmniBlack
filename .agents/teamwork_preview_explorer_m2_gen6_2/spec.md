# Architectural Specification: Physics Engine, Window Transaction, and Zero-Snap Layout Pipeline (M2)

**Author:** teamwork_preview_explorer_m2_gen6_2  
**Target Milestone:** M2 (Animation Core & Compositor Pipeline)  
**Parent Orchestrator:** 8653fecb-0ead-471b-a436-434589bc065e  
**Working Directory:** `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_2`  
**Date:** 2026-09-19  

---

## 1. Executive Summary & Root Cause Analysis

### 1.1 The Snapping Defect in OmniBlack
Under macOS WindowServer, window management by a third-party daemon requires manipulating windows owned by foreign application processes. In previous iterations of OmniBlack, layout repositioning in `LiveWindowManager.applyLayoutToDisplay` suffered from visual jumping and snapping:
1. **Unconditional Premature Bounds Commit**: In `LiveWindowManager.swift:1272`, when layout solved for a new target rectangle `targetRect`, it called `applyPhysicalFrame(wid: targetBounds:)` followed immediately by `txn.setTile(wid: targetBounds:)`.
2. **Transform Erasure**: `setTile` locks window bounds to `targetBounds` and resets the compositor transform to identity (or a static scale downscaling ratio). This instantaneously moved the window to `targetBounds` on frame 0.
3. **Nullified Physics**: Although `HyprlandPhysicsEngine` was populated with animation goals, the window had already jumped to its final frame visually. Subsequent display link ticks attempting to animate from `currentRect` to `targetRect` caused visual stutter, oscillation fighting, or snapping.
4. **Missing Alpha Dynamics**: `HyprlandPhysicsEngine` only tracked 4 spatial dimensions $(x, y, w, h)$. Popin animations (`windowsIn`) requiring opacity transitions ($0.0 \to 1.0$) were unsupported.
5. **No Settle Finalization**: There were no settle callbacks or hooks to transition a window from an in-flight visual transform to its permanent resting coordinate mapping (`Translation(-origin.x, -origin.y)`).

### 1.2 Target Architecture: The 4-Stage Zero-Snap Pipeline
This specification designs a robust, mathematically grounded, 4-stage pipeline that completely eliminates snapping:
- **Stage 1 (Pre-commit Visual Frame)**: Before or concurrently with updating application physical geometry, an atomic `SLSTransaction` commits a visual transform mapping the window's *new* physical destination frame back to its *current* on-screen position. To the human eye, the window remains stationary on frame 0.
- **Stage 2 (Single Non-Blocking AX Write)**: The foreign application's geometry is set once via Accessibility (`kAXPositionAttribute` and `kAXSizeAttribute`) without committing any WindowServer transaction.
- **Stage 3 (Physics Spring Registration)**: The spring oscillator is armed in `PhysicsEngine` with start position `currentRect` and destination `targetRect`. `setTile(final)` is **never** committed here.
- **Stage 4 (Settle Finalization Hook)**: At 120Hz, `CompositorAnimationLoop` ticks the spring, updating `setVisualFrame`. When the spring settles into equilibrium, a registered settle hook commits `setRestingFrame`, locking bounds and setting the canonical resting transform `Translation(-targetRect.origin.x, -targetRect.origin.y)`.
- **Baseline Invariant**: `commitRestingGeometry()` is executed during daemon startup and shutdown to guarantee clean resting baselines.

---

## 2. Component 1: `Sources/OmniCore/PhysicsEngine.swift`

### 2.1 Design Objectives
1. **5D Spring Simulation**: Extend `WindowPhysicsFrame` to simulate 5 dimensions $(x, y, \text{width}, \text{height}, \alpha)$.
2. **Decoupled Settling Criteria**: Spatial coordinates use standard pixel displacement thresholds (e.g., $0.1$ pt) and velocity thresholds ($0.5$ pt/s). Opacity $\alpha$ ranges strictly within $[0.0, 1.0]$ and requires a fine-grained settling threshold (displacement $< 0.005$, velocity $< 0.01$) to prevent premature settling at 90% opacity.
3. **Presented Geometry Queries**: Provide thread-safe read access to in-flight presentation geometry: `presentedRect(wid:)`, `presentedAlpha(wid:)`, and `presentedFrame(wid:)`.
4. **Settle Hooks**: Support window-specific settle callbacks: `onSettle(wid: @Sendable (wid) -> Void)` and a global delegate `onWindowSettled: (@Sendable (UInt32, CGRect, Float) -> Void)?`. Callbacks must be invoked **outside** the lock to avoid deadlocks.
5. **Animation Cancellation**: Provide `cancelAnimation(wid:)` and `cancelAllAnimations()`, freezing animations at their current presented coordinates and safely pruning settle queues.

### 2.2 Detailed Interface Design

#### 2.2.1 `WindowPhysicsFrame`
```swift
public struct WindowPhysicsFrame: Sendable, Equatable {
    public var x: SpringState1D
    public var y: SpringState1D
    public var width: SpringState1D
    public var height: SpringState1D
    public var alpha: SpringState1D

    public init(
        current: CGRect,
        target: CGRect,
        initialVelocity: CGVector = .zero,
        currentAlpha: Float = 1.0,
        targetAlpha: Float = 1.0,
        initialAlphaVelocity: Float = 0.0
    ) {
        self.x = SpringState1D(current: Double(current.origin.x), target: Double(target.origin.x), velocity: Double(initialVelocity.dx))
        self.y = SpringState1D(current: Double(current.origin.y), target: Double(target.origin.y), velocity: Double(initialVelocity.dy))
        self.width = SpringState1D(current: Double(current.size.width), target: Double(target.size.width))
        self.height = SpringState1D(current: Double(current.size.height), target: Double(target.size.height))
        self.alpha = SpringState1D(current: Double(currentAlpha), target: Double(targetAlpha), velocity: Double(initialAlphaVelocity))
    }

    /// The instantaneous frame rectangle clamped to positive dimensions.
    public var currentRect: CGRect {
        CGRect(x: x.current, y: y.current, width: max(1.0, width.current), height: max(1.0, height.current))
    }

    /// The target resting frame rectangle.
    public var targetRect: CGRect {
        CGRect(x: x.target, y: y.target, width: max(1.0, width.target), height: max(1.0, height.target))
    }

    /// The instantaneous opacity clamped to [0.0, 1.0].
    public var currentAlpha: Float {
        Float(max(0.0, min(1.0, alpha.current)))
    }

    /// The target opacity clamped to [0.0, 1.0].
    public var targetAlpha: Float {
        Float(max(0.0, min(1.0, alpha.target)))
    }

    /// Checks if all 5 oscillators have reached resting equilibrium.
    public func isSettled(config: SpringConfiguration) -> Bool {
        let spatialSettled = x.isSettled(config: config) &&
                             y.isSettled(config: config) &&
                             width.isSettled(config: config) &&
                             height.isSettled(config: config)
        // Dedicated fine-grained settling check for alpha to avoid cutting off fade prematurely
        let alphaSettled = abs(alpha.current - alpha.target) < 0.005 &&
                           abs(alpha.velocity) < 0.01
        return spatialSettled && alphaSettled
    }

    /// Retargets the spring to a new destination while preserving current velocity for C1 continuity.
    public mutating func retarget(to newTarget: CGRect, targetAlpha: Float? = nil) {
        x.target = Double(newTarget.origin.x)
        y.target = Double(newTarget.origin.y)
        width.target = Double(newTarget.size.width)
        height.target = Double(newTarget.size.height)
        if let ta = targetAlpha {
            alpha.target = Double(ta)
        }
    }

    /// Advances the 5D frame physics by dt seconds.
    public mutating func step(dt: Double, config: SpringConfiguration) {
        x.step(dt: dt, config: config)
        y.step(dt: dt, config: config)
        width.step(dt: dt, config: config)
        height.step(dt: dt, config: config)
        alpha.step(dt: dt, config: config)
    }
}
```

#### 2.2.2 `HyprlandPhysicsEngine`
```swift
public final class HyprlandPhysicsEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var activeFrames: [UInt32: WindowPhysicsFrame] = [:]
    private var settleHandlers: [UInt32: [@Sendable (UInt32) -> Void]] = [:]
    public var configuration: SpringConfiguration

    /// Global settle callback invoked on any window settling: (wid, restingRect, restingAlpha)
    public var onWindowSettled: (@Sendable (UInt32, CGRect, Float) -> Void)?

    public init(configuration: SpringConfiguration = .hyprlandSnappy) {
        self.configuration = configuration
    }

    // MARK: - Animation Registration

    /// Initiates a physical animation from current geometry/alpha to target geometry/alpha.
    /// Guarantees C1 velocity continuity when retargeting an active oscillator.
    public func animateWindow(
        wid: UInt32,
        from current: CGRect,
        to target: CGRect,
        initialVelocity: CGVector = .zero,
        fromAlpha: Float = 1.0,
        toAlpha: Float = 1.0,
        initialAlphaVelocity: Float = 0.0
    ) {
        lock.lock()
        defer { lock.unlock() }

        var frame = WindowPhysicsFrame(
            current: current,
            target: target,
            initialVelocity: initialVelocity,
            currentAlpha: fromAlpha,
            targetAlpha: toAlpha,
            initialAlphaVelocity: initialAlphaVelocity
        )

        if let existing = activeFrames[wid] {
            // C1 continuity: inherit existing current position and velocity
            frame.x.current = existing.x.current
            frame.y.current = existing.y.current
            frame.width.current = existing.width.current
            frame.height.current = existing.height.current
            frame.alpha.current = existing.alpha.current

            frame.x.velocity = (initialVelocity.dx != 0) ? Double(initialVelocity.dx) : existing.x.velocity
            frame.y.velocity = (initialVelocity.dy != 0) ? Double(initialVelocity.dy) : existing.y.velocity
            frame.width.velocity = existing.width.velocity
            frame.height.velocity = existing.height.velocity
            frame.alpha.velocity = (initialAlphaVelocity != 0) ? Double(initialAlphaVelocity) : existing.alpha.velocity
        }

        activeFrames[wid] = frame
    }

    /// Convenience animation for alpha channel only.
    public func animateAlpha(
        wid: UInt32,
        from currentAlpha: Float,
        to targetAlpha: Float,
        initialVelocity: Float = 0.0
    ) {
        lock.lock()
        defer { lock.unlock() }

        if var existing = activeFrames[wid] {
            existing.alpha.current = Double(currentAlpha)
            existing.alpha.target = Double(targetAlpha)
            existing.alpha.velocity = Double(initialVelocity)
            activeFrames[wid] = existing
        } else {
            let dummyRect = CGRect.zero
            let frame = WindowPhysicsFrame(
                current: dummyRect,
                target: dummyRect,
                currentAlpha: currentAlpha,
                targetAlpha: targetAlpha,
                initialAlphaVelocity: initialVelocity
            )
            activeFrames[wid] = frame
        }
    }

    // MARK: - Settle Hooks

    /// Registers a callback to execute when the specified window reaches equilibrium.
    /// If the window is not animating or already settled, the callback is fired immediately.
    public func onSettle(wid: UInt32, _ handler: @escaping @Sendable (UInt32) -> Void) {
        lock.lock()
        guard activeFrames[wid] != nil else {
            lock.unlock()
            handler(wid)
            return
        }
        var list = settleHandlers[wid] ?? []
        list.append(handler)
        settleHandlers[wid] = list
        lock.unlock()
    }

    // MARK: - Queries (Presented Geometry)

    public func presentedRect(wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return activeFrames[wid]?.currentRect
    }

    public func presentedRect(for wid: UInt32) -> CGRect? {
        presentedRect(wid: wid)
    }

    public func presentedAlpha(wid: UInt32) -> Float? {
        lock.lock()
        defer { lock.unlock() }
        return activeFrames[wid]?.currentAlpha
    }

    public func presentedAlpha(for wid: UInt32) -> Float? {
        presentedAlpha(wid: wid)
    }

    public func presentedFrame(wid: UInt32) -> (rect: CGRect, alpha: Float)? {
        lock.lock()
        defer { lock.unlock() }
        guard let frame = activeFrames[wid] else { return nil }
        return (rect: frame.currentRect, alpha: frame.currentAlpha)
    }

    public func targetRect(for wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return activeFrames[wid]?.targetRect
    }

    public func targetAlpha(for wid: UInt32) -> Float? {
        lock.lock()
        defer { lock.unlock() }
        return activeFrames[wid]?.targetAlpha
    }

    // MARK: - Cancellation

    /// Cancels active animation for a window, returning the presented rect at interruption time.
    /// Pending settle callbacks for this window are removed without firing.
    @discardableResult
    public func cancelAnimation(wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        settleHandlers.removeValue(forKey: wid)
        guard let frame = activeFrames.removeValue(forKey: wid) else { return nil }
        return frame.currentRect
    }

    /// Cancels all active animations across all windows, returning dictionary of interrupted rects.
    @discardableResult
    public func cancelAllAnimations() -> [UInt32: CGRect] {
        lock.lock()
        defer { lock.unlock() }
        settleHandlers.removeAll()
        var cancelled: [UInt32: CGRect] = [:]
        for (wid, frame) in activeFrames {
            cancelled[wid] = frame.currentRect
        }
        activeFrames.removeAll()
        return cancelled
    }

    public func snapToTarget(wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        settleHandlers.removeValue(forKey: wid)
        guard let frame = activeFrames.removeValue(forKey: wid) else { return nil }
        return frame.targetRect
    }

    public var hasActiveAnimations: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !activeFrames.isEmpty
    }

    // MARK: - Step Simulator Loop

    /// Steps all active window physics oscillators forward by dt seconds.
    /// Returns dictionary of window IDs updated during this tick with their new presented rects.
    public func step(dt: Double) -> [UInt32: CGRect] {
        lock.lock()

        var updated: [UInt32: CGRect] = [:]
        var settledWindows: [(wid: UInt32, rect: CGRect, alpha: Float, handlers: [@Sendable (UInt32) -> Void])] = []

        for (wid, var frame) in activeFrames {
            frame.step(dt: dt, config: configuration)
            updated[wid] = frame.currentRect

            if frame.isSettled(config: configuration) {
                updated[wid] = frame.targetRect
                activeFrames.removeValue(forKey: wid)
                let handlers = settleHandlers.removeValue(forKey: wid) ?? []
                settledWindows.append((wid: wid, rect: frame.targetRect, alpha: frame.targetAlpha, handlers: handlers))
            } else {
                activeFrames[wid] = frame
            }
        }

        let globalSettle = self.onWindowSettled
        lock.unlock()

        // Critical: Invoke callbacks OUTSIDE the lock to avoid re-entrancy deadlocks
        for item in settledWindows {
            globalSettle?(item.wid, item.rect, item.alpha)
            for handler in item.handlers {
                handler(item.wid)
            }
        }

        return updated
    }
}
```

---

## 3. Component 2: `Sources/OmniCore/WindowTransaction.swift` & `WindowTransactionContext`

### 3.1 Design Objectives
1. **`setVisualFrame`**: Commit affine GPU transform representing an in-flight visual state during animation *without* setting or modifying locked bounds.
2. **`setRestingFrame`**: Atomically lock window bounds to `frame` and commit the canonical resting coordinate transform (`Translation(-frame.origin.x, -frame.origin.y)`).
3. **`moveWindowWithGroup`**: Bind to private WindowServer transaction SPI `SLSTransactionMoveWindowWithGroup` to translate a window and its coupled movement group atomically.
4. **`clearLockedBounds`**: Bind to private WindowServer transaction SPI `SLSTransactionClearWindowLockedBounds` (with zero-rect fallback) to release bounds locking.
5. **Strict Concurrency & Safety**: Maintain `~Copyable` semantics on `WindowTransactionContext`, error recording, and explicit throwing variants.

### 3.2 Dynamic Symbol Resolution in `OmniBridge`

To support these transaction operations via private WindowServer SPIs, declare and resolve the symbols in `OmniBridge`:

#### 3.2.1 `Sources/OmniBridge/include/OmniBridge.h` Additions
```c
// Window Movement Groups & Bounds Management in Transactions
CGError OmniBridge_TransactionMoveWindowWithGroup(void *txn, uint32_t wid, CGPoint delta);
CGError OmniBridge_TransactionClearWindowLockedBounds(void *txn, uint32_t wid);
```

#### 3.2.2 `Sources/OmniBridge/OmniBridge.c` Implementation
```c
typedef CGError (*fn_SLSTransactionMoveWindowWithGroup)(void *transaction, uint32_t wid, CGPoint delta);
typedef CGError (*fn_SLSTransactionClearWindowLockedBounds)(void *transaction, uint32_t wid);

static fn_SLSTransactionMoveWindowWithGroup s_fn_SLSTransactionMoveWindowWithGroup = NULL;
static fn_SLSTransactionClearWindowLockedBounds s_fn_SLSTransactionClearWindowLockedBounds = NULL;

static void OmniBridge_InitAllSymbolsInternal(void) {
    // ... existing resolutions ...
    s_fn_SLSTransactionMoveWindowWithGroup = (fn_SLSTransactionMoveWindowWithGroup)resolve_with_fallbacks("SLSTransactionMoveWindowWithGroup", NULL);
    s_fn_SLSTransactionClearWindowLockedBounds = (fn_SLSTransactionClearWindowLockedBounds)resolve_with_fallbacks("SLSTransactionClearWindowLockedBounds", NULL);
}

CGError OmniBridge_TransactionMoveWindowWithGroup(void *txn, uint32_t wid, CGPoint delta) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionMoveWindowWithGroup) {
        return s_fn_SLSTransactionMoveWindowWithGroup(txn, wid, delta);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionClearWindowLockedBounds(void *txn, uint32_t wid) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionClearWindowLockedBounds) {
        s_fn_SLSTransactionClearWindowLockedBounds(txn, wid);
        return kCGErrorSuccess;
    }
    // Graceful fallback: reset locked bounds to zero rect
    if (s_fn_SLSTransactionSetWindowLockedBounds) {
        s_fn_SLSTransactionSetWindowLockedBounds(txn, wid, CGRectZero);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}
```

### 3.3 `WindowTransactionContext` Extensions

In `Sources/OmniCore/WindowTransaction.swift`, add:

```swift
extension WindowTransactionContext {

    // MARK: - Visual & Resting Frame Operations

    /// Commits an in-flight visual transform to present a window at `visual` given its real physical frame `real`.
    /// Does NOT lock window bounds, allowing the physical window to remain at its AX bounds while the GPU renders
    /// the interpolated frame.
    public mutating func setVisualFrame(
        wid: UInt32,
        visual: CGRect,
        real: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) {
        let tx = WindowVisualTransform.screenTransform(
            forPresentedRect: visual,
            physicalRect: real,
            physicalSize: physicalSize,
            semantics: semantics
        )
        setTransform(wid: wid, transform: tx)
    }

    /// Sets the resting frame of a window: atomically locks bounds to `frame` and commits
    /// the resting coordinate transform Translation(-frame.origin.x, -frame.origin.y).
    public mutating func setRestingFrame(
        wid: UInt32,
        frame: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) {
        setLockedBounds(wid: wid, bounds: frame)
        let tx = WindowVisualTransform.restingTransform(
            forPhysicalRect: frame,
            physicalSize: physicalSize,
            semantics: semantics
        )
        setTransform(wid: wid, transform: tx)
    }

    // MARK: - Movement Groups & Bounds Release

    /// Moves a window and all windows attached to its WindowServer movement group by delta (dx, dy).
    public mutating func moveWindowWithGroup(wid: UInt32, delta: CGPoint) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "moveWindowWithGroup: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionMoveWindowWithGroup(txn, wid, delta)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionMoveWindowWithGroup", underlying: status))
        }
    }

    /// Clears locked bounds on a window to release WindowServer bounds constraints.
    public mutating func clearLockedBounds(wid: UInt32) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "clearLockedBounds: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionClearWindowLockedBounds(txn, wid)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionClearWindowLockedBounds", underlying: status))
        }
    }

    // MARK: - Explicit Throwing Variants

    public mutating func setVisualFrameThrowing(
        wid: UInt32,
        visual: CGRect,
        real: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) throws {
        setVisualFrame(wid: wid, visual: visual, real: real, physicalSize: physicalSize, semantics: semantics)
        try checkError()
    }

    public mutating func setRestingFrameThrowing(
        wid: UInt32,
        frame: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) throws {
        setRestingFrame(wid: wid, frame: frame, physicalSize: physicalSize, semantics: semantics)
        try checkError()
    }

    public mutating func moveWindowWithGroupThrowing(wid: UInt32, delta: CGPoint) throws {
        moveWindowWithGroup(wid: wid, delta: delta)
        try checkError()
    }

    public mutating func clearLockedBoundsThrowing(wid: UInt32) throws {
        clearLockedBounds(wid: wid)
        try checkError()
    }
}
```

*Note on Organization*: `WindowVisualTransform.swift` currently defines a lightweight extension on `WindowTransactionContext` with `setVisualFrame` and `setRestingFrame`. To prevent duplicate symbol errors, consolidate the complete extension in `WindowTransaction.swift` or maintain the shared definitions across files cleanly.

---

## 4. Component 3: `Sources/OmniCore/LiveWindowManager.swift` (Zero-Snap Pipeline & Lifecycle)

### 4.1 Root Cause & Mechanism in Current Code
At `LiveWindowManager.swift:1272`:
```swift
// CURRENT DEFECTIVE CODE:
for (wid, pid, rect) in toPosition {
    applyPhysicalFrame(wid: wid, pid: pid, targetBounds: rect) // Sets AX bounds AND commits setTile!
}
if connection.isActive && (!toPosition.isEmpty || !tabGroups.isEmpty) {
    _ = try? connection.withTransaction(synchronous: false) { [self] txn in
        for (wid, _, targetRect) in toPosition {
            let physSize = self.physicalSize(for: wid) ?? targetRect.size
            txn.setTile(wid: wid, targetBounds: targetRect, physicalSize: physSize) // Snaps window immediately!
        }
        // ... tab group updates ...
    }
}
```
In `applyPhysicalFrame` (lines 1209–1213), an immediate transaction with `txn.setTile` is also committed! Thus, two separate transactions snap the window to `targetRect` before the display link can ever render a single interpolated frame.

### 4.2 The 4-Stage Zero-Snap Pipeline in `applyLayoutToDisplay`

When `animated == true`, `LiveWindowManager` coordinates the transition across 4 distinct stages:

```
[ Layout Solved: targetRect ]
           │
           ▼
┌────────────────────────────────────────────────────────────────────────┐
│ Stage 1: Pre-commit Visual Frame (Atomic SLSTransaction)              │
│ - Reads current visual/presented rect: currentRect                     │
│ - txn.setVisualFrame(wid, visual: currentRect, real: targetRect)       │
│ - Sets tab visibility & Z-order                                        │
│ - Window remains stationary on screen; zero frame-0 snap!             │
└──────────────────────────────────┬─────────────────────────────────────┘
                                   │
                                   ▼
┌────────────────────────────────────────────────────────────────────────┐
│ Stage 2: Single Non-Blocking AX Write                                 │
│ - Updates target app's AXPosition and AXSize to targetRect             │
│ - Queries physical size limits for downscaling                        │
│ - ZERO WindowServer transactions committed here                        │
└──────────────────────────────────┬─────────────────────────────────────┘
                                   │
                                   ▼
┌────────────────────────────────────────────────────────────────────────┐
│ Stage 3: Register Physics Spring Goal                                 │
│ - physicsEngine.animateWindow(wid, from: currentRect, to: targetRect)  │
│ - Arm 120Hz display link driver                                        │
│ - CompositorAnimationLoop ticks txn.setVisualFrame each VBlank         │
└──────────────────────────────────┬─────────────────────────────────────┘
                                   │
                                   ▼
┌────────────────────────────────────────────────────────────────────────┐
│ Stage 4: Settle Finalization Hook                                     │
│ - When oscillator reaches equilibrium: onSettle(wid) fires             │
│ - txn.setRestingFrame(wid, frame: targetRect, physicalSize: physSize) │
│ - Locks bounds to targetRect & commits Translation(-x, -y)             │
│ - Transition complete with zero discontinuities                        │
└────────────────────────────────────────────────────────────────────────┘
```

### 4.3 Detailed Code Design in `LiveWindowManager.swift`

#### 4.3.1 Separate AX Geometry Write from Transaction Commit
Refactor AX positioning so it does not invoke `txn.setTile`:

```swift
    /// Sets physical window position and size via Accessibility without committing any WindowServer transaction.
    /// Non-blocking with 50ms messaging timeout.
    private func applyAXGeometry(wid: WindowID, pid: pid_t, targetBounds: CGRect) {
        guard pid > 0, pid != getpid() else { return }
        guard let unmanagedAX = OmniBridge_CopyWindowAXElement(pid, wid) else { return }
        let axElem = unmanagedAX.takeRetainedValue()
        AXUIElementSetMessagingTimeout(axElem, 0.05)
        _ = OmniBridge_SetWindowPosition(axElem, targetBounds.origin)
        _ = OmniBridge_SetWindowSize(axElem, targetBounds.size)
        _ = OmniBridge_SetWindowPosition(axElem, targetBounds.origin)

        // Query physical bounds via restricted WindowServer SPI to detect minimum size enforcement
        var actualBounds = CGRect.zero
        let status = OmniBridge_GetWindowBounds(connection.connectionID, wid, &actualBounds)
        let physSize: CGSize
        if status == .success && actualBounds.width > 0 && actualBounds.height > 0 {
            physSize = actualBounds.size
        } else {
            lock.lock()
            physSize = trackedWindows[wid]?.physicalSize ?? trackedWindows[wid]?.info.bounds.size ?? targetBounds.size
            lock.unlock()
        }

        lock.lock()
        if var managed = trackedWindows[wid] {
            managed.physicalSize = physSize
            managed.physicalBounds = targetBounds
            trackedWindows[wid] = managed
        }
        lock.unlock()
        engine.setPhysicalSize(windowID: wid, size: physSize)
    }

    /// Preserved for backwards compatibility with direct test callers.
    public func applyPhysicalFrame(wid: WindowID, pid: pid_t? = nil, targetBounds: CGRect) {
        let owningPID: pid_t
        if let p = pid {
            owningPID = p
        } else {
            lock.lock()
            owningPID = trackedWindows[wid]?.info.owningPID ?? 0
            lock.unlock()
        }
        applyAXGeometry(wid: wid, pid: owningPID, targetBounds: targetBounds)

        if connection.isActive {
            let physSize = physicalSize(for: wid) ?? targetBounds.size
            _ = try? connection.withTransaction(synchronous: false) { txn in
                txn.setRestingFrame(wid: wid, frame: targetBounds, physicalSize: physSize, semantics: .absolute)
            }
        }
    }
```

#### 4.3.2 Querying Current In-Flight Presentation Rect
```swift
    /// Returns the active presented screen rect of a window:
    /// 1. If currently animating in physicsEngine, returns the in-flight presentedRect.
    /// 2. Otherwise returns the tracked physicalBounds or info.bounds.
    public func currentVisualRect(for wid: WindowID) -> CGRect? {
        if let presented = physicsEngine?.presentedRect(for: wid) {
            return presented
        }
        lock.lock()
        defer { lock.unlock() }
        return trackedWindows[wid]?.physicalBounds ?? trackedWindows[wid]?.info.bounds
    }
```

#### 4.3.3 Settle Handler
```swift
    /// Finalizes a settled window: commits resting transform and locked bounds atomically.
    private func handleWindowSettled(wid: WindowID, restingFrame: CGRect) {
        guard connection.isActive else { return }
        let physSize = self.physicalSize(for: wid) ?? restingFrame.size
        _ = try? connection.withTransaction(synchronous: false) { txn in
            txn.setRestingFrame(
                wid: wid,
                frame: restingFrame,
                physicalSize: physSize,
                semantics: .absolute
            )
        }
        lock.lock()
        if var managed = trackedWindows[wid] {
            managed.physicalBounds = restingFrame
            trackedWindows[wid] = managed
        }
        lock.unlock()
    }
```

#### 4.3.4 Refactored `applyLayoutToDisplay`
```swift
    @discardableResult
    private func applyLayoutToDisplay(
        displayID: CGDirectDisplayID,
        workspaceID: UInt64,
        animated: Bool
    ) -> [WindowID: CGRect] {
        let (solved, toPosition, tabGroups): (
            [WindowID: CGRect],
            [(WindowID, pid_t, CGRect)],
            [(activeID: WindowID?, allIDs: [WindowID])]
        ) = {
            lock.lock()
            defer { lock.unlock() }

            let area = displayTilingAreas[displayID] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
            let solved = engine.solve(workspaceID: workspaceID, tilingArea: area)

            var toPos: [(WindowID, pid_t, CGRect)] = []
            for (wid, rect) in solved {
                if let managed = trackedWindows[wid], managed.decision.isTiled {
                    toPos.append((wid, managed.info.owningPID, rect))
                }
            }

            let currentTree = engine.tree(for: workspaceID)
            let leaves = currentTree.root?.collectLeaves() ?? []
            var groups: [(activeID: WindowID?, allIDs: [WindowID])] = []
            for leaf in leaves where leaf.isTabbed {
                groups.append((activeID: leaf.windowID, allIDs: leaf.tabbedWindowIDs))
            }

            onLayoutUpdated?(solved)
            return (solved, toPos, groups)
        }()

        guard !toPosition.isEmpty || !tabGroups.isEmpty else { return solved }

        if animated, let physics = physicsEngine, connection.isActive {
            // =================================================================
            // 4-STAGE ZERO-SNAP TRANSITION PIPELINE
            // =================================================================

            // --- STAGE 1: Pre-commit visual frame matching current position ---
            // Atomically holds every window at its current on-screen position relative
            // to the incoming new physical targetRect.
            _ = try? connection.withTransaction(synchronous: false) { [self] txn in
                for (wid, _, targetRect) in toPosition {
                    let currentRect = self.currentVisualRect(for: wid) ?? targetRect
                    let physSize = self.physicalSize(for: wid) ?? targetRect.size
                    txn.setVisualFrame(
                        wid: wid,
                        visual: currentRect,
                        real: targetRect,
                        physicalSize: physSize,
                        semantics: .absolute
                    )
                }

                // Apply tab container visibility and Z-ordering
                for group in tabGroups {
                    let activeID = group.activeID
                    for tabWID in group.allIDs {
                        if tabWID == activeID {
                            txn.setAlpha(wid: tabWID, alpha: 1.0)
                            txn.order(wid: tabWID, mode: .above, relativeTo: 0)
                        } else {
                            txn.setAlpha(wid: tabWID, alpha: 0.0)
                            if let active = activeID {
                                txn.order(wid: tabWID, mode: .below, relativeTo: active)
                            }
                        }
                    }
                }
            }

            // --- STAGE 2: Single non-blocking AX write for target physical frame ---
            // Physical frame updates while compositor holds the visual transform steady.
            for (wid, pid, targetRect) in toPosition {
                applyAXGeometry(wid: wid, pid: pid, targetBounds: targetRect)
            }

            // --- STAGE 3: Register physics spring goal WITHOUT committing setTile(final) ---
            for (wid, _, targetRect) in toPosition {
                let currentRect = self.currentVisualRect(for: wid) ?? targetRect
                if currentRect != targetRect {
                    physics.animateWindow(wid: wid, from: currentRect, to: targetRect)
                }
            }

            // --- STAGE 4: Settle hook commits setRestingFrame ---
            for (wid, _, targetRect) in toPosition {
                let currentRect = self.currentVisualRect(for: wid) ?? targetRect
                if currentRect != targetRect {
                    physics.onSettle(wid: wid) { [weak self] settledWID in
                        guard let self = self else { return }
                        self.handleWindowSettled(wid: settledWID, restingFrame: targetRect)
                    }
                } else {
                    // Window is already at target: commit resting frame directly
                    let physSize = self.physicalSize(for: wid) ?? targetRect.size
                    _ = try? connection.withTransaction(synchronous: false) { txn in
                        txn.setRestingFrame(
                            wid: wid,
                            frame: targetRect,
                            physicalSize: physSize,
                            semantics: .absolute
                        )
                    }
                }
            }

        } else {
            // =================================================================
            // IMMEDIATE / NON-ANIMATED COMMIT
            // =================================================================
            for (wid, pid, targetRect) in toPosition {
                applyAXGeometry(wid: wid, pid: pid, targetBounds: targetRect)
            }

            if connection.isActive {
                _ = try? connection.withTransaction(synchronous: false) { [self] txn in
                    for (wid, _, targetRect) in toPosition {
                        let physSize = self.physicalSize(for: wid) ?? targetRect.size
                        txn.setRestingFrame(
                            wid: wid,
                            frame: targetRect,
                            physicalSize: physSize,
                            semantics: .absolute
                        )
                    }

                    for group in tabGroups {
                        let activeID = group.activeID
                        for tabWID in group.allIDs {
                            if tabWID == activeID {
                                txn.setAlpha(wid: tabWID, alpha: 1.0)
                                txn.order(wid: tabWID, mode: .above, relativeTo: 0)
                            } else {
                                txn.setAlpha(wid: tabWID, alpha: 0.0)
                                if let active = activeID {
                                    txn.order(wid: tabWID, mode: .below, relativeTo: active)
                                }
                            }
                        }
                    }
                }
            }
        }

        return solved
    }
```

---

## 5. Clean Resting Baseline Lifecycle: `commitRestingGeometry()`

### 5.1 Motivation & Invariant
WindowServer retains affine transforms and locked bounds across process boundaries. If `omniblackd` starts or restarts, foreign windows may be in arbitrary states. Similarly, upon daemon shutdown (via `SIGINT` or `SIGTERM`), leaving windows with non-identity offsets or locked bounds would render windows unmovable or offset on screen.

`commitRestingGeometry()` enforces the **Resting Baseline Invariant**:
- Every managed tiled window must have its resting transform `Translation(-frame.origin.x, -frame.origin.y)` committed.
- In-flight animation oscillators must be cancelled.
- On shutdown, locked bounds can optionally be cleared so normal macOS window management is fully restored.

### 5.2 Implementation in `LiveWindowManager.swift`

```swift
    /// Atomically commits resting transforms and locked bounds for all managed tiled windows
    /// across all displays, establishing a clean resting baseline. Cancels pending animations.
    ///
    /// - Parameter clearBounds: If true (e.g. during daemon shutdown), clears locked bounds
    ///   so applications can be moved freely by the standard macOS WindowServer / Dock.
    public func commitRestingGeometry(clearBounds: Bool = false) {
        lock.lock()
        let windowsToCommit: [(WindowID, CGRect, CGSize)] = trackedWindows.compactMap { (wid, managed) in
            guard managed.decision.isTiled else { return nil }
            let frame = managed.physicalBounds ?? managed.info.bounds
            let physSize = managed.physicalSize ?? frame.size
            return (wid, frame, physSize)
        }
        lock.unlock()

        // Cancel any pending animations in physicsEngine
        if let physics = physicsEngine {
            for (wid, _, _) in windowsToCommit {
                _ = physics.cancelAnimation(wid: wid)
            }
        }

        guard connection.isActive, !windowsToCommit.isEmpty else { return }

        _ = try? connection.withTransaction(synchronous: true) { txn in
            for (wid, frame, physSize) in windowsToCommit {
                if clearBounds {
                    txn.clearLockedBounds(wid: wid)
                    // Reset to resting transform so contents display without offset
                    let restingTx = WindowVisualTransform.restingTransform(
                        forPhysicalRect: frame,
                        physicalSize: physSize,
                        semantics: .absolute
                    )
                    txn.setTransform(wid: wid, transform: restingTx)
                } else {
                    txn.setRestingFrame(
                        wid: wid,
                        frame: frame,
                        physicalSize: physSize,
                        semantics: .absolute
                    )
                }
            }
        }
    }
```

### 5.3 Lifecycle Integration in `omniblackd/main.swift`

1. **Startup Baseline (`main.swift:920`)**:
   ```swift
   let initialCount = wm.discoverAndTileInitialWindows(animated: false)
   wm.commitRestingGeometry(clearBounds: false)
   print("[+] Clean resting geometry baseline established for \(initialCount) window(s).")
   ```

2. **Shutdown Teardown (`main.swift:1380`)**:
   ```swift
   @MainActor
   func shutdownDaemon(sig: Int32) {
       let sigName = (sig == SIGTERM) ? "SIGTERM" : "SIGINT"
       print("\n[*] Received \(sigName). Shutting down OmniBlack cleanly...")
       // ... stop event taps & watchers ...
       windowManager?.commitRestingGeometry(clearBounds: true)
       compositorLoop.stop()
       // ...
   }
   ```

---

## 6. Popin Animations (`windowsIn`) Design

### 6.1 Mechanics
When a newly spawned application window passes the 6-layer filter matrix in `handleWindowCreated`:
1. Solve new layout: target rectangle is `targetRect = solved[window.id]`.
2. Compute popin initial geometry at **87% scale** centered on `targetRect`:
   $$\text{scale} = 0.87$$
   $$\text{startW} = 0.87 \times \text{targetRect.width}, \quad \text{startH} = 0.87 \times \text{targetRect.height}$$
   $$\text{startX} = \text{targetRect.midX} - \frac{\text{startW}}{2}, \quad \text{startY} = \text{targetRect.midY} - \frac{\text{startH}}{2}$$
   $$\text{startRect} = (\text{startX}, \text{startY}, \text{startW}, \text{startH})$$
3. Initial opacity: $\alpha_0 = 0.0$, animating to $\alpha_1 = 1.0$.
4. **Pre-commit**:
   ```swift
   txn.setVisualFrame(wid: window.id, visual: startRect, real: targetRect, physicalSize: physSize, semantics: .absolute)
   txn.setAlpha(wid: window.id, alpha: 0.0)
   ```
5. **Physical AX Write**: `applyAXGeometry(wid: window.id, pid: window.owningPID, targetBounds: targetRect)`.
6. **Register Popin Physics Goal**:
   ```swift
   physics.animateWindow(
       wid: window.id,
       from: startRect,
       to: targetRect,
       fromAlpha: 0.0,
       toAlpha: 1.0
   )
   ```
7. **Settle Hook**: On settle, commit `setRestingFrame` and `setAlpha(1.0)`.

The new window gracefully scales up from 87% and fades in over ~200ms using the iconic Hyprland spring curve with zero white flashes or size popping.

---

## 7. Compositor Animation Loop Integration

In `Sources/OmniCore/CompositorAnimationLoop.swift`, `step(dt:)` must be updated to commit visual transforms using `setVisualFrame`:

```swift
    // In CompositorAnimationLoop.step(dt:):
    if !finalFrames.isEmpty && connectionID > 0 {
        let conn = WindowServerConnection(connectionID: connectionID)
        let cachedSizes = physicalSizes
        let provider = physicalSizeProvider
        _ = try? conn.withTransaction(synchronous: false) { [weak self] txn in
            guard let self = self else { return }
            for (wid, visualRect) in finalFrames {
                let physSize = cachedSizes[wid] ?? provider?(wid)
                let realRect = self.physicsEngine.targetRect(for: wid) ?? visualRect

                txn.setVisualFrame(
                    wid: wid,
                    visual: visualRect,
                    real: realRect,
                    physicalSize: physSize,
                    semantics: .absolute
                )

                if let alpha = self.physicsEngine.presentedAlpha(wid: wid) {
                    txn.setAlpha(wid: wid, alpha: alpha)
                }
            }
        }
    }
```

---

## 8. Concurrency, Invariants & Zero-Stub Verification

| Invariant | Guarantee | Enforcement Mechanism |
|---|---|---|
| **Swift 6 Strict Concurrency** | `@Sendable` closures, thread safety | NSRecursiveLock / NSLock; all callback dispatches occur outside critical locks. |
| **Zero Stub Policy** | Real WindowServer FFI calls | Symbols dynamically loaded via `dlopen`/`dlsym` with fallback to `SLSTransactionSetWindowLockedBounds(..., CGRectZero)`. |
| **API Priority Hierarchy** | Private SPI > Public API | `SLSTransactionSetWindowTransform` & `SLSTransactionSetWindowLockedBounds` (Private SPI) used for all compositor transforms; AX is restricted strictly to physical process sizing. |
| **C1 Continuity** | No velocity discontinuities on rapid layout retargeting | `WindowPhysicsFrame.retarget` and `animateWindow` inherit in-flight position and velocity from `activeFrames[wid]`. |
| **Lockstep Border Sync** | Focused border moves synchronously with focused window | Single atomic `SLSTransaction` batches window visual transforms and border visual transform. |

---

## 9. Comprehensive Verification & Test Suite Plan

### 9.1 Unit Test Suite: `AnimatedLayoutCommitTests.swift`
Location: `Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift`

1. **Test `testZeroSnapVisualPreCommit`**:
   - Verify that when `applyLayoutToDisplay` is called with `animated: true`, `WindowVisualTransform.screenTransform` is called with `visual: currentRect` and `real: targetRect`.
   - Assert `transform.tx == -currentRect.origin.x` under `.absolute` semantics.
2. **Test `testSingleRestingCommitOnSettle`**:
   - Advance `HyprlandPhysicsEngine` through multiple steps until `isSettled` is true.
   - Verify that `onSettle` callback fires exactly once per window.
   - Verify `setRestingFrame` locks bounds to `targetRect` and commits resting transform `Translation(-targetRect.origin.x, -targetRect.origin.y)`.
3. **Test `testAlphaPopinOscillator`**:
   - Register popin animation from alpha 0.0 to 1.0.
   - Advance physics by $dt = 1/120$. Verify monotonic or spring approach of `presentedAlpha`.
   - Verify alpha settles strictly above 0.995 without clipping at 0.90.
4. **Test `testCancellationFreezesGeometry`**:
   - Interrupt animation mid-flight with `cancelAnimation(wid:)`.
   - Verify returned rect matches `presentedRect` at the exact interruption step.
   - Verify settle hook is NOT invoked for the cancelled animation.
5. **Test `testCommitRestingGeometryOnShutdown`**:
   - Populate tracked windows with simulated in-flight offsets.
   - Invoke `commitRestingGeometry(clearBounds: true)`.
   - Verify all active windows are reset to resting transforms and locked bounds are cleared.

---

## 10. Summary of Deliverables & Downstream Actions

1. **`PhysicsEngine.swift`**:
   - Add `alpha: SpringState1D` to `WindowPhysicsFrame`.
   - Add fine-grained settling check for alpha ($< 0.005$ displacement, $< 0.01$ velocity).
   - Add `presentedRect(wid:)`, `presentedAlpha(wid:)`, `presentedFrame(wid:)`, `targetRect(for:)`, `targetAlpha(for:)`.
   - Add `onSettle(wid:)` per-window hooks and `onWindowSettled` global delegate.
   - Add `cancelAnimation(wid:)` and `cancelAllAnimations()`.
2. **`WindowTransaction.swift` & `OmniBridge`**:
   - Declare and bind `OmniBridge_TransactionMoveWindowWithGroup` and `OmniBridge_TransactionClearWindowLockedBounds`.
   - Implement `setVisualFrame`, `setRestingFrame`, `moveWindowWithGroup`, and `clearLockedBounds` in `WindowTransactionContext`.
3. **`LiveWindowManager.swift`**:
   - Implement the 4-Stage Zero-Snap Pipeline in `applyLayoutToDisplay`.
   - Separate `applyAXGeometry` from transaction commits.
   - Implement `commitRestingGeometry(clearBounds:)` and integrate into startup and shutdown.
   - Wire `windowsIn` 87% popin and alpha fade into `handleWindowCreated`.

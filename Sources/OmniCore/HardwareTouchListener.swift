import Foundation
import CoreGraphics
import OmniBridge

/// High-performance, thread-safe hardware multi-touch trackpad listener.
/// Wraps MultitouchSupport.framework via OmniBridge, computes contact centroids
/// and velocities, converts normalized trackpad units to typographic screen points,
/// and feeds the multi-touch gesture routing engine.
public final class HardwareTouchListener: @unchecked Sendable {
    private let lock = NSLock()

    // --- Subsystems & Configuration ---
    public let gestureEngine: MultiTouchGestureEngine
    public let travelDistance: Double
    public let gainScaleFactor: Double
    public var effectiveScaleFactor: Double { travelDistance * gainScaleFactor }
    public var gain: Double { effectiveScaleFactor }

    // --- C Bridge Lifecycle State ---
    private var listenerPtr: OpaquePointer?
    public private(set) var isRunning: Bool = false

    // --- Kinematics & Gesture Tracking State ---
    private var lastCentroid: CGPoint?
    private var lastTimestamp: TimeInterval = 0.0
    private var lastVelocity: (vx: Double, vy: Double) = (0.0, 0.0)
    private var trackingFingerCount: Int = 0
    private var isTracking: Bool = false

    // MARK: - Initialization & Deinitialization

    /// Initializes a hardware touch listener attached to the target gesture engine.
    /// - Parameters:
    ///   - gestureEngine: Engine that gates and routes gestures to subsystems.
    ///   - travelDistance: Linear reference travel for 100% progress (default: 300.0 pt).
    ///   - gainScaleFactor: Ergonomic sensitivity gain multiplier (default: 1.5).
    public init(
        gestureEngine: MultiTouchGestureEngine,
        travelDistance: Double = MissionControlConstants.travelDistance,
        gainScaleFactor: Double = 1.5
    ) {
        self.gestureEngine = gestureEngine
        self.travelDistance = travelDistance
        self.gainScaleFactor = gainScaleFactor
    }

    /// Convenience initializer allowing direct specification of effective gain (e.g. 450.0 pt).
    public convenience init(gestureEngine: MultiTouchGestureEngine, gain: Double) {
        let reference = MissionControlConstants.travelDistance
        let scale = reference > 0 ? gain / reference : 1.5
        self.init(gestureEngine: gestureEngine, travelDistance: reference, gainScaleFactor: scale)
    }

    deinit {
        stop()
    }

    // MARK: - Lifecycle Control

    /// Starts streaming live multi-touch events from the system trackpad.
    /// Returns true if the device was successfully opened and started, false otherwise.
    @discardableResult
    public func start() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard listenerPtr == nil else { return isRunning }

        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let ptr = OmniBridge_CreateTouchListener(omniTouchFrameTrampoline, context) else {
            return false
        }

        if OmniBridge_StartTouchListener(ptr) {
            self.listenerPtr = ptr
            self.isRunning = true
            return true
        } else {
            OmniBridge_DestroyTouchListener(ptr)
            self.listenerPtr = nil
            self.isRunning = false
            return false
        }
    }

    #if DEBUG
    /// Starts streaming in mock mode for deterministic headless unit tests.
    @discardableResult
    public func startMock() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard listenerPtr == nil else { return isRunning }

        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let ptr = OmniBridge_CreateMockTouchListener(omniTouchFrameTrampoline, context) else {
            return false
        }

        if OmniBridge_StartTouchListener(ptr) {
            self.listenerPtr = ptr
            self.isRunning = true
            return true
        } else {
            OmniBridge_DestroyTouchListener(ptr)
            self.listenerPtr = nil
            self.isRunning = false
            return false
        }
    }
    #endif

    /// Stops streaming events and safely cleans up hardware driver hooks.
    public func stop() {
        let ptrToDestroy: OpaquePointer?
        lock.lock()
        // 1. Terminate active gesture cleanly if lifted during stop
        if isTracking {
            gestureEngine.touchCancelled()
            isTracking = false
            trackingFingerCount = 0
            lastCentroid = nil
            lastVelocity = (0.0, 0.0)
        }

        ptrToDestroy = listenerPtr
        self.listenerPtr = nil
        self.isRunning = false
        lock.unlock()

        // 2. Tear down C listener outside of class lock to maintain strict lock hierarchy
        if let ptr = ptrToDestroy {
            _ = OmniBridge_StopTouchListener(ptr)
            OmniBridge_DestroyTouchListener(ptr)
        }
    }

    // MARK: - Frame Ingestion & Kinematics Engine

    /// Ingests a raw contact frame delivered from OmniBridge on the driver thread.
    public func handleTouchFrame(
        contacts: UnsafePointer<OmniTouchContact>?,
        count: Int,
        timestamp: TimeInterval,
        frameID: Int = 0
    ) {
        lock.lock()
        defer { lock.unlock() }

        guard isRunning else { return }

        // 1. Filter active contacts (State 3: MakeTouch, State 4: Touching)
        var sumX: Double = 0.0
        var sumY: Double = 0.0
        var sumVx: Double = 0.0
        var sumVy: Double = 0.0
        var activeCount: Int = 0

        if let contacts = contacts, count > 0 {
            for i in 0..<count {
                let c = contacts[i]
                // kOmniTouchStateMakeTouch = 3, kOmniTouchStateTouching = 4
                if c.state == 3 || c.state == 4 {
                    sumX += Double(c.posX)
                    sumY += Double(c.posY)
                    sumVx += Double(c.velX)
                    sumVy += Double(c.velY)
                    activeCount += 1
                }
            }
        }

        // 2. Evaluate Multi-Touch Threshold (Requirement: 3 or 4 fingers)
        if activeCount < 3 {
            if isTracking {
                // Fingers lifted: Hand off to continuous spring animation with release velocity
                let (releaseVx, releaseVy) = lastVelocity
                gestureEngine.touchEnded(
                    vx: releaseVx,
                    vy: releaseVy,
                    fingerCount: trackingFingerCount,
                    timestamp: timestamp
                )
                isTracking = false
                trackingFingerCount = 0
                lastCentroid = nil
                lastVelocity = (0.0, 0.0)
            }
            return
        }

        // 3. Compute Centroid Position & Driver Velocity
        let invCount = 1.0 / Double(activeCount)
        let currentCentroid = CGPoint(x: sumX * invCount, y: sumY * invCount)
        let driverVx = sumVx * invCount
        let driverVy = sumVy * invCount

        let scale = effectiveScaleFactor // 300.0 * 1.5 = 450.0 pt

        if !isTracking {
            // Touch Contact Began
            isTracking = true
            trackingFingerCount = activeCount
            lastCentroid = currentCentroid
            lastTimestamp = timestamp
            lastVelocity = (0.0, 0.0)
            gestureEngine.touchBegan(fingerCount: activeCount, timestamp: timestamp)
        } else if let last = lastCentroid {
            // Touch Contact Moved
            let dt = max(1e-4, timestamp - lastTimestamp)
            let deltaNormX = Double(currentCentroid.x - last.x)
            let deltaNormY = Double(currentCentroid.y - last.y)

            let dx = deltaNormX * scale
            let dy = deltaNormY * scale

            // Compute instantaneous velocity in points/second
            let vx: Double
            let vy: Double
            if abs(driverVx) > 1e-4 || abs(driverVy) > 1e-4 {
                // Driver velocity reported in normalized units per second
                vx = driverVx * scale
                vy = driverVy * scale
            } else {
                // Finite difference fallback
                vx = dx / dt
                vy = dy / dt
            }

            // Smooth release velocity buffer with exponential moving average (alpha = 0.7)
            let alpha = 0.7
            lastVelocity = (
                vx: alpha * vx + (1.0 - alpha) * lastVelocity.vx,
                vy: alpha * vy + (1.0 - alpha) * lastVelocity.vy
            )

            lastCentroid = currentCentroid
            lastTimestamp = timestamp
            trackingFingerCount = activeCount

            gestureEngine.touchMoved(
                dx: dx,
                dy: dy,
                vx: lastVelocity.vx,
                vy: lastVelocity.vy,
                fingerCount: activeCount,
                timestamp: timestamp
            )
        }
    }

    // MARK: - Test Injection APIs

    /// Allows test suites to inject contact frames deterministically without physical hardware.
    public func injectTestFrame(
        contacts: [OmniTouchContact],
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime,
        frameID: Int = 0
    ) {
        contacts.withUnsafeBufferPointer { buffer in
            handleTouchFrame(
                contacts: buffer.baseAddress,
                count: buffer.count,
                timestamp: timestamp,
                frameID: frameID
            )
        }
    }

    /// Convenience alias for injectTestFrame.
    public func injectTouchFrame(
        contacts: [OmniTouchContact],
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        injectTestFrame(contacts: contacts, timestamp: timestamp)
    }
}

// MARK: - @convention(c) Trampoline Function

private func omniTouchFrameTrampoline(
    userData: UnsafeMutableRawPointer?,
    contacts: UnsafePointer<OmniTouchContact>?,
    contactCount: Int32,
    timestamp: Double,
    frameID: Int32
) {
    guard let userData else { return }
    let listener = Unmanaged<HardwareTouchListener>.fromOpaque(userData).takeUnretainedValue()
    listener.handleTouchFrame(
        contacts: contacts,
        count: Int(contactCount),
        timestamp: timestamp,
        frameID: Int(frameID)
    )
}

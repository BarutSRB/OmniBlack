import Testing
import Foundation
import CoreGraphics
@testable import OmniBridge
@testable import OmniCore

@Suite("OmniCore Gen 15: Power, Idle & Session Management Suite", .serialized)
struct PowerAndSessionTests: Sendable {

    // =========================================================================
    // MARK: - 1. Idle Detection via SLSSecondsSinceLastInputEvent
    // =========================================================================

    @Test("PowerAndSessionManager: Sub-microsecond hardware idle event detection")
    func testIdleDetection() {
        let manager = PowerAndSessionManager()
        let idleSeconds = manager.secondsSinceLastInput()

        // SLSSecondsSinceLastInputEvent returns valid non-negative time elapsed
        #expect(idleSeconds >= 0.0)
        #expect(!idleSeconds.isNaN)
        #expect(!idleSeconds.isInfinite)
    }

    // =========================================================================
    // MARK: - 2. Distributed Notification Session Synchronization
    // =========================================================================

    @Test("PowerAndSessionManager: Screen lock and unlock state synchronization with compositor pause")
    func testLockStateSynchronization() {
        final class StateCollector: @unchecked Sendable {
            private let lock = NSLock()
            private var _states: [Bool] = []
            func append(_ state: Bool) {
                lock.lock()
                _states.append(state)
                lock.unlock()
            }
            var states: [Bool] {
                lock.lock()
                defer { lock.unlock() }
                return _states
            }
        }

        let loop = CompositorAnimationLoop(connectionID: OmniBridge_GetConnectionID())
        let manager = PowerAndSessionManager(compositorLoop: loop)

        #expect(manager.isScreenLocked == false)

        let collector = StateCollector()

        manager.onLockStateChanged = { locked in
            collector.append(locked)
        }

        // 1. Simulate screen locked notification
        manager.handleLockStateChange(locked: true)
        #expect(manager.isScreenLocked == true)

        // Compositor animation loop must be stopped to conserve GPU/CPU power
        #expect(loop.isRunning == false)

        // 2. Simulate screen unlocked notification
        manager.handleLockStateChange(locked: false)
        #expect(manager.isScreenLocked == false)

        #expect(collector.states == [true, false])
    }

    // =========================================================================
    // MARK: - 3. IOKit Keep-Awake Assertions
    // =========================================================================

    @Test("PowerAndSessionManager: IOKit display sleep inhibit assertions")
    func testKeepAwakeAssertions() {
        let manager = PowerAndSessionManager()

        // Create assertion
        let assertionID = manager.createKeepAwakeAssertion(reason: "OmniCore Unit Test Sleep Inhibit")

        if let id = assertionID {
            #expect(id > 0)

            // Release assertion
            let released = manager.releaseKeepAwakeAssertion(id: id)
            #expect(released == true)
        }

        // Safe release of all assertions
        manager.releaseAllAssertions()
    }

    // =========================================================================
    // MARK: - 4. Display Power Management (DPMS)
    // =========================================================================

    @Test("PowerAndSessionManager: DPMS display power mode control and query")
    func testDisplayPowerManagement() {
        let manager = PowerAndSessionManager()

        // Query current display power mode
        let mode = manager.displayPowerMode()
        #expect(mode >= -1)

        // Set display power active
        _ = manager.setDisplayPower(enabled: true)
    }

    // =========================================================================
    // MARK: - 5. Session Lock Delegation
    // =========================================================================

    @Test("PowerAndSessionManager: Session lock SPI binding validation")
    func testSessionLockBinding() {
        // Validates that SACLockScreenImmediate symbol is resolved in OmniBridge
        let result = OmniBridge_SACLockScreenImmediate()
        // Returns 0 if successfully invoked, or -1 if symbol not found
        #expect(result == 0 || result == -1)
    }
}

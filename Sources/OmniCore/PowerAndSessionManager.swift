import Foundation
import CoreGraphics
import OmniBridge

// =============================================================================
// MARK: - PowerAndSessionManager
// =============================================================================

/// Manages native macOS session locking, distributed lock-state synchronization,
/// sub-microsecond hardware idle detection, keep-awake display assertions,
/// DPMS display power modes, and system sleep transitions.
public final class PowerAndSessionManager: @unchecked Sendable {

    public static let shared = PowerAndSessionManager()

    private let stateLock = NSLock()
    private var _isScreenLocked: Bool = false
    private var lockObserverTokens: [NSObjectProtocol] = []
    private var activeAssertions: Set<UInt32> = []

    /// Handler invoked whenever the screen lock status changes.
    public var onLockStateChanged: (@Sendable (Bool) -> Void)?

    /// Optional reference to compositor animation loop for automatic pausing/resuming.
    public weak var compositorLoop: CompositorAnimationLoop?

    /// Whether the current macOS user session is locked.
    public var isScreenLocked: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _isScreenLocked
    }

    public init(compositorLoop: CompositorAnimationLoop? = nil) {
        self.compositorLoop = compositorLoop
        startObserving()
    }

    deinit {
        stopObserving()
        releaseAllAssertions()
    }

    // MARK: - Session Lock & Distributed Notifications

    /// Engages native macOS session locking immediately via `login.framework`'s `SACLockScreenImmediate`.
    @discardableResult
    public func lockSession() -> Bool {
        let result = OmniBridge_SACLockScreenImmediate()
        return result == 0
    }

    /// Registers distributed notification observers for macOS lock and unlock events.
    public func startObserving() {
        stateLock.lock()
        defer { stateLock.unlock() }

        guard lockObserverTokens.isEmpty else { return }

        let center = DistributedNotificationCenter.default()

        let lockToken = center.addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleLockStateChange(locked: true)
        }

        let unlockToken = center.addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleLockStateChange(locked: false)
        }

        lockObserverTokens = [lockToken, unlockToken]
    }

    /// Removes distributed notification observers.
    public func stopObserving() {
        stateLock.lock()
        defer { stateLock.unlock() }

        let center = DistributedNotificationCenter.default()
        for token in lockObserverTokens {
            center.removeObserver(token)
        }
        lockObserverTokens.removeAll()
    }

    /// Handles a detected screen lock or unlock event.
    public func handleLockStateChange(locked: Bool) {
        stateLock.lock()
        _isScreenLocked = locked
        let handler = onLockStateChanged
        let loop = compositorLoop
        stateLock.unlock()

        if locked {
            // Suspend 120Hz display link animation loop while screen is locked to conserve GPU/CPU power
            loop?.stop()
        } else {
            // Resume display link compositor loop on session restore
            loop?.startIfNeeded()
        }

        handler?(locked)
    }

    // MARK: - Idle Detection

    /// Returns the number of seconds elapsed since the last hardware user input event
    /// (keyboard, mouse, or trackpad) by querying SkyLight's shared scoreboard buffer in ~10ns.
    public func secondsSinceLastInput() -> Double {
        let cid = OmniBridge_GetConnectionID()
        return OmniBridge_SecondsSinceLastInputEvent(cid)
    }

    // MARK: - Keep-Awake Assertions (IOKit)

    /// Creates an IOKit power assertion preventing display sleep.
    ///
    /// - Parameter reason: Descriptive string logged in system power management telemetry (`pmset -g assertions`).
    /// - Returns: The allocated assertion ID, or `nil` on failure.
    @discardableResult
    public func createKeepAwakeAssertion(reason: String = "OmniBlack Session Inhibit Sleep") -> UInt32? {
        var assertionID: UInt32 = 0
        let cfReason = reason as CFString
        let kr = OmniBridge_CreateKeepAwakeAssertion(cfReason, &assertionID)

        if kr == 0 && assertionID != 0 {
            stateLock.lock()
            activeAssertions.insert(assertionID)
            stateLock.unlock()
            return assertionID
        }
        return nil
    }

    /// Releases a previously allocated IOKit power assertion.
    @discardableResult
    public func releaseKeepAwakeAssertion(id: UInt32) -> Bool {
        stateLock.lock()
        activeAssertions.remove(id)
        stateLock.unlock()

        let kr = OmniBridge_ReleaseKeepAwakeAssertion(id)
        return kr == 0
    }

    /// Releases all active keep-awake assertions held by this manager.
    public func releaseAllAssertions() {
        stateLock.lock()
        let assertions = activeAssertions
        activeAssertions.removeAll()
        stateLock.unlock()

        for id in assertions {
            OmniBridge_ReleaseKeepAwakeAssertion(id)
        }
    }

    // MARK: - Display Power Management (DPMS)

    /// Controls display power mode (DPMS) via `DisplayServicesSetPowerMode` or `SLSDisplayManagerRequestDisplaysIdle`.
    ///
    /// - Parameters:
    ///   - enabled: `true` to wake displays (DPMS on); `false` to put displays into standby / power down (DPMS off).
    ///   - displayID: Target display ID (defaults to primary screen).
    /// - Returns: Whether the operation succeeded.
    @discardableResult
    public func setDisplayPower(enabled: Bool, displayID: CGDirectDisplayID? = nil) -> Bool {
        let did = displayID ?? CGMainDisplayID()
        if enabled {
            let err = OmniBridge_SetDisplayPowerMode(did, 1 /* active */)
            return err == .success
        } else {
            let err = OmniBridge_SetDisplayPowerMode(did, 0 /* standby */)
            if err == .success { return true }
            // Fallback to SkyLight global display idle request
            let idleErr = OmniBridge_RequestDisplaysIdle()
            return idleErr == .success
        }
    }

    /// Queries the current power mode of the specified display.
    ///
    /// - Parameter displayID: Target display ID.
    /// - Returns: Power mode code (e.g. 1 = on, 0 = off), or -1 if unsupported.
    public func displayPowerMode(displayID: CGDirectDisplayID? = nil) -> Int {
        let did = displayID ?? CGMainDisplayID()
        return Int(OmniBridge_GetDisplayPowerMode(did))
    }

    // MARK: - System Suspend / Sleep

    /// Puts the host macOS system to sleep immediately via `IOPMSleepSystem`.
    @discardableResult
    public func sleepSystem() -> Bool {
        let kr = OmniBridge_SleepSystem()
        return kr == 0
    }
}

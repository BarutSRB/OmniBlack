import Foundation
import CoreFoundation

/// Manages disarming and deterministic restoration of native macOS 15+ (Sequoia / macOS 27)
/// edge-drag and window margin tiling via `com.apple.WindowManager` preferences.
///
/// Native macOS tiling interferes with OmniBlack's compositor gestures, Dwindle layout,
/// and border calculations by snapping windows unexpectedly when dragged near display edges.
public final class NativeTilingDisarmManager: @unchecked Sendable {
    public static let shared = NativeTilingDisarmManager()

    private let lock = NSLock()
    public static let domain: String = "com.apple.WindowManager"

    /// Target preference keys responsible for native macOS 15+ edge-drag tiling behavior.
    public static let tilingKeys: [String] = [
        "EnableTilingByEdgeDrag",
        "EnableTopTilingByEdgeDrag",
        "EnableTilingOptionAccelerator",
        "EnableTiledWindowMargins"
    ]
    public static let managedKeys = tilingKeys

    private var savedPreferences: [String: Bool] = [:]
    private var isDisarmed: Bool = false

    public init() {}

    deinit {
        restore()
    }

    /// Disarms macOS 15+ native edge-drag tiling and window margins, preserving previous user preferences.
    ///
    /// - Returns: True if preferences were synchronized successfully.
    @discardableResult
    public func disarm() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let domainCF = Self.domain as CFString

        // 1. Record existing user preferences
        for key in Self.tilingKeys {
            let keyCF = key as CFString
            let val = CFPreferencesCopyAppValue(keyCF, domainCF)
            if let boolVal = val as? Bool {
                savedPreferences[key] = boolVal
            } else if let numVal = val as? NSNumber {
                savedPreferences[key] = numVal.boolValue
            } else {
                // If not set in preferences, default on macOS 15+ is true
                savedPreferences[key] = true
            }
            // 2. Disable preference
            CFPreferencesSetAppValue(keyCF, kCFBooleanFalse, domainCF)
        }

        let syncResult = CFPreferencesAppSynchronize(domainCF)
        isDisarmed = true
        return syncResult
    }

    /// Restores previously recorded user preferences for native macOS tiling.
    ///
    /// - Returns: True if preferences were synchronized successfully.
    @discardableResult
    public func restore() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard !savedPreferences.isEmpty else {
            isDisarmed = false
            return true
        }

        let domainCF = Self.domain as CFString

        for (key, val) in savedPreferences {
            let keyCF = key as CFString
            let cfBool: CFBoolean = val ? kCFBooleanTrue : kCFBooleanFalse
            CFPreferencesSetAppValue(keyCF, cfBool, domainCF)
        }

        let syncResult = CFPreferencesAppSynchronize(domainCF)
        savedPreferences.removeAll()
        isDisarmed = false
        return syncResult
    }

    /// True if native tiling has been disarmed by this manager.
    public var isCurrentlyDisarmed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isDisarmed
    }

    /// Alias for isCurrentlyDisarmed.
    public var isDisarmedState: Bool {
        return isCurrentlyDisarmed
    }

    /// Disarms native tiling preferences.
    @discardableResult
    public func disarmNativeTiling() -> Bool {
        return disarm()
    }

    /// Restores native tiling preferences.
    @discardableResult
    public func restoreNativeTiling() -> Bool {
        return restore()
    }

    /// Dictionary of recorded original settings prior to disarming.
    public var savedSettings: [String: Bool] {
        lock.lock()
        defer { lock.unlock() }
        return savedPreferences
    }
}

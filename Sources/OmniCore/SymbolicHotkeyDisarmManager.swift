import Foundation
import CoreGraphics
import OmniBridge

/// Manages the disarming and deterministic restoration of native macOS symbolic hotkeys
/// (such as Mission Control, Exposé, Show Desktop, and Spaces navigation) that conflict
/// with OmniBlack's compositor navigation, overview grid, and workspace management.
public final class SymbolicHotkeyDisarmManager: @unchecked Sendable {
    public static let shared = SymbolicHotkeyDisarmManager()

    private let lock = NSLock()
    private var previouslyEnabledHotkeys: Set<UInt32> = []
    private var isDisarmed: Bool = false

    /// Standard conflicting Mission Control, Exposé, and Space switching shortcuts:
    /// - 32: Mission Control (Ctrl+Up)
    /// - 33: Application Windows / Exposé (Ctrl+Down)
    /// - 34: Show Desktop (F11 / Cmd+F3)
    /// - 79: Move left a space (Ctrl+Left)
    /// - 80: Move right a space (Ctrl+Right)
    /// - 81..85: Switch to Desktop 1..5 (Ctrl+1..5)
    public static let defaultConflictingHotkeyIDs: [UInt32] = [
        32, 33, 34, 79, 80, 81, 82, 83, 84, 85
    ]

    public init() {}

    deinit {
        restoreAll()
    }

    /// Disarms specified conflicting symbolic hotkeys after recording their current enabled state.
    ///
    /// - Parameter hotkeyIDs: Array of symbolic hotkey IDs to disarm.
    /// - Returns: List of hotkey IDs that were actually enabled and successfully disarmed.
    @discardableResult
    public func disarmConflictingHotkeys(_ hotkeyIDs: [UInt32] = defaultConflictingHotkeyIDs) -> [UInt32] {
        lock.lock()
        defer { lock.unlock() }

        var disarmed: [UInt32] = []
        for id in hotkeyIDs {
            if OmniBridge_IsSymbolicHotKeyEnabled(id) {
                previouslyEnabledHotkeys.insert(id)
                let err = OmniBridge_SetSymbolicHotKeyEnabled(id, false)
                if err == .success {
                    disarmed.append(id)
                }
            }
        }
        isDisarmed = true
        return disarmed
    }

    /// Restores all previously disarmed symbolic hotkeys back to enabled state.
    ///
    /// - Returns: List of hotkey IDs successfully restored.
    @discardableResult
    public func restoreAll() -> [UInt32] {
        lock.lock()
        defer { lock.unlock() }

        guard !previouslyEnabledHotkeys.isEmpty else {
            isDisarmed = false
            return []
        }

        var restored: [UInt32] = []
        for id in previouslyEnabledHotkeys {
            let err = OmniBridge_SetSymbolicHotKeyEnabled(id, true)
            if err == .success {
                restored.append(id)
            }
        }
        previouslyEnabledHotkeys.removeAll()
        isDisarmed = false
        return restored
    }

    /// Queries the keycode and modifier mask for a given symbolic hotkey.
    public func queryHotKeyValue(for hotkeyID: UInt32) -> (key: UInt32, mods: UInt32)? {
        var key: UInt32 = 0
        var mods: UInt32 = 0
        let err = OmniBridge_GetSymbolicHotKeyValue(hotkeyID, &key, &mods)
        guard err == .success else { return nil }
        return (key, mods)
    }

    /// Batch queries enabled states for an array of hotkey IDs.
    public func queryStates(for hotkeyIDs: [UInt32]) -> [UInt32: Bool] {
        guard !hotkeyIDs.isEmpty, hotkeyIDs.count <= 256 else { return [:] }
        var keys = [UInt16](repeating: 0, count: hotkeyIDs.count)
        var mods = [UInt32](repeating: 0, count: hotkeyIDs.count)
        var states = [Bool](repeating: false, count: hotkeyIDs.count)

        let err = hotkeyIDs.withUnsafeBufferPointer { idPtr in
            keys.withUnsafeMutableBufferPointer { keyPtr in
                mods.withUnsafeMutableBufferPointer { modPtr in
                    states.withUnsafeMutableBufferPointer { statePtr in
                        OmniBridge_GetSymbolicHotKeyValuesAndStates(
                            idPtr.baseAddress,
                            UInt32(hotkeyIDs.count),
                            keyPtr.baseAddress,
                            modPtr.baseAddress,
                            statePtr.baseAddress
                        )
                    }
                }
            }
        }

        guard err == .success else {
            // Fallback to individual queries
            var result: [UInt32: Bool] = [:]
            for id in hotkeyIDs {
                result[id] = OmniBridge_IsSymbolicHotKeyEnabled(id)
            }
            return result
        }

        var result: [UInt32: Bool] = [:]
        for (i, id) in hotkeyIDs.enumerated() {
            result[id] = states[i]
        }
        return result
    }

    /// True if conflicting hotkeys have been disarmed by this manager.
    public var isCurrentlyDisarmed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isDisarmed
    }

    /// Set of hotkey IDs currently disarmed and pending restoration.
    public var disarmedHotkeyIDs: [UInt32] {
        lock.lock()
        defer { lock.unlock() }
        return Array(previouslyEnabledHotkeys).sorted()
    }

    /// Set of hotkey IDs currently disarmed and pending restoration.
    public var activeDisarmedHotkeys: Set<UInt32> {
        lock.lock()
        defer { lock.unlock() }
        return previouslyEnabledHotkeys
    }

    /// Restores all previously disarmed symbolic hotkeys back to enabled state.
    @discardableResult
    public func restoreAllHotkeys() -> [UInt32] {
        return restoreAll()
    }
}

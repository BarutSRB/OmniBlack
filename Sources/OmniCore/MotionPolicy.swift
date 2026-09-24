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

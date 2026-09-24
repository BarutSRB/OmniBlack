import Foundation
import CoreGraphics

// =============================================================================
// MARK: - BorderColors
// =============================================================================

/// Encapsulates active and optional inactive border colors in 32-bit ARGB/RGBA format.
public struct BorderColors: Sendable, Hashable, Equatable, Codable {
    public var active: UInt32
    public var inactive: UInt32?

    public init(active: UInt32, inactive: UInt32? = nil) {
        self.active = active
        self.inactive = inactive
    }

    /// Parses color strings like `#RRGGBB`, `0xRRGGBB`, `#AARRGGBB`, `0xAARRGGBB`,
    /// or space-separated active and inactive colors.
    public init?(hex: String) {
        let parts = hex.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = parts.first, let activeVal = Self.parseSingleColor(first) else {
            return nil
        }
        self.active = activeVal
        if parts.count > 1, let inactiveVal = Self.parseSingleColor(parts[1]) {
            self.inactive = inactiveVal
        } else {
            self.inactive = nil
        }
    }

    private static func parseSingleColor(_ string: String) -> UInt32? {
        var str = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if str.hasPrefix("#") {
            str = String(str.dropFirst())
        } else if str.hasPrefix("0x") {
            str = String(str.dropFirst(2))
        }

        guard let val = UInt32(str, radix: 16) else { return nil }
        // If 6 hex digits (RRGGBB), add full alpha (0xFF000000)
        if str.count == 6 {
            return 0xFF000000 | val
        }
        return val
    }
}

// =============================================================================
// MARK: - WindowRuleCriteria
// =============================================================================

/// Criteria evaluated against candidate windows to determine whether a rule applies.
public struct WindowRuleCriteria: Sendable, Hashable, Equatable, Codable {
    /// Bundle identifier regex (e.g. `^com\.apple\.Terminal$`).
    public var appID: String?

    /// Application localized name regex (e.g. `^kitty$`).
    public var appName: String?

    /// Window title regex (e.g. `^scratchpad.*$`).
    public var title: String?

    /// Window title at discovery time regex.
    public var initialTitle: String?

    /// Matches whether window is currently floating.
    public var isFloating: Bool?

    /// Matches whether window is currently fullscreen.
    public var isFullscreen: Bool?

    /// Matches current workspace identifier or special workspace name.
    public var workspace: String?

    /// Matches custom metadata tag attached to the window.
    public var tag: String?

    public init(
        appID: String? = nil,
        appName: String? = nil,
        title: String? = nil,
        initialTitle: String? = nil,
        isFloating: Bool? = nil,
        isFullscreen: Bool? = nil,
        workspace: String? = nil,
        tag: String? = nil
    ) {
        self.appID = appID
        self.appName = appName
        self.title = title
        self.initialTitle = initialTitle
        self.isFloating = isFloating
        self.isFullscreen = isFullscreen
        self.workspace = workspace
        self.tag = tag
    }

    public var isEmpty: Bool {
        appID == nil && appName == nil && title == nil && initialTitle == nil &&
        isFloating == nil && isFullscreen == nil && workspace == nil && tag == nil
    }
}

// =============================================================================
// MARK: - WindowRuleEffects
// =============================================================================

/// Static and dynamic property overrides applied when a window matches a rule.
public struct WindowRuleEffects: Sendable, Equatable, Codable {
    public var floating: Bool?
    public var workspace: String?
    public var size: CGSize?
    public var position: CGPoint?
    public var center: Bool?
    public var noInitialFocus: Bool?
    public var splitRatio: Double?
    public var columnWidth: ColumnWidth?
    public var animationStyle: AnimationStyle?
    public var noAnim: Bool?
    public var opacity: Float?
    public var inactiveOpacity: Float?
    public var borderWidth: CGFloat?
    public var borderColor: BorderColors?
    public var noBorder: Bool?
    public var tag: String?
    public var ignore: Bool?

    public init(
        floating: Bool? = nil,
        workspace: String? = nil,
        size: CGSize? = nil,
        position: CGPoint? = nil,
        center: Bool? = nil,
        noInitialFocus: Bool? = nil,
        splitRatio: Double? = nil,
        columnWidth: ColumnWidth? = nil,
        animationStyle: AnimationStyle? = nil,
        noAnim: Bool? = nil,
        opacity: Float? = nil,
        inactiveOpacity: Float? = nil,
        borderWidth: CGFloat? = nil,
        borderColor: BorderColors? = nil,
        noBorder: Bool? = nil,
        tag: String? = nil,
        ignore: Bool? = nil
    ) {
        self.floating = floating
        self.workspace = workspace
        self.size = size
        self.position = position
        self.center = center
        self.noInitialFocus = noInitialFocus
        self.splitRatio = splitRatio
        self.columnWidth = columnWidth
        self.animationStyle = animationStyle
        self.noAnim = noAnim
        self.opacity = opacity
        self.inactiveOpacity = inactiveOpacity
        self.borderWidth = borderWidth
        self.borderColor = borderColor
        self.noBorder = noBorder
        self.tag = tag
        self.ignore = ignore
    }

    /// Merges another set of effects, overriding non-nil properties.
    public mutating func merge(with other: WindowRuleEffects) {
        if let f = other.floating { self.floating = f }
        if let ws = other.workspace { self.workspace = ws }
        if let s = other.size { self.size = s }
        if let p = other.position { self.position = p }
        if let c = other.center { self.center = c }
        if let n = other.noInitialFocus { self.noInitialFocus = n }
        if let sr = other.splitRatio { self.splitRatio = sr }
        if let cw = other.columnWidth { self.columnWidth = cw }
        if let a = other.animationStyle { self.animationStyle = a }
        if let na = other.noAnim { self.noAnim = na }
        if let op = other.opacity { self.opacity = op }
        if let iop = other.inactiveOpacity { self.inactiveOpacity = iop }
        if let bw = other.borderWidth { self.borderWidth = bw }
        if let bc = other.borderColor { self.borderColor = bc }
        if let nb = other.noBorder { self.noBorder = nb }
        if let t = other.tag { self.tag = t }
        if let ig = other.ignore { self.ignore = ig }
    }
}

// =============================================================================
// MARK: - WindowRuleV2
// =============================================================================

/// An individual declarative window rule combining criteria and effects.
public struct WindowRuleV2: Sendable, Equatable, Identifiable, Codable {
    public let id: UUID
    public let rawRule: String
    public let effects: WindowRuleEffects
    public let criteria: WindowRuleCriteria

    public init(
        id: UUID = UUID(),
        rawRule: String,
        effects: WindowRuleEffects,
        criteria: WindowRuleCriteria
    ) {
        self.id = id
        self.rawRule = rawRule
        self.effects = effects
        self.criteria = criteria
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case rawRule = "raw_rule"
        case effects
        case criteria
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.rawRule = (try? container.decode(String.self, forKey: .rawRule)) ?? ""
        self.effects = (try? container.decode(WindowRuleEffects.self, forKey: .effects)) ?? WindowRuleEffects()
        self.criteria = (try? container.decode(WindowRuleCriteria.self, forKey: .criteria)) ?? WindowRuleCriteria()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(rawRule, forKey: .rawRule)
        try container.encode(effects, forKey: .effects)
        try container.encode(criteria, forKey: .criteria)
    }
}

// =============================================================================
// MARK: - ColumnWidth Description
// =============================================================================

extension ColumnWidth: CustomStringConvertible {
    public var description: String {
        switch self {
        case .presetOneThird: return "1/3"
        case .presetOneHalf: return "1/2"
        case .presetTwoThirds: return "2/3"
        case .presetFull: return "1/1"
        case .proportion(let p):
            if abs(p - 1.0 / 3.0) < 0.001 { return "1/3" }
            if abs(p - 0.5) < 0.001 { return "1/2" }
            if abs(p - 2.0 / 3.0) < 0.001 { return "2/3" }
            if abs(p - 1.0) < 0.001 { return "1/1" }
            return "\(p)"
        case .fixed(let f):
            return "\(f)"
        }
    }
}

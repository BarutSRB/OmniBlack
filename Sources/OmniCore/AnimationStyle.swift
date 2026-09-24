import Foundation
import CoreGraphics

// =============================================================================
// MARK: - SlideDirection
// =============================================================================

/// Specifies the directional vector for slide animations.
public enum SlideDirection: String, Sendable, Hashable, Equatable, Codable, CaseIterable {
    case auto
    case top
    case bottom
    case left
    case right

    public init?(parsing string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch trimmed {
        case "auto", "default":
            self = .auto
        case "top", "up":
            self = .top
        case "bottom", "down":
            self = .bottom
        case "left":
            self = .left
        case "right":
            self = .right
        default:
            return nil
        }
    }
}

// =============================================================================
// MARK: - AnimationStyle
// =============================================================================

/// Parameterized window animation styles matching Hyprland's dynamic motion semantics.
public enum AnimationStyle: Sendable, Hashable, Equatable, Codable {
    /// Window scales smoothly from/to a centered fraction of its goal size with opacity fade.
    case popin(minPercent: Double)

    /// Window slides in/out across the specified monitor edge with full opacity.
    case slide(direction: SlideDirection)

    /// Window slides in/out across the specified monitor edge while simultaneously fading opacity.
    case slideFade(direction: SlideDirection)

    /// Window transitions opacity in place with zero spatial motion.
    case fade

    /// Window collapses vertically into a thin horizontal slit at its vertical midpoint.
    case gnomed

    /// Standard default popin animation style.
    public static let `default`: AnimationStyle = .popin(minPercent: 0.87)

    // MARK: - Parsing

    /// Parses an `AnimationStyle` from a configuration or rule string.
    /// Examples:
    /// - `"popin"` -> `.popin(minPercent: 0.87)`
    /// - `"popin 80%"` / `"popin 0.8"` -> `.popin(minPercent: 0.8)`
    /// - `"slide"` / `"slide auto"` -> `.slide(direction: .auto)`
    /// - `"slide bottom"` -> `.slide(direction: .bottom)`
    /// - `"slidefade"` / `"slidefade auto"` -> `.slideFade(direction: .auto)`
    /// - `"slidefade left"` -> `.slideFade(direction: .left)`
    /// - `"fade"` -> `.fade`
    /// - `"gnomed"` / `"gnome"` -> `.gnomed`
    public static func parse(string: String) -> AnimationStyle? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace })
        guard let first = tokens.first else { return nil }
        let command = first.lowercased()

        switch command {
        case "popin":
            if tokens.count > 1 {
                let rawArg = String(tokens[1]).trimmingCharacters(in: .whitespacesAndNewlines)
                if rawArg.hasSuffix("%"), let val = Double(rawArg.dropLast()) {
                    let clamped = max(0.01, min(1.0, val / 100.0))
                    return .popin(minPercent: clamped)
                } else if let val = Double(rawArg) {
                    let p = val > 1.0 ? val / 100.0 : val
                    let clamped = max(0.01, min(1.0, p))
                    return .popin(minPercent: clamped)
                }
            }
            return .popin(minPercent: 0.87)

        case "slide":
            if tokens.count > 1 {
                let dirStr = String(tokens[1])
                let dir = SlideDirection(parsing: dirStr) ?? .auto
                return .slide(direction: dir)
            }
            return .slide(direction: .auto)

        case "slidefade":
            if tokens.count > 1 {
                let dirStr = String(tokens[1])
                let dir = SlideDirection(parsing: dirStr) ?? .auto
                return .slideFade(direction: dir)
            }
            return .slideFade(direction: .auto)

        case "fade":
            return .fade

        case "gnomed", "gnome":
            return .gnomed

        default:
            return nil
        }
    }

    public init?(parsing string: String) {
        guard let parsed = AnimationStyle.parse(string: string) else { return nil }
        self = parsed
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case type
        case minPercent = "min_percent"
        case direction
    }

    public init(from decoder: Decoder) throws {
        if let singleValue = try? decoder.singleValueContainer(),
           let stringVal = try? singleValue.decode(String.self) {
            if let parsed = AnimationStyle.parse(string: stringVal) {
                self = parsed
                return
            }
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type).lowercased()
        switch type {
        case "popin":
            let minPercent = (try? container.decode(Double.self, forKey: .minPercent)) ?? 0.87
            self = .popin(minPercent: minPercent)
        case "slide":
            let dir = (try? container.decode(SlideDirection.self, forKey: .direction)) ?? .auto
            self = .slide(direction: dir)
        case "slidefade":
            let dir = (try? container.decode(SlideDirection.self, forKey: .direction)) ?? .auto
            self = .slideFade(direction: dir)
        case "fade":
            self = .fade
        case "gnomed", "gnome":
            self = .gnomed
        default:
            self = .default
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .popin(let minPercent):
            try container.encode("popin", forKey: .type)
            try container.encode(minPercent, forKey: .minPercent)
        case .slide(let direction):
            try container.encode("slide", forKey: .type)
            try container.encode(direction, forKey: .direction)
        case .slideFade(let direction):
            try container.encode("slideFade", forKey: .type)
            try container.encode(direction, forKey: .direction)
        case .fade:
            try container.encode("fade", forKey: .type)
        case .gnomed:
            try container.encode("gnomed", forKey: .type)
        }
    }

    public var description: String {
        switch self {
        case .popin(let p):
            let pct = Int(round(p * 100))
            return "popin \(pct)%"
        case .slide(let d):
            return "slide \(d.rawValue)"
        case .slideFade(let d):
            return "slidefade \(d.rawValue)"
        case .fade:
            return "fade"
        case .gnomed:
            return "gnomed"
        }
    }
}

// =============================================================================
// MARK: - WindowAnimationGeometry
// =============================================================================

/// Encapsulates the initial and target 5D geometry and alpha states for entrance and exit transitions.
public struct WindowAnimationGeometry: Sendable, Equatable {
    public let fromRect: CGRect
    public let toRect: CGRect
    public let fromAlpha: Float
    public let toAlpha: Float

    // Aliases for initial/target naming
    public var initialRect: CGRect { fromRect }
    public var targetRect: CGRect { toRect }
    public var initialAlpha: Float { fromAlpha }
    public var targetAlpha: Float { toAlpha }

    public init(fromRect: CGRect, toRect: CGRect, fromAlpha: Float, toAlpha: Float) {
        self.fromRect = Self.sanitize(fromRect)
        self.toRect = Self.sanitize(toRect)
        self.fromAlpha = Self.sanitizeAlpha(fromAlpha)
        self.toAlpha = Self.sanitizeAlpha(toAlpha)
    }

    public init(initialRect: CGRect, targetRect: CGRect, initialAlpha: Float = 0.0, targetAlpha: Float = 1.0) {
        self.init(fromRect: initialRect, toRect: targetRect, fromAlpha: initialAlpha, toAlpha: targetAlpha)
    }

    // MARK: - Edge Detection & Offsets

    /// Resolves `.auto` to the closest monitor edge using Manhattan perpendicular distance from window center.
    /// In case of ties, deterministic priority order is: bottom -> left -> right -> top.
    public static func resolveDirection(
        _ direction: SlideDirection,
        for rect: CGRect,
        in monitorBounds: CGRect
    ) -> SlideDirection {
        guard direction == .auto else { return direction }

        let safeMon = monitorBounds.isEmpty ? CGRect(x: 0, y: 0, width: 1920, height: 1080) : monitorBounds
        let midX = rect.midX
        let midY = rect.midY

        let distTop = abs(midY - safeMon.minY)
        let distRight = abs(safeMon.maxX - midX)
        let distBottom = abs(safeMon.maxY - midY)
        let distLeft = abs(midX - safeMon.minX)

        let minDist = min(distTop, distRight, distBottom, distLeft)

        if minDist == distBottom {
            return .bottom
        } else if minDist == distLeft {
            return .left
        } else if minDist == distRight {
            return .right
        } else {
            return .top
        }
    }

    /// Computes the offscreen projection rectangle for a given edge.
    public static func edgeOffsetRect(
        for direction: SlideDirection,
        rect: CGRect,
        in monitorBounds: CGRect
    ) -> CGRect {
        let safeMon = monitorBounds.isEmpty ? CGRect(x: 0, y: 0, width: 1920, height: 1080) : monitorBounds
        let dir = resolveDirection(direction, for: rect, in: safeMon)

        switch dir {
        case .bottom:
            return CGRect(x: rect.origin.x, y: safeMon.maxY, width: rect.width, height: rect.height)
        case .top:
            return CGRect(x: rect.origin.x, y: safeMon.minY - rect.height, width: rect.width, height: rect.height)
        case .left:
            return CGRect(x: safeMon.minX - rect.width, y: rect.origin.y, width: rect.width, height: rect.height)
        case .right:
            return CGRect(x: safeMon.maxX, y: rect.origin.y, width: rect.width, height: rect.height)
        case .auto:
            return CGRect(x: rect.origin.x, y: safeMon.maxY, width: rect.width, height: rect.height)
        }
    }

    // MARK: - Factory Methods

    /// Computes entrance geometry for a window arriving at `goalRect`.
    public static func makeEntrance(
        goalRect: CGRect,
        displayBounds: CGRect,
        style: AnimationStyle,
        targetAlpha: Float = 1.0
    ) -> WindowAnimationGeometry {
        let safeGoal = sanitize(goalRect)
        let safeDisplay = displayBounds.isEmpty ? CGRect(x: 0, y: 0, width: 1920, height: 1080) : displayBounds
        let safeTargetAlpha = sanitizeAlpha(targetAlpha)

        switch style {
        case .popin(let minPercent):
            let p = max(0.01, min(1.0, minPercent))
            let w = max(5.0, safeGoal.width * CGFloat(p))
            let h = max(5.0, safeGoal.height * CGFloat(p))
            let x = safeGoal.origin.x + (safeGoal.width - w) / 2.0
            let y = safeGoal.origin.y + (safeGoal.height - h) / 2.0
            let from = CGRect(x: x, y: y, width: w, height: h)
            return WindowAnimationGeometry(fromRect: from, toRect: safeGoal, fromAlpha: 0.0, toAlpha: safeTargetAlpha)

        case .slide(let direction):
            let from = edgeOffsetRect(for: direction, rect: safeGoal, in: safeDisplay)
            return WindowAnimationGeometry(fromRect: from, toRect: safeGoal, fromAlpha: safeTargetAlpha, toAlpha: safeTargetAlpha)

        case .slideFade(let direction):
            let from = edgeOffsetRect(for: direction, rect: safeGoal, in: safeDisplay)
            return WindowAnimationGeometry(fromRect: from, toRect: safeGoal, fromAlpha: 0.0, toAlpha: safeTargetAlpha)

        case .fade:
            return WindowAnimationGeometry(fromRect: safeGoal, toRect: safeGoal, fromAlpha: 0.0, toAlpha: safeTargetAlpha)

        case .gnomed:
            let collapsed = CGRect(x: safeGoal.origin.x, y: safeGoal.origin.y + safeGoal.height / 2.0, width: safeGoal.width, height: 1.0)
            return WindowAnimationGeometry(fromRect: collapsed, toRect: safeGoal, fromAlpha: 0.0, toAlpha: safeTargetAlpha)
        }
    }

    /// Convenience alias matching alternative signature.
    public static func makeEntrance(
        targetRect: CGRect,
        style: AnimationStyle,
        monitorBounds: CGRect,
        targetAlpha: Float = 1.0
    ) -> WindowAnimationGeometry {
        makeEntrance(goalRect: targetRect, displayBounds: monitorBounds, style: style, targetAlpha: targetAlpha)
    }

    /// Computes exit geometry for a departing window.
    public static func makeExit(
        currentRect: CGRect,
        displayBounds: CGRect,
        currentAlpha: Float = 1.0,
        style: AnimationStyle
    ) -> WindowAnimationGeometry {
        let safeCurr = sanitize(currentRect)
        let safeDisplay = displayBounds.isEmpty ? CGRect(x: 0, y: 0, width: 1920, height: 1080) : displayBounds
        let safeCurrAlpha = sanitizeAlpha(currentAlpha)

        switch style {
        case .popin(let minPercent):
            let p = max(0.01, min(1.0, minPercent))
            let w = max(5.0, safeCurr.width * CGFloat(p))
            let h = max(5.0, safeCurr.height * CGFloat(p))
            let x = safeCurr.origin.x + (safeCurr.width - w) / 2.0
            let y = safeCurr.origin.y + (safeCurr.height - h) / 2.0
            let to = CGRect(x: x, y: y, width: w, height: h)
            return WindowAnimationGeometry(fromRect: safeCurr, toRect: to, fromAlpha: safeCurrAlpha, toAlpha: 0.0)

        case .slide(let direction):
            let to = edgeOffsetRect(for: direction, rect: safeCurr, in: safeDisplay)
            return WindowAnimationGeometry(fromRect: safeCurr, toRect: to, fromAlpha: safeCurrAlpha, toAlpha: safeCurrAlpha)

        case .slideFade(let direction):
            let to = edgeOffsetRect(for: direction, rect: safeCurr, in: safeDisplay)
            return WindowAnimationGeometry(fromRect: safeCurr, toRect: to, fromAlpha: safeCurrAlpha, toAlpha: 0.0)

        case .fade:
            return WindowAnimationGeometry(fromRect: safeCurr, toRect: safeCurr, fromAlpha: safeCurrAlpha, toAlpha: 0.0)

        case .gnomed:
            let collapsed = CGRect(x: safeCurr.origin.x, y: safeCurr.origin.y + safeCurr.height / 2.0, width: safeCurr.width, height: 1.0)
            return WindowAnimationGeometry(fromRect: safeCurr, toRect: collapsed, fromAlpha: safeCurrAlpha, toAlpha: 0.0)
        }
    }

    /// Convenience alias matching alternative signature.
    public static func makeExit(
        currentRect: CGRect,
        style: AnimationStyle,
        monitorBounds: CGRect,
        currentAlpha: Float = 1.0
    ) -> WindowAnimationGeometry {
        makeExit(currentRect: currentRect, displayBounds: monitorBounds, currentAlpha: currentAlpha, style: style)
    }

    // MARK: - Sanitization

    private static func sanitize(_ rect: CGRect) -> CGRect {
        let x = (rect.origin.x.isNaN || rect.origin.x.isInfinite) ? 0.0 : rect.origin.x
        let y = (rect.origin.y.isNaN || rect.origin.y.isInfinite) ? 0.0 : rect.origin.y
        let w = (rect.size.width.isNaN || rect.size.width.isInfinite) ? 100.0 : max(1.0, rect.size.width)
        let h = (rect.size.height.isNaN || rect.size.height.isInfinite) ? 100.0 : max(1.0, rect.size.height)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private static func sanitizeAlpha(_ alpha: Float) -> Float {
        if alpha.isNaN || alpha.isInfinite {
            return 1.0
        }
        return max(0.0, min(1.0, alpha))
    }
}

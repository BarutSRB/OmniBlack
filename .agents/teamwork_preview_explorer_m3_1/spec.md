# Technical Specification: OmniConfig Animation & Border Extension (Features 20 & 23)

## 1. Executive Summary & Architectural Scope

This specification provides the exhaustive design and implementation blueprint for **Feature 20** (`OmniConfig` Animation & Border Extension) and **Feature 23** (`OmniConfigTests` Test Suite Expansion) in the OmniBlack macOS window manager and compositor.

OmniBlack Milestone M3 (R3) introduces declarative, Hyprland-style animation curves, event-to-curve bindings, and expanded border controls into the configuration schema at `~/.config/omniblack/config.toml`. This specification extends `OmniConfig.swift` to natively parse, validate, resolve, and serialize:
1. `AnimationConfig`: Master toggle, user-defined cubic bezier timing curves, user-defined harmonic spring oscillators, and event bindings (`window_open`, `window_close`, `window_move`, `workspaces`, `overview`).
2. `BorderConfig` updates: WindowServer layer ordering (`BorderOrder`: `.belowWindow` default, `.aboveWindow`), window corner radius synchronization (`follow_window_radius`: default `true`), and focus transition fade duration (`fade_duration`: default `0.15s`).
3. Complete backward compatibility: Existing TOML configurations lacking `[animations]` or new border fields seamlessly decode to production defaults without error.
4. Robust error handling: In non-throwing mode (`OmniConfig.parse(toml:)`), invalid syntax falls back cleanly without crashing; in throwing mode (`OmniConfig.parseThrowing(toml:)`), granular syntax and type errors are surfaced with precise position diagnostics.
5. Strict Swift 6 Concurrency: Zero warnings under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`, enforced through immutable value semantics (`struct`, `enum`) conforming to `Sendable`, `Equatable`, and `Codable`.

---

## 2. Type System Specifications

### 2.1 `BorderOrder` Enum

Defines the z-order placement of the hardware border window relative to the target application window in WindowServer.

```swift
/// Specifies the WindowServer z-ordering of the hardware border overlay relative to the focused application window.
public enum BorderOrder: String, Sendable, Equatable, Codable, CaseIterable {
    /// Render border behind target window (rim shows outside target frame clearance).
    case belowWindow = "below"
    /// Render border in front of target window (rim shows over target window edges).
    case aboveWindow = "above"

    /// Convenience aliases
    public static let below: BorderOrder = .belowWindow
    public static let above: BorderOrder = .aboveWindow
    public static let `default`: BorderOrder = .belowWindow

    /// Tolerant parser supporting various user string formats.
    public init(from string: String) {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "above", "abovewindow", "above_window", "over", "top":
            self = .aboveWindow
        case "below", "belowwindow", "below_window", "under", "bottom":
            self = .belowWindow
        default:
            self = .belowWindow
        }
    }

    /// Maps BorderOrder to the underlying WindowOrderMode used by WindowServer atomic transactions.
    public var windowOrderMode: WindowOrderMode {
        switch self {
        case .belowWindow: return .below
        case .aboveWindow: return .above
        }
    }
}
```

### 2.2 `BorderConfig` Updates

`BorderConfig` in `Sources/OmniCore/OmniConfig.swift` is updated with three new properties, preserving full source compatibility with existing callers.

```swift
/// Configuration for hardware border overlays.
public struct BorderConfig: Sendable, Equatable, Codable {
    public var enabled: Bool
    public var width: CGFloat
    public var color: String
    public var unfocusedColor: String
    public var radius: CGFloat
    public var followSystemAXBorders: Bool

    // --- New Milestone M3 Fields ---
    /// WindowServer relative z-ordering of the border window (.belowWindow default or .aboveWindow).
    public var order: BorderOrder

    /// Whether the border rim automatically mirrors the target window's physical corner radius.
    public var followWindowRadius: Bool

    /// Duration in seconds for border focus/unfocus color transitions (default 0.15s).
    public var fadeDuration: Double

    // --- Property Aliases ---
    public var rimWidth: CGFloat {
        get { width }
        set { width = newValue }
    }

    public var borderWidth: CGFloat {
        get { width }
        set { width = newValue }
    }

    public var focusedColor: String {
        get { color }
        set { color = newValue }
    }

    public var activeColor: String {
        get { color }
        set { color = newValue }
    }

    public var inactiveColor: String {
        get { unfocusedColor }
        set { unfocusedColor = newValue }
    }

    public var cornerRadius: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    public var borderOrder: BorderOrder {
        get { order }
        set { order = newValue }
    }

    public var follow_window_radius: Bool {
        get { followWindowRadius }
        set { followWindowRadius = newValue }
    }

    public var fade_duration: Double {
        get { fadeDuration }
        set { fadeDuration = newValue }
    }

    public init(
        enabled: Bool = true,
        width: CGFloat = 2.5,
        rimWidth: CGFloat? = nil,
        color: String = "#33D17A",
        focusedColor: String? = nil,
        activeColor: String? = nil,
        unfocusedColor: String = "#00000000",
        inactiveColor: String? = nil,
        radius: CGFloat = 10.0,
        cornerRadius: CGFloat? = nil,
        followSystemAXBorders: Bool = false,
        order: BorderOrder = .belowWindow,
        borderOrder: BorderOrder? = nil,
        followWindowRadius: Bool = true,
        follow_window_radius: Bool? = nil,
        fadeDuration: Double = 0.15,
        fade_duration: Double? = nil
    ) {
        self.enabled = enabled
        self.width = rimWidth ?? width
        self.color = focusedColor ?? activeColor ?? color
        self.unfocusedColor = inactiveColor ?? unfocusedColor
        self.radius = cornerRadius ?? radius
        self.followSystemAXBorders = followSystemAXBorders
        self.order = borderOrder ?? order
        self.followWindowRadius = follow_window_radius ?? followWindowRadius
        self.fadeDuration = fade_duration ?? fadeDuration
    }
}
```

### 2.3 `AnimationEvent` Enum

Canonical enumeration of compositor events that can be driven by custom animation curves.

```swift
/// Discrete window management events that can be assigned custom animation curves.
public enum AnimationEvent: String, Sendable, Equatable, Hashable, CaseIterable, Codable {
    case windowOpen = "window_open"
    case windowClose = "window_close"
    case windowMove = "window_move"
    case workspaces = "workspaces"
    case overview = "overview"

    public var identifier: String { rawValue }
}
```

### 2.4 `AnimationConfig` Struct

Declarative animation configuration supporting named bezier curves, named spring oscillators, and event mappings.

```swift
/// Declarative configuration for window manager motion dynamics, bezier timing curves,
/// harmonic spring oscillators, and event-to-curve bindings.
public struct AnimationConfig: Sendable, Equatable, Codable {
    /// Master toggle for all window manager animations.
    public var enabled: Bool

    /// Dictionary of registered cubic bezier timing curves keyed by curve name.
    public var beziers: [String: CubicBezierConfig]

    /// Dictionary of registered second-order damped harmonic spring oscillators keyed by curve name.
    public var springs: [String: SpringConfiguration]

    /// Name of the curve to apply when a new window appears or opens.
    public var windowOpen: String

    /// Name of the curve to apply when a window closes or unmaps.
    public var windowClose: String

    /// Name of the curve to apply when a window changes position or tiles.
    public var windowMove: String

    /// Name of the curve to apply during workspace transitions.
    public var workspaces: String

    /// Name of the curve to apply when entering or exiting Mission Control overview.
    public var overview: String

    // --- Property Aliases for snake_case ---
    public var window_open: String {
        get { windowOpen }
        set { windowOpen = newValue }
    }

    public var window_close: String {
        get { windowClose }
        set { windowClose = newValue }
    }

    public var window_move: String {
        get { windowMove }
        set { windowMove = newValue }
    }

    // --- Standard Defaults ---
    public static let defaultBeziers: [String: CubicBezierConfig] = [
        "linear": .linear,
        "ease": .ease,
        "easeIn": .easeIn,
        "easeOut": .easeOut,
        "easeInOut": .easeInOut,
        "overshoot": .overshoot,
        "hyprland": .hyprlandBezier,
        "myBezier": .hyprlandBezier,
        "default": .hyprlandBezier
    ]

    public static let defaultSprings: [String: SpringConfiguration] = [
        "snappy": .hyprlandSnappy,
        "hyprlandSnappy": .hyprlandSnappy,
        "easy": .hyprlandEasy,
        "hyprlandEasy": .hyprlandEasy,
        "criticallyDamped": .criticallyDamped,
        "missionControl": .missionControl,
        "default": .hyprlandSnappy
    ]

    public init(
        enabled: Bool = true,
        beziers: [String: CubicBezierConfig] = Self.defaultBeziers,
        springs: [String: SpringConfiguration] = Self.defaultSprings,
        windowOpen: String = "snappy",
        window_open: String? = nil,
        windowClose: String = "snappy",
        window_close: String? = nil,
        windowMove: String = "snappy",
        window_move: String? = nil,
        workspaces: String = "easy",
        overview: String = "missionControl"
    ) {
        self.enabled = enabled
        self.beziers = beziers
        self.springs = springs
        self.windowOpen = window_open ?? windowOpen
        self.windowClose = window_close ?? windowClose
        self.windowMove = window_move ?? windowMove
        self.workspaces = workspaces
        self.overview = overview
    }

    // =========================================================================
    // MARK: - Curve Resolution Helpers
    // =========================================================================

    /// Resolves a curve name to an `AnimationCurve` (spring or bezier).
    ///
    /// Resolution Order:
    /// 1. Look up in configured `springs` dictionary.
    /// 2. Look up in configured `beziers` dictionary.
    /// 3. Case-insensitive lookup in `springs`, then `beziers`.
    /// 4. Check built-in static presets in `AnimationCurve`.
    /// 5. Return nil if name cannot be resolved.
    public func resolveCurve(named name: String) -> AnimationCurve? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Direct spring match
        if let spring = springs[trimmed] {
            return .spring(spring)
        }

        // 2. Direct bezier match
        if let bezier = beziers[trimmed] {
            return .bezier(bezier)
        }

        // 3. Case-insensitive dictionary match
        let lower = trimmed.lowercased()
        for (k, v) in springs where k.lowercased() == lower {
            return .spring(v)
        }
        for (k, v) in beziers where k.lowercased() == lower {
            return .bezier(v)
        }

        // 4. Standard static presets
        switch lower {
        case "snappy", "hyprlandsnappy":
            return .hyprlandSnappy
        case "easy", "hyprlandeasy":
            return .hyprlandEasy
        case "criticallydamped", "critical":
            return .criticallyDamped
        case "missioncontrol":
            return .missionControl
        case "linear":
            return .linear
        case "ease":
            return .ease
        case "easein":
            return .easeIn
        case "easeout":
            return .easeOut
        case "easeinout":
            return .easeInOut
        case "overshoot":
            return .overshoot
        case "hyprland", "hyprlandbezier", "mybezier":
            return .hyprlandBezier
        default:
            return nil
        }
    }

    /// Resolves a curve name to `AnimationCurve`, returning `fallback` if not found.
    public func resolveCurve(named name: String, fallback: AnimationCurve) -> AnimationCurve {
        resolveCurve(named: name) ?? fallback
    }

    /// Resolves the configured `AnimationCurve` assigned to a specific window management event.
    public func curve(for event: AnimationEvent) -> AnimationCurve {
        switch event {
        case .windowOpen:
            return resolveCurve(named: windowOpen, fallback: .hyprlandSnappy)
        case .windowClose:
            return resolveCurve(named: windowClose, fallback: .hyprlandSnappy)
        case .windowMove:
            return resolveCurve(named: windowMove, fallback: .hyprlandSnappy)
        case .workspaces:
            return resolveCurve(named: workspaces, fallback: .hyprlandEasy)
        case .overview:
            return resolveCurve(named: overview, fallback: .missionControl)
        }
    }

    /// Convenience lookup by event identifier string (e.g. "window_open", "workspaces").
    public func curve(forEventName name: String) -> AnimationCurve {
        if let event = AnimationEvent(rawValue: name.lowercased()) {
            return curve(for: event)
        }
        return resolveCurve(named: name, fallback: .hyprlandSnappy)
    }

    /// Convenience helper returning `SpringConfiguration` for an event if resolved curve is a spring.
    public func spring(for event: AnimationEvent) -> SpringConfiguration? {
        curve(for: event).springConfiguration
    }

    /// Convenience helper returning `CubicBezierConfig` for an event if resolved curve is a bezier.
    public func bezier(for event: AnimationEvent) -> CubicBezierConfig? {
        curve(for: event).bezierConfiguration
    }
}
```

### 2.5 `OmniConfig` Integration

`OmniConfig` in `Sources/OmniCore/OmniConfig.swift` gains the `animations: AnimationConfig` member:

```swift
public struct OmniConfig: Sendable, Equatable, Codable {
    public var borders: BorderConfig
    public var dwindle: DwindleConfig
    public var rules: RuleConfig
    public var hotkeys: [HotkeyBinding]
    public var animations: AnimationConfig

    public init(
        borders: BorderConfig = BorderConfig(),
        dwindle: DwindleConfig = DwindleConfig(),
        rules: RuleConfig = RuleConfig(),
        hotkeys: [HotkeyBinding] = Self.defaultHotkeys,
        animations: AnimationConfig = AnimationConfig()
    ) {
        self.borders = borders
        self.dwindle = dwindle
        self.rules = rules
        self.hotkeys = hotkeys
        self.animations = animations
    }

    public static let `default` = OmniConfig()
}
```

---

## 3. TOML Syntax & Format Specifications

### 3.1 Declarative Configuration Schema

```toml
# OmniBlack Desktop Environment Configuration (~/.config/omniblack/config.toml)

[borders]
enabled = true
width = 2.5
color = "#33D17A"
unfocused_color = "#00000000"
radius = 10.0
followSystemAXBorders = false
order = "below"                   # "below" (default) or "above"
follow_window_radius = true      # Automatically mirror target window corner radius
fade_duration = 0.15             # Focus color transition fade duration in seconds

[animations]
enabled = true
window_open = "snappy"
window_close = "snappy"
window_move = "snappy"
workspaces = "easy"
overview = "missionControl"

# Custom Bezier Curves
# Supports array format: name = [x1, y1, x2, y2]
[animations.beziers]
myBezier = [0.05, 0.9, 0.1, 1.05]
overshoot = [0.34, 1.56, 0.64, 1.0]

# Alternatively, table format for individual bezier curves:
# [animations.beziers.customEase]
# x1 = 0.25
# y1 = 0.1
# x2 = 0.25
# y2 = 1.0

# Custom Spring Oscillators
# Supports modal parameters (damping_ratio, angular_frequency)
[animations.springs.bouncy]
damping_ratio = 0.72
angular_frequency = 36.0
mass = 1.0

# Supports physical parameters (stiffness, damping, mass)
[animations.springs.heavy]
stiffness = 850.0
damping = 65.0
mass = 1.8
velocity_threshold = 0.2
displacement_threshold = 0.05

# Alternatively, inline table or array format under [animations.springs]:
# [animations.springs]
# snappy = { damping_ratio = 0.82, angular_frequency = 34.0 }
# quick = [1200.0, 58.0] # [stiffness, damping]
```

---

## 4. Parsing & Decoding Engine Specifications

### 4.1 Decoding `[borders]` Updates

In `OmniConfig.decode(from root: [String: TOMLValue])`:

```swift
// Decode Borders
if let bordersVal = root["borders"] {
    guard case .table(let bTable) = bordersVal else {
        throw TOMLError.typeMismatch(key: "borders", expected: "table", actual: actualTypeDescription(bordersVal), position: nil)
    }
    for (key, val) in bTable {
        switch key {
        // ... existing keys: enabled, width, color, unfocused_color, radius, followSystemAXBorders ...

        case "order", "border_order", "borderOrder":
            guard let s = val.stringValue else {
                throw TOMLError.typeMismatch(key: "borders.order", expected: "string", actual: actualTypeDescription(val), position: nil)
            }
            borders.order = BorderOrder(from: s)

        case "follow_window_radius", "followWindowRadius":
            guard let b = val.boolValue else {
                throw TOMLError.typeMismatch(key: "borders.follow_window_radius", expected: "boolean", actual: actualTypeDescription(val), position: nil)
            }
            borders.followWindowRadius = b

        case "fade_duration", "fadeDuration":
            guard let num = val.doubleValue else {
                throw TOMLError.typeMismatch(key: "borders.fade_duration", expected: "number", actual: actualTypeDescription(val), position: nil)
            }
            borders.fadeDuration = num

        default:
            break
        }
    }
}
```

### 4.2 Decoding `[animations]` Engine

The animation decoder handles top-level keys, nested bezier tables/arrays, and spring tables/arrays, merging user definitions with standard presets:

```swift
// Decode Animations
var animations = AnimationConfig()

if let animVal = root["animations"] {
    guard case .table(let aTable) = animVal else {
        throw TOMLError.typeMismatch(key: "animations", expected: "table", actual: actualTypeDescription(animVal), position: nil)
    }

    for (key, val) in aTable {
        switch key {
        case "enabled":
            guard let b = val.boolValue else {
                throw TOMLError.typeMismatch(key: "animations.enabled", expected: "boolean", actual: actualTypeDescription(val), position: nil)
            }
            animations.enabled = b

        case "window_open", "windowOpen":
            guard let s = val.stringValue else {
                throw TOMLError.typeMismatch(key: "animations.window_open", expected: "string", actual: actualTypeDescription(val), position: nil)
            }
            animations.windowOpen = s

        case "window_close", "windowClose":
            guard let s = val.stringValue else {
                throw TOMLError.typeMismatch(key: "animations.window_close", expected: "string", actual: actualTypeDescription(val), position: nil)
            }
            animations.windowClose = s

        case "window_move", "windowMove":
            guard let s = val.stringValue else {
                throw TOMLError.typeMismatch(key: "animations.window_move", expected: "string", actual: actualTypeDescription(val), position: nil)
            }
            animations.windowMove = s

        case "workspaces":
            guard let s = val.stringValue else {
                throw TOMLError.typeMismatch(key: "animations.workspaces", expected: "string", actual: actualTypeDescription(val), position: nil)
            }
            animations.workspaces = s

        case "overview":
            guard let s = val.stringValue else {
                throw TOMLError.typeMismatch(key: "animations.overview", expected: "string", actual: actualTypeDescription(val), position: nil)
            }
            animations.overview = s

        case "beziers":
            guard case .table(let bDict) = val else {
                throw TOMLError.typeMismatch(key: "animations.beziers", expected: "table", actual: actualTypeDescription(val), position: nil)
            }
            for (name, bVal) in bDict {
                if case .array(let coords) = bVal {
                    guard coords.count >= 4,
                          let x1 = coords[0].doubleValue,
                          let y1 = coords[1].doubleValue,
                          let x2 = coords[2].doubleValue,
                          let y2 = coords[3].doubleValue else {
                        throw TOMLError.typeMismatch(key: "animations.beziers.\(name)", expected: "array of 4 numbers [x1, y1, x2, y2]", actual: actualTypeDescription(bVal), position: nil)
                    }
                    animations.beziers[name] = CubicBezierConfig(x1: x1, y1: y1, x2: x2, y2: y2)
                } else if case .table(let t) = bVal {
                    guard let x1 = t["x1"]?.doubleValue,
                          let y1 = t["y1"]?.doubleValue,
                          let x2 = t["x2"]?.doubleValue,
                          let y2 = t["y2"]?.doubleValue else {
                        throw TOMLError.typeMismatch(key: "animations.beziers.\(name)", expected: "table with x1, y1, x2, y2", actual: actualTypeDescription(bVal), position: nil)
                    }
                    animations.beziers[name] = CubicBezierConfig(x1: x1, y1: y1, x2: x2, y2: y2)
                } else {
                    throw TOMLError.typeMismatch(key: "animations.beziers.\(name)", expected: "array or table", actual: actualTypeDescription(bVal), position: nil)
                }
            }

        case "springs":
            guard case .table(let sDict) = val else {
                throw TOMLError.typeMismatch(key: "animations.springs", expected: "table", actual: actualTypeDescription(val), position: nil)
            }
            for (name, sVal) in sDict {
                if case .table(let t) = sVal {
                    let mass = t["mass"]?.doubleValue ?? 1.0
                    let vThresh = t["velocity_threshold"]?.doubleValue ?? t["velocityThreshold"]?.doubleValue ?? 0.5
                    let dThresh = t["displacement_threshold"]?.doubleValue ?? t["displacementThreshold"]?.doubleValue ?? 0.1

                    if let k = (t["stiffness"]?.doubleValue ?? t["stiff"]?.doubleValue ?? t["k"]?.doubleValue),
                       let c = (t["damping"]?.doubleValue ?? t["damp"]?.doubleValue ?? t["c"]?.doubleValue) {
                        animations.springs[name] = SpringConfiguration(
                            stiffness: k,
                            damping: c,
                            mass: mass,
                            velocityThreshold: vThresh,
                            displacementThreshold: dThresh
                        )
                    } else if let zeta = (t["damping_ratio"]?.doubleValue ?? t["dampingRatio"]?.doubleValue ?? t["zeta"]?.doubleValue),
                              let omega = (t["angular_frequency"]?.doubleValue ?? t["angularFrequency"]?.doubleValue ?? t["frequency"]?.doubleValue ?? t["omega"]?.doubleValue) {
                        animations.springs[name] = SpringConfiguration(
                            dampingRatio: zeta,
                            angularFrequency: omega,
                            mass: mass,
                            velocityThreshold: vThresh,
                            displacementThreshold: dThresh
                        )
                    } else {
                        throw TOMLError.typeMismatch(
                            key: "animations.springs.\(name)",
                            expected: "table with (stiffness, damping) or (damping_ratio, angular_frequency)",
                            actual: actualTypeDescription(sVal),
                            position: nil
                        )
                    }
                } else if case .array(let nums) = sVal {
                    guard nums.count >= 2,
                          let val1 = nums[0].doubleValue,
                          let val2 = nums[1].doubleValue else {
                        throw TOMLError.typeMismatch(key: "animations.springs.\(name)", expected: "array of at least 2 numbers [stiffness, damping]", actual: actualTypeDescription(sVal), position: nil)
                    }
                    let mass = nums.count >= 3 ? (nums[2].doubleValue ?? 1.0) : 1.0
                    animations.springs[name] = SpringConfiguration(
                        stiffness: val1,
                        damping: val2,
                        mass: mass
                    )
                } else {
                    throw TOMLError.typeMismatch(key: "animations.springs.\(name)", expected: "table or array", actual: actualTypeDescription(sVal), position: nil)
                }
            }

        default:
            break
        }
    }
}
```

### 4.3 Backward Compatibility & Fallbacks

1. **Configurations lacking `[animations]`**:
   If `root["animations"]` is `nil`, `var animations = AnimationConfig()` is used directly. All animations default to `enabled = true`, default presets, and standard event bindings.
2. **Configurations lacking new border fields**:
   `borders.order` defaults to `.belowWindow`.
   `borders.followWindowRadius` defaults to `true`.
   `borders.fadeDuration` defaults to `0.15`.
3. **Invalid Syntax Handling**:
   - In `OmniConfig.parse(toml:)`: Thrown errors are caught by `(try? parseThrowing(toml: toml)) ?? .default`.
   - In `OmniConfig.parseThrowing(toml:)`: Precise `TOMLError` is thrown indicating the offending line, column, and mismatched types.

---

## 5. Serialization Engine Specifications

`OmniConfig.serialize()` is updated to serialize both the new border fields and the complete `[animations]` section with deterministic ordering:

```swift
public func serialize() -> String {
    var toml = """
    # OmniBlack Desktop Environment Configuration
    # Location: ~/.config/omniblack/config.toml
    # Changes are automatically reloaded via compositor hot-reload.

    [borders]
    enabled = \(borders.enabled)
    width = \(borders.width)
    color = "\(Self.escapeTOMLString(borders.color))"
    unfocused_color = "\(Self.escapeTOMLString(borders.unfocusedColor))"
    radius = \(borders.radius)
    followSystemAXBorders = \(borders.followSystemAXBorders)
    order = "\(borders.order.rawValue)"
    follow_window_radius = \(borders.followWindowRadius)
    fade_duration = \(borders.fadeDuration)

    [animations]
    enabled = \(animations.enabled)
    window_open = "\(Self.escapeTOMLString(animations.windowOpen))"
    window_close = "\(Self.escapeTOMLString(animations.windowClose))"
    window_move = "\(Self.escapeTOMLString(animations.windowMove))"
    workspaces = "\(Self.escapeTOMLString(animations.workspaces))"
    overview = "\(Self.escapeTOMLString(animations.overview))"

    [animations.beziers]

    """

    // Deterministic sorted output for beziers
    for (name, bezier) in animations.beziers.sorted(by: { $0.key < $1.key }) {
        toml += "\(name) = [\(bezier.x1), \(bezier.y1), \(bezier.x2), \(bezier.y2)]\n"
    }

    // Deterministic sorted output for springs
    for (name, spring) in animations.springs.sorted(by: { $0.key < $1.key }) {
        toml += "\n[animations.springs.\(name)]\n"
        toml += "damping_ratio = \(spring.dampingRatio)\n"
        toml += "angular_frequency = \(spring.angularFrequency)\n"
        toml += "mass = \(spring.mass)\n"
        toml += "stiffness = \(spring.stiffness)\n"
        toml += "damping = \(spring.damping)\n"
        toml += "velocity_threshold = \(spring.velocityThreshold)\n"
        toml += "displacement_threshold = \(spring.displacementThreshold)\n"
    }

    toml += """

    [dwindle]
    defaultSplitRatio = \(dwindle.defaultSplitRatio)
    splitWidthMultiplier = \(dwindle.splitWidthMultiplier)
    smartSplit = \(dwindle.smartSplit)
    innerGap = \(dwindle.innerGap)
    outerGap = \(dwindle.outerGap)
    singleWindowMode = "\(Self.escapeTOMLString(dwindle.singleWindowMode))"

    [rules]
    float = [
    \(rules.float.map { "    \"\(Self.escapeTOMLString($0))\"" }.joined(separator: ",\n"))
    ]
    ignore = [
    \(rules.ignore.map { "    \"\(Self.escapeTOMLString($0))\"" }.joined(separator: ",\n"))
    ]

    """

    for r in rules.rules {
        toml += "\n[[rules]]\n"
        if let bid = r.bundleID {
            toml += "bundle_id = \"\(Self.escapeTOMLString(bid))\"\n"
        }
        if let reg = r.titleRegex {
            toml += "title_regex = \"\(Self.escapeTOMLString(reg))\"\n"
        }
        if let fl = r.floating {
            toml += "floating = \(fl)\n"
        }
        if let ws = r.workspace {
            toml += "workspace = \(ws)\n"
        }
        if let ig = r.ignore {
            toml += "ignore = \(ig)\n"
        }
    }

    for hk in hotkeys {
        toml += "\n[[hotkeys]]\n"
        toml += "binding = \"\(Self.escapeTOMLString(hk.binding))\"\n"
        toml += "action = \"\(Self.escapeTOMLString(hk.action))\"\n"
        if !hk.modifiers.isEmpty {
            let mods = hk.modifiers.map { "\"\(Self.escapeTOMLString($0))\"" }.joined(separator: ", ")
            toml += "modifiers = [\(mods)]\n"
        }
        if let k = hk.key {
            toml += "key = \"\(Self.escapeTOMLString(k))\"\n"
        }
        if !hk.args.isEmpty {
            let a = hk.args.map { "\"\(Self.escapeTOMLString($0))\"" }.joined(separator: ", ")
            toml += "args = [\(a)]\n"
        }
    }

    toml += "\n"
    return toml
}
```

---

## 6. Comprehensive Test Suite Specifications (`OmniConfigTests.swift`)

The following 15 test cases are specified for addition to `Tests/OmniCoreTests/OmniConfigTests.swift` (Feature 23). They expand test coverage across defaults, custom parsing, curve resolution, error handling, syntax variants, backward compatibility, and round-trip idempotency.

### Test 1: `testDefaultConfigIncludesAnimationsAndBorderExtensions`
Validates that `OmniConfig.default` exposes all default animation and border fields as specified:
- `animations.enabled == true`
- `animations.windowOpen == "snappy"`
- `animations.windowClose == "snappy"`
- `animations.windowMove == "snappy"`
- `animations.workspaces == "easy"`
- `animations.overview == "missionControl"`
- `borders.order == .belowWindow`
- `borders.followWindowRadius == true`
- `borders.fadeDuration == 0.15`
- Default `beziers` contains `.linear`, `.ease`, `.overshoot`, `.hyprlandBezier`.
- Default `springs` contains `.hyprlandSnappy`, `.hyprlandEasy`, `.criticallyDamped`, `.missionControl`.

```swift
func testDefaultConfigIncludesAnimationsAndBorderExtensions() {
    let config = OmniConfig.default

    XCTAssertTrue(config.animations.enabled)
    XCTAssertEqual(config.animations.windowOpen, "snappy")
    XCTAssertEqual(config.animations.windowClose, "snappy")
    XCTAssertEqual(config.animations.windowMove, "snappy")
    XCTAssertEqual(config.animations.workspaces, "easy")
    XCTAssertEqual(config.animations.overview, "missionControl")

    XCTAssertEqual(config.borders.order, .belowWindow)
    XCTAssertTrue(config.borders.followWindowRadius)
    XCTAssertEqual(config.borders.fadeDuration, 0.15)

    XCTAssertNotNil(config.animations.beziers["hyprland"])
    XCTAssertNotNil(config.animations.beziers["overshoot"])
    XCTAssertNotNil(config.animations.springs["snappy"])
    XCTAssertNotNil(config.animations.springs["easy"])
    XCTAssertNotNil(config.animations.springs["missionControl"])
}
```

### Test 2: `testAnimationCurveResolutionByName`
Validates `resolveCurve(named:)`:
- Resolves registered spring curve `"snappy"` to `.spring` with matching parameters.
- Resolves registered bezier curve `"overshoot"` to `.bezier` with matching control points.
- Resolves built-in preset `"hyprlandBezier"` case-insensitively.
- Returns `nil` for non-existent curve names.
- Resolves fallback correctly when supplied.

```swift
func testAnimationCurveResolutionByName() {
    let anim = AnimationConfig.default

    let snappy = anim.resolveCurve(named: "snappy")
    XCTAssertNotNil(snappy)
    XCTAssertTrue(snappy?.isSpring ?? false)
    XCTAssertEqual(snappy?.springConfiguration?.dampingRatio, 0.82)

    let overshoot = anim.resolveCurve(named: "overshoot")
    XCTAssertNotNil(overshoot)
    XCTAssertTrue(overshoot?.isBezier ?? false)
    XCTAssertEqual(overshoot?.bezierConfiguration?.x1, 0.34)

    let unknown = anim.resolveCurve(named: "nonExistentCurve")
    XCTAssertNil(unknown)

    let fallbackResolved = anim.resolveCurve(named: "unknown", fallback: .linear)
    XCTAssertEqual(fallbackResolved, .linear)
}
```

### Test 3: `testAnimationCurveResolutionForEvents`
Validates `curve(for:)` across all `AnimationEvent` cases:
- `windowOpen` -> spring curve `"snappy"`
- `windowClose` -> spring curve `"snappy"`
- `windowMove` -> spring curve `"snappy"`
- `workspaces` -> spring curve `"easy"`
- `overview` -> spring curve `"missionControl"`
- Custom curve assignment correctly switches curve type (e.g. assigning `"overshoot"` to `windowOpen` returns `.bezier`).

```swift
func testAnimationCurveResolutionForEvents() {
    var anim = AnimationConfig()
    XCTAssertEqual(anim.curve(for: .windowOpen), .hyprlandSnappy)
    XCTAssertEqual(anim.curve(for: .workspaces), .hyprlandEasy)
    XCTAssertEqual(anim.curve(for: .overview), .missionControl)

    anim.windowOpen = "overshoot"
    let openCurve = anim.curve(for: .windowOpen)
    XCTAssertTrue(openCurve.isBezier)
    XCTAssertEqual(openCurve.bezierConfiguration, .overshoot)
}
```

### Test 4: `testCustomAnimationConfigParsing`
Parses custom TOML defining `[animations]` with custom event bindings and custom bezier and spring tables:

```swift
func testCustomAnimationConfigParsing() throws {
    let toml = """
    [animations]
    enabled = false
    window_open = "custom_spring"
    window_close = "my_bezier"
    window_move = "snappy"
    workspaces = "criticallyDamped"
    overview = "overshoot"

    [animations.beziers]
    my_bezier = [0.1, 0.9, 0.2, 1.0]

    [animations.springs.custom_spring]
    damping_ratio = 0.75
    angular_frequency = 40.0
    mass = 1.2
    """

    let config = try OmniConfig.parseThrowing(toml: toml)
    XCTAssertFalse(config.animations.enabled)
    XCTAssertEqual(config.animations.windowOpen, "custom_spring")
    XCTAssertEqual(config.animations.windowClose, "my_bezier")
    XCTAssertEqual(config.animations.windowMove, "snappy")
    XCTAssertEqual(config.animations.workspaces, "criticallyDamped")
    XCTAssertEqual(config.animations.overview, "overshoot")

    let customBezier = config.animations.beziers["my_bezier"]
    XCTAssertNotNil(customBezier)
    XCTAssertEqual(customBezier?.x1, 0.1)
    XCTAssertEqual(customBezier?.y1, 0.9)

    let customSpring = config.animations.springs["custom_spring"]
    XCTAssertNotNil(customSpring)
    XCTAssertEqual(customSpring?.dampingRatio, 0.75)
    XCTAssertEqual(customSpring?.angularFrequency, 40.0)
    XCTAssertEqual(customSpring?.mass, 1.2)

    XCTAssertEqual(config.animations.curve(for: .windowOpen), .spring(customSpring!))
    XCTAssertEqual(config.animations.curve(for: .windowClose), .bezier(customBezier!))
}
```

### Test 5: `testCustomBeziersArrayAndTableSyntax`
Tests that beziers can be specified as inline arrays `[x1, y1, x2, y2]`, subtables `[animations.beziers.<name>]`, and inline tables `{ x1 = ..., y1 = ..., x2 = ..., y2 = ... }`:

```swift
func testCustomBeziersArrayAndTableSyntax() throws {
    let toml = """
    [animations.beziers]
    b_array = [0.05, 0.95, 0.15, 1.05]
    b_inline = { x1 = 0.2, y1 = 0.8, x2 = 0.3, y2 = 0.9 }

    [animations.beziers.b_subtable]
    x1 = 0.1
    y1 = 0.85
    x2 = 0.25
    y2 = 1.0
    """

    let config = try OmniConfig.parseThrowing(toml: toml)
    XCTAssertEqual(config.animations.beziers["b_array"], CubicBezierConfig(x1: 0.05, y1: 0.95, x2: 0.15, y2: 1.05))
    XCTAssertEqual(config.animations.beziers["b_inline"], CubicBezierConfig(x1: 0.2, y1: 0.8, x2: 0.3, y2: 0.9))
    XCTAssertEqual(config.animations.beziers["b_subtable"], CubicBezierConfig(x1: 0.1, y1: 0.85, x2: 0.25, y2: 1.0))
}
```

### Test 6: `testCustomSpringsModalAndPhysicalSyntax`
Tests that springs can be declared using modal parameters (`damping_ratio`, `angular_frequency`) or physical parameters (`stiffness`, `damping`, `mass`):

```swift
func testCustomSpringsModalAndPhysicalSyntax() throws {
    let toml = """
    [animations.springs.modal_spring]
    damping_ratio = 0.85
    angular_frequency = 32.0
    mass = 1.5

    [animations.springs.physical_spring]
    stiffness = 1200.0
    damping = 60.0
    mass = 2.0
    velocity_threshold = 0.1
    displacement_threshold = 0.02
    """

    let config = try OmniConfig.parseThrowing(toml: toml)
    let modal = config.animations.springs["modal_spring"]
    XCTAssertNotNil(modal)
    XCTAssertEqual(modal?.dampingRatio, 0.85)
    XCTAssertEqual(modal?.angularFrequency, 32.0)
    XCTAssertEqual(modal?.mass, 1.5)

    let physical = config.animations.springs["physical_spring"]
    XCTAssertNotNil(physical)
    XCTAssertEqual(physical?.stiffness, 1200.0)
    XCTAssertEqual(physical?.damping, 60.0)
    XCTAssertEqual(physical?.mass, 2.0)
    XCTAssertEqual(physical?.velocityThreshold, 0.1)
    XCTAssertEqual(physical?.displacementThreshold, 0.02)
}
```

### Test 7: `testBorderOrderEnumParsingAndConversion`
Tests `BorderOrder` parsing and mapping to `WindowOrderMode`:
- `"above"` -> `BorderOrder.aboveWindow`, `windowOrderMode == .above`
- `"below"` -> `BorderOrder.belowWindow`, `windowOrderMode == .below`
- `"aboveWindow"`, `"above_window"`, `"belowWindow"`, `"below_window"`
- Unknown strings fall back safely to `.belowWindow`.

```swift
func testBorderOrderEnumParsingAndConversion() throws {
    let tomlAbove = """
    [borders]
    order = "above"
    """
    let cfgAbove = try OmniConfig.parseThrowing(toml: tomlAbove)
    XCTAssertEqual(cfgAbove.borders.order, .aboveWindow)
    XCTAssertEqual(cfgAbove.borders.order.windowOrderMode, .above)

    let tomlBelow = """
    [borders]
    order = "below"
    """
    let cfgBelow = try OmniConfig.parseThrowing(toml: tomlBelow)
    XCTAssertEqual(cfgBelow.borders.order, .belowWindow)
    XCTAssertEqual(cfgBelow.borders.order.windowOrderMode, .below)

    XCTAssertEqual(BorderOrder(from: "above_window"), .aboveWindow)
    XCTAssertEqual(BorderOrder(from: "BELOW"), .belowWindow)
    XCTAssertEqual(BorderOrder(from: "invalid"), .belowWindow)
}
```

### Test 8: `testBorderRadiusAndFadeDurationConfig`
Tests `follow_window_radius` and `fade_duration` properties:

```swift
func testBorderRadiusAndFadeDurationConfig() throws {
    let toml = """
    [borders]
    follow_window_radius = false
    fade_duration = 0.28
    """

    let config = try OmniConfig.parseThrowing(toml: toml)
    XCTAssertFalse(config.borders.followWindowRadius)
    XCTAssertFalse(config.borders.follow_window_radius)
    XCTAssertEqual(config.borders.fadeDuration, 0.28)
    XCTAssertEqual(config.borders.fade_duration, 0.28)
}
```

### Test 9: `testBackwardCompatibilityWithoutAnimationsSection`
Parses a legacy TOML string missing `[animations]` and verifies default values are preserved:

```swift
func testBackwardCompatibilityWithoutAnimationsSection() throws {
    let legacyToml = """
    [borders]
    width = 3.5
    color = "#FF0055"

    [dwindle]
    innerGap = 12.0
    """

    let config = try OmniConfig.parseThrowing(toml: legacyToml)
    XCTAssertEqual(config.borders.width, 3.5)
    XCTAssertEqual(config.borders.color, "#FF0055")
    XCTAssertEqual(config.borders.order, .belowWindow)
    XCTAssertTrue(config.borders.followWindowRadius)
    XCTAssertEqual(config.borders.fadeDuration, 0.15)

    XCTAssertTrue(config.animations.enabled)
    XCTAssertEqual(config.animations.windowOpen, "snappy")
    XCTAssertEqual(config.animations.workspaces, "easy")
    XCTAssertEqual(config.animations.overview, "missionControl")
}
```

### Test 10: `testRoundTripSerializationWithAnimations`
Serializes `OmniConfig.default`, verifies TOML contains `[animations]`, and checks round-trip equality:

```swift
func testRoundTripSerializationWithAnimations() throws {
    let original = OmniConfig.default
    let serialized = original.serialize()

    XCTAssertTrue(serialized.contains("[animations]"))
    XCTAssertTrue(serialized.contains("window_open = \"snappy\""))
    XCTAssertTrue(serialized.contains("[animations.beziers]"))
    XCTAssertTrue(serialized.contains("[animations.springs.snappy]"))
    XCTAssertTrue(serialized.contains("order = \"below\""))
    XCTAssertTrue(serialized.contains("follow_window_radius = true"))
    XCTAssertTrue(serialized.contains("fade_duration = 0.15"))

    let parsed = try OmniConfig.parseThrowing(toml: serialized)
    XCTAssertEqual(parsed.animations.enabled, original.animations.enabled)
    XCTAssertEqual(parsed.animations.windowOpen, original.animations.windowOpen)
    XCTAssertEqual(parsed.borders.order, original.borders.order)
    XCTAssertEqual(parsed.borders.followWindowRadius, original.borders.followWindowRadius)
    XCTAssertEqual(parsed.borders.fadeDuration, original.borders.fadeDuration)
}
```

### Test 11: `testRoundTripCustomAnimationConfigIdempotency`
Constructs custom animation and border parameters and executes 3-cycle round-trip (`C1 -> S1 -> C2 -> S2 -> C3`):

```swift
func testRoundTripCustomAnimationConfigIdempotency() throws {
    var custom = OmniConfig()
    custom.borders.order = .aboveWindow
    custom.borders.followWindowRadius = false
    custom.borders.fadeDuration = 0.22
    custom.animations.enabled = false
    custom.animations.windowOpen = "heavy"
    custom.animations.workspaces = "overshoot"
    custom.animations.beziers["custom_curve"] = CubicBezierConfig(x1: 0.12, y1: 0.88, x2: 0.34, y2: 1.02)
    custom.animations.springs["heavy"] = SpringConfiguration(stiffness: 900.0, damping: 70.0, mass: 2.0)

    let s1 = custom.serialize()
    let c2 = try OmniConfig.parseThrowing(toml: s1)
    XCTAssertEqual(custom.animations, c2.animations)
    XCTAssertEqual(custom.borders, c2.borders)

    let s2 = c2.serialize()
    let c3 = try OmniConfig.parseThrowing(toml: s2)
    XCTAssertEqual(c2.animations, c3.animations)
    XCTAssertEqual(s1, s2)
}
```

### Test 12: `testErrorHandlingInvalidAnimationValuesFallback`
Tests invalid TOML types:
- Non-throwing `parse` returns `.default` without crashing.
- Throwing `parseThrowing` raises `TOMLError.typeMismatch`.

```swift
func testErrorHandlingInvalidAnimationValuesFallback() {
    let invalidToml = """
    [animations]
    enabled = "should_be_bool"
    """

    let parsed = OmniConfig.parse(toml: invalidToml)
    XCTAssertEqual(parsed, OmniConfig.default)

    XCTAssertThrowsError(try OmniConfig.parseThrowing(toml: invalidToml)) { error in
        guard let tomlErr = error as? TOMLError, case .typeMismatch = tomlErr else {
            XCTFail("Expected TOMLError.typeMismatch, got \(error)")
            return
        }
    }
}
```

### Test 13: `testMalformedBezierCoordinatesSafety`
Validates that invalid bezier arrays (e.g. fewer than 4 coordinates) throw `TOMLError.typeMismatch` in strict mode, and that values outside [0, 1] for x coordinates clamp safely:

```swift
func testMalformedBezierCoordinatesSafety() {
    let malformedCoords = """
    [animations.beziers]
    incomplete = [0.1, 0.2]
    """

    XCTAssertThrowsError(try OmniConfig.parseThrowing(toml: malformedCoords))

    let overshootX = """
    [animations.beziers]
    clamped = [-0.5, 0.9, 1.5, 1.1]
    """
    let cfg = try? OmniConfig.parseThrowing(toml: overshootX)
    let bezier = cfg?.animations.beziers["clamped"]
    XCTAssertNotNil(bezier)
    XCTAssertEqual(bezier?.x1, 0.0) // Clamped to lower bound
    XCTAssertEqual(bezier?.x2, 1.0) // Clamped to upper bound
    XCTAssertEqual(bezier?.y1, 0.9) // y preserved
    XCTAssertEqual(bezier?.y2, 1.1) // y preserved for overshoot
}
```

### Test 14: `testSwift6ConcurrencyAndSendability`
Validates that all new types are fully `Sendable` and can be passed across concurrent Tasks:

```swift
func testSwift6ConcurrencyAndSendability() async {
    let original = OmniConfig.default

    let result = await Task.detached { () -> Bool in
        let cfg = original
        let curve = cfg.animations.curve(for: .windowMove)
        let order = cfg.borders.order
        return curve.isSpring && order == .belowWindow
    }.value

    XCTAssertTrue(result)
}
```

### Test 15: `testSnakeCaseAndCamelCaseAnimationAliases`
Validates that getters and setters for property aliases stay synchronized:

```swift
func testSnakeCaseAndCamelCaseAnimationAliases() {
    var anim = AnimationConfig()

    anim.window_open = "curveA"
    XCTAssertEqual(anim.windowOpen, "curveA")

    anim.windowOpen = "curveB"
    XCTAssertEqual(anim.window_open, "curveB")

    anim.window_close = "curveC"
    XCTAssertEqual(anim.windowClose, "curveC")

    anim.window_move = "curveD"
    XCTAssertEqual(anim.windowMove, "curveD")
}
```

---

## 7. Downstream Integration Guidelines (Features 21 & 22)

### 7.1 Hot-Reload Wiring in `Sources/omniblackd/main.swift` (Feature 21)

When `configWatcher.onConfigReloaded` fires:
```swift
configWatcher.onConfigReloaded = { [weak windowManager, weak borderManager, weak hotkeyEngine] reloaded in
    print("[+] Configuration hot-reloaded from \(configWatcher.configURL.path)")

    // 1. Hotkeys & Tiling Rules
    hotkeyEngine?.loadBindings(from: reloaded.hotkeys)
    if let wm = windowManager {
        wm.engine.settings = reloaded.dwindle.toDwindleSettings()
        wm.filterMatrix.floatingBundleIDs = WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)
        wm.filterMatrix.blacklistedOwnerNames = WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)

        // 2. Motion Policy Hot-Reload
        wm.motionPolicySettings.configEnabled = reloaded.animations.enabled

        // 3. Active Physics Curve Hot-Reload
        if let spring = reloaded.animations.resolveCurve(named: reloaded.animations.windowMove)?.springConfiguration {
            wm.physicsEngine.configuration = spring
        }

        wm.refreshDisplayGeometries()
        _ = try? wm.syncWithSystem(animated: reloaded.animations.enabled)
    }

    // 4. Border Geometry, Ordering & Fade Hot-Reload
    Task { @MainActor in
        if let bm = borderManager {
            bm.rimWidth = reloaded.borders.width
            bm.cornerRadius = reloaded.borders.radius
            bm.orderMode = reloaded.borders.order.windowOrderMode
            if let color = CGColor.parseHex(reloaded.borders.color) {
                bm.focusedColor = color
            }
            if !reloaded.borders.enabled {
                bm.removeAllBorders()
            } else {
                bm.refreshFocusedWindowFrame()
            }
        }
    }
}
```

### 7.2 IPC Control Socket Integration (Feature 22)

In `Sources/OmniCore/IPCSocketServer.swift`:
1. `get_state`: Include `"animations": { "enabled": config.animations.enabled, "window_move": config.animations.windowMove, "window_open": config.animations.windowOpen }` in the JSON response.
2. `set_animations`: Command taking boolean `enabled` or curve names, updating live configuration in memory and notifying `LiveWindowManager`.

---

## 8. Verification & Acceptance Criteria

1. `swift build` passes with zero warnings under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.
2. All 21 existing tests in `OmniConfigTests.swift` continue to pass without regression.
3. All 15 new test methods pass under `swift test --filter OmniConfigTests`.
4. Adversarial tests in `OmniConfigAdversarialTests.swift` pass without regression.
5. Zero placeholder stubs, dummy returns, or mock objects are present.

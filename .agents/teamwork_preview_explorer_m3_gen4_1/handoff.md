# Milestone M3 (R3) Handoff Report: TOML Configuration Engine & Data Models

## 1. Observation

### 1.1 Existing Configuration Structures & Consumers
Direct source inspection across `/Users/barut/OmniBlack/` revealed the existing configuration architecture:

1. **`Package.swift` (Lines 34–41)**:
   ```swift
   .target(
       name: "OmniCore",
       dependencies: ["OmniBridge"],
       swiftSettings: [
           .swiftLanguageMode(.v6),
           .unsafeFlags(["-strict-concurrency=complete"]),
           .unsafeFlags(["-O", "-whole-module-optimization"], .when(configuration: .release))
       ]
   )
   ```
   `OmniCore` has strictly **zero** third-party package dependencies. Any TOML parser and serializer must be implemented natively in Swift within `OmniCore`.

2. **`Sources/OmniCore/OmniConfig.swift` (Lines 7–104)**:
   Currently defines four models:
   - `BorderConfig` (lines 7–27): `enabled: Bool`, `width: CGFloat`, `color: String`, `radius: CGFloat`, `followSystemAXBorders: Bool`.
     - *Missing keys*: `rim_width`, `focused_color`, `active_color`, `unfocused_color`, `inactive_color`, `corner_radius`.
   - `DwindleConfig` (lines 30–70): `defaultSplitRatio: CGFloat`, `splitWidthMultiplier: CGFloat`, `smartSplit: Bool`, `innerGap: CGFloat`, `outerGap: CGFloat`, `singleWindowMode: String`.
     - *Missing keys*: `default_split_ratio`, `min_aspect_ratio`, `outer_gaps`, `inner_gaps`.
   - `RuleConfig` (lines 73–93): `float: [String]`, `ignore: [String]`.
     - *Missing structures*: Detailed window rules matching `bundle_id`, `title_regex`, `floating`, `workspace`.
   - `HotkeyBinding` (lines 96–104): `binding: String`, `action: String`.
     - *Missing structures*: Array of tables with discrete `key`, `modifiers`, `action`, `args`.

3. **Rudimentary Parser in `Sources/OmniCore/OmniConfig.swift` (Lines 230–346)**:
   - Implements an ad-hoc line scanner with `components(separatedBy: .newlines)`.
   - Naively splits on the first `=` (`guard let eqIndex = line.firstIndex(of: "=")`).
   - Fails on inline comments (e.g. `width = 2.5 # points` results in `Double("2.5 # points") == nil`, falling back to default).
   - Fails on nested tables (e.g. `[dwindle.outer_gaps]`).
   - Lacks generic AST; ignores syntax errors silently (non-throwing `OmniConfig.parse(toml: String) -> OmniConfig`).
   - Does not provide line or column numbers for syntax errors.
   - Does not support TOML escape sequences (`\"`, `\n`, `\t`, `\uXXXX`), literal strings (`'...'`), or multiline strings (`"""..."""`).

4. **Consumer Call Sites**:
   - `Sources/OmniUI/HardwareBorderManager.swift` (lines 21–61):
     ```swift
     public var cornerRadius: CGFloat
     public var rimWidth: CGFloat
     public var borderWidth: CGFloat { get { rimWidth } set { rimWidth = newValue } }
     public var focusedColor: CGColor
     public var activeColor: CGColor { get { focusedColor } set { focusedColor = newValue } }
     public var unfocusedColor: CGColor
     ```
     Borders are modeled around `rimWidth`/`borderWidth`, `focusedColor`/`activeColor`, `unfocusedColor`/`inactiveColor`, and `cornerRadius`.
   - `Sources/OmniCore/DwindleTree.swift` (lines 45–60):
     ```swift
     public struct DwindleSettings: Sendable, Equatable, Codable {
         public var defaultSplitRatio: CGFloat
         public var splitWidthMultiplier: CGFloat
         public var smartSplit: Bool
         public var innerGap: CGFloat
         public var outerGaps: GapInsets
         public var singleWindowMode: SingleWindowMode
         public var minWindowSize: CGSize
     ```
     Tiling layout uses `outerGaps: GapInsets` (top, left, bottom, right), `innerGap`, and `splitWidthMultiplier`.
   - `Sources/OmniCore/LiveWindowManager.swift` (lines 157–202):
     ```swift
     public struct WindowFilterMatrix: Sendable {
         public var blacklistedOwnerNames: Set<String>
         public var blacklistedBundleIDs: Set<String>
         public var floatingBundleIDs: Set<String>
     ```
   - `Sources/omniblackd/main.swift` (lines 323–340, 452–479, 754–778):
     `ConfigWatcher` reloads `OmniConfig` on file modification and propagates changes to `LiveWindowManager`, `HardwareBorderManager`, and `SkyLightHotkeyEngine`.
   - `Sources/OmniCore/IPCSocketServer.swift` (lines 447–456):
     Reads `borders.enabled`, `borders.width`, `borders.color`.
   - `Tests/OmniCoreTests/OmniConfigTests.swift` (lines 5–88):
     Tests `defaultConfigSerializationAndParsing` and `testCustomConfigParsing`.

---

## 2. Logic Chain

1. **Zero-Dependency Constraint**:
   Because `Package.swift` defines `OmniCore` without third-party dependencies, the TOML engine cannot import `Yams`, `TOMLDecoder`, or other external packages. A self-contained, native Swift 6 implementation is required.

2. **Swift 6 Concurrency & Value Semantics**:
   All configuration models and TOML AST nodes must be `Sendable`, `Equatable`, and preferably `Codable`. Value semantics (`struct`, `enum`) guarantee zero data races across concurrent actor/thread boundaries in `omniblackd` and `IPCSocketServer`.

3. **Dual Syntax & Backward Compatibility**:
   - UNIX desktop environments (Hyprland, Sway, Ghostty, Alacritty) conventionally use `snake_case` (e.g. `focused_color`, `default_split_ratio`, `outer_gaps`, `rim_width`).
   - Existing Swift codebase and existing tests (`OmniConfigTests.swift`) reference camelCase property names (e.g. `defaultSplitRatio`, `splitWidthMultiplier`, `innerGap`, `outerGap`, `followSystemAXBorders`).
   - Therefore, the configuration data models and TOML decoder must seamlessly accept both `snake_case` and `camelCase` identifiers. Computed property aliases (e.g. `rimWidth` referencing `width`, `focusedColor` referencing `color`, `minAspectRatio` referencing `splitWidthMultiplier`) preserve 100% source compatibility across all existing call sites.

4. **Multi-Model Rule Configuration**:
   - Legacy configuration exposes `[rules]` with `float = [...]` and `ignore = [...]`.
   - Milestone R3 requires window rules matching `bundle_id`, `title_regex`, `floating`, `workspace`.
   - The design integrates both: `[rules]` table (holding `float` and `ignore`) and `[[rules]]` array of tables (holding `WindowRuleConfig` elements). When decoded, rules with `floating == true` are automatically consolidated into `float`, and rules with `ignore == true` into `ignore`, guaranteeing that `WindowFilterMatrix` in `LiveWindowManager` instantly benefits from either syntax.

5. **Hotkey Model Unification**:
   - `[[hotkeys]]` in Milestone R3 specifies `key`, `modifiers`, `action`, `args`.
   - Existing `SkyLightHotkeyEngine` accepts `binding: String` (e.g. `"Option+h"`) and `action: String`.
   - Unification: `HotkeyBinding` holds `key: String?`, `modifiers: [String]`, `binding: String`, `action: String`, `args: [String]`. If `binding` is given, it deconstructs `modifiers` and `key`; if `key` and `modifiers` are given, it synthesizes `binding = (modifiers + [key]).joined(separator: "+")`. This provides zero-breakage interoperability.

6. **Parser Architecture & Error Diagnostics**:
   - A robust lexer-parser pipeline with position tracking (`line: Int, column: Int`) replaces the brittle string scanner.
   - Lexer recognizes: basic strings (`"..."`), literal strings (`'...'`), multi-line strings (`"""..."""`, `'''...'''`), escape sequences (`\n`, `\t`, `\"`, `\\`, `\uXXXX`), integers (decimal, hex `0x`, octal `0o`, binary `0b`), floats, booleans (`true`/`false`), bare keys, dotted keys, tables (`[...]`), arrays of tables (`[[...]]`), inline arrays (`[...]`), inline tables (`{...}`), and comments (`#...`).
   - Detailed `TOMLError` enum provides human-readable diagnostic messages with exact line and column coordinates, allowing invalid user configs to be rejected gracefully without terminating the daemon.

---

## 3. Recommended Implementation Blueprint

### 3.1 Data Structures in `Sources/OmniCore/OmniConfig.swift`

```swift
import Foundation
import CoreGraphics

// MARK: - Position & Error Reporting

public struct TOMLPosition: Sendable, Equatable, Hashable, CustomStringConvertible {
    public let line: Int
    public let column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }

    public var description: String {
        "line \(line), column \(column)"
    }
}

public enum TOMLError: Error, Sendable, Equatable, CustomStringConvertible {
    case unexpectedCharacter(Character, position: TOMLPosition)
    case unterminatedString(position: TOMLPosition)
    case invalidEscapeSequence(String, position: TOMLPosition)
    case invalidNumber(String, position: TOMLPosition)
    case unexpectedToken(token: String, expected: String, position: TOMLPosition)
    case unexpectedEOF(expected: String)
    case duplicateKey(key: String, position: TOMLPosition)
    case invalidTableHeader(header: String, position: TOMLPosition)
    case typeMismatch(key: String, expected: String, actual: String, position: TOMLPosition?)
    case invalidEncoding

    public var description: String {
        switch self {
        case .unexpectedCharacter(let c, let pos):
            return "TOML Parse Error at \(pos): unexpected character '\(c)'"
        case .unterminatedString(let pos):
            return "TOML Parse Error at \(pos): unterminated string literal"
        case .invalidEscapeSequence(let seq, let pos):
            return "TOML Parse Error at \(pos): invalid escape sequence '\(seq)'"
        case .invalidNumber(let raw, let pos):
            return "TOML Parse Error at \(pos): invalid number format '\(raw)'"
        case .unexpectedToken(let tok, let exp, let pos):
            return "TOML Parse Error at \(pos): unexpected token '\(tok)', expected '\(exp)'"
        case .unexpectedEOF(let exp):
            return "TOML Parse Error at EOF: unexpected end of file, expected '\(exp)'"
        case .duplicateKey(let k, let pos):
            return "TOML Parse Error at \(pos): duplicate key '\(k)'"
        case .invalidTableHeader(let h, let pos):
            return "TOML Parse Error at \(pos): invalid table header '[\(h)]'"
        case .typeMismatch(let k, let exp, let act, let pos):
            let posStr = pos.map { " at \($0)" } ?? ""
            return "TOML Decode Error\(posStr): key '\(k)' expected \(exp), got \(act)"
        case .invalidEncoding:
            return "TOML Error: input is not valid UTF-8 text"
        }
    }
}

// MARK: - TOML AST Values

public enum TOMLValue: Sendable, Equatable {
    case string(String)
    case integer(Int64)
    case float(Double)
    case boolean(Bool)
    case array([TOMLValue])
    case table([String: TOMLValue])
    case arrayTable([[String: TOMLValue]])

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .integer(let i): return Int(i)
        case .float(let f): return Int(f)
        default: return nil
        }
    }

    public var int64Value: Int64? {
        switch self {
        case .integer(let i): return i
        case .float(let f): return Int64(f)
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .float(let f): return f
        case .integer(let i): return Double(i)
        default: return nil
        }
    }

    public var cgFloatValue: CGFloat? {
        guard let d = doubleValue else { return nil }
        return CGFloat(d)
    }

    public var boolValue: Bool? {
        if case .boolean(let b) = self { return b }
        return nil
    }

    public var arrayValue: [TOMLValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var tableValue: [String: TOMLValue]? {
        if case .table(let t) = self { return t }
        return nil
    }

    public var arrayTableValue: [[String: TOMLValue]]? {
        switch self {
        case .arrayTable(let a): return a
        case .array(let a): return a.compactMap { $0.tableValue }
        default: return nil
        }
    }

    public subscript(key: String) -> TOMLValue? {
        if case .table(let t) = self { return t[key] }
        return nil
    }
}

// MARK: - OmniConfig Models

/// Configuration for hardware border overlays.
public struct BorderConfig: Sendable, Equatable, Codable {
    public var enabled: Bool
    public var width: CGFloat
    public var color: String
    public var unfocusedColor: String
    public var radius: CGFloat
    public var followSystemAXBorders: Bool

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
        followSystemAXBorders: Bool = false
    ) {
        self.enabled = enabled
        self.width = rimWidth ?? width
        self.color = focusedColor ?? activeColor ?? color
        self.unfocusedColor = inactiveColor ?? unfocusedColor
        self.radius = cornerRadius ?? radius
        self.followSystemAXBorders = followSystemAXBorders
    }
}

/// Configuration for Hyprland-style Dwindle BSP layout.
public struct DwindleConfig: Sendable, Equatable, Codable {
    public var defaultSplitRatio: CGFloat
    public var splitWidthMultiplier: CGFloat
    public var smartSplit: Bool
    public var innerGap: CGFloat
    public var outerGaps: GapInsets
    public var singleWindowMode: String

    public var minAspectRatio: CGFloat {
        get { splitWidthMultiplier }
        set { splitWidthMultiplier = newValue }
    }

    public var innerGaps: CGFloat {
        get { innerGap }
        set { innerGap = newValue }
    }

    public var outerGap: CGFloat {
        get { outerGaps.top }
        set { outerGaps = GapInsets(all: newValue) }
    }

    public init(
        defaultSplitRatio: CGFloat = 1.0,
        splitWidthMultiplier: CGFloat = 1.0,
        smartSplit: Bool = true,
        innerGap: CGFloat = 8.0,
        outerGap: CGFloat = 8.0,
        outerGaps: GapInsets? = nil,
        singleWindowMode: String = "fullscreen"
    ) {
        self.defaultSplitRatio = defaultSplitRatio
        self.splitWidthMultiplier = splitWidthMultiplier
        self.smartSplit = smartSplit
        self.innerGap = innerGap
        self.outerGaps = outerGaps ?? GapInsets(all: outerGap)
        self.singleWindowMode = singleWindowMode
    }

    public func toDwindleSettings() -> DwindleSettings {
        let mode: SingleWindowMode
        switch singleWindowMode.lowercased() {
        case "tiled": mode = .tiled
        case "fit": mode = .fit
        default: mode = .fullscreen
        }
        return DwindleSettings(
            defaultSplitRatio: defaultSplitRatio,
            splitWidthMultiplier: splitWidthMultiplier,
            smartSplit: smartSplit,
            innerGap: innerGap,
            outerGaps: outerGaps,
            singleWindowMode: mode
        )
    }
}

/// Specific window rule for matching application windows.
public struct WindowRuleConfig: Sendable, Equatable, Codable {
    public var bundleID: String?
    public var titleRegex: String?
    public var floating: Bool?
    public var workspace: UInt64?
    public var ignore: Bool?

    public init(
        bundleID: String? = nil,
        titleRegex: String? = nil,
        floating: Bool? = nil,
        workspace: UInt64? = nil,
        ignore: Bool? = nil
    ) {
        self.bundleID = bundleID
        self.titleRegex = titleRegex
        self.floating = floating
        self.workspace = workspace
        self.ignore = ignore
    }
}

/// Window filtering and exclusion rules.
public struct RuleConfig: Sendable, Equatable, Codable {
    public var float: [String]
    public var ignore: [String]
    public var rules: [WindowRuleConfig]

    public init(
        float: [String] = [
            "com.apple.systempreferences",
            "com.apple.Settings",
            "com.apple.archiveutility",
            "com.apple.keychainaccess",
            "com.1password.1password"
        ],
        ignore: [String] = [
            "Window Server", "Dock", "SystemUIServer", "ControlCenter",
            "NotificationCenter", "Spotlight", "Wallpaper"
        ],
        rules: [WindowRuleConfig] = []
    ) {
        self.float = float
        self.ignore = ignore
        self.rules = rules
    }

    public var allFloatingBundleIDs: Set<String> {
        var set = Set(float)
        for r in rules where r.floating == true {
            if let bid = r.bundleID { set.insert(bid) }
        }
        return set
    }

    public var allIgnoredNames: Set<String> {
        var set = Set(ignore)
        for r in rules where r.ignore == true {
            if let bid = r.bundleID { set.insert(bid) }
        }
        return set
    }
}

/// Individual keyboard shortcut mapping.
public struct HotkeyBinding: Sendable, Equatable, Codable {
    public var key: String?
    public var modifiers: [String]
    public var binding: String
    public var action: String
    public var args: [String]

    public init(
        binding: String,
        action: String,
        args: [String] = []
    ) {
        self.binding = binding
        self.action = action
        self.args = args

        let parts = binding.components(separatedBy: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count > 1 {
            self.modifiers = Array(parts.dropLast())
            self.key = parts.last
        } else if parts.count == 1 {
            self.modifiers = []
            self.key = parts[0]
        } else {
            self.modifiers = []
            self.key = nil
        }
    }

    public init(
        key: String,
        modifiers: [String] = [],
        action: String,
        args: [String] = []
    ) {
        self.key = key
        self.modifiers = modifiers
        self.action = action
        self.args = args
        if modifiers.isEmpty {
            self.binding = key
        } else {
            self.binding = (modifiers + [key]).joined(separator: "+")
        }
    }
}

/// Root declarative configuration for OmniBlack.
public struct OmniConfig: Sendable, Equatable, Codable {
    public var borders: BorderConfig
    public var dwindle: DwindleConfig
    public var rules: RuleConfig
    public var hotkeys: [HotkeyBinding]

    public init(
        borders: BorderConfig = BorderConfig(),
        dwindle: DwindleConfig = DwindleConfig(),
        rules: RuleConfig = RuleConfig(),
        hotkeys: [HotkeyBinding] = Self.defaultHotkeys
    ) {
        self.borders = borders
        self.dwindle = dwindle
        self.rules = rules
        self.hotkeys = hotkeys
    }

    public static let defaultHotkeys: [HotkeyBinding] = [
        HotkeyBinding(binding: "Option+Left Arrow", action: "focus_left"),
        HotkeyBinding(binding: "Option+Right Arrow", action: "focus_right"),
        HotkeyBinding(binding: "Option+Up Arrow", action: "focus_up"),
        HotkeyBinding(binding: "Option+Down Arrow", action: "focus_down"),
        HotkeyBinding(binding: "Option+h", action: "focus_left"),
        HotkeyBinding(binding: "Option+l", action: "focus_right"),
        HotkeyBinding(binding: "Option+k", action: "focus_up"),
        HotkeyBinding(binding: "Option+j", action: "focus_down"),

        HotkeyBinding(binding: "Option+Shift+Left Arrow", action: "swap_left"),
        HotkeyBinding(binding: "Option+Shift+Right Arrow", action: "swap_right"),
        HotkeyBinding(binding: "Option+Shift+Up Arrow", action: "swap_up"),
        HotkeyBinding(binding: "Option+Shift+Down Arrow", action: "swap_down"),
        HotkeyBinding(binding: "Option+Shift+h", action: "swap_left"),
        HotkeyBinding(binding: "Option+Shift+l", action: "swap_right"),
        HotkeyBinding(binding: "Option+Shift+k", action: "swap_up"),
        HotkeyBinding(binding: "Option+Shift+j", action: "swap_down"),

        HotkeyBinding(binding: "Control+Option+Left Arrow", action: "move_left"),
        HotkeyBinding(binding: "Control+Option+Right Arrow", action: "move_right"),
        HotkeyBinding(binding: "Control+Option+Up Arrow", action: "move_up"),
        HotkeyBinding(binding: "Control+Option+Down Arrow", action: "move_down"),

        HotkeyBinding(binding: "Option+g", action: "group_tab"),
        HotkeyBinding(binding: "Option+u", action: "ungroup_tab"),
        HotkeyBinding(binding: "Option+BracketRight", action: "cycle_tab_forward"),
        HotkeyBinding(binding: "Option+BracketLeft", action: "cycle_tab_backward"),

        HotkeyBinding(binding: "Option+f", action: "toggle_fullscreen"),
        HotkeyBinding(binding: "Option+Shift+Space", action: "toggle_floating"),

        HotkeyBinding(binding: "Option+Tab", action: "toggle_overview"),
        HotkeyBinding(binding: "Option+Space", action: "toggle_overview"),
        HotkeyBinding(binding: "Command+Option+Space", action: "toggle_overview"),
        HotkeyBinding(binding: "Command+Option+o", action: "toggle_overview"),

        HotkeyBinding(binding: "Option+Equal", action: "split_ratio_grow"),
        HotkeyBinding(binding: "Option+Minus", action: "split_ratio_shrink"),
        HotkeyBinding(binding: "Option+r", action: "toggle_split"),
        HotkeyBinding(binding: "Option+Shift+r", action: "reload_config")
    ]

    public static let `default` = OmniConfig()

    public static var defaultConfigURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/omniblack/config.toml")
    }
}
```

---

### 3.2 Native Swift TOML Engine Architecture

The TOML engine consists of three decoupled components:
1. `TOMLLexer`: Scans raw string into discrete tokens with exact line and column coordinates.
2. `TOMLParser`: Consumes tokens, handles table headers, nested dotted keys, arrays of tables, inline tables, inline arrays, and produces a strongly typed `[String: TOMLValue]` table.
3. `TOMLSerializer`: Converts values and models back into clean, canonical TOML text with preserved comments.

#### Lexer Specification (`TOMLLexer`)
- **State**:
  `source: String`, `index: String.Index`, `line: Int` (1-based), `column: Int` (1-based).
- **Token Types**:
  - Delimiters: `.equal`, `.period`, `.comma`, `.leftBracket`, `.rightBracket`, `.doubleLeftBracket`, `.doubleRightBracket`, `.leftBrace`, `.rightBrace`, `.newline`.
  - Values: `.string(String)`, `.integer(Int64)`, `.float(Double)`, `.boolean(Bool)`.
  - Identifiers: `.bareKey(String)`.
  - Termination: `.eof`.
- **Lexing Invariants**:
  - Handles multiline strings (`"""..."""` and `'''...'''`). Spec compliance: if the first character following the opening `"""` is a newline, it is automatically discarded.
  - Decodes escape characters: `\"`, `\\`, `\b`, `\f`, `\n`, `\r`, `\t`, and unicode scalars `\uXXXX` (4 hex digits) and `\UXXXXXXXX` (8 hex digits).
  - Handles numbers: underscores between digits (e.g. `1_000_000`) are stripped before parsing. Prefixes `0x` (hexadecimal), `0o` (octal), `0b` (binary) parse into `Int64`.
  - Handles comments: `#` consumes characters until `\n` or EOF.
  - Bracket nesting: Inside `[...]` and `{...}`, newlines and trailing commas are treated as whitespace.

#### Parser Specification (`TOMLParser`)
- **Dotted Key Support**:
  When encountering `borders.width = 3.0` or `a.b.c = "val"`, intermediate tables are created dynamically.
- **Array of Tables (`[[section]]`)**:
  When `[[section]]` is encountered:
  If `root[section]` does not exist, initialize with `TOMLValue.arrayTable([])`.
  Append a new empty dictionary `[String: TOMLValue]()` and set active table path pointing to the new table element.
- **Error Propagation**:
  Any unexpected token, unmatched bracket, or syntax corruption immediately throws `TOMLError` with exact `TOMLPosition(line: line, column: column)` and descriptive explanation.

#### Serializer Specification (`TOMLSerializer`)
- Outputs canonical TOML:
  ```toml
  # OmniBlack Desktop Environment Configuration
  # Location: ~/.config/omniblack/config.toml

  [borders]
  enabled = true
  width = 2.5
  focused_color = "#33D17A"
  unfocused_color = "#00000000"
  corner_radius = 10.0
  follow_system_ax_borders = false

  [dwindle]
  default_split_ratio = 1.0
  split_width_multiplier = 1.0
  smart_split = true
  inner_gaps = 8.0
  outer_gaps = 8.0
  single_window_mode = "fullscreen"

  [rules]
  float = [
      "com.apple.systempreferences",
      "com.apple.Settings",
  ]
  ignore = [
      "Window Server",
      "Dock",
  ]

  [[rules]]
  bundle_id = "com.apple.Safari"
  title_regex = "^Picture in Picture$"
  floating = true
  workspace = 2

  [[hotkeys]]
  key = "Left Arrow"
  modifiers = ["Option"]
  binding = "Option+Left Arrow"
  action = "focus_left"
  args = []
  ```

#### Decoding Helpers on `OmniConfig`
```swift
extension OmniConfig {
    public static func parse(toml: String) -> OmniConfig {
        (try? parseThrowing(toml: toml)) ?? .default
    }

    public static func parseThrowing(toml: String) throws -> OmniConfig {
        let parser = TOMLParser(source: toml)
        let root = try parser.parse()
        return try decode(from: root)
    }

    public static func load(from url: URL = defaultConfigURL) -> OmniConfig {
        guard let data = try? Data(contentsOf: url),
              let str = String(data: data, encoding: .utf8) else {
            return .default
        }
        return parse(toml: str)
    }

    public static func loadThrowing(from url: URL = defaultConfigURL) throws -> OmniConfig {
        let data = try Data(contentsOf: url)
        guard let str = String(data: data, encoding: .utf8) else {
            throw TOMLError.invalidEncoding
        }
        return try parseThrowing(toml: str)
    }

    public func save(to url: URL = defaultConfigURL) throws {
        let parentDir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        let tomlString = serialize()
        try tomlString.write(to: url, atomically: true, encoding: .utf8)
    }
}
```

---

## 4. Caveats

1. **No Third-Party Package Usage**:
   The parser must remain 100% native Swift without external dependencies.
2. **Backward Compatibility Guarantee**:
   Existing tests (`OmniConfigTests.swift`) assert properties like `borders.color`, `borders.width`, `dwindle.defaultSplitRatio`, and `dwindle.outerGap`. All property aliases (`focusedColor`, `rimWidth`, etc.) and non-throwing `parse(toml:)` must be preserved.
3. **Regex Performance in Window Rules**:
   `titleRegex` compilation should be cached lazily in `NSRegularExpression` when evaluated in `LiveWindowManager` to prevent recompilation during high-frequency window creation events.

---

## 5. Conclusion

- The existing `OmniConfig.swift` implementation is a preliminary line-by-line scanner that lacks full TOML 1.0 AST support, misses required configuration knobs (`rim_width`, `focused_color`, `active_color`, `unfocused_color`, `inactive_color`, `min_aspect_ratio`, `outer_gaps`, `inner_gaps`, `[[rules]]`, `[[hotkeys]]`), and drops errors silently.
- The proposed architecture delivers:
  1. A dependency-free, memory-safe, Swift 6 strictly concurrent (`Sendable`) TOML parser and serializer.
  2. Complete syntax error diagnostics with 1-based line and column coordinates (`TOMLError`).
  3. Seamless support for snake_case and camelCase identifiers across all sections (`[borders]`, `[dwindle]`, `[rules]`, `[[rules]]`, `[[hotkeys]]`).
  4. 100% backward compatibility with all existing consumers (`LiveWindowManager`, `HardwareBorderManager`, `SkyLightHotkeyEngine`, `IPCSocketServer`, `omniblackd`).

---

## 6. Verification Method

1. **Compile OmniCore under Swift 6 Strict Concurrency**:
   ```bash
   swift build
   ```
   Must compile with zero warnings and zero errors under `-strict-concurrency=complete`.

2. **Run Existing Test Suite**:
   ```bash
   swift test --filter OmniConfigTests
   ```
   All existing tests must pass with 0 failures.

3. **Verify New Test Cases**:
   Add comprehensive test coverage in `Tests/OmniCoreTests/OmniConfigTests.swift`:
   - `testSyntaxErrorReporting`: Assert that malformed TOML (e.g. `foo = "unclosed`, `bar = 1.2.3`, `[unclosed_table`) throws `TOMLError` with correct line and column positions.
   - `testSnakeCaseAndAliases`: Assert that `rim_width`, `focused_color`, `active_color`, `unfocused_color`, `corner_radius`, `default_split_ratio`, `min_aspect_ratio`, `outer_gaps`, `inner_gaps` decode and serialize properly.
   - `testWindowRulesArrayOfTables`: Assert `[[rules]]` parses `bundle_id`, `title_regex`, `floating`, and `workspace`.
   - `testHotkeysArrayOfTables`: Assert `[[hotkeys]]` parses `key`, `modifiers`, `action`, `args`.
   - `testCommentsAndWhitespace`: Assert inline comments (`# ...`) and blank lines do not corrupt parsed values.
   - `testRoundTripSerialization`: Assert `OmniConfig.parse(toml: config.serialize()) == config`.

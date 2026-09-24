# Comprehensive Architectural Specification & Design Analysis
## Milestone M3: Special Workspace Manager, Window Rule V2 Engine & OmniConfig Integration
### Features 14, 15, and 16

- **Agent**: `teamwork_preview_explorer_m3_gen9_2`
- **Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_2`
- **Authoritative Milestone**: Milestone M3 (Features 14, 15, 16)
- **Authoritative Roadmap**: `/Users/barut/OmniBlack/PROJECT.md`
- **User Request Context**: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (§R3, 2026-09-22T03:40:31Z)
- **Reference Repositories**: `/Users/barut/OmniWM/Refrences/Hyprland`, `/Users/barut/OmniBlack/docs/macosspacesrev/`

---

## 1. Executive Summary & Problem Boundary

Milestone M3 achieves functional and architectural parity with Hyprland's advanced dynamic desktop mechanics, specifically:
1. **Feature 14 (`Hyprland_SpecialWorkspaces`)**: `SpecialWorkspaceManager` managing named scratchpads (`special:<name>`), WindowServer level stacking at floating level (`kCGFloatingWindowLevel = 3`) above tiled windows (`level = 0`), animated slide and popin toggle transitions, backdrop dimming panels, multi-monitor display migration, and seamless focus restoration.
2. **Feature 15 (`Hyprland_WindowRulesV2`)**: Regex-backed `WindowRuleV2Engine` matching window criteria (`app_id`, `appName`, `title`, `initialTitle`, `isFloating`, `isFullscreen`, `workspace`, `tag`) and applying static/dynamic property overrides (`floating`, `workspace`, `size`, `position`, `center`, `noInitialFocus`, `splitRatio`, `columnWidth`, `animationStyle`, `noAnim`, `opacity`, `inactiveOpacity`, `borderWidth`, `borderColor`, `noBorder`, `tag`, `ignore`) with thread-safe regex compilation caching.
3. **Feature 16 (`Hyprland_ConfigIntegration`)**: Extension of `Sources/OmniCore/OmniConfig.swift` TOML parser and serializer to support `[[rules.v2]]` table arrays, Hyprland-style `windowrulev2 = [...]` string arrays, and `[niri]` horizontal ribbon settings.

All components strictly comply with:
- **AGENTS.md API Selection Hierarchy**: WindowServer private SPIs (`_SLSTransactionSetWindowSystemLevel`, `_SLSTransactionOrderWindow`, `_SLSMoveWindow`, `_SLPSSetFrontProcessWithOptions`) via `OmniBridge` without public `AXUIElement` mutations.
- **Swift 6 Strict Concurrency**: All models are `Sendable` or thread-safe `@unchecked Sendable` under `-strict-concurrency=complete`.
- **Atomic Operations**: All geometry, ordering, and level changes are batched atomically via `SLSTransaction`.
- **Zero Stub Policy**: Concrete, mathematically rigorous implementations ready for implementation.

---

## 2. Deep Analysis of Existing Codebase

### 2.1 OmniConfig.swift Architecture
- **Location**: `Sources/OmniCore/OmniConfig.swift` (2401 lines).
- **Core Mechanism**:
  - `TOMLLexer`: Tokenizes UTF-8 source into `TOMLToken` stream with exact line/column tracking (`TOMLPosition`).
  - `TOMLParser`: Hand-written recursive descent parser converting tokens into a strongly-typed AST: `[String: TOMLValue]`, where `TOMLValue` encompasses `.string`, `.integer`, `.float`, `.boolean`, `.array`, `.table`, and `.arrayTable`.
  - Nested table paths: Table headers `[section]` and array table headers `[[array.path]]` parse dotted key segments (e.g. `path = ["rules", "v2"]`).
  - Decoder: `OmniConfig.decode(from: [String: TOMLValue])` translates AST nodes into typed configuration structs (`BorderConfig`, `DwindleConfig`, `RuleConfig`, `[HotkeyBinding]`, `AnimationConfig`).
  - Serializer: `OmniConfig.serialize()` renders configuration structs back into canonical, human-readable TOML.
- **Current Limitations**:
  - Only supports v1 rule configuration (`RuleConfig` with `float: [String]`, `ignore: [String]`, and `rules: [WindowRuleConfig]`).
  - Lacks `[niri]` configuration section (leaving NiriLayoutEngine relying solely on internal defaults).
  - Lacks support for Hyprland's `[[rules.v2]]` table arrays or `windowrulev2 = [...]` string arrays.

### 2.2 LiveWindowManager.swift Architecture
- **Location**: `Sources/OmniCore/LiveWindowManager.swift` (2027 lines).
- **Window Management Flow**:
  - `handleWindowCreated(window: WindowInfo, ...)`: Evaluates candidate window against `WindowFilterMatrix` (6 layers: window level, self-PID, system agents, geometry sanity, bundle ID, AX subrole).
  - Classifies as `.tile` or `.float(reason:)`.
  - Tiled windows are inserted into `engine` (Dwindle) and `niriEngine` (Ribbon).
  - Focus is granted via private SPI: `OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)`.
- **Current Limitations**:
  - Does not check dynamic window rules v2 upon window creation or state changes.
  - Lacks special workspace / scratchpad routing; all windows are assigned to normal desktop workspaces.
  - No mechanism to elevate windows to floating level (`kCGFloatingWindowLevel = 3`) during runtime without changing their space.

### 2.3 WindowTransaction.swift & OmniBridge SPI Bindings
- **Location**: `Sources/OmniCore/WindowTransaction.swift` and `Sources/OmniBridge/OmniBridge.c`.
- **Available SPIs**:
  - `OmniBridge_TransactionSetWindowSystemLevel(txn, wid, level)`: Dynamically bound to `s_fn_SLSTransactionSetWindowSystemLevel`. Directly changes the WindowServer display level of a window atomically inside an `SLSTransaction`.
  - `WindowTransactionContext.setSystemLevel(wid: UInt32, level: Int32)`: Swift wrapper in `WindowTransaction.swift:78-87`.
  - `WindowTransactionContext.order(wid: UInt32, mode: WindowOrderMode, relativeTo: UInt32)`: Controls z-ordering (`.above = 1`, `.below = -1`, `.out = 0`).
  - `WindowTransactionContext.setTransform(wid: UInt32, transform: CGAffineTransform, flags: UInt32)`: Applies hardware-accelerated affine transformations to window backing surfaces.
  - `WindowTransactionContext.setAlpha(wid: UInt32, alpha: Float)`: Adjusts window compositor opacity without AppKit animation glide.
- **Key Observation**: The WindowServer primitives for window level elevation, hardware transform animation, opacity fading, and atomic unmapping already exist in `WindowTransactionContext`. `SpecialWorkspaceManager` can orchestrate them cleanly.

---

## 3. Specification & Design: OmniConfig Integration (Feature 16)

### 3.1 Data Structures & Models

#### 3.1.1 NiriConfig
Represents configuration settings for the Niri infinite horizontal scrolling ribbon engine:

```swift
public struct NiriConfig: Sendable, Equatable, Codable {
    public var gap: CGFloat
    public var defaultColumnWidth: ColumnWidth
    public var centerFocusedColumn: CenterFocusedColumn
    public var windowInset: CGFloat
    public var presetColumnWidths: [ColumnWidth]

    public init(
        gap: CGFloat = 8.0,
        defaultColumnWidth: ColumnWidth = .presetOneHalf,
        centerFocusedColumn: CenterFocusedColumn = .onOverflow,
        windowInset: CGFloat = 0.0,
        presetColumnWidths: [ColumnWidth] = ColumnWidth.defaultPresets
    ) {
        self.gap = max(0.0, gap)
        self.defaultColumnWidth = defaultColumnWidth
        self.centerFocusedColumn = centerFocusedColumn
        self.windowInset = max(0.0, windowInset)
        self.presetColumnWidths = presetColumnWidths
    }

    public func toNiriSettings() -> NiriSettings {
        NiriSettings(
            gap: gap,
            defaultWidth: defaultColumnWidth,
            centerMode: centerFocusedColumn,
            windowInset: windowInset
        )
    }
}
```

#### 3.1.2 WindowRuleV2Config & RuleConfig Extensions
Extending `RuleConfig` to accommodate v2 rules while preserving 100% backward compatibility:

```swift
public struct RuleConfig: Sendable, Equatable, Codable {
    public var float: [String]
    public var ignore: [String]
    public var rules: [WindowRuleConfig]         // Legacy v1 rules
    public var rulesV2: [WindowRuleV2]           // Hyprland v2 structured rules
    public var windowRuleV2Strings: [String]     // Hyprland v2 string rules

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
        rules: [WindowRuleConfig] = [],
        rulesV2: [WindowRuleV2] = [],
        windowRuleV2Strings: [String] = []
    ) {
        self.float = float
        self.ignore = ignore
        self.rules = rules
        self.rulesV2 = rulesV2
        self.windowRuleV2Strings = windowRuleV2Strings
    }
}
```

### 3.2 TOML Syntax Specification

#### 3.2.1 `[niri]` Section
```toml
[niri]
gap = 12.0
default_column_width = "1/2"               # Accepts "1/3", "1/2", "2/3", "1/1", or float 0.5
center_focused_column = "on_overflow"     # Accepts "always", "on_overflow", "never"
window_inset = 0.0
preset_column_widths = ["1/3", "1/2", "2/3", "1/1"]
```

#### 3.2.2 `[[rules.v2]]` Table Array
```toml
[[rules.v2]]
# Match Criteria
bundle_id = "com.apple.Terminal"
title = "^Terminal —.*"
is_floating = false

# Overrides / Effects
floating = true
workspace = "special:term"
size = [900, 600]
position = [100, 100]
center = true
no_initial_focus = false
split_ratio = 1.1
column_width = "2/3"
animation_style = "popin 80%"
no_anim = false
opacity = 0.95
inactive_opacity = 0.85
border_width = 3.0
border_color = "#33D17A"
no_border = false
tag = "terminal"
ignore = false
```

#### 3.2.3 `windowrulev2 = [...]` String Array
```toml
[rules]
float = ["com.apple.Calculator"]
ignore = ["Dock"]

windowrulev2 = [
    "float, class:(com.apple.Calculator)",
    "workspace special:term, class:(com.apple.Terminal)",
    "size 900 600, class:(com.apple.Terminal)",
    "center, class:(com.apple.Terminal)",
    "opacity 0.92 0.82, class:(com.sublimetext.4)",
    "animation slide bottom, class:(com.apple.Terminal)",
    "splitratio 1.2, class:(com.apple.finder)",
    "column_width 1/2, class:(com.tinyspeck.slackmacgap)",
    "noborder, class:(mpv)"
]
```

### 3.3 Parser & Serializer Implementation Details

#### 3.3.1 Parsing AST Logic
In `OmniConfig.decode(from root:)`:
1. **Decode `[niri]`**:
   Inspect `root["niri"]`. Extract `gap` (double), `default_column_width` (string or float), `center_focused_column` (string mapped to enum), `window_inset` (double), `preset_column_widths` (array of strings/doubles).
2. **Decode `[[rules.v2]]`**:
   - `TOMLParser` path resolution produces either:
     - `root["rules"]?.tableValue?["v2"]?.arrayTableValue`
     - or `root["rules.v2"]?.arrayTableValue`
     - or `root["rules_v2"]?.arrayTableValue`
   - Iterate over each dictionary, decoding criteria (`bundle_id`/`app_id`, `appName`/`class`, `title`, `initialTitle`, `isFloating`, `isFullscreen`, `workspace`, `tag`) and effects (`floating`, `workspace`, `size`, `position`, `center`, `noInitialFocus`, `splitRatio`, `columnWidth`, `animationStyle`, `noAnim`, `opacity`, `inactiveOpacity`, `borderWidth`, `borderColor`, `noBorder`, `tag`, `ignore`).
3. **Decode `windowrulev2 = [...]`**:
   - Inspect `root["windowrulev2"]` or `root["rules"]?.tableValue?["windowrulev2"]`.
   - Parse each string using `WindowRuleV2.parse(ruleString:)` and append to `rules.rulesV2`.

#### 3.3.2 Serialization Logic
In `OmniConfig.serialize()`:
```swift
// Serialize [niri]
toml += """

[niri]
gap = \(niri.gap)
default_column_width = "\(niri.defaultColumnWidth.description)"
center_focused_column = "\(niri.centerFocusedColumn.rawValue)"
window_inset = \(niri.windowInset)

"""

// Serialize windowrulev2 strings
if !rules.windowRuleV2Strings.isEmpty {
    toml += "windowrulev2 = [\n"
    toml += rules.windowRuleV2Strings.map { "    \"\(Self.escapeTOMLString($0))\"" }.joined(separator: ",\n")
    toml += "\n]\n"
}

// Serialize [[rules.v2]]
for r in rules.rulesV2 {
    toml += "\n[[rules.v2]]\n"
    if let bid = r.criteria.appID { toml += "bundle_id = \"\(Self.escapeTOMLString(bid))\"\n" }
    if let t = r.criteria.title { toml += "title = \"\(Self.escapeTOMLString(t))\"\n" }
    if let fl = r.effects.floating { toml += "floating = \(fl)\n" }
    if let ws = r.effects.workspace { toml += "workspace = \"\(Self.escapeTOMLString(ws))\"\n" }
    if let s = r.effects.size { toml += "size = [\(s.width), \(s.height)]\n" }
    if let c = r.effects.center { toml += "center = \(c)\n" }
    if let r = r.effects.splitRatio { toml += "split_ratio = \(r)\n" }
    if let cw = r.effects.columnWidth { toml += "column_width = \"\(cw.description)\"\n" }
    // ... remaining properties
}
```

---

## 4. Specification & Design: SpecialWorkspaceManager (Feature 14)

### 4.1 System Overview & Responsibilities
`SpecialWorkspaceManager` manages Hyprland-grade named scratchpads (`special:<name>`) within macOS WindowServer:
- **Scratchpad Lifecycle**: Windows can be moved into a named scratchpad (`movetoworkspace special:<name>`) and toggled onto the active monitor (`togglespecialworkspace [name]`).
- **Level Stacking**: Scratchpad windows are elevated to `kCGFloatingWindowLevel = 3` (`NSWindow.Level.floating`) inside an atomic `SLSTransaction`, guaranteeing they float securely above all tiled desktop windows (`level = 0`).
- **Dimming Backdrop Panel**: Coordinates an obsidian backdrop panel positioned at `level = 2` (between tiled windows and floating scratchpads), providing visual isolation with smooth opacity fading (0.0 to 0.40).
- **Transitions**: Parameterized entrance and exit animations (Popin spring, Slide from monitor edge, SlideFade).
- **Multi-Monitor Stealing / Display Migration**: When a scratchpad is summoned on Display B while currently visible on Display A, it is smoothly withdrawn from Display A and presented on Display B without coordinate disorientation.
- **Focus Restoration**: Remembers the previously focused window on the target monitor and restores key focus via `_SLPSSetFrontProcessWithOptions` upon scratchpad dismissal.

### 4.2 Data Models

```swift
public struct SpecialWorkspace: Sendable, Equatable {
    public let name: String                              // e.g. "special:term"
    public var windowIDs: [WindowID]                     // Windows assigned to this scratchpad
    public var activeWindowID: WindowID?                 // Currently active window within the scratchpad
    public var isVisible: Bool                           // Currently presented on screen
    public var displayID: CGDirectDisplayID?             // Display where scratchpad is currently rendered
    public var previousFocusedWindowID: WindowID?        // Window focused before scratchpad was toggled
    public var customBounds: CGRect?                     // Optional custom bounds override
    public var animationStyle: AnimationStyle            // Entrance/exit animation style

    public init(
        name: String,
        windowIDs: [WindowID] = [],
        activeWindowID: WindowID? = nil,
        isVisible: Bool = false,
        displayID: CGDirectDisplayID? = nil,
        previousFocusedWindowID: WindowID? = nil,
        customBounds: CGRect? = nil,
        animationStyle: AnimationStyle = .popin(minPercent: 0.8)
    ) {
        self.name = name.hasPrefix("special:") ? name : "special:\(name)"
        self.windowIDs = windowIDs
        self.activeWindowID = activeWindowID
        self.isVisible = isVisible
        self.displayID = displayID
        self.previousFocusedWindowID = previousFocusedWindowID
        self.customBounds = customBounds
        self.animationStyle = animationStyle
    }
}
```

### 4.3 WindowServer Stacking & Level Transitions
In macOS WindowServer, window hierarchy is strictly dictated by window level:
- `kCGNormalWindowLevel = 0` (Tiled application windows).
- `kCGFloatingWindowLevel = 3` (Floating application palettes, Hyprland scratchpads).
- `kCGModalPanelWindowLevel = 8` (System modals, dialogs).

#### Level Transition Pipeline
1. **Presentation (Toggle In)**:
   ```swift
   connection.withTransaction { ctx in
       for wid in specialWorkspace.windowIDs {
           // 1. Elevate WindowServer level to floating (level 3)
           ctx.setSystemLevel(wid: wid, level: 3)
           // 2. Order onto screen above level 0 windows
           ctx.order(wid: wid, mode: .above, relativeTo: 0)
       }
   }
   ```
2. **Dismissal (Toggle Out)**:
   ```swift
   connection.withTransaction { ctx in
       for wid in specialWorkspace.windowIDs {
           // 1. Order out of screen display list
           ctx.order(wid: wid, mode: .out)
           // 2. Demote back to base level 0
           ctx.setSystemLevel(wid: wid, level: 0)
       }
   }
   ```

### 4.4 Backdrop Dimming Panel Architecture
To match Hyprland's `decoration:dim_special` without public AXUIElement or AppKit focus stealing:
- `SpecialWorkspaceBackdropPanel`: An `NSPanel` subclass initialized with:
  - `styleMask = [.borderless, .nonactivatingPanel]`
  - `canBecomeKey = false`, `canBecomeMain = false`
  - `level = NSWindow.Level(2)` (placed precisely between tiled windows at level 0 and scratchpad windows at level 3).
  - `isOpaque = false`, `backgroundColor = .clear`
  - `ignoresMouseEvents = false` (clicking the backdrop dismisses the scratchpad!).
  - Layer-backed: `CALayer` with black background (`CGColor(gray: 0, alpha: 1)`).
- **Animation**: Fades opacity from `0.0` to `0.40` over 150ms on entrance; fades from `0.40` to `0.0` on exit before calling `orderOut(nil)`.

### 4.5 Display Migration & Multi-Monitor Stealing
Modeled directly from Hyprland's `Monitor.cpp:1613-1640`:
```swift
if let currentDisplay = workspace.displayID, currentDisplay != targetDisplay, workspace.isVisible {
    // 1. Withdraw scratchpad from current display
    hideSpecialWorkspace(name: name, on: currentDisplay, animated: false)
    // 2. Migrate window display assignment to target display
    workspace.displayID = targetDisplay
    // 3. Present scratchpad on target display with entrance animation
    showSpecialWorkspace(name: name, on: targetDisplay, displayBounds: displayBounds, animated: true)
}
```

### 4.6 Focus Restoration Pipeline
1. When `toggleSpecialWorkspace` opens a scratchpad on Display `D`:
   - Cache `let prevFocused = currentFocusedWindowID`.
   - Store `workspace.previousFocusedWindowID = prevFocused`.
   - Front the scratchpad's primary window via `_SLPSSetFrontProcessWithOptions(&psn, scratchpadWID, kOmniCPSUserGenerated)`.
2. When `toggleSpecialWorkspace` closes the scratchpad:
   - Retrieve `guard let restoreWID = workspace.previousFocusedWindowID else { return }`.
   - Verify `restoreWID` is still tracked and active on Display `D`.
   - Invoke `onFocusRestore(restoreWID)` which executes `_SLPSSetFrontProcessWithOptions(&restorePSN, restoreWID, kOmniCPSUserGenerated)`.

### 4.7 Public API Contract

```swift
public final class SpecialWorkspaceManager: @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private var workspaces: [String: SpecialWorkspace] = [:]
    private var backdropPanels: [CGDirectDisplayID: SpecialWorkspaceBackdropPanel] = [:]

    public init() {}

    /// Toggles presentation of a named special workspace on the specified display.
    public func toggleSpecialWorkspace(
        name: String,
        on displayID: CGDirectDisplayID,
        displayBounds: CGRect,
        windowsProvider: @Sendable () -> [WindowInfo],
        onFocusRestore: @Sendable (WindowID) -> Void
    ) -> Bool

    /// Moves a window into a named special workspace.
    public func moveToSpecialWorkspace(
        wid: WindowID,
        name: String,
        silent: Bool,
        on displayID: CGDirectDisplayID,
        displayBounds: CGRect
    )

    /// Removes a window from special workspace tracking.
    public func removeFromSpecialWorkspace(wid: WindowID) -> String?

    /// Checks if a window belongs to any special workspace.
    public func specialWorkspaceName(for wid: WindowID) -> String?
}
```

---

## 5. Specification & Design: WindowRuleV2Engine (Feature 15)

### 5.1 System Overview & Responsibilities
`WindowRuleV2Engine` provides dynamic, regex-backed window pattern matching and rule resolution for both BSP (Dwindle) and horizontal column ribbon (Niri) layout engines:
- **Criteria Matching**: Evaluates candidate windows against regexes on `appID` (macOS Bundle Identifier), `appName` (Localized Process Name), `title`, `initialTitle`, as well as state predicates `isFloating`, `isFullscreen`, `workspace`, and `tag`.
- **Regex Compilation Caching**: Maintains a thread-safe `RegexCache` mapping pattern strings to compiled `NSRegularExpression` objects, eliminating regex recompilation overhead during 120Hz compositor ticks.
- **Rule Effects Resolution**: Evaluates all matching rules in declaration order, merging effects so that specific or later rules cleanly override earlier ones.
- **Dynamic Property Overrides**: Overrides layout properties (Dwindle split ratio, Niri column width), floating state, window geometry, focus acquisition, animation style, opacity, and hardware border appearance.

### 5.2 Data Models

```swift
public struct WindowRuleCriteria: Sendable, Equatable, Codable {
    public var appID: String?           // Regex/literal on bundleIdentifier (e.g. "^com.apple.Terminal$")
    public var appName: String?         // Regex/literal on process localized name (e.g. "^Safari$")
    public var title: String?           // Regex on current window title
    public var initialTitle: String?    // Regex on window title at creation time
    public var isFloating: Bool?        // State predicate: floating
    public var isFullscreen: Bool?      // State predicate: fullscreen
    public var workspace: String?       // Workspace selector ("1", "special:term")
    public var tag: String?             // Tag membership match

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
}

public struct WindowRuleEffects: Sendable, Equatable, Codable {
    public var floating: Bool?
    public var workspace: String?
    public var size: CGSize?
    public var position: CGPoint?
    public var center: Bool?
    public var noInitialFocus: Bool?
    public var splitRatio: CGFloat?
    public var columnWidth: ColumnWidth?
    public var animationStyle: AnimationStyle?
    public var noAnim: Bool?
    public var opacity: Float?
    public var inactiveOpacity: Float?
    public var borderWidth: CGFloat?
    public var borderColor: String?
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
        splitRatio: CGFloat? = nil,
        columnWidth: ColumnWidth? = nil,
        animationStyle: AnimationStyle? = nil,
        noAnim: Bool? = nil,
        opacity: Float? = nil,
        inactiveOpacity: Float? = nil,
        borderWidth: CGFloat? = nil,
        borderColor: String? = nil,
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

    /// Merges self with a newer rule effect, giving precedence to non-nil newer fields.
    public func merging(with newer: WindowRuleEffects) -> WindowRuleEffects {
        WindowRuleEffects(
            floating: newer.floating ?? self.floating,
            workspace: newer.workspace ?? self.workspace,
            size: newer.size ?? self.size,
            position: newer.position ?? self.position,
            center: newer.center ?? self.center,
            noInitialFocus: newer.noInitialFocus ?? self.noInitialFocus,
            splitRatio: newer.splitRatio ?? self.splitRatio,
            columnWidth: newer.columnWidth ?? self.columnWidth,
            animationStyle: newer.animationStyle ?? self.animationStyle,
            noAnim: newer.noAnim ?? self.noAnim,
            opacity: newer.opacity ?? self.opacity,
            inactiveOpacity: newer.inactiveOpacity ?? self.inactiveOpacity,
            borderWidth: newer.borderWidth ?? self.borderWidth,
            borderColor: newer.borderColor ?? self.borderColor,
            noBorder: newer.noBorder ?? self.noBorder,
            tag: newer.tag ?? self.tag,
            ignore: newer.ignore ?? self.ignore
        )
    }
}

public struct WindowRuleV2: Sendable, Equatable, Codable, Identifiable {
    public let id: UUID
    public var criteria: WindowRuleCriteria
    public var effects: WindowRuleEffects
    public var rawString: String?

    public init(
        id: UUID = UUID(),
        criteria: WindowRuleCriteria,
        effects: WindowRuleEffects,
        rawString: String? = nil
    ) {
        self.id = id
        self.criteria = criteria
        self.effects = effects
        self.rawString = rawString
    }
}
```

### 5.3 Thread-Safe Regex Compilation Cache

```swift
public final class RegexCache: @unchecked Sendable {
    private let lock = NSLock()
    private var cache: [String: NSRegularExpression] = [:]

    public init() {}

    public func regex(for pattern: String) -> NSRegularExpression? {
        lock.lock()
        defer { lock.unlock() }

        if let cached = cache[pattern] {
            return cached
        }

        do {
            let regex = try NSRegularExpression(pattern: pattern, options: [])
            cache[pattern] = regex
            return regex
        } catch {
            return nil
        }
    }

    public func matches(pattern: String, text: String) -> Bool {
        // Fast path for exact literal match without regex meta characters
        if !pattern.contains(where: { "^$*+?()[]{}|\\.".contains($0) }) {
            return pattern == text
        }

        guard let reg = regex(for: pattern) else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return reg.firstMatch(in: text, options: [], range: range) != nil
    }
}
```

### 5.4 String Rule Parser (Hyprland Syntax)
Supports Hyprland rule syntax: `"EFFECT [ARGS], CRITERIA1, CRITERIA2"`:
```swift
extension WindowRuleV2 {
    public static func parse(ruleString: String) throws -> WindowRuleV2 {
        let segments = splitRespectingParens(ruleString)
        guard !segments.isEmpty else {
            throw TOMLError.syntaxError(line: 0, column: 0, message: "Empty windowrulev2 string")
        }

        var criteria = WindowRuleCriteria()
        var effects = WindowRuleEffects()

        // First segment contains effect
        let effectSegment = segments[0].trimmingCharacters(in: .whitespaces)
        parseEffect(effectSegment, into: &effects)

        // Subsequent segments contain criteria (e.g. class:(...), title:(...))
        for seg in segments.dropFirst() {
            let trimmed = seg.trimmingCharacters(in: .whitespaces)
            parseCriterion(trimmed, into: &criteria)
        }

        return WindowRuleV2(criteria: criteria, effects: effects, rawString: ruleString)
    }
}
```

### 5.5 Evaluation Context & Evaluation Engine
```swift
public struct WindowEvaluationContext: Sendable {
    public let wid: WindowID
    public let pid: pid_t
    public let bundleID: String?
    public let appName: String?
    public let title: String?
    public let initialTitle: String?
    public let isFloating: Bool
    public let isFullscreen: Bool
    public let workspace: String
    public let tags: Set<String>
    public let layer: Int32
    public let bounds: CGRect
}

public final class WindowRuleV2Engine: @unchecked Sendable {
    private let lock = NSLock()
    private var rules: [WindowRuleV2] = []
    private let regexCache = RegexCache()

    public init(rules: [WindowRuleV2] = []) {
        self.rules = rules
    }

    public func setRules(_ newRules: [WindowRuleV2]) {
        lock.lock()
        self.rules = newRules
        lock.unlock()
    }

    public func addRule(_ rule: WindowRuleV2) {
        lock.lock()
        self.rules.append(rule)
        lock.unlock()
    }

    public func evaluate(context: WindowEvaluationContext) -> WindowRuleEffects {
        lock.lock()
        let activeRules = self.rules
        lock.unlock()

        var combined = WindowRuleEffects()

        for rule in activeRules {
            if matches(rule.criteria, context: context) {
                combined = combined.merging(with: rule.effects)
            }
        }

        return combined
    }

    private func matches(_ c: WindowRuleCriteria, context: WindowEvaluationContext) -> Bool {
        if let appID = c.appID {
            guard let bid = context.bundleID, regexCache.matches(pattern: appID, text: bid) else { return false }
        }
        if let appName = c.appName {
            guard let name = context.appName, regexCache.matches(pattern: appName, text: name) else { return false }
        }
        if let title = c.title {
            guard let t = context.title, regexCache.matches(pattern: title, text: t) else { return false }
        }
        if let initial = c.initialTitle {
            guard let it = context.initialTitle, regexCache.matches(pattern: initial, text: it) else { return false }
        }
        if let fl = c.isFloating, fl != context.isFloating {
            return false
        }
        if let fs = c.isFullscreen, fs != context.isFullscreen {
            return false
        }
        if let ws = c.workspace, ws != context.workspace {
            return false
        }
        if let tag = c.tag, !context.tags.contains(tag) {
            return false
        }
        return true
    }
}
```

### 5.6 Override Application to Layout Engines
1. **Window Creation Hook (`LiveWindowManager.handleWindowCreated`)**:
   - Construct `WindowEvaluationContext`.
   - Run `let effects = ruleEngine.evaluate(context: ctx)`.
   - **Exclusion**: If `effects.ignore == true`, immediately abort registration.
   - **Routing**: If `let ws = effects.workspace`:
     - If `ws.hasPrefix("special:")`: dispatch directly to `specialWorkspaceManager.moveToSpecialWorkspace(wid: window.id, name: ws, silent: effects.noInitialFocus ?? false, on: did, displayBounds: area)`.
     - Else if numerical workspace: redirect `workspaceID = parsedID`.
   - **Floating**:
     - If `effects.floating == true`: override decision to `.float(reason: .userRequested)`.
     - If `effects.floating == false`: override decision to `.tile`.
     - Floating placement: If `effects.center == true`: center window frame within display bounds. If `let size = effects.size`: apply size override.
   - **Dwindle Engine Override**:
     - If `let ratio = effects.splitRatio`: set custom split ratio on target container node in `engine.tree(for: ws)`.
   - **Niri Ribbon Engine Override**:
     - If `let colWidth = effects.columnWidth`: set column width on newly created column in `niriEngine.ribbon(for: ws)`.
   - **Focus Override**:
     - If `effects.noInitialFocus == true`: bypass `activateProcessAndWindow` and do not reassign `focusedWindowID`.
   - **Border & Opacity**:
     - Forward `borderWidth`, `borderColor`, `noBorder`, `opacity` to `HardwareBorderManager`.

2. **Window State Changes Hook (`LiveWindowManager.handleWindowTitleChanged`)**:
   - When a window's title updates dynamically, re-evaluate against `ruleEngine`.
   - If a rule transitions the window from tiled to floating (e.g. title changed to "Open File" or "Preferences"):
     - Remove window from `engine` / `niriEngine`.
     - Promote to floating window and relayout display.
   - If a rule transitions the window from floating back to tiled:
     - Insert back into `engine` / `niriEngine` and relayout display.

---

## 6. Verification & Validation Strategy

1. **TOML Configuration Parser & Serializer (`OmniConfigTests`)**:
   - Parse TOML documents with `[niri]`, `[[rules.v2]]`, and `windowrulev2 = [...]`.
   - Verify all fields populate correctly.
   - Verify serialization preserves all sections and parses back identically (round-trip idempotency).
   - Test invalid syntax (malformed regex, bad array formatting) to ensure graceful error reporting.
2. **SpecialWorkspaceManager Unit & Integration Tests**:
   - Register scratchpads with different names (`special:term`, `special:magic`).
   - Test toggle show/hide lifecycle: verify window level elevates to 3 on open and demotes to 0 on close.
   - Test focus restoration: verify `onFocusRestore` receives the exact pre-toggle window ID.
   - Test multi-monitor migration: toggle on Display 1, then toggle on Display 2; verify scratchpad withdraws from Display 1 and appears on Display 2.
   - Test backdrop panel activation: verify panel orders in at level 2 and fades alpha.
3. **WindowRuleV2Engine Unit Tests**:
   - Test regex matching on bundle ID, app name, and title with case sensitivity and regex metacharacters.
   - Test effect precedence: ensure later rules override earlier rules when merged.
   - Test Hyprland string syntax parsing: verify `"float, class:(^kitty$), title:(^term$)"` parses criteria and effects accurately.
   - Verify layout engine override hooks: verify Dwindle split ratio and Niri column width apply as expected.
4. **Strict Concurrency Compliance**:
   - Compile under Swift 6 strict mode: `swift build -c release -Xswiftc -strict-concurrency=complete`.
   - Ensure 0 warnings and 0 errors across all targets.

---

## 7. Next Actions & Implementation Steps
1. Create `Sources/OmniCore/WindowRuleV2.swift` and `Sources/OmniCore/WindowRuleV2Engine.swift`.
2. Create `Sources/OmniCore/SpecialWorkspaceManager.swift`.
3. Update `Sources/OmniCore/OmniConfig.swift` with `NiriConfig`, `[[rules.v2]]`, and `windowrulev2` support.
4. Integrate `SpecialWorkspaceManager` and `WindowRuleV2Engine` into `LiveWindowManager.swift`.
5. Add unit and integration tests to `Tests/OmniCoreTests/`.

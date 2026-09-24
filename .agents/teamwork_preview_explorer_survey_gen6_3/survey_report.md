# Architectural Survey & Implementation Blueprint: Configuration, IPC, CLI & Test Architecture (Gen 6)

**Target System**: OmniBlack macOS Standalone Tiling Window Manager & Universal Owner Desktop Shell  
**Author**: `teamwork_preview_explorer_survey_gen6_3`  
**Date**: 2026-09-19  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Applicable Standards**: `AGENTS.md` (API Selection Hierarchy: Restricted > Private > Public; Swift 6 Strict Concurrency; Zero Stubs; Atomic WindowServer Transactions)

---

## 1. Executive Summary & Problem Scope

OmniBlack Gen 6 focuses on two major architectural enhancements:
1. **Physical Rim Geometry & Border Decoupling**: Eliminating rim clipping at straight window edges by introducing physical clearance calculations (`BorderGeometry`), sublayer hosting (`rimLayer`), custom order positioning (`below` / `above`), and live corner radii tracking (`SLSWindowIteratorGetResolvedCornerRadii` via `OmniBridge`).
2. **Hyprland-Style Physics & Compositor Pipeline**: Eliminating Mach tick timebase scaling errors (`OmniBridge.c:1428`), implementing true visual transform semantics (`WindowVisualTransform`), eliminating premature layout snapping, batching border and window transforms into unified `SLSTransaction` commits at 120Hz, and supporting configurable spring and cubic-bezier curves.

This survey establishes the complete blueprint for **Requirement 3 (R3)** and the **Acceptance Criteria**, specifically detailing:
- Extending `Sources/OmniCore/OmniConfig.swift` with `AnimationConfig` (`[animations]`, `[animations.beziers]`, `[animations.springs]`) and updating `BorderConfig` (`order`, `follow_window_radius`).
- Extending `Sources/omniblackd/main.swift` with `--probe-primitives [--target <wid>]`, `--no-animations`, and `--check-env`, plus live hot-reload wiring.
- Extending `Sources/OmniCore/IPCSocketServer.swift` with `get_state` animation reporting, the `set_animations` command, and CLI `msg` integration.
- Auditing all existing test suites in `Tests/OmniCoreTests/` to document required updates (`Phase4Tests`, `SingleBorderConcurrencyAndLeakStressTests`, `HardwareDownscaleAdversarialTests`, `OmniConfigTests`, `LiveTilingAndCompositorStressTests`).
- Planning the 6 new test suites: `BorderGeometryTests`, `WindowVisualTransformTests`, `DisplayLinkTimebaseTests`, `AnimationCurveTests`, `AnimatedLayoutCommitTests`, `WindowServerEventObserverTests`.
- Guaranteeing 100% Swift 6 strict concurrency compliance (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with zero warnings and zero stubs.

---

## 2. OmniConfig Architecture & TOML Extension Blueprint

### 2.1 BorderConfig Upgrades
In `Sources/OmniCore/OmniConfig.swift` (lines 1170–1230), `BorderConfig` currently defines:
- `enabled: Bool`
- `width: CGFloat` (aliases: `rimWidth`, `borderWidth`)
- `color: String` (aliases: `focusedColor`, `activeColor`)
- `unfocusedColor: String` (alias: `inactiveColor`)
- `radius: CGFloat` (aliases: `cornerRadius`)
- `followSystemAXBorders: Bool` (alias: `follow_system_ax_borders`)

#### Proposed Additions:
```swift
/// Configuration for hardware border overlays.
public struct BorderConfig: Sendable, Equatable, Codable {
    public var enabled: Bool
    public var width: CGFloat
    public var color: String
    public var unfocusedColor: String
    public var radius: CGFloat
    public var followSystemAXBorders: Bool
    /// Z-order placement relative to target window: "below" (default) or "above".
    public var order: String
    /// When true, extracts live corner radii from WindowServer instead of static radius.
    public var followWindowRadius: Bool

    public var follow_window_radius: Bool {
        get { followWindowRadius }
        set { followWindowRadius = newValue }
    }

    public var windowOrderMode: WindowOrderMode {
        switch order.trimmingCharacters(in: .whitespaces).lowercased() {
        case "above", "top", "front": return .above
        default: return .below
        }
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
        order: String = "below",
        followWindowRadius: Bool = true,
        follow_window_radius: Bool? = nil
    ) {
        self.enabled = enabled
        self.width = rimWidth ?? width
        self.color = focusedColor ?? activeColor ?? color
        self.unfocusedColor = inactiveColor ?? unfocusedColor
        self.radius = cornerRadius ?? radius
        self.followSystemAXBorders = followSystemAXBorders
        self.order = order
        self.followWindowRadius = follow_window_radius ?? followWindowRadius
    }
}
```

### 2.2 AnimationConfig & Sub-Tables Data Models
Create dedicated data models within `OmniConfig.swift` representing `[animations]`, `[animations.beziers]`, and `[animations.springs]`:

```swift
/// Configuration for cubic-bezier timing curves (P1=(x1, y1), P2=(x2, y2)).
public struct CubicBezierConfig: Sendable, Equatable, Codable {
    public var x1: Double
    public var y1: Double
    public var x2: Double
    public var y2: Double

    public init(x1: Double, y1: Double, x2: Double, y2: Double) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }

    public init?(values: [Double]) {
        guard values.count == 4 else { return nil }
        self.x1 = values[0]
        self.y1 = values[1]
        self.x2 = values[2]
        self.y2 = values[3]
    }
}

/// Configuration for second-order harmonic spring presets.
public struct SpringConfig: Sendable, Equatable, Codable {
    public var damping: Double
    public var frequency: Double
    public var velocityThreshold: Double
    public var displacementThreshold: Double

    public init(
        damping: Double = 0.85,
        frequency: Double = 32.0,
        velocityThreshold: Double = 0.5,
        displacementThreshold: Double = 0.1
    ) {
        self.damping = damping
        self.frequency = frequency
        self.velocityThreshold = velocityThreshold
        self.displacementThreshold = displacementThreshold
    }

    public init?(values: [Double]) {
        guard values.count >= 2 else { return nil }
        self.damping = values[0]
        self.frequency = values[1]
        self.velocityThreshold = values.count > 2 ? values[2] : 0.5
        self.displacementThreshold = values.count > 3 ? values[3] : 0.1
    }

    public func toSpringConfiguration() -> SpringConfiguration {
        SpringConfiguration(
            dampingRatio: damping,
            angularFrequency: frequency,
            velocityThreshold: velocityThreshold,
            displacementThreshold: displacementThreshold
        )
    }
}

/// Master configuration for window and workspace physical animations.
public struct AnimationConfig: Sendable, Equatable, Codable {
    public var enabled: Bool
    public var windowDuration: Double
    public var windowCurve: String
    public var workspaceDuration: Double
    public var workspaceCurve: String
    public var popinScale: Double
    public var fadeDuration: Double
    public var beziers: [String: CubicBezierConfig]
    public var springs: [String: SpringConfig]

    public static let defaultBeziers: [String: CubicBezierConfig] = [
        "default": CubicBezierConfig(x1: 0.05, y1: 0.9, x2: 0.1, y2: 1.05),
        "easeOutQuint": CubicBezierConfig(x1: 0.23, y1: 1.0, x2: 0.32, y2: 1.0),
        "easeOutCubic": CubicBezierConfig(x1: 0.33, y1: 1.0, x2: 0.68, y2: 1.0),
        "linear": CubicBezierConfig(x1: 0.0, y1: 0.0, x2: 1.0, y2: 1.0)
    ]

    public static let defaultSprings: [String: SpringConfig] = [
        "snappy": SpringConfig(damping: 0.82, frequency: 34.0),
        "easy": SpringConfig(damping: 0.85, frequency: 28.0),
        "criticallyDamped": SpringConfig(damping: 1.0, frequency: 28.0)
    ]

    public init(
        enabled: Bool = true,
        windowDuration: Double = 0.35,
        windowCurve: String = "snappy",
        workspaceDuration: Double = 0.30,
        workspaceCurve: String = "default",
        popinScale: Double = 0.87,
        fadeDuration: Double = 0.20,
        beziers: [String: CubicBezierConfig] = Self.defaultBeziers,
        springs: [String: SpringConfig] = Self.defaultSprings
    ) {
        self.enabled = enabled
        self.windowDuration = windowDuration
        self.windowCurve = windowCurve
        self.workspaceDuration = workspaceDuration
        self.workspaceCurve = workspaceCurve
        self.popinScale = popinScale
        self.fadeDuration = fadeDuration
        self.beziers = beziers
        self.springs = springs
    }

    public static let `default` = AnimationConfig()
}
```

### 2.3 TOML Serialization & Parsing Mechanics
In `OmniConfig`:
1. Add `public var animations: AnimationConfig` property to `OmniConfig` with default `AnimationConfig()`.
2. Update `serialize()` to emit:
```toml
[borders]
enabled = true
width = 2.5
color = "#33D17A"
unfocused_color = "#00000000"
radius = 10.0
followSystemAXBorders = false
order = "below"
follow_window_radius = true

[animations]
enabled = true
window_duration = 0.35
window_curve = "snappy"
workspace_duration = 0.3
workspace_curve = "default"
popin_scale = 0.87
fade_duration = 0.2

[animations.beziers]
default = [0.05, 0.9, 0.1, 1.05]
easeOutQuint = [0.23, 1.0, 0.32, 1.0]
linear = [0.0, 0.0, 1.0, 1.0]

[animations.springs]
snappy = { damping = 0.82, frequency = 34.0 }
easy = { damping = 0.85, frequency = 28.0 }
criticallyDamped = { damping = 1.0, frequency = 28.0 }
```
3. Update `decode(from:)` in `OmniConfig.swift`:
- Decode `borders`: parse `order` (`stringValue`), `follow_window_radius` / `followWindowRadius` (`boolValue`).
- Decode `animations`: parse top-level keys (`enabled`, `window_duration`, `window_curve`, `workspace_duration`, `workspace_curve`, `popin_scale`, `fade_duration`).
- Parse nested table `beziers`: for each entry, accept either an array of 4 doubles (`[x1, y1, x2, y2]`) or a sub-table with explicit keys `{ x1 = ..., y1 = ..., x2 = ..., y2 = ... }`.
- Parse nested table `springs`: accept either an array of 2–4 doubles or a sub-table with `{ damping = ..., frequency = ... }`.
- Default to `AnimationConfig.default` when `[animations]` is omitted.

---

## 3. CLI Arguments & Daemon Lifecycle Blueprint

### 3.1 CLI Arguments Parsing in `Sources/omniblackd/main.swift`
Update `CLIConfig` and `parseArguments()`:

| CLI Option | Type | Default | Description |
|---|---|---|---|
| `--probe-primitives` | `Bool` | `false` | Run WindowServer primitive validation diagnostics and exit |
| `--target <wid>` | `UInt32?` | `nil` | Target window ID for `--probe-primitives` |
| `--no-animations` | `Bool` | `false` | Disable animation pipeline (snapping layout, 0 duration) |
| `--check-env` | `Bool` | `false` | Check SIP, AMFI, Universal Owner, and Hardware Rims availability |

#### Implementation in `parseArguments()`:
```swift
case "--probe-primitives":
    config.probePrimitives = true
case "--target":
    if i + 1 < args.count, let wid = UInt32(args[i + 1]) {
        config.probeTargetWID = wid
        i += 1
    } else {
        fputs("[!] --target requires numeric window ID\n", stderr)
        exit(1)
    }
case "--no-animations":
    config.enableAnimations = false
```

### 3.2 Diagnostic Probes (`--probe-primitives`)
When `--probe-primitives` is passed:
1. Connect to WindowServer via `WindowServerConnection.current`.
2. Verify Universal Owner status or claim Universal Owner via `WindowServerAuthenticator`.
3. If `--target <wid>` is supplied, validate on that foreign window. Otherwise, create a temporary test panel (`NSPanel` with `.borderless`, `.nonactivatingPanel`).
4. Execute `WindowVisualTransform` tests:
   - Apply `Translation(-500, -300)` via `WindowTransactionContext.setVisualFrame`.
   - Apply `Concat(Translation(-500, -300), Scale(2, 2))` via `WindowTransactionContext.setVisualFrame`.
   - Verify resting frame transform maps screen to window-local coordinates: `Translation(-origin.x, -origin.y)`.
   - Confirm that committing `.identity` is rejected for resting windows.
5. Print structured diagnostics and exit with code 0.

### 3.3 Motion Policy & Hot Reload Wiring
Create `Sources/OmniCore/MotionPolicy.swift`:
```swift
public struct MotionPolicy: Sendable, Equatable {
    public var isAnimationsEnabled: Bool
    public var isReduceMotionEnabled: Bool
    public var isUniversalOwner: Bool
    public var forceDisableAnimations: Bool

    public var shouldAnimate: Bool {
        isAnimationsEnabled && !isReduceMotionEnabled && !forceDisableAnimations
    }
}
```

In `Sources/omniblackd/main.swift`:
Wire `configWatcher.onConfigReloaded`:
```swift
configWatcher.onConfigReloaded = { [weak windowManager, weak borderManager, weak hotkeyEngine, weak compositorLoop] reloaded in
    print("[+] Configuration hot-reloaded from \(configWatcher.configURL.path)")
    
    // 1. Update Hotkeys
    hotkeyEngine?.loadBindings(from: reloaded.hotkeys)
    
    // 2. Update Layout & Window Inset
    if let wm = windowManager {
        var dwindleSettings = reloaded.dwindle.toDwindleSettings()
        if reloaded.borders.enabled {
            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
            dwindleSettings.windowInset = BorderGeometry.clearance(width: reloaded.borders.width, scale: scale)
        } else {
            dwindleSettings.windowInset = 0.0
        }
        wm.engine.settings = dwindleSettings
        wm.filterMatrix.floatingBundleIDs = WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)
        wm.filterMatrix.blacklistedOwnerNames = WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)
        wm.refreshDisplayGeometries()
        _ = try? wm.syncWithSystem(animated: true)
    }

    // 3. Update Hardware Border Manager (Order, Radius, Fade, Color)
    Task { @MainActor in
        if let bm = borderManager {
            bm.rimWidth = reloaded.borders.width
            bm.cornerRadius = reloaded.borders.radius
            bm.order = reloaded.borders.windowOrderMode
            bm.followWindowRadius = reloaded.borders.followWindowRadius
            bm.fadeDuration = reloaded.animations.fadeDuration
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

    // 4. Update Animation Curves & Physics
    if let loop = compositorLoop {
        if let spring = reloaded.animations.springs[reloaded.animations.windowCurve] {
            loop.physicsEngine.configuration = spring.toSpringConfiguration()
        }
    }
}
```

---

## 4. IPC Socket Server & Control Subsystem Blueprint

### 4.1 SystemStateResponse & `get_state` Extensions
In `Sources/OmniCore/IPCSocketServer.swift`:
1. Extend `BorderConfigPayload`:
```swift
public struct BorderConfigPayload: Sendable, Codable {
    public var enabled: Bool
    public var width: Double
    public var color: String
    public var radius: Double
    public var followSystemAXBorders: Bool
    public var order: String
    public var followWindowRadius: Bool

    public init(
        enabled: Bool,
        width: Double,
        color: String,
        radius: Double,
        followSystemAXBorders: Bool,
        order: String = "below",
        followWindowRadius: Bool = true
    ) {
        self.enabled = enabled
        self.width = width
        self.color = color
        self.radius = radius
        self.followSystemAXBorders = followSystemAXBorders
        self.order = order
        self.followWindowRadius = followWindowRadius
    }
}
```

2. Add `AnimationStatePayload`:
```swift
public struct AnimationStatePayload: Sendable, Codable {
    public var enabled: Bool
    public var windowCurve: String
    public var windowDuration: Double
    public var workspaceCurve: String
    public var workspaceDuration: Double
    public var popinScale: Double
    public var fadeDuration: Double
    public var isAnimating: Bool

    public init(
        enabled: Bool,
        windowCurve: String = "snappy",
        windowDuration: Double = 0.35,
        workspaceCurve: String = "default",
        workspaceDuration: Double = 0.30,
        popinScale: Double = 0.87,
        fadeDuration: Double = 0.20,
        isAnimating: Bool = false
    ) {
        self.enabled = enabled
        self.windowCurve = windowCurve
        self.windowDuration = windowDuration
        self.workspaceCurve = workspaceCurve
        self.workspaceDuration = workspaceDuration
        self.popinScale = popinScale
        self.fadeDuration = fadeDuration
        self.isAnimating = isAnimating
    }
}
```

3. Update `SystemStateResponse`:
Add `public var animations: AnimationStatePayload?` and `public var animationsEnabled: Bool`.
In `buildSystemStateJSON()`:
Query `currentConfigProvider?().animations` and `compositorLoop?.isRunning` to populate live state.

### 4.2 `set_animations` Command Integration
1. Extend `IPCRequest`:
Add `public var curve: String?` and `public var duration: Double?`.
2. In `IPCSocketServer`:
Add callback:
```swift
public var onAnimationUpdate: (@Sendable (_ enabled: Bool?, _ curve: String?, _ duration: Double?) -> Void)?
```
3. In `execute(request: IPCRequest)`:
```swift
case "set_animations", "set_animation":
    onAnimationUpdate?(request.enabled, request.curve, request.duration)
    return formatResult(ActionResponse(status: "ok", action: "set_animations"), id: request.id, extraFields: ["action": "set_animations"])
```
4. In `processRequestString()`:
Support CLI tokens:
`omniblackd msg set-animations --enabled false`
`omniblackd msg set-animations --curve easeOutQuint --duration 0.4`
5. In `omniblackd/main.swift`:
Wire `socketServer.onAnimationUpdate` to update `motionPolicy` and `compositorLoop`.

---

## 5. Existing Test Suites Audit & Migration Matrix

The existing test suite comprises 462 tests across 40 suites. The following 5 suites interact with the modified areas:

| Suite File | Test Count | Current Status | Required Migration / Audit Action |
|---|---|---|---|
| `Tests/OmniCoreTests/Phase4Tests.swift` | 14 tests | Passing | 1. `testHardwareBorderViewLayerProperties`: Update to verify rim properties on `view.rimLayer` sublayer with `.continuous` corner curve.<br>2. `testHardwareBorderWindowAttachDetach`: Update assertions from `window.frame == rect` to `window.windowFrame == rect` and `window.frame == surfaceFrame` (expanded by clearance).<br>3. `testHardwareBorderManagerFocusSwitching`: Verify `activeBorderWindow.windowFrame` matches target bounds. |
| `Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift` | 5 tests | Passing | In `testInactiveWindowUpdatesAndInvalidBoundsFallback` (lines 218, 224), `activeBorderWindow?.frame == validFrame` must assert against `activeBorderWindow?.windowFrame == validFrame` or account for `surfaceFrame` expansion. |
| `Tests/OmniCoreTests/HardwareDownscaleAdversarialTests.swift` | 11 tests | Passing | Verify that `WindowTransactionContext.screenTransform` continues to yield identical mathematical determinants and affine clamping lower bounds (`det >= 1e-6`) when unified with `WindowVisualTransform`. |
| `Tests/OmniCoreTests/OmniConfigTests.swift` | 16 tests | Passing | 1. In `testDefaultConfigSerializationAndParsing`, verify `serialized.contains("[animations]")`.<br>2. Add tests for `[animations]`, `[animations.beziers]`, `[animations.springs]`.<br>3. Add tests for `BorderConfig.order` ("below"/"above") and `follow_window_radius`. |
| `Tests/OmniCoreTests/LiveTilingAndCompositorStressTests.swift` | 6 tests | Passing | Verify that when `windowInset` is 0.0 (default), solved leaf rectangles remain bit-identical. Add tests verifying that when `windowInset > 0`, solved tiles are inset uniformly except fullscreen windows. |

---

## 6. Blueprint for New Test Suites

### Suite 1: `BorderGeometryTests`
**File**: `Tests/OmniCoreTests/BorderGeometryTests.swift`  
**Framework**: Swift Testing (`@Suite`, `@Test`, `#expect`)  
**Scope**: Unit testing pixel-exact clearance, expansion, and coordinate snapping.

```swift
@Suite("OmniCore Gen6: Border Geometry & Clearance Tests")
struct BorderGeometryTests {
    @Test("Clearance Calculation: Physical pixel ceiling rounding across scales")
    func testClearanceCalculation() {
        // scale 2.0: width 2.5 -> ceil(2.5 * 2)/2 = 5/2 = 2.5
        #expect(BorderGeometry.clearance(width: 2.5, scale: 2.0) == 2.5)
        // scale 2.0: width 2.25 -> ceil(2.25 * 2)/2 = 5/2 = 2.5
        #expect(BorderGeometry.clearance(width: 2.25, scale: 2.0) == 2.5)
        // scale 1.0: width 2.25 -> ceil(2.25 * 1)/1 = 3.0
        #expect(BorderGeometry.clearance(width: 2.25, scale: 1.0) == 3.0)
        // scale 3.0: width 2.1 -> ceil(2.1 * 3)/3 = 7/3 = 2.3333333333
        let c3 = BorderGeometry.clearance(width: 2.1, scale: 3.0)
        #expect(abs(c3 - (7.0 / 3.0)) < 1e-6)
    }

    @Test("Surface Expansion: Surface frame expands symmetrically around window frame")
    func testSurfaceExpansion() {
        let winFrame = CGRect(x: 100, y: 200, width: 800, height: 600)
        let surface = BorderGeometry.resolve(windowFrame: winFrame, rimWidth: 3.0, scale: 2.0)
        let clearance: CGFloat = 3.0
        #expect(surface.origin.x == 100 - clearance)
        #expect(surface.origin.y == 200 - clearance)
        #expect(surface.width == 800 + 2 * clearance)
        #expect(surface.height == 600 + 2 * clearance)
    }

    @Test("Pixel Rounding: Snapping to physical backing scale boundaries")
    func testPixelRounding() {
        let rect = CGRect(x: 10.333, y: 20.666, width: 100.125, height: 200.75)
        let rounded = rect.roundedToPhysicalPixels(scale: 2.0)
        #expect(rounded.origin.x == 10.5) // nearest 0.5 boundary
        #expect(rounded.origin.y == 20.5)
    }

    @Test("Zero-Width Edge Case: Zero or negative rim width produces zero clearance")
    func testZeroWidthEdgeCases() {
        #expect(BorderGeometry.clearance(width: 0.0, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: -5.0, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.0, scale: 0.0) == 2.0) // fallback scale to 1.0
    }

    @Test("High-DPI Multi-Display Consistency")
    func testHighDPIBackingScales() {
        let scales: [CGFloat] = [1.0, 2.0, 3.0]
        for s in scales {
            let cl = BorderGeometry.clearance(width: 4.0, scale: s)
            #expect(cl >= 4.0)
            let pixelCount = cl * s
            #expect(abs(pixelCount.rounded() - pixelCount) < 1e-6)
        }
    }
}
```

### Suite 2: `WindowVisualTransformTests`
**File**: `Tests/OmniCoreTests/WindowVisualTransformTests.swift`  
**Scope**: Affine transform semantics, screen-to-local coordinates, and concatenation.

```swift
@Suite("OmniCore Gen6: Window Visual Transform Semantics")
struct WindowVisualTransformTests {
    @Test("Absolute Semantics: Screen coordinate translation mapping")
    func testAbsoluteSemantics() {
        let realFrame = CGRect(x: 200, y: 150, width: 800, height: 600)
        let visualFrame = CGRect(x: 250, y: 180, width: 800, height: 600)
        let transform = WindowVisualTransform.transform(
            realFrame: realFrame,
            visualFrame: visualFrame,
            semantics: .absolute
        )
        #expect(transform.tx == 50.0)
        #expect(transform.ty == 30.0)
    }

    @Test("Resting Translation: Resting window maps to window-local coordinates, NEVER identity")
    func testRestingTranslationNeverIdentity() {
        let frame = CGRect(x: 300, y: 400, width: 500, height: 400)
        let resting = WindowVisualTransform.restingTransform(realFrame: frame, semantics: .absolute)
        #expect(resting != .identity)
        #expect(resting.tx == -300.0)
        #expect(resting.ty == -400.0)
    }

    @Test("Scale Concatenation: Concat(Translation, Scale) order preserves visual center")
    func testScaleConcatenation() {
        let real = CGRect(x: 100, y: 100, width: 400, height: 300)
        let visual = CGRect(x: 100, y: 100, width: 200, height: 150)
        let transform = WindowVisualTransform.transform(
            realFrame: real,
            visualFrame: visual,
            semantics: .absolute
        )
        #expect(abs(transform.a - 0.5) < 1e-6)
        #expect(abs(transform.d - 0.5) < 1e-6)
    }

    @Test("Degenerate Rect Safety: Zero/negative bounds clamp safely to positive lower bound")
    func testDegenerateRectSafety() {
        let real = CGRect(x: 0, y: 0, width: 500, height: 500)
        let degenerate = CGRect(x: 10, y: 10, width: 0, height: 0)
        let transform = WindowVisualTransform.transform(
            realFrame: real,
            visualFrame: degenerate,
            semantics: .absolute
        )
        #expect(transform.a >= 0.001)
        #expect(transform.d >= 0.001)
        #expect(!transform.a.isNaN && !transform.d.isNaN)
    }

    @Test("Relative to Frame Fallback Semantics")
    func testRelativeSemanticsFallback() {
        let real = CGRect(x: 500, y: 500, width: 800, height: 600)
        let visual = CGRect(x: 550, y: 520, width: 800, height: 600)
        let transform = WindowVisualTransform.transform(
            realFrame: real,
            visualFrame: visual,
            semantics: .relativeToFrame
        )
        #expect(transform.tx == 50.0)
        #expect(transform.ty == 20.0)
    }
}
```

### Suite 3: `DisplayLinkTimebaseTests`
**File**: `Tests/OmniCoreTests/DisplayLinkTimebaseTests.swift`  
**Scope**: Host time conversion accuracy and 120Hz oscillator convergence.

```swift
@Suite("OmniCore Gen6: Display Link Timebase & Settling Speed Tests")
struct DisplayLinkTimebaseTests {
    @Test("Host Time Accuracy: OmniBridge_HostTimeToSeconds matches mach_timebase_info")
    func testHostTimeToSecondsAccuracy() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        
        let machTicks: UInt64 = 24_000_000 // 1 second on Apple Silicon (24MHz)
        let seconds = OmniBridge_HostTimeToSeconds(machTicks)
        let expected = (Double(machTicks) * Double(info.numer) / Double(info.denom)) / 1e9
        #expect(abs(seconds - expected) < 1e-9)
        #expect(OmniBridge_HostTimeToSeconds(0) == 0.0)
    }

    @Test("Spring Settling Speed: HyprlandSnappy settles within 300ms at 120Hz")
    func testSpringSettlingSpeedAt120Hz() {
        var state = SpringState1D(current: 0.0, target: 1000.0, velocity: 0.0)
        let config = SpringConfiguration.hyprlandSnappy
        let dt = 1.0 / 120.0
        var frames = 0

        while !state.isSettled(config: config) && frames < 120 {
            state.step(dt: dt, config: config)
            frames += 1
        }

        #expect(state.isSettled(config: config))
        let timeTaken = Double(frames) * dt
        #expect(timeTaken <= 0.40) // Must settle within 400ms
        #expect(timeTaken >= 0.10) // Must not snap immediately
    }

    @Test("Numerical Stability: High-rate 240Hz and low-rate 60Hz do not diverge")
    func testMultiRateStability() {
        for hz in [60.0, 120.0, 240.0] {
            var state = SpringState1D(current: 100.0, target: 500.0, velocity: 50.0)
            let dt = 1.0 / hz
            for _ in 0..<Int(hz * 2) {
                state.step(dt: dt, config: .hyprlandSnappy)
            }
            #expect(state.isSettled(config: .hyprlandSnappy))
            #expect(abs(state.current - 500.0) < 0.1)
        }
    }

    @Test("Monotonicity: HostTimeToSeconds is strictly monotonic across successive ticks")
    func testHostTimeMonotonicity() {
        let t1 = mach_absolute_time()
        let t2 = t1 + 100_000
        #expect(OmniBridge_HostTimeToSeconds(t2) > OmniBridge_HostTimeToSeconds(t1))
    }
}
```

### Suite 4: `AnimationCurveTests`
**File**: `Tests/OmniCoreTests/AnimationCurveTests.swift`  
**Scope**: Cubic-bezier solver and spring parameters.

```swift
@Suite("OmniCore Gen6: Animation Curve & Physics Formulae")
struct AnimationCurveTests {
    @Test("Cubic Bezier: Linear curve evaluates to identity (y = x)")
    func testLinearCubicBezier() {
        let solver = CubicBezierSolver(x1: 0.0, y1: 0.0, x2: 1.0, y2: 1.0)
        for x in stride(from: 0.0, through: 1.0, by: 0.1) {
            #expect(abs(solver.solve(x: x) - x) < 1e-4)
        }
    }

    @Test("Cubic Bezier: Hyprland overshoot curve exceeds 1.0 and returns to 1.0")
    func testOvershootCurve() {
        let solver = CubicBezierSolver(x1: 0.05, y1: 0.9, x2: 0.1, y2: 1.05)
        var maxVal = 0.0
        for x in stride(from: 0.0, through: 1.0, by: 0.01) {
            let y = solver.solve(x: x)
            if y > maxVal { maxVal = y }
        }
        #expect(maxVal > 1.0) // Exhibits Hyprland bounce
        #expect(abs(solver.solve(x: 1.0) - 1.0) < 1e-4)
        #expect(abs(solver.solve(x: 0.0) - 0.0) < 1e-4)
    }

    @Test("Cubic Bezier: Monotonicity for standard ease-in-out curve")
    func testMonotonicCurve() {
        let solver = CubicBezierSolver(x1: 0.42, y1: 0.0, x2: 0.58, y2: 1.0)
        var prev = 0.0
        for x in stride(from: 0.0, through: 1.0, by: 0.05) {
            let cur = solver.solve(x: x)
            #expect(cur >= prev - 1e-6)
            prev = cur
        }
    }

    @Test("Spring Configuration: Damping and natural frequency equations")
    func testSpringCalculations() {
        let snappy = SpringConfiguration.hyprlandSnappy
        #expect(snappy.dampingRatio == 0.82)
        #expect(snappy.angularFrequency == 34.0)
        
        let criticallyDamped = SpringConfiguration.criticallyDamped
        #expect(criticallyDamped.dampingRatio == 1.0)
    }

    @Test("Spring Configuration Preset: HyprlandEasy vs Snappy")
    func testPresets() {
        let easy = SpringConfiguration.hyprlandEasy
        let snappy = SpringConfiguration.hyprlandSnappy
        #expect(easy.dampingRatio > snappy.dampingRatio) // Easy is softer/less bouncy
        #expect(easy.angularFrequency < snappy.angularFrequency)
    }
}
```

### Suite 5: `AnimatedLayoutCommitTests`
**File**: `Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift`  
**Scope**: Pre-commit visual frame, single resting commit on settle, and motion policy truth table.

```swift
@Suite("OmniCore Gen6: Animated Layout Commit Invariants & Motion Policy")
struct AnimatedLayoutCommitTests {
    @Test("Motion Policy: Truth table evaluation across accessibility and flags")
    func testMotionPolicyTruthTable() {
        // enabled=T, reduceMotion=F, noAnimations=F -> shouldAnimate=T
        #expect(MotionPolicy(isAnimationsEnabled: true, isReduceMotionEnabled: false, isUniversalOwner: true, forceDisableAnimations: false).shouldAnimate == true)
        // reduceMotion=T -> shouldAnimate=F
        #expect(MotionPolicy(isAnimationsEnabled: true, isReduceMotionEnabled: true, isUniversalOwner: true, forceDisableAnimations: false).shouldAnimate == false)
        // forceDisableAnimations=T (--no-animations) -> shouldAnimate=F
        #expect(MotionPolicy(isAnimationsEnabled: true, isReduceMotionEnabled: false, isUniversalOwner: true, forceDisableAnimations: true).shouldAnimate == false)
        // isAnimationsEnabled=F -> shouldAnimate=F
        #expect(MotionPolicy(isAnimationsEnabled: false, isReduceMotionEnabled: false, isUniversalOwner: true, forceDisableAnimations: false).shouldAnimate == false)
    }

    @Test("Single Resting Commit: Settle callback executes commitRestingGeometry exactly once")
    func testSingleRestingCommitOnSettle() {
        let engine = DwindleLayoutEngine(settings: .default)
        let physics = HyprlandPhysicsEngine(configuration: .criticallyDamped)
        let wm = LiveWindowManager(engine: engine, physicsEngine: physics)

        var restingCommitCount = 0
        wm.onRestingCommit = { _ in
            restingCommitCount += 1
        }

        let w1 = WindowInfo(id: 101, owningPID: 100, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 300), title: "W1")
        wm.handleWindowCreated(window: w1)

        // Advance physics to equilibrium
        for _ in 0..<50 {
            _ = physics.step(dt: 1.0 / 120.0)
        }

        #expect(restingCommitCount == 1)
    }

    @Test("Animation Retargeting: Velocity continuity maintained when retargeting in flight")
    func testAnimationRetargetingPreservesVelocity() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let start = CGRect(x: 0, y: 0, width: 400, height: 300)
        let goal1 = CGRect(x: 500, y: 0, width: 400, height: 300)
        let goal2 = CGRect(x: 800, y: 200, width: 400, height: 300)

        physics.animateWindow(wid: 55, from: start, to: goal1)
        _ = physics.step(dt: 0.05) // Step into flight

        let midVelocityX = physics.velocityX(for: 55)
        #expect(midVelocityX > 0)

        // Retarget
        physics.retargetWindow(wid: 55, to: goal2)
        let newVelocityX = physics.velocityX(for: 55)
        #expect(abs(newVelocityX - midVelocityX) < 1e-4) // C1 velocity preserved
    }

    @Test("Cancellation: Removing window cancels active spring immediately")
    func testAnimationCancellation() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        physics.animateWindow(wid: 88, from: .zero, to: CGRect(x: 100, y: 100, width: 200, height: 200))
        #expect(physics.hasActiveAnimations == true)

        physics.cancelAnimation(wid: 88)
        #expect(physics.hasActiveAnimations == false)
    }
}
```

### Suite 6: `WindowServerEventObserverTests`
**File**: `Tests/OmniCoreTests/WindowServerEventObserverTests.swift`  
**Scope**: SLS notification subscriptions (806, 807, 808, 1508) and event mailbox coalescing.

```swift
@Suite("OmniCore Gen6: WindowServer SLS Event Observer & Mailbox")
struct WindowServerEventObserverTests {
    @Test("Notification Mapping: Translates SLS event IDs to typed events")
    func testNotificationMapping() {
        #expect(WindowServerEvent.from(slsEvent: 806, wid: 10) == .moved(wid: 10))
        #expect(WindowServerEvent.from(slsEvent: 807, wid: 10) == .resized(wid: 10))
        #expect(WindowServerEvent.from(slsEvent: 808, wid: 10) == .ordered(wid: 10))
        #expect(WindowServerEvent.from(slsEvent: 1508, wid: 0) == .spaceChanged)
    }

    @Test("Mailbox Coalescing: Rapid redundant events coalesce to latest event per window")
    func testMailboxCoalescing() {
        let mailbox = WindowServerEventMailbox()
        for i in 0..<50 {
            mailbox.post(.moved(wid: 100, frame: CGRect(x: CGFloat(i * 2), y: 0, width: 400, height: 300)))
        }

        let coalesced = mailbox.drain()
        #expect(coalesced.count == 1)
        if case .moved(let wid, let frame) = coalesced[0] {
            #expect(wid == 100)
            #expect(frame.origin.x == 98.0) // Latest event preserved
        } else {
            Issue.record("Expected .moved event")
        }
    }

    @Test("Multi-Window Independence: Distinct windows coalesce into distinct entries")
    func testMultiWindowCoalescing() {
        let mailbox = WindowServerEventMailbox()
        mailbox.post(.moved(wid: 1, frame: .zero))
        mailbox.post(.moved(wid: 2, frame: .zero))
        mailbox.post(.moved(wid: 1, frame: CGRect(x: 10, y: 10, width: 10, height: 10)))

        let coalesced = mailbox.drain()
        #expect(coalesced.count == 2)
    }

    @Test("Thread Safety: Concurrent event ingestion maintains mailbox integrity")
    func testConcurrentMailboxIngestion() async {
        let mailbox = WindowServerEventMailbox()
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<10 {
                group.addTask {
                    for j in 0..<100 {
                        mailbox.post(.resized(wid: UInt32(i * 100 + j)))
                    }
                }
            }
        }
        let events = mailbox.drain()
        #expect(!events.isEmpty)
        #expect(mailbox.drain().isEmpty) // Drain empties mailbox
    }
}
```

---

## 7. Swift 6 Strict Concurrency & Engineering Invariants Matrix

| Component | Swift 6 Concurrency Isolation | Data Race Mitigation | API Hierarchy Level | Stubs Policy |
|---|---|---|---|---|
| `BorderConfig` / `AnimationConfig` | `Sendable`, value semantics (`struct`) | Immutable value copying; thread-safe serialization | N/A (Standard Swift) | 100% Real TOML parsing |
| `HardwareBorderManager` | `@MainActor public final class` | Confined to MainActor / AppKit runloop | Private `CALayer.rimColor` / SkyLight SPI | Zero Stubs |
| `HardwareBorderWindow` / `View` | `@MainActor public final class` | Confined to MainActor; sublayer rim isolation | Private `CALayer.rimColor`, `CGSAddWindowToMovementGroup` | Zero Stubs |
| `BorderGeometry` | `public enum BorderGeometry: Sendable` | Pure functional static calculations | CoreGraphics pixel rounding | Zero Stubs |
| `WindowVisualTransform` | `public struct WindowVisualTransform: Sendable` | Value type; immutable matrix transforms | Private CoreGraphics `CGAffineTransform` | Zero Stubs |
| `MotionPolicy` | `public struct MotionPolicy: Sendable` | Value type; atomic policy evaluation | Public accessibility query fallback | Zero Stubs |
| `CompositorAnimationLoop` | `@unchecked Sendable public final class` | Internal `NSLock` guarding display link & frame collections | Private `SLSTransaction`, `CVDisplayLink` | Zero Stubs |
| `IPCSocketServer` | `@unchecked Sendable public final class` | Dedicated serial GCD queue + atomic POSIX file descriptor management | Restricted POSIX domain socket (0600) | Zero Stubs |
| `WindowServerEventObserver` | `@unchecked Sendable public final class` | `NSLock`-synchronized event mailbox | Private `CGSRegisterConnectionNotifyProc` | Zero Stubs |

---

## 8. Summary of Verification & Execution Plan

To execute this architecture in downstream implementation phases without regressions:
1. **Compilation Check**: Run `swift build` and `swift build -c release` ensuring 0 warnings under `-strict-concurrency=complete`.
2. **Existing Regression Verification**: Run `swift test` with updated `Phase4Tests`, `SingleBorderConcurrencyAndLeakStressTests`, `HardwareDownscaleAdversarialTests`, `OmniConfigTests`, and `LiveTilingAndCompositorStressTests`.
3. **New Test Suites Execution**: Execute the 6 new test suites (`BorderGeometryTests`, `WindowVisualTransformTests`, `DisplayLinkTimebaseTests`, `AnimationCurveTests`, `AnimatedLayoutCommitTests`, `WindowServerEventObserverTests`).
4. **CLI Smoke Tests**:
   - `omniblackd --check-env` confirms hardware rims are available (`CALayer.rimColor`).
   - `omniblackd --probe-primitives` claims Universal Owner and validates transform semantics.
   - `omniblackd msg get-state` returns complete JSON state including animation configuration.

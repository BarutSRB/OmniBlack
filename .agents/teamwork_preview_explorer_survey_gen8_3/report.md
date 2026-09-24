# Architectural Investigation & Design Report: Hyprland Dynamic Animations, Special Workspaces, Window Rules v2, and IPC

**Target Project**: OmniBlack (`/Users/barut/OmniBlack`)  
**Investigator**: Teamwork Explorer (Survey Gen8 Subagent)  
**Date**: 2026-09-21  
**Scope**: Requirements R3 and R4 of `ORIGINAL_REQUEST.md` (§2026-09-21T06:31:06Z)  
**Status**: Read-Only Survey Complete & Ready for Implementation  

---

## 1. Executive Summary

OmniBlack has established a high-performance, Universal Owner compositor foundation on macOS, leveraging private WindowServer SPIs (`SLSTransaction`, `SLSSetUniversalOwner`, `_SLSEventTapCreate`), second-order harmonic spring physics, and 120Hz hardware VBlank display synchronization. 

However, to achieve true parity with **Hyprland** and seamlessly integrate with the upcoming **Niri** scrolling ribbon engine, OmniBlack currently lacks four critical desktop environment subsystems:
1. **Dynamic Animation Styles**: Window transitions are currently limited to a hardcoded 87% scale popin on window creation (`LiveWindowManager.swift:756-768`). There is no parameterized animation style engine supporting `popin [minPerc]%`, directional `slide [left|right|top|bottom|auto]`, `slidefade`, `fade`, or graceful window unmapping/exit animations (`animateOut`).
2. **Special Workspaces / Scratchpads**: There is currently no concept of scratchpad or overlay workspaces in OmniBlack. All windows must exist in the primary tiled tree of a native CGS space or float permanently. Hyprland's toggleable special workspaces (`special:<name>`) allow instant access to floating or tiled utility windows (terminals, music, notes) with dedicated entrance/exit animations, focus restoration, and backdrop dimming.
3. **Dynamic Window Rules v2 Engine**: Currently, window filtering in `LiveWindowManager.swift` relies on a static, compile-time `WindowFilterMatrix` with hardcoded bundle IDs. The declarative `RuleConfig` in `OmniConfig.swift` is rudimentary and unused in production dispatch. Hyprland's `windowrulev2` architecture enables rich regular expression matching against application bundle IDs, window titles, initial titles, and runtime properties to declaratively assign workspace placement, floating state, dimensions, animations, opacity, and borders.
4. **Comprehensive IPC & CLI Command Suite**: `IPCSocketServer.swift` supports 15 baseline commands, but lacks support for scratchpad toggling (`togglespecialworkspace`), window migration to special workspaces (`movetoworkspace special:<name>`), live split ratio adjustments (`splitratio`), dynamic window rule registration, animation style switches, and Niri ribbon column manipulation.

This report provides complete, source-grounded reverse-engineering analyses of Hyprland's C++ implementations (`/Users/barut/OmniWM/Refrences/Hyprland`) and specifies full, Swift 6 strict-concurrency-compliant architectural designs for all four subsystems in OmniBlack, adhering strictly to the **Restricted > Private > Public** SPI hierarchy and atomic `SLSTransaction` batching.

---

## 2. Gap Analysis: Current OmniBlack vs. Hyprland

| Feature Domain | Hyprland Reference (`Refrences/Hyprland`) | Current OmniBlack (`Sources/OmniCore`) | Architectural Gap / Action Required |
| :--- | :--- | :--- | :--- |
| **Animation Styles** | `WindowAnimationController.cpp:36-121`: Formal `popin [minPerc]%`, `slide [dir]`, `slidefade`, `gnomed`. Evaluates closest monitor edge in `applySlide`. | `LiveWindowManager.swift:756-768`: Hardcoded `startRect = targetRect * 0.87`. No style abstractions. | Design `AnimationStyle` enum, `WindowAnimationContext`, automatic edge detection, and unmapping exit physics pipeline. |
| **Window Unmap / Exit Anim** | `WindowAnimationController.cpp:171`: `animateOut()` calculates target offscreen/shrunk geometry, maintains window in "dying" state until physics settles, then cleans up. | `LiveWindowManager.swift:772-785`: `handleWindowDestroyed` immediately purges window from tree and snaps layout. | Implement `dyingWindows` state in `LiveWindowManager`, stepping physics to completion before issuing `SLSOrderWindow(..., kCGSOrderOut)`. |
| **Special Workspaces / Scratchpads** | `ConfigActions.cpp:1113` (`toggleSpecial`), `Monitor.cpp:1557` (`setSpecialWorkspace`): Named special workspaces (`special:name`), monitor assignment, toggle visibility, focus fallback, and `dim_special`. | `SpaceManager.swift:7-40`: Exclusively queries native macOS CGS Spaces. No virtual or scratchpad workspaces. | Implement `SpecialWorkspaceManager` in `OmniCore` supporting named scratchpads, level stacking above tiled windows, and backdrop dimming. |
| **Window Rules v2 Matching** | `WindowRule.cpp:378-482`, `Rule.hpp:13-37`: `CWindowRule` matches `class`, `title`, `initial_class`, `initial_title`, `floating`, `fullscreen`, `workspace` via regex engines. | `OmniConfig.swift:1396`: Basic `WindowRuleConfig` with unused fields. `LiveWindowManager.swift:205`: Hardcoded `WindowFilterMatrix`. | Implement `WindowRuleV2Engine` with regex-based criteria matching (`WindowRuleCriteria`) and static/dynamic effect applicators (`WindowRuleEffects`). |
| **Split Ratio Adjustments** | Hyprland dispatcher `splitratio <float>` adjusts active container ratio dynamically. | `DwindleTree.swift:616`: `adjustSplitRatio(windowID:delta:)` exists in tree, but is NOT exposed to IPC or `LiveWindowManager`. | Expose `adjustSplitRatio` via `LiveWindowManager` and wire into `IPCSocketServer` as `split_ratio` / CLI `splitratio`. |
| **IPC & CLI Control** | `hyprctl dispatch <action>`: rich command dispatcher with `togglespecialworkspace`, `movetoworkspace`, `windowrulev2`. | `IPCSocketServer.swift`: JSON-RPC server handles 15 commands; missing scratchpad, rule inspection, split ratio, and ribbon commands. | Add JSON-RPC methods and CLI subcommands (`omniblackd msg ...`) for scratchpads, rules, split ratios, and ribbon layout operations. |

---

## 3. Subsystem 1: Hyprland-Grade Dynamic Animation Engine

### 3.1 Hyprland Source Analysis (`WindowAnimationController.cpp`)

In Hyprland, window animations are decoupled into a geometry calculator (`WindowAnimationController.cpp`) and an animated variable driver (`AnimationManager.cpp`).

#### A. Popin (`WindowAnimationController.cpp:36-49`)
```cpp
static void applyPopin(Animation::SViewAnimationContext& ctx, const bool close, const float minPerc) {
    const auto GOALPOS  = ctx.pos.to;
    const auto GOALSIZE = ctx.size.to;
    const auto ENDSIZE  = (GOALSIZE * minPerc).clamp({5, 5}, {GOALSIZE.x, GOALSIZE.y});
    const auto ENDPOS   = GOALPOS + GOALSIZE / 2.F - ENDSIZE / 2.F;

    if (!close) { // animateIn
        ctx.size.from = ENDSIZE;
        ctx.pos.from  = ENDPOS;
    } else {      // animateOut
        ctx.size.to = ENDSIZE;
        ctx.pos.to  = ENDPOS;
    }
}
```
*Key Takeaway*:
- For `animateIn`, the window starts scaled down to `minPerc` (e.g. 0.8 for 80%), centered at the goal position, with alpha ramping from 0.0 to 1.0.
- For `animateOut`, the window shrinks from current size to `minPerc` centered at goal position, with alpha ramping from 1.0 to 0.0.

#### B. Directional & Automatic Slide (`WindowAnimationController.cpp:66-121`)
```cpp
static void applySlide(Animation::SViewAnimationContext& ctx, CWindow* window, const std::string& force, const bool close) {
    const auto GOALPOS  = ctx.pos.to;
    const auto GOALSIZE = ctx.size.to;
    const auto PMONITOR = window->m_monitor.lock();
    // ...
    if (!force.empty()) {
        if (force == "bottom") posOffset = Vector2D(GOALPOS.x, PMONITOR->m_position.y + PMONITOR->m_size.y);
        else if (force == "left") posOffset = GOALPOS - Vector2D(GOALSIZE.x, 0.0);
        else if (force == "right") posOffset = GOALPOS + Vector2D(GOALSIZE.x, 0.0);
        else posOffset = Vector2D(GOALPOS.x, PMONITOR->m_position.y - GOALSIZE.y); // top
    } else {
        // Automatic selection based on closest monitor edge:
        const auto MIDPOINT = GOALPOS + GOALSIZE / 2.F;
        const auto MONBOX   = PMONITOR->logicalBox();
        const std::array<float, 4> distances = {
            MIDPOINT.y - MONBOX.y,            // top
            MONBOX.x + MONBOX.w - MIDPOINT.x, // right
            MONBOX.y + MONBOX.h - MIDPOINT.y, // bottom
            MIDPOINT.x - MONBOX.x,            // left
        };
        const auto MIN_DIST = std::min({distances[0], distances[1], distances[2], distances[3]});
        // Select edge with MIN_DIST...
    }
}
```
*Key Takeaway*:
- Slide moves the window along an axis while preserving its size.
- Automatic slide computes the Euclidean distance from the window's midpoint to each of the 4 display edges, sliding to/from the nearest border.
- Slide variants: `slide` keeps alpha constant at 1.0; `slidefade` pairs translation with alpha $0.0 \leftrightarrow 1.0$.

### 3.2 Proposed OmniCore Animation Engine Design

#### 1. Animation Style Abstraction (`Sources/OmniCore/AnimationStyle.swift`)

```swift
import Foundation
import CoreGraphics

/// Direction for slide animations.
@frozen
public enum SlideDirection: String, Sendable, Equatable, Codable, CaseIterable {
    case left
    case right
    case top
    case bottom
    case auto
}

/// Visual style governing window entrance and exit animations.
public enum AnimationStyle: Sendable, Equatable, Codable {
    /// Pop in from a centered percentage scale (e.g. 0.8 = 80%). Alpha transitions 0 <-> 1.
    case popin(minPercent: Double)
    /// Pure translation from/to screen edge without alpha fade.
    case slide(direction: SlideDirection)
    /// Directional slide combined with alpha fade (0 <-> 1).
    case slideFade(direction: SlideDirection)
    /// Pure alpha fade (geometry remains resting).
    case fade
    /// Gnome-style vertical collapse towards midline.
    case gnomed

    public static let defaultPopin = AnimationStyle.popin(minPercent: 0.8)

    public init(fromString string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tokens = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard let first = tokens.first else {
            self = .defaultPopin
            return
        }

        switch first {
        case "popin":
            if tokens.count > 1, let percStr = tokens.last?.replacingOccurrences(of: "%", with: ""),
               let perc = Double(percStr) {
                self = .popin(minPercent: max(0.05, min(1.0, perc / 100.0)))
            } else {
                self = .defaultPopin
            }
        case "slide":
            let dir = tokens.count > 1 ? (SlideDirection(rawValue: tokens[1]) ?? .auto) : .auto
            self = .slide(direction: dir)
        case "slidefade":
            let dir = tokens.count > 1 ? (SlideDirection(rawValue: tokens[1]) ?? .auto) : .auto
            self = .slideFade(direction: dir)
        case "fade":
            self = .fade
        case "gnomed", "gnome":
            self = .gnomed
        default:
            self = .defaultPopin
        }
    }
}
```

#### 2. Animation Context Calculation

```swift
public struct WindowAnimationGeometry: Sendable, Equatable {
    public let initialRect: CGRect
    public let targetRect: CGRect
    public let initialAlpha: Float
    public let targetAlpha: Float

    public static func makeEntrance(
        target: CGRect,
        displayBounds: CGRect,
        style: AnimationStyle
    ) -> WindowAnimationGeometry {
        switch style {
        case .popin(let minPercent):
            let startW = max(5.0, target.width * CGFloat(minPercent))
            let startH = max(5.0, target.height * CGFloat(minPercent))
            let startX = target.midX - (startW / 2.0)
            let startY = target.midY - (startH / 2.0)
            return WindowAnimationGeometry(
                initialRect: CGRect(x: startX, y: startY, width: startW, height: startH),
                targetRect: target,
                initialAlpha: 0.0,
                targetAlpha: 1.0
            )

        case .slide(let direction):
            let offsetRect = calculateSlideOffset(for: target, displayBounds: displayBounds, direction: direction)
            return WindowAnimationGeometry(
                initialRect: offsetRect,
                targetRect: target,
                initialAlpha: 1.0,
                targetAlpha: 1.0
            )

        case .slideFade(let direction):
            let offsetRect = calculateSlideOffset(for: target, displayBounds: displayBounds, direction: direction)
            return WindowAnimationGeometry(
                initialRect: offsetRect,
                targetRect: target,
                initialAlpha: 0.0,
                targetAlpha: 1.0
            )

        case .fade:
            return WindowAnimationGeometry(
                initialRect: target,
                targetRect: target,
                initialAlpha: 0.0,
                targetAlpha: 1.0
            )

        case .gnomed:
            let collapsedRect = CGRect(x: target.origin.x, y: target.midY, width: target.width, height: 1.0)
            return WindowAnimationGeometry(
                initialRect: collapsedRect,
                targetRect: target,
                initialAlpha: 0.0,
                targetAlpha: 1.0
            )
        }
    }

    public static func makeExit(
        current: CGRect,
        displayBounds: CGRect,
        style: AnimationStyle
    ) -> WindowAnimationGeometry {
        switch style {
        case .popin(let minPercent):
            let endW = max(5.0, current.width * CGFloat(minPercent))
            let endH = max(5.0, current.height * CGFloat(minPercent))
            let endX = current.midX - (endW / 2.0)
            let endY = current.midY - (endH / 2.0)
            return WindowAnimationGeometry(
                initialRect: current,
                targetRect: CGRect(x: endX, y: endY, width: endW, height: endH),
                initialAlpha: 1.0,
                targetAlpha: 0.0
            )

        case .slide(let direction):
            let offsetRect = calculateSlideOffset(for: current, displayBounds: displayBounds, direction: direction)
            return WindowAnimationGeometry(
                initialRect: current,
                targetRect: offsetRect,
                initialAlpha: 1.0,
                targetAlpha: 1.0
            )

        case .slideFade(let direction):
            let offsetRect = calculateSlideOffset(for: current, displayBounds: displayBounds, direction: direction)
            return WindowAnimationGeometry(
                initialRect: current,
                targetRect: offsetRect,
                initialAlpha: 1.0,
                targetAlpha: 0.0
            )

        case .fade:
            return WindowAnimationGeometry(
                initialRect: current,
                targetRect: current,
                initialAlpha: 1.0,
                targetAlpha: 0.0
            )

        case .gnomed:
            let collapsedRect = CGRect(x: current.origin.x, y: current.midY, width: current.width, height: 1.0)
            return WindowAnimationGeometry(
                initialRect: current,
                targetRect: collapsedRect,
                initialAlpha: 1.0,
                targetAlpha: 0.0
            )
        }
    }

    private static func calculateSlideOffset(
        for rect: CGRect,
        displayBounds: CGRect,
        direction: SlideDirection
    ) -> CGRect {
        let resolvedDir: SlideDirection
        if direction == .auto {
            let mid = CGPoint(x: rect.midX, y: rect.midY)
            let dTop = mid.y - displayBounds.minY
            let dRight = displayBounds.maxX - mid.x
            let dBottom = displayBounds.maxY - mid.y
            let dLeft = mid.x - displayBounds.minX
            let minVal = min(dTop, dRight, dBottom, dLeft)
            if minVal == dLeft { resolvedDir = .left }
            else if minVal == dRight { resolvedDir = .right }
            else if minVal == dBottom { resolvedDir = .bottom }
            else { resolvedDir = .top }
        } else {
            resolvedDir = direction
        }

        switch resolvedDir {
        case .left:
            return CGRect(x: displayBounds.minX - rect.width, y: rect.origin.y, width: rect.width, height: rect.height)
        case .right:
            return CGRect(x: displayBounds.maxX, y: rect.origin.y, width: rect.width, height: rect.height)
        case .top:
            return CGRect(x: rect.origin.x, y: displayBounds.minY - rect.height, width: rect.width, height: rect.height)
        case .bottom:
            return CGRect(x: rect.origin.x, y: displayBounds.maxY, width: rect.width, height: rect.height)
        case .auto:
            return rect
        }
    }
}
```

#### 3. Unmapping / Dying Window Pipeline in `LiveWindowManager`
When a window closes:
1. `LiveWindowManager` receives window unmap / destruction notification.
2. The window is removed from the Dwindle/Ribbon layout tree, but placed into an internal `dyingWindows: [WindowID: ManagedWindow]` map.
3. An exit animation is initiated on `physicsEngine.animateWindow(wid:from:to:fromAlpha:toAlpha:)` using `WindowAnimationGeometry.makeExit`.
4. Layout for remaining windows is re-solved and animated simultaneously.
5. In the settle callback (`physicsEngine.onSettle(wid:)`):
   - Atomically issue `SLSOrderWindow(conn, wid, kCGSOrderOut, 0)`.
   - Purge `dyingWindows[wid]`.
   - Free tracked allocations.

---

## 4. Subsystem 2: Hyprland Special Workspaces & Scratchpads

### 4.1 Hyprland Source Analysis (`ConfigActions.cpp` & `Monitor.cpp`)

In Hyprland:
1. **Model**: A special workspace is designated by `m_isSpecialWorkspace = true` (e.g. `special:scratchpad`, `special:term`).
2. **Toggle Logic (`ConfigActions.cpp:1113-1154`)**:
   - If the requested special workspace is already open on the focused monitor, calling `toggleSpecial` closes it:
     ```cpp
     PMONITOR->setSpecialWorkspace(nullptr);
     focusedWorkspace = PMONITOR->m_activeWorkspace;
     ```
   - If it is closed, calling `toggleSpecial` opens it:
     ```cpp
     PMONITOR->setSpecialWorkspace(special);
     focusedWorkspace = special;
     ```
3. **Monitor Transition & Stealing (`Monitor.cpp:1557-1700`)**:
   - If the special workspace was open on another monitor, it is closed on the old monitor and opened on the active monitor ("stolen").
   - Opening runs `Animation::Workspace::startAnimation(ws, ANIMATION_TYPE_IN, true)`.
   - Closing runs `Animation::Workspace::startAnimation(ws, ANIMATION_TYPE_OUT, false)`.
   - WindowServer / Render ordering: The special workspace renders *above* all normal workspace windows.
   - Background dimming: `setSpecialWorkspaceVisualState(true)` animates `specialDim` to `dim_special` (e.g. 0.4) and enables background blur.

### 4.2 Proposed OmniCore Special Workspace Architecture

```
┌─────────────────────────────────────────────────────────┐
│                    macOS WindowServer                   │
│                                                         │
│  ┌───────────────────────────────────────────────────┐  │
│  │ Special Workspace Window Level (kCGFloating / top)│  │
│  │   [ Scratchpad Window: Terminal / Spotify ]       │  │
│  └───────────────────────────────────────────────────┘  │
│                           ▲                             │
│  ┌───────────────────────────────────────────────────┐  │
│  │ Optional Hardware Dimming Panel (alpha: 0.35)     │  │
│  └───────────────────────────────────────────────────┘  │
│                           ▲                             │
│  ┌───────────────────────────────────────────────────┐  │
│  │ Standard Managed Windows (kCGNormalWindowLevel)   │  │
│  │   [ Tiled Column 1 ]    [ Tiled Column 2 ]        │  │
│  └───────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────┘
```

#### 1. Data Model (`Sources/OmniCore/SpecialWorkspaceManager.swift`)

```swift
import Foundation
import CoreGraphics
import OmniBridge

public struct SpecialWorkspaceInfo: Sendable, Equatable, Codable {
    public let name: String
    public var windowIDs: [UInt32]
    public var isVisible: Bool
    public var activeDisplayID: CGDirectDisplayID?
    public var lastFocusedWindowID: UInt32?

    public init(name: String, windowIDs: [UInt32] = [], isVisible: Bool = false) {
        self.name = name
        self.windowIDs = windowIDs
        self.isVisible = isVisible
    }
}

public final class SpecialWorkspaceManager: @unchecked Sendable {
    private let lock = NSLock()
    private var workspaces: [String: SpecialWorkspaceInfo] = [:]
    private var activeSpecialPerDisplay: [CGDirectDisplayID: String] = [:]
    private let connection: WindowServerConnection
    private let physicsEngine: HyprlandPhysicsEngine

    public init(
        connection: WindowServerConnection,
        physicsEngine: HyprlandPhysicsEngine
    ) {
        self.connection = connection
        self.physicsEngine = physicsEngine
        // Initialize default scratchpad
        workspaces["scratchpad"] = SpecialWorkspaceInfo(name: "scratchpad")
    }

    /// Toggles visibility of a named special workspace on the specified display.
    public func toggleSpecialWorkspace(
        name: String = "scratchpad",
        on displayID: CGDirectDisplayID,
        displayBounds: CGRect,
        windowsProvider: (UInt32) -> WindowInfo?,
        onFocusRestore: @Sendable (UInt32?) -> Void
    ) {
        lock.lock()
        defer { lock.unlock() }

        var ws = workspaces[name] ?? SpecialWorkspaceInfo(name: name)
        let currentActiveOnDisplay = activeSpecialPerDisplay[displayID]

        if ws.isVisible && currentActiveOnDisplay == name {
            // HIDE: Close special workspace
            animateSpecialOut(ws: ws, displayBounds: displayBounds)
            ws.isVisible = false
            ws.activeDisplayID = nil
            activeSpecialPerDisplay.removeValue(forKey: displayID)
            workspaces[name] = ws
            onFocusRestore(ws.lastFocusedWindowID)
        } else {
            // Close any currently active special workspace on this display first
            if let activeOther = currentActiveOnDisplay, var otherWs = workspaces[activeOther] {
                animateSpecialOut(ws: otherWs, displayBounds: displayBounds)
                otherWs.isVisible = false
                otherWs.activeDisplayID = nil
                workspaces[activeOther] = otherWs
            }

            // SHOW: Open special workspace
            ws.isVisible = true
            ws.activeDisplayID = displayID
            activeSpecialPerDisplay[displayID] = name
            workspaces[name] = ws
            animateSpecialIn(ws: ws, displayBounds: displayBounds, windowsProvider: windowsProvider)
        }
    }

    /// Moves a window to a named special workspace.
    public func moveToSpecialWorkspace(
        wid: UInt32,
        name: String = "scratchpad",
        silent: Bool = false,
        on displayID: CGDirectDisplayID,
        displayBounds: CGRect
    ) {
        lock.lock()
        defer { lock.unlock() }

        var ws = workspaces[name] ?? SpecialWorkspaceInfo(name: name)
        if !ws.windowIDs.contains(wid) {
            ws.windowIDs.append(wid)
        }
        workspaces[name] = ws

        if !ws.isVisible || silent {
            // Hide window immediately if special workspace is closed or silent
            _ = try? connection.withTransaction(synchronous: false) { txn in
                txn.orderWindow(wid: wid, op: .orderOut, relativeTo: 0)
            }
        }
    }

    private func animateSpecialIn(
        ws: SpecialWorkspaceInfo,
        displayBounds: CGRect,
        windowsProvider: (UInt32) -> WindowInfo?
    ) {
        let count = ws.windowIDs.count
        guard count > 0 else { return }

        // Compute floating scratchpad frame (e.g., centered 80% width, 80% height)
        let scratchW = displayBounds.width * 0.8
        let scratchH = displayBounds.height * 0.8
        let scratchX = displayBounds.midX - (scratchW / 2.0)
        let scratchY = displayBounds.midY - (scratchH / 2.0)
        let targetRect = CGRect(x: scratchX, y: scratchY, width: scratchW, height: scratchH)

        _ = try? connection.withTransaction(synchronous: false) { txn in
            for wid in ws.windowIDs {
                // Order above normal windows
                txn.orderWindow(wid: wid, op: .orderAbove, relativeTo: 0)
                // Slide in from top
                let startRect = CGRect(x: targetRect.origin.x, y: displayBounds.minY - targetRect.height, width: targetRect.width, height: targetRect.height)
                physicsEngine.animateWindow(
                    wid: wid,
                    from: startRect,
                    to: targetRect,
                    fromAlpha: 0.0,
                    toAlpha: 1.0
                )
            }
        }
    }

    private func animateSpecialOut(
        ws: SpecialWorkspaceInfo,
        displayBounds: CGRect
    ) {
        for wid in ws.windowIDs {
            if let current = physicsEngine.presentedRect(for: wid) {
                let exitRect = CGRect(x: current.origin.x, y: displayBounds.minY - current.height, width: current.width, height: current.height)
                physicsEngine.animateWindow(
                    wid: wid,
                    from: current,
                    to: exitRect,
                    fromAlpha: 1.0,
                    toAlpha: 0.0
                )
                physicsEngine.onSettle(wid: wid) { [weak self] settledWID in
                    _ = try? self?.connection.withTransaction(synchronous: false) { txn in
                        txn.orderWindow(wid: settledWID, op: .orderOut, relativeTo: 0)
                    }
                }
            }
        }
    }
}
```

---

## 5. Subsystem 3: Dynamic Window Rules v2 Matching Engine

### 5.1 Hyprland Source Analysis (`WindowRule.cpp` & `WindowRuleApplicator.cpp`)

Hyprland uses a two-phase rule application system:
1. **Static Rules (`applyStaticRule`)**:
   Evaluated during window creation (`readStaticRules`). Determines initial placement:
   - `float` / `tile`
   - `workspace` (e.g. `workspace 3`, `workspace special:scratchpad`)
   - `size`, `move`, `center`
   - `monitor`
   - `scrolling_width`
2. **Dynamic Rules (`applyDynamicRule`)**:
   Evaluated reactively when properties change (title updates, focus shifts, tagging):
   - `animationStyle` (`popin 80%`, `slide left`, `fade`)
   - `noAnim`
   - `opacity` (active, inactive, fullscreen)
   - `borderColor`, `borderSize`
   - `rounding`
3. **Matcher Execution (`matches`)**:
   Evaluates regular expressions against window metadata:
   ```cpp
   case RULE_PROP_TITLE:
       if (!engine->match(w->m_title)) return false;
   case RULE_PROP_CLASS:
       if (!engine->match(w->m_class)) return false;
   case RULE_PROP_FLOATING:
       if (!engine->match(w->m_isFloating)) return false;
   ```

### 5.2 Proposed OmniCore Window Rules v2 Architecture

#### 1. Criteria & Effects Models (`Sources/OmniCore/WindowRuleV2.swift`)

```swift
import Foundation
import CoreGraphics

/// Evaluation criteria matching incoming macOS window properties.
public struct WindowRuleCriteria: Sendable, Equatable, Codable {
    /// Regex pattern matching application bundle identifier (e.g. "^com\\.apple\\.Terminal$")
    public var appID: String?
    /// Regex pattern matching application localized name (e.g. "^Google Chrome$")
    public var appName: String?
    /// Regex pattern matching current window title
    public var title: String?
    /// Regex pattern matching initial window title at creation
    public var initialTitle: String?
    /// Matches floating status (true: floating, false: tiled)
    public var isFloating: Bool?
    /// Matches fullscreen status
    public var isFullscreen: Bool?
    /// Matches current workspace (e.g. "1", "special:term")
    public var workspace: String?
    /// Custom user tag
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
}

/// Static and dynamic property overrides applied to matched windows.
public struct WindowRuleEffects: Sendable, Equatable, Codable {
    // --- Static Placement Effects ---
    public var floating: Bool?
    public var workspace: String? // "1", "2", "special:scratchpad"
    public var size: CGSize?
    public var position: CGPoint?
    public var center: Bool?
    public var noInitialFocus: Bool?
    public var splitRatio: CGFloat?
    public var columnWidth: String? // "1/3", "1/2", "2/3", "1/1", "0.5"

    // --- Dynamic Appearance Effects ---
    public var animationStyle: AnimationStyle?
    public var animationCurve: String?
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
        columnWidth: String? = nil,
        animationStyle: AnimationStyle? = nil,
        animationCurve: String? = nil,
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
        self.animationCurve = animationCurve
        self.noAnim = noAnim
        self.opacity = opacity
        self.inactiveOpacity = inactiveOpacity
        self.borderWidth = borderWidth
        self.borderColor = borderColor
        self.noBorder = noBorder
        self.tag = tag
        self.ignore = ignore
    }
}

/// A complete Window Rule v2 definition.
public struct WindowRuleV2: Sendable, Equatable, Codable {
    public var id: UUID
    public var name: String
    public var criteria: WindowRuleCriteria
    public var effects: WindowRuleEffects

    public init(
        id: UUID = UUID(),
        name: String = "",
        criteria: WindowRuleCriteria,
        effects: WindowRuleEffects
    ) {
        self.id = id
        self.name = name
        self.criteria = criteria
        self.effects = effects
    }

    /// Parses canonical Hyprland string syntax:
    /// e.g. "float, class:^(com.apple.calculator)$, title:^(Calculator)$"
    /// e.g. "workspace special:term, class:^(kitty)$"
    /// e.g. "animation popin 80%, class:^(com.apple.Terminal)$"
    public static func parse(hyprlandRuleString raw: String) -> WindowRuleV2? {
        let parts = raw.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2 else { return nil }

        var effects = WindowRuleEffects()
        let effectTokens = parts[0].components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard let effectCmd = effectTokens.first else { return nil }

        switch effectCmd {
        case "float":
            effects.floating = true
        case "tile":
            effects.floating = false
        case "center":
            effects.center = true
        case "workspace":
            if effectTokens.count > 1 { effects.workspace = effectTokens[1] }
        case "animation":
            let styleStr = effectTokens.dropFirst().joined(separator: " ")
            effects.animationStyle = AnimationStyle(fromString: styleStr)
        case "noanim":
            effects.noAnim = true
        case "opacity":
            if effectTokens.count > 1, let a = Float(effectTokens[1]) { effects.opacity = a }
            if effectTokens.count > 2, let ia = Float(effectTokens[2]) { effects.inactiveOpacity = ia }
        case "bordercolor":
            if effectTokens.count > 1 { effects.borderColor = effectTokens[1] }
        case "bordersize":
            if effectTokens.count > 1, let bw = Double(effectTokens[1]) { effects.borderWidth = CGFloat(bw) }
        default:
            break
        }

        var criteria = WindowRuleCriteria()
        for part in parts.dropFirst() {
            let kv = part.components(separatedBy: ":")
            guard kv.count == 2 else { continue }
            let key = kv[0].trimmingCharacters(in: .whitespaces)
            let val = kv[1].trimmingCharacters(in: .whitespaces)

            switch key {
            case "class", "app_id":
                criteria.appID = val
            case "title":
                criteria.title = val
            case "initialTitle", "initial_title":
                criteria.initialTitle = val
            case "floating":
                criteria.isFloating = (val == "1" || val == "true")
            case "workspace":
                criteria.workspace = val
            case "tag":
                criteria.tag = val
            default:
                break
            }
        }

        return WindowRuleV2(name: raw, criteria: criteria, effects: effects)
    }
}
```

#### 2. Matching Engine Implementation

```swift
public final class WindowRuleV2Engine: @unchecked Sendable {
    private let lock = NSLock()
    private var rules: [WindowRuleV2] = []
    private var regexCache: [String: NSRegularExpression] = [:]

    public init(rules: [WindowRuleV2] = []) {
        self.rules = rules
    }

    public func setRules(_ newRules: [WindowRuleV2]) {
        lock.lock()
        defer { lock.unlock() }
        self.rules = newRules
        self.regexCache.removeAll()
    }

    public func addRule(_ rule: WindowRuleV2) {
        lock.lock()
        defer { lock.unlock() }
        self.rules.append(rule)
    }

    /// Evaluates all matching rules for a window and combines effects (later rules override earlier).
    public func evaluate(
        appID: String?,
        appName: String?,
        title: String?,
        initialTitle: String?,
        isFloating: Bool,
        isFullscreen: Bool,
        workspace: String?,
        tag: String?
    ) -> WindowRuleEffects {
        lock.lock()
        defer { lock.unlock() }

        var combined = WindowRuleEffects()

        for rule in rules {
            guard matches(
                criteria: rule.criteria,
                appID: appID,
                appName: appName,
                title: title,
                initialTitle: initialTitle,
                isFloating: isFloating,
                isFullscreen: isFullscreen,
                workspace: workspace,
                tag: tag
            ) else { continue }

            merge(effects: rule.effects, into: &combined)
        }

        return combined
    }

    private func matches(
        criteria: WindowRuleCriteria,
        appID: String?,
        appName: String?,
        title: String?,
        initialTitle: String?,
        isFloating: Bool,
        isFullscreen: Bool,
        workspace: String?,
        tag: String?
    ) -> Bool {
        if let p = criteria.appID, !regexMatch(pattern: p, text: appID ?? "") { return false }
        if let p = criteria.appName, !regexMatch(pattern: p, text: appName ?? "") { return false }
        if let p = criteria.title, !regexMatch(pattern: p, text: title ?? "") { return false }
        if let p = criteria.initialTitle, !regexMatch(pattern: p, text: initialTitle ?? "") { return false }
        if let f = criteria.isFloating, f != isFloating { return false }
        if let fs = criteria.isFullscreen, fs != isFullscreen { return false }
        if let ws = criteria.workspace, ws != workspace { return false }
        if let t = criteria.tag, t != tag { return false }
        return true
    }

    private func regexMatch(pattern: String, text: String) -> Bool {
        // Strip Hyprland regex delimiter if present: ^...$
        let cleanPattern = pattern.hasPrefix("^") && pattern.hasSuffix("$") ?
            String(pattern.dropFirst().dropLast()) : pattern

        if let cached = regexCache[cleanPattern] {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            return cached.firstMatch(in: text, range: range) != nil
        }

        if let regex = try? NSRegularExpression(pattern: cleanPattern, options: [.caseInsensitive]) {
            regexCache[cleanPattern] = regex
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            return regex.firstMatch(in: text, range: range) != nil
        }

        return text.localizedCaseInsensitiveContains(cleanPattern)
    }

    private func merge(effects: WindowRuleEffects, into target: inout WindowRuleEffects) {
        if let f = effects.floating { target.floating = f }
        if let ws = effects.workspace { target.workspace = ws }
        if let s = effects.size { target.size = s }
        if let pos = effects.position { target.position = pos }
        if let c = effects.center { target.center = c }
        if let nif = effects.noInitialFocus { target.noInitialFocus = nif }
        if let sr = effects.splitRatio { target.splitRatio = sr }
        if let cw = effects.columnWidth { target.columnWidth = cw }
        if let anim = effects.animationStyle { target.animationStyle = anim }
        if let curve = effects.animationCurve { target.animationCurve = curve }
        if let na = effects.noAnim { target.noAnim = na }
        if let op = effects.opacity { target.opacity = op }
        if let iop = effects.inactiveOpacity { target.inactiveOpacity = iop }
        if let bw = effects.borderWidth { target.borderWidth = bw }
        if let bc = effects.borderColor { target.borderColor = bc }
        if let nb = effects.noBorder { target.noBorder = nb }
        if let t = effects.tag { target.tag = t }
        if let ign = effects.ignore { target.ignore = ign }
    }
}
```

#### 3. TOML Configuration Integration (`~/.config/omniblack/config.toml`)
Users can configure rules either via structured TOML tables or canonical string vectors:

```toml
# Structured syntax
[[rules.v2]]
app_id = "com.apple.Terminal"
title = ".*scratchpad.*"
workspace = "special:term"
floating = true
size = [1200, 800]
center = true
animation = "popin 80%"

[[rules.v2]]
app_id = "com.apple.calculator"
floating = true
center = true
animation = "fade"
opacity = 0.95

# Hyprland-compatible string vector syntax
windowrulev2 = [
  "float, class:^(com.apple.calculator)$",
  "workspace special:scratchpad, class:^(kitty)$, title:^(scratchpad)$",
  "animation popin 80%, class:^(com.apple.Terminal)$",
  "opacity 0.9 0.8, class:^(com.microsoft.VSCode)$"
]
```

---

## 6. Subsystem 4: Extended CLI & IPC Socket Integration

### 6.1 JSON-RPC 2.0 Method Specification

The UNIX domain socket (`~/.config/omniblack/omniblack.sock`) is extended with the following methods:

| Method | Parameters | Description |
| :--- | :--- | :--- |
| `toggle_special_workspace` | `name: String?` | Toggles visibility of named scratchpad (`default: "scratchpad"`) |
| `move_to_workspace` | `workspace: String`, `window_id: UInt32?`, `silent: Bool?` | Moves target window to workspace or `special:<name>` |
| `split_ratio` | `delta: Float?`, `ratio: Float?` | Adjusts active BSP container split ratio (+delta or absolute) |
| `add_rule` | `rule: String` | Dynamically parses and injects a `windowrulev2` rule |
| `get_rules` | None | Returns active list of compiled static and dynamic rules |
| `set_animation_style` | `style: String`, `target: String?` | Sets animation style (`popin 80%`, `slide left`, `fade`) |
| `focus_column` | `direction: String` (`left`\|`right`), `index: Int?` | Niri ribbon column navigation |
| `move_column` | `direction: String` (`left`\|`right`), `index: Int?` | Niri ribbon column repositioning |
| `consume_window` | `direction: String?` (`left`\|`right`) | Consumes adjacent window into active ribbon column |
| `expel_window` | `direction: String?` (`left`\|`right`) | Expels bottom window from active ribbon column |
| `set_column_width` | `width: String` (`1/3`, `1/2`, `2/3`, `1/1`, `0.5`) | Sets active ribbon column width preset |
| `set_layout` | `layout: String` (`dwindle`\|`ribbon`) | Switches active display between Dwindle and Niri ribbon |

### 6.2 CLI Subcommand Ergonomics (`omniblackd msg ...`)

`main.swift` is updated so developers and hotkey daemons (e.g. `skhd` or native `SkyLightHotkeyEngine`) can issue clean CLI commands:

```bash
# Scratchpads / Special Workspaces
omniblackd msg togglespecialworkspace [name]
omniblackd msg movetoworkspace special:term
omniblackd msg movetoworkspacesilent special:music

# Split Ratio
omniblackd msg splitratio +0.05
omniblackd msg splitratio -0.05
omniblackd msg splitratio 0.65

# Window Rules v2
omniblackd msg windowrulev2 "float, class:^(com.apple.calculator)$"
omniblackd msg get-rules

# Animation Customization
omniblackd msg set-animation-style "popin 80%" --target window_open
omniblackd msg set-animation-style "slide left" --target window_move

# Niri Ribbon Commands
omniblackd msg focus-col left
omniblackd msg focus-col right
omniblackd msg consume-col
omniblackd msg expel-col
omniblackd msg set-column-width 1/2
omniblackd msg set-layout ribbon
```

---

## 7. Handoff Protocol 5-Component Report

### 1. Observation
- **`Sources/OmniCore/LiveWindowManager.swift:756-768`**:
  ```swift
  let startW = targetRect.width * 0.87
  let startH = targetRect.height * 0.87
  let startX = targetRect.midX - (startW / 2.0)
  let startY = targetRect.midY - (startH / 2.0)
  let startRect = CGRect(x: startX, y: startY, width: startW, height: startH)

  physics.animateWindow(
      wid: window.id,
      from: startRect,
      to: targetRect,
      fromAlpha: 0.0,
      toAlpha: 1.0
  )
  ```
  Window creation hardcodes 87% popin. No slide, fade, or custom style parameters exist.
- **`Sources/OmniCore/LiveWindowManager.swift:772-785`**:
  `handleWindowDestroyed` immediately purges the window from the tree and executes `applyLayoutToDisplay`, snapping or settling without an exit animation.
- **`Sources/OmniCore/LiveWindowManager.swift:205-257`**:
  `WindowFilterMatrix` evaluates filtering strictly against hardcoded sets: `defaultBlacklistedOwnerNames`, `defaultBlacklistedBundleIDs`, `defaultFloatingBundleIDs`. It does not ingest user-defined `RuleConfig` from `OmniConfig.swift`.
- **`Sources/OmniCore/DwindleTree.swift:616-631`**:
  `adjustSplitRatio(windowID:delta:)` is fully implemented in `DwindleTree`, but has no hook in `LiveWindowManager` or `IPCSocketServer`.
- **`/Users/barut/OmniWM/Refrences/Hyprland/src/desktop/view/animationControllers/WindowAnimationController.cpp:36-121`**:
  Hyprland cleanly implements `applyPopin`, `applySlide` (with closest monitor edge detection), and `applyWindowStyle` for both `animateIn` and `animateOut`.
- **`/Users/barut/OmniWM/Refrences/Hyprland/src/config/shared/actions/ConfigActions.cpp:1113-1154`**:
  Hyprland handles special workspace toggling with monitor active ID checks and focus restoration.

### 2. Logic Chain
1. *Observation*: Popin scale is hardcoded at 0.87 in `LiveWindowManager.swift:756` and unmapping has no exit physics.
   *Inference*: Parameterizing entrance/exit geometries via `AnimationStyle` (`popin`, `slide`, `slideFade`, `fade`) will give OmniBlack identical visual fidelity to Hyprland.
2. *Observation*: `LiveWindowManager` tracks windows only per integer `workspaceID` mapped to native macOS display spaces.
   *Inference*: Overlaying a `SpecialWorkspaceManager` that keeps named scratchpad window groups above normal windows, with slide/popin show/hide transitions and focus restoration, achieves full scratchpad parity without requiring native macOS Mission Control space switching.
3. *Observation*: `WindowFilterMatrix` is hardcoded while `RuleConfig` is disconnected from window management.
   *Inference*: Implementing `WindowRuleV2Engine` with compiled regex evaluation will enable both static placement (`floating`, `workspace`, `size`, `center`) and dynamic runtime properties (`animationStyle`, `opacity`, `border_color`).
4. *Observation*: `DwindleTree.swift:616` already has `adjustSplitRatio`, but IPC lacks a command.
   *Inference*: Exposing `split_ratio` over JSON-RPC requires only plumbing `LiveWindowManager.adjustSplitRatio` to `DwindleLayoutEngine` and adding the command to `IPCSocketServer.swift`.

### 3. Caveats
1. **Window Destruction Timeouts**: When a foreign macOS application crashes or terminates abruptly, its WindowServer window ID may become invalid before an exit animation completes. The `dyingWindows` pipeline must catch `SLSOrderWindow` return codes and gracefully drop the animation if the surface is destroyed prematurely.
2. **Special Workspace Stacking Levels**: Placing scratchpad windows at `kCGFloatingWindowLevel` (level 3) ensures they appear above standard level 0 tiled windows. However, native modal sheets and system alert panels (level 8+) must still render above the scratchpad.
3. **Regex Performance**: Compiling NSRegularExpression patterns on every window discovery event can cause micro-stutters during rapid multi-window spawns. The proposed `WindowRuleV2Engine` explicitly caches compiled `NSRegularExpression` instances in an internal dictionary.

### 4. Conclusion
OmniBlack has the necessary low-level primitives (120Hz display link, 5D spring physics, affine hardware downscaling, and atomic `SLSTransaction` batching) to host Hyprland's dynamic features. 

The implementation roadmap is concrete and self-contained:
1. Implement `AnimationStyle.swift` and `WindowAnimationGeometry.swift` in `Sources/OmniCore`.
2. Connect window unmapping (`handleWindowDestroyed`) to exit animations via `dyingWindows` in `LiveWindowManager.swift`.
3. Implement `SpecialWorkspaceManager.swift` in `Sources/OmniCore` and wire `toggleSpecialWorkspace` and `moveToSpecialWorkspace`.
4. Implement `WindowRuleV2.swift` and `WindowRuleV2Engine.swift`, integrating them into `LiveWindowManager.swift` and `OmniConfig.swift`.
5. Expand `IPCSocketServer.swift` and `omniblackd msg` with commands for scratchpads, split ratios, window rules, animation styles, and Niri ribbon actions.

### 5. Verification Method
1. **Unit & Property Tests**:
   - `AnimationStyleTests`: Verify `popin`, `slide [left|right|top|bottom|auto]`, `slideFade`, and `fade` geometric frame calculations.
   - `SpecialWorkspaceTests`: Verify scratchpad show/hide cycles, multi-window stacking, display migration, and focus restoration.
   - `WindowRuleV2Tests`: Verify regex matching for `app_id`, `title`, and `initialTitle`, rule chaining/overrides, and TOML parsing round-trip.
   - `IPCSocketExtendedTests`: Verify JSON-RPC serialization and dispatch for `toggle_special_workspace`, `split_ratio`, and `windowrulev2`.
2. **Compiler & Concurrency Checks**:
   - `swift build` (0 warnings under Swift 6 `-strict-concurrency=complete`)
   - `swift test` (ensure all 55+ test suites pass)
3. **Live Daemon Probing**:
   - Run `omniblackd msg togglespecialworkspace scratchpad`
   - Run `omniblackd msg splitratio +0.05`
   - Run `omniblackd msg windowrulev2 "float, class:^(com.apple.calculator)$"`

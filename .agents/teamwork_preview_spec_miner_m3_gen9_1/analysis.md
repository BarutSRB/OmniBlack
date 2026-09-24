# Milestone M3 Specification Analysis: Window Rules v2, Special Workspaces & Scratchpads, Animation Styles, and Exit Physics

- **Agent:** `teamwork_preview_spec_miner_m3_gen9_1`
- **Date:** 2026-09-22T04:05:00Z
- **Authoritative Sources Examined:**
  - Hyprland Reference Repository: `/Users/barut/OmniWM/Refrences/Hyprland`
    - `src/desktop/rule/windowRule/WindowRule.hpp` & `WindowRule.cpp`
    - `src/desktop/rule/windowRule/WindowRuleEffectContainer.hpp` & `WindowRuleEffectContainer.cpp`
    - `src/desktop/rule/windowRule/WindowRuleApplicator.hpp` & `WindowRuleApplicator.cpp`
    - `src/desktop/rule/Rule.hpp` & `Rule.cpp`
    - `src/desktop/view/animationControllers/WindowAnimationController.cpp`
    - `src/animation/AnimationManager.cpp`
    - `src/output/Monitor.hpp` & `Monitor.cpp` (`CMonitor::setSpecialWorkspace`)
    - `src/desktop/view/Window.cpp` (`onUnmap`, `unmapWindow`, `commitWindow`)
    - `src/config/shared/actions/ConfigActions.cpp` (`moveToWorkspace`)
    - Git History: Commits `c2670e9a` (windowrules rewrite), `5ba33f84`, `a9902ea6`
  - macOS Spaces Reverse Engineering: `/Users/barut/OmniBlack/docs/macosspacesrev/`
    - `SPACES_TRANSITION_APIS.md` (WindowServer `SLSTransaction` stream, Space opcodes, Window levels)
    - `ARCHITECTURE.md` (Window classification, z-order levels, display spaces UUID mapping)
  - Project Roadmap & Groundwork:
    - `/Users/barut/OmniBlack/PROJECT.md`
    - `/Users/barut/OmniBlack/Sources/OmniCore/PhysicsEngine.swift`
    - `/Users/barut/OmniBlack/Sources/OmniCore/LiveWindowManager.swift`
    - `/Users/barut/OmniBlack/Sources/OmniCore/OmniConfig.swift`

---

## 1. Executive Summary

Milestone M3 establishes Hyprland-grade dynamic window rules, named scratchpads/special workspaces, parameterized entrance/exit animation styles, and unmapping exit physics in OmniBlack. By inspecting the authoritative Hyprland implementation and adapting its semantics to macOS WindowServer restricted/private SPIs (`SLSTransaction`, `SLSMoveWindow`, window levels, and private tags), this document specifies the complete syntax, mathematical transformations, data structures, and evaluation algorithms required for Swift 6 strict concurrency implementation.

Key architectural findings:
1. **Window Rules v2 (`windowrulev2`)**: Employs a decoupled effect-criteria grammar: `windowrulev2 = <effect> [args], <criterion>:<regex_or_value>, ...`. Multiple effects and multi-criteria filters can be chained in a single declaration. Evaluator applies static overrides on map and dynamic property overrides on live state changes.
2. **Scratchpads / Special Workspaces (`special:<name>`)**: Isolated from normal workspace number sequences. Scratchpads stack at `kCGFloatingWindowLevel` (3) directly above tiled desktop windows (`kCGNormalWindowLevel` = 0) with backdrop dimming. The toggle state machine handles 3 distinct states: (a) open on current display -> close & restore underlying focus, (b) open on remote display -> migrate display coordinates & focus, (c) closed globally -> open & transfer focus. Empty scratchpads automatically close (`close_special_on_empty`).
3. **Animation Styles & Closest Monitor Edge**: Parameterized `.popin(minPercent:)`, `.slide(direction:)`, `.slideFade(direction:)`, `.fade`, and `.gnomed`. In `.slide(direction: .auto)`, closest monitor edge is determined by computing minimum orthogonal distance from the window's midpoint to the four monitor bounding edges: $D_{top} = Y_{mid} - Y_{mon}$, $D_{right} = (X_{mon} + W_{mon}) - X_{mid}$, $D_{bottom} = (Y_{mon} + H_{mon}) - Y_{mid}$, $D_{left} = X_{mid} - X_{mon}$.
4. **Dying Windows & Exit Physics**: When a window unmaps or terminates, it is placed in `dyingWindows` where its position, size, and alpha step toward exit target geometry before being ordered out and freed via `SLSTransaction`.

---

## 2. Features Discovered

| # | Category | Feature | Description | Inputs | Outputs | Error Behavior | Discovered Via |
|---|----------|---------|-------------|--------|---------|----------------|----------------|
| 1 | Rules V2 | `windowrulev2` Parsing | Parses Hyprland-format string into effects and criteria | String: e.g. `float,class:^(kitty)$,title:^(term)$` | `WindowRuleV2` model | Syntax error reported; invalid rule dropped | `ConfigManager.cpp:2679`, `WindowRule.cpp:484` |
| 2 | Rules V2 | Regex Criteria Matching | Matches window attributes against precompiled NSRegularExpression | Window properties: `appID`, `appName`, `title`, `initialTitle`, `isFloating`, `isFullscreen`, `workspace`, `tag` | `Bool` (match result) | Regex compile error logged once; non-matching rule skipped | `Rule.cpp:90-106`, `RegexMatchEngine.cpp` |
| 3 | Rules V2 | Static Effect: `floating` / `tile` | Forces window into floating or tiled mode on map | `floating: Bool` (`tile` = !floating) | Layout mode override | Invalid boolean falls back to unadjusted | `WindowRuleApplicator.cpp:400` |
| 4 | Rules V2 | Static Effect: `workspace` | Directs window to specific regular or special workspace | `workspace: String` (e.g. `special:scratch`, `2`) | Destination workspace ID | Invalid workspace falls back to current workspace | `WindowRuleApplicator.cpp:452` |
| 5 | Rules V2 | Static Effect: `size` | Overrides initial floating window size | String: `800 600` or `50% 50%` | `CGSize` (absolute or percentage) | Clamped to positive non-zero minimum $(5, 5)$ | `WindowRule.cpp:271`, `WindowRuleApplicator.cpp:431` |
| 6 | Rules V2 | Static Effect: `position` / `move` | Overrides initial floating window position | String: `100 100` or percentage offsets | `CGPoint` | Sanitized against NaN/Inf; clamped to display | `WindowRule.cpp:268`, `WindowRuleApplicator.cpp:422` |
| 7 | Rules V2 | Static Effect: `center` | Re-centers floating window within display tiling bounds | `center: Bool` | `CGPoint` centered on monitor | Ignored if window is tiled | `WindowRuleApplicator.cpp:440` |
| 8 | Rules V2 | Static Effect: `noInitialFocus` | Suppresses focus grab when window maps | `noInitialFocus: Bool` | Focus policy flag | Default `false` | `WindowRuleApplicator.cpp:456` |
| 9 | Rules V2 | Static Effect: `splitRatio` | Overrides Dwindle binary tree node split ratio | Float: `0.1` to `1.9` | Tree split fraction | Clamped to $(0.1, 1.9)$ | `DwindleTree.swift`, `PROJECT.md` |
| 10 | Rules V2 | Static Effect: `columnWidth` | Overrides Niri ribbon column width | String / Enum: `1/3`, `1/2`, `2/3`, `1/1`, fixed `600`, proportion `0.5` | `ColumnWidth` | Invalid width falls back to default 1/2 | `NiriColumn.swift`, `PROJECT.md` |
| 11 | Rules V2 | Dynamic Effect: `animationStyle` | Sets window-specific entrance/exit animation style | String: `popin 80%`, `slide bottom`, `fade`, `gnomed` | `AnimationStyle` | Invalid style falls back to global config | `WindowAnimationController.cpp:129` |
| 12 | Rules V2 | Dynamic Effect: `noAnim` | Disables physics animations on window | `noAnim: Bool` | Physics bypass flag | Immediate coordinate warp | `WindowRuleApplicator.cpp:263` |
| 13 | Rules V2 | Dynamic Effect: `opacity` | Sets window opacity (active, inactive, fullscreen) | Float: `0.0` to `1.0` | Alpha override | Clamped to $[0.0, 1.0]$ | `WindowRule.cpp:94`, `WindowRuleApplicator.cpp:43` |
| 14 | Rules V2 | Dynamic Effect: `borderWidth` | Overrides hardware border rim thickness | Int / CGFloat: points | Border width | Clamped to non-negative; 0 disables | `WindowRuleApplicator.cpp:58` |
| 15 | Rules V2 | Dynamic Effect: `borderColor` | Overrides active/inactive border color | Hex / RGBA color string | Border rim color pair | Invalid color format falls back to theme color | `WindowRule.cpp:51`, `WindowRuleApplicator.cpp:137` |
| 16 | Rules V2 | Dynamic Effect: `noBorder` | Removes hardware border rim completely | `noBorder: Bool` | Border disabled | Border layer hidden | `WindowRuleApplicator.cpp:58` |
| 17 | Rules V2 | Dynamic Effect: `tag` | Attaches metadata tag for subsequent rule matching | String: e.g. `terminal`, `browser` | Tag set update | Empty tag ignored | `WindowRuleApplicator.cpp:66` |
| 18 | Rules V2 | Static Effect: `ignore` | Completely excludes window from tiling & borders | `ignore: Bool` | Unmanaged window | Window remains floating with native macOS chrome | `RuleConfig.swift`, `PROJECT.md` |
| 19 | Scratchpads | `special:<name>` Workspace | Named scratchpad workspace container | Name string (defaults to `special:special`) | Isolated workspace | Invalid name defaults to `special:special` | `MiscFunctions.cpp:130`, `tests/state/WorkspaceQueryCore.cpp` |
| 20 | Scratchpads | Scratchpad Toggle Semantics | Toggles scratchpad visibility on current display | Workspace name string | Transition action (show/hide/migrate) | If not found, creates on first toggle | `Monitor.cpp:1557`, `KeybindManager.cpp:1840` |
| 21 | Scratchpads | Scratchpad Display Migration | Migrates open scratchpad to current display | Target display ID | Translated window frames | Clamped to target display if offscreen | `Monitor.cpp:1671-1692` |
| 22 | Scratchpads | Focus Restoration | Restores focus to previous window on hide; to scratchpad on show | None | Focus change via `_SLPSSetFrontProcessWithOptions` | Refocuses display root if window closed | `Monitor.cpp:1590, 1700` |
| 23 | Scratchpads | Autoclose on Empty | Closes special workspace when its window count hits 0 | Window close event | Special workspace hidden | None | `Window.cpp:757-761` |
| 24 | Scratchpads | Stacking Level (Floating Level 3) | Lifts scratchpad above normal windows | Window ID | WindowServer level 3 (`kCGFloatingWindowLevel`) | None | `SPACES_TRANSITION_APIS.md:591` |
| 25 | Scratchpads | Backdrop Dimming | Dims background tiled windows while scratchpad is open | Dim opacity float ($0.0$ to $1.0$) | Dimming layer alpha transition | None | `Monitor.cpp:1552` |
| 26 | Animation | Popin Transition | Scales window around center on entrance/exit | `minPercent: Double` (default 0.8) | Interpolated $(x, y, w, h)$ and $\alpha$ | Clamped to minimum size $(5, 5)$ | `WindowAnimationController.cpp:36` |
| 27 | Animation | Slide Directional Transition | Slides window from/to edge (.top, .bottom, .left, .right) | `SlideDirection` | Position offset trajectory | None | `WindowAnimationController.cpp:66` |
| 28 | Animation | Closest Monitor Edge Calculation | Automatically computes closest edge for slide | Goal frame and monitor box | Resolved `SlideDirection` | Minimum orthogonal distance tie resolves top | `WindowAnimationController.cpp:100-116` |
| 29 | Animation | SlideFade Transition | Combines slide translation with alpha fade | `SlideDirection` | Synchronized position & opacity spring | None | `PROJECT.md:63`, `AnimationManager.cpp:420` |
| 30 | Animation | Gnomed Transition | GNOME-style window collapse to 0 height at midY | None | Geometry $(x, y + h/2, w, 0)$ | None | `WindowAnimationController.cpp:51` |
| 31 | Exit Physics | Dying Windows Pipeline | Retains unmapping window in memory until exit physics settles | Window close / unmap event | Stepped spring frames until `isSettled` | Once settled, orders window out & deallocates | `Window.cpp:2724`, `PhysicsEngine.swift` |

---

## 3. Edge Cases

| # | Feature | Input | Observed Behavior |
|---|---------|-------|-------------------|
| 1 | Rules V2 Regex | Special regex characters in title (e.g. `[Vim] (file.txt) - ~`) | Regex pattern must escape metacharacters; raw string matching safely wraps in `\Q...\E` or handles unescaped brackets without crashing parser. |
| 2 | Rules V2 Criteria | Empty criteria string `windowrulev2 = float` | Treated as a catch-all rule matching ALL windows, or invalid depending on strict parsing; in Hyprland, empty criteria matches all windows. OmniBlack requires at least one criterion or logs warning. |
| 3 | Rules V2 Conflicting | Two rules matching same window: Rule 1 `size 600 400`, Rule 2 `size 800 600` | Rules applied sequentially; later rule overrides earlier rule for the same property key. |
| 4 | Rules V2 Geometry | Relative size percentage `size 150% 150%` exceeding display bounds | Clamped to usable display bounds to prevent window from spilling beyond screen edges unless explicitly allowed. |
| 5 | Rules V2 Floating/Tiled | Window mapped with rule `tile` while config default is float | `static_.floating` explicitly set to `false`, inserting window into Dwindle tree or Niri ribbon. |
| 6 | Scratchpad Toggle | Toggling `special:magic` when it is already open on current screen | Closes `special:magic`, triggers exit animations, restores focus to the underlying workspace's previously focused window. |
| 7 | Scratchpad Migration | Toggling `special:magic` on Display 2 when it is currently visible on Display 1 | Disappears from Display 1 (visual state false), window frames translated by $(D2.origin - D1.origin)$, appears on Display 2, focus transfers to Display 2. |
| 8 | Scratchpad Clamping | Scratchpad window migrated from large external monitor ($3840\times2160$) to laptop display ($1512\times982$) | Translated origin may fall outside laptop screen. Centering logic detects `!displayBounds.contains(midpoint)` and centers window: $origin = midDisplay - size / 2$. |
| 9 | Scratchpad Empty | User closes all windows inside `special:magic` while visible | `onUnmap` detects `specialWorkspace.windowCount == 0`, invokes `setSpecialWorkspace(nil)`, closes scratchpad and restores main desktop focus. |
| 10 | MoveToSpecial Silent | `movetoworkspace special:term silent` executed on active window | Window moves to `special:term` and vanishes from current workspace without activating `special:term`; remaining window on current workspace gains focus. |
| 11 | Closest Edge Auto | Window centered exactly in middle of monitor $(D_{top} == D_{bottom} == D_{left} == D_{right})$ | Minimum distance comparison orders: bottom -> left -> right -> top; deterministic tie-breaker ensures consistent slide direction. |
| 12 | Exit Physics Interrupt | Window unmapping begins exit animation, but app aborts close or spawns sheet | Window state is marked unmapping; if WindowServer destroys the surface mid-animation, dying window is immediately pruned without crash. |
| 13 | Zero-Sized Window | Window maps with $(0, 0)$ initial geometry | Popin / slide formulas enforce `clamp(min: CGSize(width: 5, height: 5))` to avoid division by zero or degenerate matrix transformations. |

---

## 4. Window Rules v2 In-Depth Specification

### 4.1 Concrete Syntax & Grammar

In Hyprland, `windowrulev2` declarations have the general format:
```text
windowrulev2 = EFFECT [EFFECT_ARGS], CRITERION_1:PATTERN_1, CRITERION_2:PATTERN_2, ...
```

Examples:
```text
windowrulev2 = float, class:^(kitty)$, title:^(scratchpad)$
windowrulev2 = size 800 600, move 100 100, class:^(com\.apple\.Terminal)$
windowrulev2 = workspace special:term, class:^(Alacritty)$
windowrulev2 = animation popin 80%, float, class:^(Slack)$, isFloating:1
windowrulev2 = opacity 0.9 0.8, noborder, class:^(Google-chrome)$
windowrulev2 = splitratio 0.6, class:^(Xcode)$
windowrulev2 = columnWidth 2/3, class:^(Cursor)$
windowrulev2 = ignore, class:^(Window Server|Dock|SystemUIServer)$
```

### 4.2 Parsing Algorithm

```text
Algorithm ParseWindowRuleV2(line: String) -> WindowRuleV2:
  1. Strip leading "windowrulev2 =" or "windowrulev2="
  2. Split line by comma delimiter ',' while respecting quoted strings
  3. Partition tokens:
     - Check each trimmed token for criteria separator ':'
     - Exceptions: tokens where prefix before ':' is "workspace " or "monitor " or "plugin" are effects, not criteria.
     - Tokens before the first criterion that do not contain ':' are EFFECTS.
     - Tokens containing recognized criterion key ':' are CRITERIA.
  4. Parse Effects:
     For each effect token:
       Split by space: [command, args...]
       Match command:
         "float"           -> effects.floating = true
         "tile"            -> effects.floating = false
         "workspace"       -> effects.workspace = args
         "size"            -> parse SizeExpr(args)
         "move" / "position" -> parse PositionExpr(args)
         "center"          -> effects.center = true
         "noinitialfocus"  -> effects.noInitialFocus = true
         "splitratio"      -> effects.splitRatio = parseDouble(args)
         "columnWidth"     -> effects.columnWidth = parseColumnWidth(args)
         "animation"       -> effects.animationStyle = parseAnimationStyle(args)
         "noanim"          -> effects.noAnim = true
         "opacity"         -> effects.opacity = parseFloat(args)
         "border_size" / "bordersize" -> effects.borderWidth = parseFloat(args)
         "border_color" / "bordercolor" -> effects.borderColor = parseBorderColors(args)
         "noborder"        -> effects.noBorder = true
         "tag"             -> effects.tag = args
         "ignore"          -> effects.ignore = true
  5. Parse Criteria:
     For each criterion token:
       Split at first ':': [key, value]
       Match key:
         "class" / "app_id" -> criteria.appID = value (regex)
         "appName"         -> criteria.appName = value (regex)
         "title"           -> criteria.title = value (regex)
         "initialTitle"    -> criteria.initialTitle = value (regex)
         "float" / "floating" -> criteria.isFloating = (value == "1" || value == "true")
         "fullscreen"      -> criteria.isFullscreen = (value == "1" || value == "true")
         "workspace" / "onworkspace" -> criteria.workspace = value
         "tag"             -> criteria.tag = value
  6. Return WindowRuleV2(effects: effects, criteria: criteria)
```

### 4.3 Match Criteria Matrix

| Criterion | Source in OmniBlack | Evaluation Type | Example |
|---|---|---|---|
| `class` / `app_id` | `RunningApplication.bundleIdentifier` | Case-sensitive Regular Expression | `^com\.apple\.Terminal$` |
| `appName` | `RunningApplication.localizedName` | Case-insensitive Regular Expression | `^kitty$` |
| `title` | `CGWindowListCopyWindowInfo[kCGWindowName]` | Regular Expression | `^scratchpad.*$` |
| `initialTitle` | Title captured at initial window discovery | Regular Expression | `^Terminal — fish$` |
| `floating` / `isFloating` | `LiveWindowManager.isWindowFloating(wid)` | Exact Boolean (`true`/`false`, `1`/`0`) | `1` |
| `fullscreen` / `isFullscreen` | Window covers entire screen or native space | Exact Boolean (`true`/`false`, `1`/`0`) | `0` |
| `workspace` / `onworkspace` | Current workspace assignment | Exact string or `special:<name>` | `special:magic` |
| `tag` | Custom metadata tag set on window | Exact Tag String Membership | `scratchpad` |

---

## 5. Scratchpads & Special Workspaces Specification

### 5.1 Architecture & macOS WindowServer Integration

```mermaid
stateDiagram-v2
    [*] --> Closed: Initial State (Scratchpad Hidden)
    
    Closed --> Open_CurrentDisplay: toggleSpecialWorkspace(name)
    Open_CurrentDisplay --> Closed: toggleSpecialWorkspace(name) [Same Display]
    Open_CurrentDisplay --> Open_RemoteDisplay: toggleSpecialWorkspace(name) [Triggered from Remote Display]
    Open_RemoteDisplay --> Open_CurrentDisplay: toggleSpecialWorkspace(name) [Triggered from Current Display]
    
    Open_CurrentDisplay --> Closed: Last Window Closed (close_special_on_empty)
```

### 5.2 Stacking Levels & WindowServer SPI

On macOS, windows exist on discrete WindowServer levels (`CGWindowLevel`):
- `kCGNormalWindowLevel` (0): Standard tiled and user floating windows.
- `kCGFloatingWindowLevel` (3): Utility windows, inspector panels, and **OmniBlack Scratchpads**.
- `kCGStatusWindowLevel` (25): Status bar / menu bar.

Scratchpad windows are elevated to level 3 (`kCGFloatingWindowLevel`) using the private SkyLight call:
```c
_SLSSetWindowLevel(cid, wid, 3);
```
This guarantees that scratchpad windows float above all tiled windows without disrupting the tiling hierarchy.

### 5.3 Complete Toggle State Machine

Let $S$ be the requested special workspace name (`special:<name>`).
Let $D_{active}$ be the display where the toggle command originated.

```swift
func toggleSpecialWorkspace(name: String, on displayID: CGDirectDisplayID) {
    if activeSpecialOnDisplay[displayID] == name {
        // CASE 1: Currently active on this display -> HIDE
        activeSpecialOnDisplay.removeValue(forKey: displayID)
        animateScratchpadOut(name: name, on: displayID)
        hideBackdropDimming(on: displayID)
        restoreFocusToUnderlyingWorkspace(on: displayID)
    } else if let remoteDisplayID = displayHostingSpecial(name) {
        // CASE 2: Active on another display -> MIGRATE to current display
        activeSpecialOnDisplay.removeValue(forKey: remoteDisplayID)
        hideBackdropDimming(on: remoteDisplayID)
        
        migrateWindows(of: name, from: remoteDisplayID, to: displayID)
        activeSpecialOnDisplay[displayID] = name
        showBackdropDimming(on: displayID)
        animateScratchpadIn(name: name, on: displayID)
        focusTopScratchpadWindow(name: name)
    } else {
        // CASE 3: Closed everywhere -> SHOW on current display
        activeSpecialOnDisplay[displayID] = name
        showBackdropDimming(on: displayID)
        animateScratchpadIn(name: name, on: displayID)
        focusTopScratchpadWindow(name: name)
    }
}
```

### 5.4 Display Migration Coordinate Transformation

When scratchpad windows are migrated between displays:
$$\Delta X = \text{TargetDisplay.origin.x} - \text{SourceDisplay.origin.x}$$
$$\Delta Y = \text{TargetDisplay.origin.y} - \text{SourceDisplay.origin.y}$$
$$X_{new} = X_{old} + \Delta X$$
$$Y_{new} = Y_{old} + \Delta Y$$

**Out-of-Bounds Detection & Centering:**
If the center point of the window $(X_{new} + W / 2, Y_{new} + H / 2)$ falls outside the target display's usable bounds:
$$X_{new} = \text{TargetDisplay.origin.x} + \frac{\text{TargetDisplay.width} - W}{2}$$
$$Y_{new} = \text{TargetDisplay.origin.y} + \frac{\text{TargetDisplay.height} - H}{2}$$

---

## 6. Window Animation Styles & Closest Monitor Edge Math

### 6.1 Mathematical Formulations

Let:
- $R_{goal} = [X_g, Y_g, W_g, H_g]$ be the resting window geometry.
- $R_{curr} = [X_c, Y_c, W_c, H_c]$ be the current window geometry.
- $M = [X_m, Y_m, W_m, H_m]$ be the monitor's usable bounding box.

#### 1. Popin (`.popin(minPercent: P)`)
$$W_{end} = \max(5.0, W_g \cdot P)$$
$$H_{end} = \max(5.0, H_g \cdot P)$$
$$X_{end} = X_g + \frac{W_g - W_{end}}{2}$$
$$Y_{end} = Y_g + \frac{H_g - H_{end}}{2}$$
- **Entrance:** $\text{from} = [X_{end}, Y_{end}, W_{end}, H_{end}]$, $\text{to} = R_{goal}$, $\alpha: 0.0 \to 1.0$
- **Exit:** $\text{from} = R_{curr}$, $\text{to} = [X_{end}, Y_{end}, W_{end}, H_{end}]$, $\alpha: \alpha_{curr} \to 0.0$

#### 2. Closest Monitor Edge Slide (`.slide(direction: .auto)`)
Window Midpoint:
$$X_{mid} = X_g + \frac{W_g}{2}, \quad Y_{mid} = Y_g + \frac{H_g}{2}$$
Orthogonal Distances to Monitor Edges:
$$D_{top} = Y_{mid} - Y_m$$
$$D_{right} = (X_m + W_m) - X_{mid}$$
$$D_{bottom} = (Y_m + H_m) - Y_{mid}$$
$$D_{left} = X_{mid} - X_m$$

Direction Resolution:
$$D_{min} = \min(D_{top}, D_{right}, D_{bottom}, D_{left})$$
$$\text{Direction} = \begin{cases}
\text{bottom} & \text{if } D_{min} = D_{bottom} \\
\text{left}   & \text{if } D_{min} = D_{left} \\
\text{right}  & \text{if } D_{min} = D_{right} \\
\text{top}    & \text{otherwise}
\end{cases}$$

Edge Offset Positions:
$$\text{Offset}(\text{bottom}) = [X_g, Y_m + H_m]$$
$$\text{Offset}(\text{top})    = [X_g, Y_m - H_g]$$
$$\text{Offset}(\text{left})   = [X_g - W_g, Y_g]$$
$$\text{Offset}(\text{right})  = [X_g + W_g, Y_g]$$

#### 3. Gnomed (`.gnomed`)
Collapsed Frame:
$$R_{gnome} = \left[X_g, Y_g + \frac{H_g}{2}, W_g, 0\right]$$
- **Entrance:** $\text{from} = R_{gnome}$, $\text{to} = R_{goal}$
- **Exit:** $\text{from} = R_{curr}$, $\text{to} = R_{gnome}$

---

## 7. Swift 6 Interface Contracts & Data Structures

Below are the formulated Swift 6 strict concurrency types for Milestone M3:

### 7.1 AnimationStyle.swift

```swift
import Foundation
import CoreGraphics

public enum SlideDirection: String, Sendable, Equatable, Codable {
    case top
    case bottom
    case left
    case right
    case auto
}

public enum AnimationStyle: Sendable, Equatable, Codable {
    case popin(minPercent: Double)
    case slide(direction: SlideDirection)
    case slideFade(direction: SlideDirection)
    case fade
    case gnomed

    public static let `default`: AnimationStyle = .popin(minPercent: 0.8)
}

public struct WindowAnimationGeometry: Sendable, Equatable {
    public let fromRect: CGRect
    public let toRect: CGRect
    public let fromAlpha: Float
    public let toAlpha: Float

    public init(fromRect: CGRect, toRect: CGRect, fromAlpha: Float, toAlpha: Float) {
        self.fromRect = fromRect
        self.toRect = toRect
        self.fromAlpha = fromAlpha
        self.toAlpha = toAlpha
    }

    public static func makeEntrance(
        goalRect: CGRect,
        displayBounds: CGRect,
        style: AnimationStyle
    ) -> WindowAnimationGeometry {
        switch style {
        case .popin(let minPercent):
            let p = max(0.05, min(1.0, minPercent))
            let endW = max(5.0, goalRect.width * p)
            let endH = max(5.0, goalRect.height * p)
            let endX = goalRect.origin.x + (goalRect.width - endW) / 2.0
            let endY = goalRect.origin.y + (goalRect.height - endH) / 2.0
            let from = CGRect(x: endX, y: endY, width: endW, height: endH)
            return WindowAnimationGeometry(fromRect: from, toRect: goalRect, fromAlpha: 0.0, toAlpha: 1.0)

        case .slide(let direction):
            let offset = calculateSlideOffset(goalRect: goalRect, displayBounds: displayBounds, direction: direction)
            let from = CGRect(origin: offset, size: goalRect.size)
            return WindowAnimationGeometry(fromRect: from, toRect: goalRect, fromAlpha: 1.0, toAlpha: 1.0)

        case .slideFade(let direction):
            let offset = calculateSlideOffset(goalRect: goalRect, displayBounds: displayBounds, direction: direction)
            let from = CGRect(origin: offset, size: goalRect.size)
            return WindowAnimationGeometry(fromRect: from, toRect: goalRect, fromAlpha: 0.0, toAlpha: 1.0)

        case .fade:
            return WindowAnimationGeometry(fromRect: goalRect, toRect: goalRect, fromAlpha: 0.0, toAlpha: 1.0)

        case .gnomed:
            let collapsed = CGRect(x: goalRect.origin.x, y: goalRect.origin.y + goalRect.height / 2.0, width: goalRect.width, height: 0.0)
            return WindowAnimationGeometry(fromRect: collapsed, toRect: goalRect, fromAlpha: 1.0, toAlpha: 1.0)
        }
    }

    public static func makeExit(
        currentRect: CGRect,
        displayBounds: CGRect,
        currentAlpha: Float = 1.0,
        style: AnimationStyle
    ) -> WindowAnimationGeometry {
        switch style {
        case .popin(let minPercent):
            let p = max(0.05, min(1.0, minPercent))
            let endW = max(5.0, currentRect.width * p)
            let endH = max(5.0, currentRect.height * p)
            let endX = currentRect.origin.x + (currentRect.width - endW) / 2.0
            let endY = currentRect.origin.y + (currentRect.height - endH) / 2.0
            let to = CGRect(x: endX, y: endY, width: endW, height: endH)
            return WindowAnimationGeometry(fromRect: currentRect, toRect: to, fromAlpha: currentAlpha, toAlpha: 0.0)

        case .slide(let direction), .slideFade(let direction):
            let offset = calculateSlideOffset(goalRect: currentRect, displayBounds: displayBounds, direction: direction)
            let to = CGRect(origin: offset, size: currentRect.size)
            let toAlpha: Float = (style == .slide(direction: direction)) ? currentAlpha : 0.0
            return WindowAnimationGeometry(fromRect: currentRect, toRect: to, fromAlpha: currentAlpha, toAlpha: toAlpha)

        case .fade:
            return WindowAnimationGeometry(fromRect: currentRect, toRect: currentRect, fromAlpha: currentAlpha, toAlpha: 0.0)

        case .gnomed:
            let collapsed = CGRect(x: currentRect.origin.x, y: currentRect.origin.y + currentRect.height / 2.0, width: currentRect.width, height: 0.0)
            return WindowAnimationGeometry(fromRect: currentRect, toRect: collapsed, fromAlpha: currentAlpha, toAlpha: 0.0)
        }
    }

    public static func calculateSlideOffset(
        goalRect: CGRect,
        displayBounds: CGRect,
        direction: SlideDirection
    ) -> CGPoint {
        let dir: SlideDirection
        if direction == .auto {
            let midX = goalRect.midX
            let midY = goalRect.midY
            let dTop = midY - displayBounds.minY
            let dRight = displayBounds.maxX - midX
            let dBottom = displayBounds.maxY - midY
            let dLeft = midX - displayBounds.minX

            let minDist = min(dTop, dRight, dBottom, dLeft)
            if minDist == dBottom {
                dir = .bottom
            } else if minDist == dLeft {
                dir = .left
            } else if minDist == dRight {
                dir = .right
            } else {
                dir = .top
            }
        } else {
            dir = direction
        }

        switch dir {
        case .bottom:
            return CGPoint(x: goalRect.origin.x, y: displayBounds.maxY)
        case .top:
            return CGPoint(x: goalRect.origin.x, y: displayBounds.minY - goalRect.height)
        case .left:
            return CGPoint(x: goalRect.origin.x - goalRect.width, y: goalRect.origin.y)
        case .right:
            return CGPoint(x: goalRect.origin.x + goalRect.width, y: goalRect.origin.y)
        case .auto:
            return CGPoint(x: goalRect.origin.x, y: displayBounds.maxY)
        }
    }
}
```

### 7.2 WindowRuleV2.swift

```swift
import Foundation
import CoreGraphics

public struct BorderColors: Sendable, Equatable, Codable {
    public var active: UInt32
    public var inactive: UInt32?

    public init(active: UInt32, inactive: UInt32? = nil) {
        self.active = active
        self.inactive = inactive
    }
}

public struct WindowRuleCriteria: Sendable, Equatable, Codable {
    public var appID: String?
    public var appName: String?
    public var title: String?
    public var initialTitle: String?
    public var isFloating: Bool?
    public var isFullscreen: Bool?
    public var workspace: String?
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
}

public struct WindowRuleV2: Sendable, Equatable, Identifiable {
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
}
```

### 7.3 SpecialWorkspaceManager.swift

```swift
import Foundation
import CoreGraphics

public struct SpecialWorkspaceTransition: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        case open(name: String, windowIDs: [WindowID], displayID: CGDirectDisplayID)
        case close(name: String, windowIDs: [WindowID], displayID: CGDirectDisplayID)
        case migrate(name: String, windowIDs: [WindowID], from: CGDirectDisplayID, to: CGDirectDisplayID)
        case noOp
    }

    public let action: Action
    public let windowToFocus: WindowID?
}

public final class SpecialWorkspaceManager: @unchecked Sendable {
    private let lock = NSLock()
    private var activeSpecialOnDisplay: [CGDirectDisplayID: String] = [:]
    private var specialWindows: [String: Set<WindowID>] = [:]
    private var windowLastFocused: [String: WindowID] = [:]
    private var previousFocusedNormalWindow: [CGDirectDisplayID: WindowID] = [:]

    public init() {}

    public func activeSpecialWorkspace(for displayID: CGDirectDisplayID) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return activeSpecialOnDisplay[displayID]
    }

    public func isWindowInSpecialWorkspace(_ wid: WindowID) -> String? {
        lock.lock()
        defer { lock.unlock() }
        for (name, set) in specialWindows where set.contains(wid) {
            return name
        }
        return nil
    }

    public func toggleSpecialWorkspace(
        name: String,
        on displayID: CGDirectDisplayID,
        currentlyFocused: WindowID?
    ) -> SpecialWorkspaceTransition {
        lock.lock()
        defer { lock.unlock() }

        let normalizedName = name.starts_with_special ? name : "special:\(name)"

        if activeSpecialOnDisplay[displayID] == normalizedName {
            // Close on current display
            activeSpecialOnDisplay.removeValue(forKey: displayID)
            let wids = Array(specialWindows[normalizedName] ?? [])
            let restoreFocus = previousFocusedNormalWindow[displayID]
            return SpecialWorkspaceTransition(
                action: .close(name: normalizedName, windowIDs: wids, displayID: displayID),
                windowToFocus: restoreFocus
            )
        }

        // Check if open on another display
        for (remoteDisplay, openName) in activeSpecialOnDisplay where openName == normalizedName {
            activeSpecialOnDisplay.removeValue(forKey: remoteDisplay)
            activeSpecialOnDisplay[displayID] = normalizedName
            if let focused = currentlyFocused {
                previousFocusedNormalWindow[displayID] = focused
            }
            let wids = Array(specialWindows[normalizedName] ?? [])
            let targetFocus = windowLastFocused[normalizedName] ?? wids.first
            return SpecialWorkspaceTransition(
                action: .migrate(name: normalizedName, windowIDs: wids, from: remoteDisplay, to: displayID),
                windowToFocus: targetFocus
            )
        }

        // Open on current display
        activeSpecialOnDisplay[displayID] = normalizedName
        if let focused = currentlyFocused {
            previousFocusedNormalWindow[displayID] = focused
        }
        let wids = Array(specialWindows[normalizedName] ?? [])
        let targetFocus = windowLastFocused[normalizedName] ?? wids.first
        return SpecialWorkspaceTransition(
            action: .open(name: normalizedName, windowIDs: wids, displayID: displayID),
            windowToFocus: targetFocus
        )
    }

    public func addWindow(_ wid: WindowID, toSpecial name: String) {
        lock.lock()
        defer { lock.unlock() }
        let normalized = name.starts_with_special ? name : "special:\(name)"
        specialWindows[normalized, default: []].insert(wid)
        windowLastFocused[normalized] = wid
    }

    public func removeWindow(_ wid: WindowID) -> (specialName: String, shouldClose: Bool)? {
        lock.lock()
        defer { lock.unlock() }
        for (name, var set) in specialWindows where set.contains(wid) {
            set.remove(wid)
            specialWindows[name] = set
            if windowLastFocused[name] == wid {
                windowLastFocused[name] = set.first
            }
            let shouldClose = set.isEmpty
            if shouldClose {
                for (d, openName) in activeSpecialOnDisplay where openName == name {
                    activeSpecialOnDisplay.removeValue(forKey: d)
                }
            }
            return (name, shouldClose)
        }
        return nil
    }
}

private extension String {
    var starts_with_special: Bool {
        starts(with: "special:")
    }
}
```

---

## 8. TOML Configuration Syntax Specification

In `OmniConfig.swift`, configuration support is added via:
1. `[[rules.v2]]` table arrays:
```toml
[[rules.v2]]
class = "^com\\.apple\\.Terminal$"
floating = true
size = "800 600"
center = true
animation = "popin 80%"

[[rules.v2]]
class = "^kitty$"
workspace = "special:scratch"
```

2. `windowrulev2` string arrays:
```toml
windowrulev2 = [
    "float, class:^(kitty)$, title:^(scratchpad)$",
    "size 800 600, center, class:^(com\\.apple\\.Terminal)$",
    "workspace special:magic, class:^(Slack)$",
    "noborder, opacity 0.95, class:^(Google-chrome)$"
]
```

3. `[niri]` configuration section:
```toml
[niri]
column_width = "1/2"
center_focused_column = "on-overflow"
tab_bar_height = 28
```

---

## 9. Next Steps for Implementation

The discovered specifications provide a blueprint for Milestone M3:
1. Create `Sources/OmniCore/AnimationStyle.swift` implementing `AnimationStyle` and `WindowAnimationGeometry`.
2. Create `Sources/OmniCore/WindowRuleV2.swift` and `Sources/OmniCore/WindowRuleV2Engine.swift` implementing criteria regex caching, grammar parser, and evaluation against window states.
3. Create `Sources/OmniCore/SpecialWorkspaceManager.swift` implementing scratchpad isolation, multi-monitor display migration, focus restoration, and autoclose on empty.
4. Update `LiveWindowManager.swift` to wire `WindowRuleV2Engine`, `SpecialWorkspaceManager`, and unmapping `dyingWindows` exit physics pipeline.
5. Update `OmniConfig.swift` to serialize and parse `[[rules.v2]]` and `windowrulev2 = [...]`.

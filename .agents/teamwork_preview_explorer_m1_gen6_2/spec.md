# Specification: HardwareBorderManager & Dwindle WindowInset Architecture

**Author**: `teamwork_preview_explorer_m1_gen6_2`  
**Milestone**: M1 (Gen 6) Phase 1 Design  
**Date**: 2026-09-19  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Target Files**:
1. `Sources/OmniUI/HardwareBorderManager.swift`
2. `Sources/OmniCore/DwindleSettings.swift` (New file)
3. `Sources/OmniCore/DwindleTree.swift`
4. `Sources/OmniCore/DwindleLayoutEngine.swift`
5. `Sources/OmniUI/HardwareBorderView.swift` (Integration context)
6. `Sources/omniblackd/main.swift` (Daemon wiring)

---

## 1. Executive Summary & Design Goals

This specification designs two critical, coupled subsystems of the OmniBlack Gen 6 Hugging Border architecture:
1. **Dynamic Backing Scale, Animation, and Focus Lifecycle in `HardwareBorderManager`**:
   - Computes backing scale factor dynamically from the `NSScreen` containing the center of the target window frame.
   - Eliminates snap rendering by performing smooth color and opacity transitions via explicit `CABasicAnimation` on `rimLayer.rimColor` and `rimLayer.rimOpacity`.
   - Purges the legacy public `CGWindowListCopyWindowInfo` polling loop and `NSWorkspace.didActivateApplicationNotification` observer entirely.
   - Drives border attachment, movement, and detachment exclusively from `LiveWindowManager.onFocusChanged`.
   - Suppresses border presentation (`orderOut`) during native macOS fullscreen (`kCGSSpaceFullscreen`, `type == 2`) and layout fullscreen (`DwindleNode.isFullscreen`).
2. **Tile Inset Reservation in `DwindleSettings`, `DwindleTree`, and `DwindleLayoutEngine`**:
   - Introduces `windowInset: CGFloat` (default `0.0`) in `DwindleSettings`, fed by `BorderGeometry.clearance(width:scale:)`.
   - Insets leaf rects during `solve()` by `windowInset`, reserving exact physical clearance so borders never clip against adjacent windows or screen boundaries.
   - Exempts fullscreen toggled windows from `windowInset`, giving them complete un-inset display coverage.

---

## 2. Component 1: `HardwareBorderManager` Design

### 2.1 Backing Scale Factor Calculation from Screen Center

#### 2.1.1 Problem & Mathematical Formulation
Windows in macOS can span multiple monitors with differing DPI (e.g. 2x Retina built-in display and 1x standard external monitor). A fixed scale factor leads to subpixel blurring or incorrect physical clearance calculations:
$$\text{clearance}(w, s) = \frac{\lceil w \cdot s \rceil}{s}$$

To accurately determine the backing scale $s$, the manager must locate the display hosting the geometric center $C$ of the window frame:
$$C = \left( x + \frac{\text{width}}{2}, \, y + \frac{\text{height}}{2} \right)$$

#### 2.1.2 Coordinate System Alignment
In `HardwareBorderManager`:
- CoreGraphics window bounds ($cgBounds$) have origin $(0, 0)$ at the top-left of the primary display.
- Cocoa screen frames (`NSScreen.frame`) have origin $(0, 0)$ at the bottom-left of the primary display.
- Conversion is performed via `HardwareBorderManager.cgToCocoa(cgBounds:)`.

#### 2.1.3 Algorithm & Implementation
```swift
/// Calculates the backing scale factor from the NSScreen containing the center of the window frame.
/// - Parameter frame: Window frame in Cocoa screen coordinates.
/// - Returns: Backing scale factor (e.g. 2.0 or 1.0), falling back to main screen or 2.0.
public static func backingScale(for frame: CGRect) -> CGFloat {
    guard !frame.isNull && !frame.isInfinite && !frame.isEmpty else {
        return NSScreen.main?.backingScaleFactor ?? 2.0
    }

    let center = CGPoint(x: frame.midX, y: frame.midY)

    // 1. Primary test: exact point containment in Cocoa screen space
    if let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
        return screen.backingScaleFactor
    }

    // 2. Secondary test: screen with maximum intersection area (for partially offscreen windows)
    var bestScreen: NSScreen?
    var maxIntersectionArea: CGFloat = 0
    for screen in NSScreen.screens {
        let intersection = screen.frame.intersection(frame)
        let area = intersection.width * intersection.height
        if area > maxIntersectionArea {
            maxIntersectionArea = area
            bestScreen = screen
        }
    }
    if let screen = bestScreen {
        return screen.backingScaleFactor
    }

    // 3. Fallback to main display or 2.0
    return NSScreen.main?.backingScaleFactor ?? NSScreen.screens.first?.backingScaleFactor ?? 2.0
}

/// Convenience to calculate backing scale factor from CoreGraphics screen bounds.
public static func backingScale(forCGBounds cgBounds: CGRect) -> CGFloat {
    let cocoaFrame = cgToCocoa(cgBounds: cgBounds)
    return backingScale(for: cocoaFrame)
}
```

---

### 2.2 Color Fade via `CABasicAnimation` on `rimLayer.rimColor`

#### 2.2.1 CoreAnimation Action Limitation
The private SkyLight `CALayer.rimColor` and `CALayer.rimOpacity` properties do not define default actions in CoreAnimation's style dictionary (`action(forKey: "rimColor")` returns `NSNull`). Setting `layer.rimColor = targetColor` inside a standard `CATransaction` snaps instantly instead of animating.

To achieve smooth color transitions during focus shifts or theme reloads, OmniBlack must inject an explicit `CABasicAnimation` targeting the layer's presentation tree.

#### 2.2.2 Presentation Layer Sampling & Animation Definition
Inside `HardwareBorderView.applyStyles(animated:)`:
```swift
let animationDuration: CFTimeInterval = 0.15
let timingFunction = CAMediaTimingFunction(name: .easeOut)

if omniwm_layer_border_available() {
    let targetRimLayer = rimLayer // Dedicated sublayer

    if animated {
        // Sample current visual state from presentation layer or model layer
        let currentColor = (targetRimLayer.presentation()?.value(forKey: "rimColor") as? CGColor)
            ?? targetRimLayer.rimColor
            ?? focusedColor

        let colorAnim = CABasicAnimation(keyPath: "rimColor")
        colorAnim.fromValue = currentColor
        colorAnim.toValue = targetColor
        colorAnim.duration = animationDuration
        colorAnim.timingFunction = timingFunction
        colorAnim.fillMode = .forwards
        targetRimLayer.add(colorAnim, forKey: "rimColor")

        let currentOpacity = (targetRimLayer.presentation()?.value(forKey: "rimOpacity") as? Float)
            ?? targetRimLayer.rimOpacity

        let opacityAnim = CABasicAnimation(keyPath: "rimOpacity")
        opacityAnim.fromValue = currentOpacity
        opacityAnim.toValue = targetOpacity
        opacityAnim.duration = animationDuration
        opacityAnim.timingFunction = timingFunction
        opacityAnim.fillMode = .forwards
        targetRimLayer.add(opacityAnim, forKey: "rimOpacity")
    } else {
        targetRimLayer.removeAnimation(forKey: "rimColor")
        targetRimLayer.removeAnimation(forKey: "rimOpacity")
    }

    targetRimLayer.rimColor = targetColor
    targetRimLayer.rimWidth = Double(rimWidth)
    targetRimLayer.rimOpacity = targetOpacity
    targetRimLayer.cornerRadii = CACornerRadii(
        topLeft: CGSize(width: cornerRadius, height: cornerRadius),
        topRight: CGSize(width: cornerRadius, height: cornerRadius),
        bottomRight: CGSize(width: cornerRadius, height: cornerRadius),
        bottomLeft: CGSize(width: cornerRadius, height: cornerRadius)
    )
} else {
    // Non-hardware fallback to standard CALayer border properties
    let targetRimLayer = rimLayer
    if animated {
        let currentBorderColor = targetRimLayer.presentation()?.borderColor ?? targetRimLayer.borderColor
        let borderAnim = CABasicAnimation(keyPath: "borderColor")
        borderAnim.fromValue = currentBorderColor
        borderAnim.toValue = targetColor
        borderAnim.duration = animationDuration
        borderAnim.timingFunction = timingFunction
        targetRimLayer.add(borderAnim, forKey: "borderColor")

        let currentOpacity = targetRimLayer.presentation()?.opacity ?? targetRimLayer.opacity
        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = currentOpacity
        opacityAnim.toValue = targetOpacity
        opacityAnim.duration = animationDuration
        opacityAnim.timingFunction = timingFunction
        targetRimLayer.add(opacityAnim, forKey: "opacity")
    } else {
        targetRimLayer.removeAnimation(forKey: "borderColor")
        targetRimLayer.removeAnimation(forKey: "opacity")
    }

    targetRimLayer.cornerRadius = cornerRadius
    targetRimLayer.borderColor = targetColor
    targetRimLayer.borderWidth = rimWidth
    targetRimLayer.opacity = targetOpacity
}
```

#### 2.2.3 Manager Level Control
In `HardwareBorderManager`:
```swift
/// Triggers a smooth color fade transition on the active border.
public func animateColorFade(duration: CFTimeInterval = 0.15) {
    activeBorderWindow?.borderView.applyStyles(animated: true)
}

public func setFocusedColor(_ color: CGColor, animated: Bool = true) {
    self.focusedColor = color
    activeBorderWindow?.borderView.focusedColor = color
    if animated {
        activeBorderWindow?.borderView.applyStyles(animated: true)
    }
}

public func setUnfocusedColor(_ color: CGColor, animated: Bool = true) {
    self.unfocusedColor = color
    activeBorderWindow?.borderView.unfocusedColor = color
    if animated {
        activeBorderWindow?.borderView.applyStyles(animated: true)
    }
}
```

---

### 2.3 Elimination of `CGWindowListCopyWindowInfo` Polling Loop

#### 2.3.1 Reasons for Elimination
1. **Performance Overhead**: `CGWindowListCopyWindowInfo` performs a synchronous WindowServer IPC dictionary snapshot across every window in the display server. Under 120Hz display link and high window counts, polling causes CPU spikes and IPC congestion.
2. **Hierarchy Rule Violation**: `AGENTS.md` explicitly designates public CoreGraphics window list APIs as Level 3 (Last Resort — Fully Avoid).
3. **Flakiness**: Relying on `NSWorkspace.didActivateApplicationNotification` followed by dictionary guessing (`kCGWindowOwnerPID`, `kCGWindowLayer == 0`) is prone to missing transient focus shifts, non-activating panels, and tabbed window selections.

#### 2.3.2 Changes in `HardwareBorderManager.swift`
1. Remove `private var appActivateObserver: NSObjectProtocol?`.
2. Remove `private func handleAppActivated(targetPID: pid_t?)`.
3. Eliminate all references to `CGWindowListCopyWindowInfo`.
4. Adapt `startTrackingFocus()` and `stopTrackingFocus()` to no-ops or simple state flags:
```swift
public func startTrackingFocus() {
    isTrackingFocus = true
}

public func stopTrackingFocus() {
    isTrackingFocus = false
}
```

---

### 2.4 Driving Border Exclusively from `LiveWindowManager.onFocusChanged`

#### 2.4.1 Architecture & Flow
The entire border lifecycle is driven reactively by `LiveWindowManager`:

```
WindowServer Event (SLS Notification / AX Focus / User Hotkey / IPC Command)
                          │
                          ▼
            LiveWindowManager.handleWindowFocused
            LiveWindowManager.handleWindowCreated
            LiveWindowManager.handleSelectTab
                          │
                          ▼
            LiveWindowManager.onFocusChanged
                 (wid, appName, title)
                          │
                          ▼
           HardwareBorderManager.focusWindow
          (wid, frame, isFullscreen, animated)
```

#### 2.4.2 First-Class Manager Binding
In `HardwareBorderManager.swift`:
```swift
/// Binds the border manager exclusively to a LiveWindowManager instance,
/// synchronizing border focus and fullscreen state automatically.
public func bind(to windowManager: LiveWindowManager) {
    windowManager.onFocusChanged = { [weak self] wid, appName, title in
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            if wid != 0 {
                let isFull = windowManager.isWindowFullscreen(wid)
                let isNative = windowManager.isWindowNativeFullscreen(wid)
                self.focusWindow(
                    id: wid,
                    isFullscreen: isFull || isNative,
                    animated: true
                )
            } else {
                self.unfocusActiveWindow()
            }
            self.onFocusChanged?(wid, appName, title)
        }
    }
}
```

In `Sources/omniblackd/main.swift`:
```swift
wm.onFocusChanged = { wid, appName, title in
    Task { @MainActor in
        if let bm = borderManager {
            if wid != 0 {
                let isFull = wm.isWindowFullscreen(wid)
                let isNative = wm.isWindowNativeFullscreen(wid)
                bm.focusWindow(id: wid, isFullscreen: isFull || isNative, animated: true)
            } else {
                bm.unfocusActiveWindow()
            }
        }
        statusBarWindow?.updateFocusedWindow(title: title, appName: appName)
    }
}
```

---

### 2.5 Native Fullscreen & Layout Fullscreen (`isFullscreen`) Suppression

#### 2.5.1 The Invariant
When an application window is in fullscreen mode (either native macOS fullscreen space or layout fullscreen zoom), drawing an outer rim border is undesirable because:
1. The window occupies the entire physical display ($0, 0, W, H$).
2. An outer rim border expands by `clearance`, placing the border outside screen bounds and causing clipping or obscuring system menu bars.
3. Fullscreen implies focused immersion without tiling chrome.

**Requirement**: When fullscreen is active, `activeBorderWindow` must be ordered out (`orderOut(nil)`). When fullscreen is exited, the border must immediately reappear.

#### 2.5.2 Detection Mechanisms
1. **Layout Fullscreen (`DwindleNode.isFullscreen`)**:
   Exposed via `LiveWindowManager.isWindowFullscreen(wid)`:
   ```swift
   public func isWindowFullscreen(_ wid: WindowID) -> Bool {
       lock.lock()
       defer { lock.unlock() }
       guard let managed = trackedWindows[wid] else { return false }
       let tree = engine.tree(for: managed.workspaceID)
       return tree.root?.findNode(for: wid)?.isFullscreen ?? false
   }
   ```
2. **Native macOS Fullscreen Space (`SpaceType.fullscreen` / `kCGSSpaceFullscreen`)**:
   Exposed via `LiveWindowManager.isWindowNativeFullscreen(wid)` and queryable in `HardwareBorderManager`:
   ```swift
   /// Checks if the connection's active space is a native fullscreen space (type == 2).
   public static func isCurrentSpaceFullscreen(connectionID: Int32) -> Bool {
       guard connectionID > 0 else { return false }
       if let unmanagedSpaces = OmniBridge_CopyManagedDisplaySpaces(connectionID) {
           let cfSpaces = unmanagedSpaces.takeRetainedValue()
           if let displayDicts = cfSpaces as? [[String: Any]] {
               for disp in displayDicts {
                   if let currentDict = disp["Current Space"] as? [String: Any],
                      let sid = SpaceManager.extractSpaceID(from: currentDict["id64"]),
                      let spaces = disp["Spaces"] as? [[String: Any]] {
                       for s in spaces {
                           if let sID = SpaceManager.extractSpaceID(from: s["id64"]), sID == sid {
                               let rawType = (s["type"] as? NSNumber)?.intValue ?? (s["type"] as? Int) ?? 0
                               if rawType == SpaceType.fullscreen.rawValue {
                                   return true
                               }
                           }
                       }
                   }
               }
           }
       }
       return false
   }
   ```

#### 2.5.3 State Management in `HardwareBorderManager`
```swift
public private(set) var isCurrentlyFullscreen: Bool = false

public func focusWindow(
    id: UInt32?,
    frame: CGRect? = nil,
    isFullscreen: Bool = false,
    animated: Bool = true
) {
    guard isEnabled, let wid = id, wid > 0 else {
        unfocusActiveWindow()
        return
    }

    let isNative = Self.isCurrentSpaceFullscreen(connectionID: connectionID)
    let shouldHide = isFullscreen || isNative
    self.isCurrentlyFullscreen = shouldHide
    self.currentlyFocusedWindowID = wid

    if shouldHide {
        activeBorderWindow?.orderOut(nil)
        return
    }

    let targetFrame: CGRect
    if let explicitFrame = frame, explicitFrame.width > 0, explicitFrame.height > 0 {
        targetFrame = explicitFrame
    } else {
        var cgBounds = CGRect.zero
        let err = OmniBridge_GetWindowBounds(connectionID, wid, &cgBounds)
        guard err == .success, cgBounds.width > 0, cgBounds.height > 0 else {
            unfocusActiveWindow()
            return
        }
        targetFrame = Self.cgToCocoa(cgBounds: cgBounds)
    }

    let scale = Self.backingScale(for: targetFrame)

    let border: HardwareBorderWindow
    if let existing = activeBorderWindow {
        border = existing
    } else {
        let newBorder = HardwareBorderWindow(
            frame: targetFrame,
            connectionID: connectionID,
            cornerRadius: cornerRadius,
            rimWidth: rimWidth,
            focusedColor: focusedColor,
            unfocusedColor: unfocusedColor
        )
        self.activeBorderWindow = newBorder
        border = newBorder
    }

    if border.targetWindowID == wid && border.isAttached {
        border.updateFrame(targetFrame, backingScale: scale, animated: animated)
        border.setFocusState(.focused, animated: animated)
    } else {
        border.attach(to: wid, frame: targetFrame, backingScale: scale, focusState: .focused, animated: animated)
    }
}

public func setFullscreen(id: UInt32, isFullscreen: Bool) {
    guard currentlyFocusedWindowID == id else { return }
    self.isCurrentlyFullscreen = isFullscreen
    if isFullscreen {
        activeBorderWindow?.orderOut(nil)
    } else {
        refreshFocusedWindowFrame()
    }
}
```

---

## 3. Component 2: `DwindleSettings`, `DwindleTree` & `DwindleLayoutEngine` Design

### 3.1 `DwindleSettings.swift` Architecture

Extract `GapInsets`, `SingleWindowMode`, and `DwindleSettings` from `DwindleTree.swift` into a dedicated file `Sources/OmniCore/DwindleSettings.swift`.

#### Full Definition
```swift
import Foundation
import CoreGraphics

// MARK: - GapInsets

/// Insets defining display edge padding (outer gaps).
public struct GapInsets: Sendable, Equatable, Codable {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat

    public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    public init(all: CGFloat) {
        self.top = all
        self.left = all
        self.bottom = all
        self.right = all
    }

    public static let zero = GapInsets(all: 0)
}

// MARK: - SingleWindowMode

/// Layout mode when only a single window occupies a workspace.
public enum SingleWindowMode: String, Sendable, Hashable, Equatable, Codable, CaseIterable {
    /// Window covers the entire tiling area without outer gaps.
    case fullscreen
    /// Window respects outer gaps like normal tiled windows.
    case tiled
    /// Window maintains an aspect-fit rectangle centered in the tiling area.
    case fit
}

// MARK: - DwindleSettings

/// Configuration knobs controlling BSP / Dwindle splitting, spacing, and border clearance.
public struct DwindleSettings: Sendable, Equatable, Codable {
    /// Default ratio for new splits (1.0 = equal 50/50 split).
    public var defaultSplitRatio: CGFloat
    /// Aspect ratio multiplier when deciding split orientation (width >= height * multiplier -> horizontal).
    public var splitWidthMultiplier: CGFloat
    /// Automatically select split orientation based on node aspect ratio.
    public var smartSplit: Bool
    /// Distance in points between adjacent tiled windows.
    public var innerGap: CGFloat
    /// Outer edge padding between tiled windows and display edges.
    public var outerGaps: GapInsets
    /// Behavior when only a single window is tiled on the display.
    public var singleWindowMode: SingleWindowMode
    /// Minimum allowed dimensions for a leaf tile.
    public var minWindowSize: CGSize
    /// Extra clearance inset in points reserved around window leaf rects for borders.
    /// Typically set to BorderGeometry.clearance(width:scale:).
    public var windowInset: CGFloat

    /// Convenience accessor for uniform outer gap.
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
        singleWindowMode: SingleWindowMode = .fullscreen,
        minWindowSize: CGSize = CGSize(width: 50, height: 50),
        windowInset: CGFloat = 0.0
    ) {
        self.defaultSplitRatio = defaultSplitRatio
        self.splitWidthMultiplier = splitWidthMultiplier
        self.smartSplit = smartSplit
        self.innerGap = innerGap
        self.outerGaps = GapInsets(all: outerGap)
        self.singleWindowMode = singleWindowMode
        self.minWindowSize = minWindowSize
        self.windowInset = windowInset
    }

    public init(
        defaultSplitRatio: CGFloat = 1.0,
        splitWidthMultiplier: CGFloat = 1.0,
        smartSplit: Bool = true,
        innerGap: CGFloat = 8.0,
        outerGaps: GapInsets,
        singleWindowMode: SingleWindowMode = .fullscreen,
        minWindowSize: CGSize = CGSize(width: 50, height: 50),
        windowInset: CGFloat = 0.0
    ) {
        self.defaultSplitRatio = defaultSplitRatio
        self.splitWidthMultiplier = splitWidthMultiplier
        self.smartSplit = smartSplit
        self.innerGap = innerGap
        self.outerGaps = outerGaps
        self.singleWindowMode = singleWindowMode
        self.minWindowSize = minWindowSize
        self.windowInset = windowInset
    }

    private enum CodingKeys: String, CodingKey {
        case defaultSplitRatio, splitWidthMultiplier, smartSplit, innerGap, outerGaps, singleWindowMode, minWindowSize, windowInset
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.defaultSplitRatio = try container.decodeIfPresent(CGFloat.self, forKey: .defaultSplitRatio) ?? 1.0
        self.splitWidthMultiplier = try container.decodeIfPresent(CGFloat.self, forKey: .splitWidthMultiplier) ?? 1.0
        self.smartSplit = try container.decodeIfPresent(Bool.self, forKey: .smartSplit) ?? true
        self.innerGap = try container.decodeIfPresent(CGFloat.self, forKey: .innerGap) ?? 8.0
        self.outerGaps = try container.decodeIfPresent(GapInsets.self, forKey: .outerGaps) ?? GapInsets(all: 8.0)
        self.singleWindowMode = try container.decodeIfPresent(SingleWindowMode.self, forKey: .singleWindowMode) ?? .fullscreen
        self.minWindowSize = try container.decodeIfPresent(CGSize.self, forKey: .minWindowSize) ?? CGSize(width: 50, height: 50)
        self.windowInset = try container.decodeIfPresent(CGFloat.self, forKey: .windowInset) ?? 0.0
    }

    /// Snappy default settings matching Hyprland dwindle defaults.
    public static let `default` = DwindleSettings()
}
```

---

### 3.2 Leaf Rect Inset Reservation in `DwindleTree.solve()`

#### 3.2.1 Why Only Leaves are Inset
The BSP tree recursive partitioning recursively divides space according to container aspect ratios and `innerGap`. If `windowInset` were applied to internal container nodes, the inset would compound exponentially at every level of the tree hierarchy, destroying proportional split ratios. 

Therefore, tree partitioning operates entirely on partitioning rectangles, and `windowInset` is applied **only** when determining the solved frame for leaf nodes (`node.isLeaf`).

#### 3.2.2 Single Window Handling in `solveInternal`
```swift
// Single window handling
if leaves.count == 1, let leaf = leaves.first {
    var singleRect: CGRect
    if leaf.isFullscreen {
        // Toggled fullscreen: exact tilingArea, NO windowInset, NO outerGaps
        singleRect = tilingArea
    } else {
        switch settings.singleWindowMode {
        case .fullscreen:
            singleRect = tilingArea
        case .tiled:
            singleRect = insetRect(tilingArea, by: settings.outerGaps)
        case .fit:
            let inset = insetRect(tilingArea, by: settings.outerGaps)
            let side = min(inset.width, inset.height)
            singleRect = CGRect(
                x: inset.midX - side / 2,
                y: inset.midY - side / 2,
                width: side,
                height: side
            )
        }
        // Apply windowInset to reserve border clearance for non-toggled single windows
        if settings.windowInset > 0 {
            singleRect = singleRect.insetBy(dx: settings.windowInset, dy: settings.windowInset)
            singleRect.size.width = max(1, singleRect.size.width)
            singleRect.size.height = max(1, singleRect.size.height)
        }
    }

    // Pseudo-tile constraints apply after insetting
    if leaf.isPseudo, let naturalBounds = leaf.windowInfo?.bounds, naturalBounds.size.width > 0 && naturalBounds.size.height > 0 {
        let pWidth = max(1, min(singleRect.width, naturalBounds.width))
        let pHeight = max(1, min(singleRect.height, naturalBounds.height))
        singleRect = CGRect(
            x: singleRect.midX - pWidth / 2,
            y: singleRect.midY - pHeight / 2,
            width: pWidth,
            height: pHeight
        )
    }

    leaf.rect = singleRect
    var singleOut: [WindowID: CGRect] = [:]
    if !leaf.tabbedWindows.isEmpty {
        for tw in leaf.tabbedWindows {
            singleOut[tw.id] = singleRect
        }
    } else if let wid = leaf.windowID {
        singleOut[wid] = singleRect
    }
    return singleOut
}
```

#### 3.2.3 Multi-Window Layout in `solveIterative`
```swift
if node.isLeaf {
    var targetRect = availableRect

    // Inset leaf rect by windowInset, EXCEPT for fullscreen toggled windows
    if !node.isFullscreen && settings.windowInset > 0 {
        let inset = settings.windowInset
        targetRect = targetRect.insetBy(dx: inset, dy: inset)
        targetRect.size.width = max(1, targetRect.size.width)
        targetRect.size.height = max(1, targetRect.size.height)
    }

    if node.isPseudo, let naturalBounds = node.windowInfo?.bounds, naturalBounds.size.width > 0 && naturalBounds.size.height > 0 {
        let pWidth = max(1, min(targetRect.width, naturalBounds.width))
        let pHeight = max(1, min(targetRect.height, naturalBounds.height))
        targetRect = CGRect(
            x: targetRect.midX - pWidth / 2,
            y: targetRect.midY - pHeight / 2,
            width: pWidth,
            height: pHeight
        )
    }
    targetRect.size.width = max(1, targetRect.size.width)
    targetRect.size.height = max(1, targetRect.size.height)
    node.rect = targetRect

    if !node.tabbedWindows.isEmpty {
        for tw in node.tabbedWindows {
            output[tw.id] = targetRect
        }
    } else if let wid = node.windowID {
        output[wid] = targetRect
    }
    continue
}
```

#### 3.2.4 Post-Solve Fullscreen Leaf Override
```swift
// If a window is fullscreen, override its output frame to full tilingArea,
// preserving background windows' solved tiled rects.
if let fullscreenLeaf = leaves.first(where: { $0.isFullscreen }) {
    fullscreenLeaf.rect = tilingArea
    if !fullscreenLeaf.tabbedWindows.isEmpty {
        for tw in fullscreenLeaf.tabbedWindows {
            output[tw.id] = tilingArea
        }
    } else if let wid = fullscreenLeaf.windowID {
        output[wid] = tilingArea
    }
}
```

---

### 3.3 `DwindleLayoutEngine` Integration

In `Sources/OmniCore/DwindleLayoutEngine.swift`:
```swift
/// Sets the windowInset across all workspace trees.
public func setWindowInset(_ inset: CGFloat) {
    lock.lock()
    settings.windowInset = max(0, inset)
    for tree in workspaceTrees.values {
        tree.settings.windowInset = settings.windowInset
    }
    lock.unlock()
}

/// Convenience to update windowInset using BorderGeometry clearance.
public func setWindowInset(rimWidth: CGFloat, backingScale: CGFloat) {
    let clearance = BorderGeometry.clearance(width: rimWidth, scale: backingScale)
    setWindowInset(clearance)
}
```

---

## 4. End-to-End System Geometry Verification

### 4.1 Border Outset vs Window Inset Equilibrium
Let:
- Border thickness: $w = 2.5\text{ pt}$
- Backing scale factor: $s = 2.0\text{ (Retina)}$
- Inner gap: $g = 8.0\text{ pt}$
- Outer gap: $G = 8.0\text{ pt}$

1. Clearance calculation:
   $$c = \frac{\lceil 2.5 \cdot 2.0 \rceil}{2.0} = \frac{5.0}{2.0} = 2.5\text{ pt}$$
2. Layout engine setting:
   $$\text{windowInset} = c = 2.5\text{ pt}$$
3. Leaf window solving:
   Each leaf rect is inset by $c = 2.5\text{ pt}$ on each side.
4. Physical separation between adjacent window edges:
   $$\Delta x = g + 2c = 8.0 + 5.0 = 13.0\text{ pt}$$
5. Hardware border expansion:
   The hardware border view's surface frame expands outward by $c = 2.5\text{ pt}$ on all sides.
   $$\text{surfaceFrame} = \text{windowFrame.insetBy}(dx: -2.5, dy: -2.5)$$
6. Physical separation between adjacent outer border rims:
   $$\Delta \text{border} = \Delta x - 2c = 13.0 - 5.0 = 8.0\text{ pt} = g$$
7. Display edge clearance:
   At outer edges, the window is placed at $x = G + c = 10.5\text{ pt}$.
   The border expands to $x = (G + c) - c = G = 8.0\text{ pt}$.
   If $G = 0$, the border outer edge sits exactly at $x = 0.0$, achieving zero border clipping without protruding offscreen!

---

## 5. Verification & Test Plan

### 5.1 New Test Suite: `DwindleWindowInsetTests` (`Tests/OmniCoreTests/DwindleWindowInsetTests.swift`)
1. **`testLeafRectsInsetByWindowInset`**:
   - Create 2-window horizontal split in $1920 \times 1080$ area with `innerGap = 10`, `outerGaps = 0`, and `windowInset = 3.0`.
   - Verify:
     Window 1 solved rect width is $(\frac{1920 - 10}{2}) - (2 \times 3.0) = 955 - 6 = 949$.
     Window 2 solved rect width is $949$.
     Gap between windows is $(1920 / 2 + 5 + 3) - (1920 / 2 - 5 - 3) = 16 = 10 + (2 \times 3)$.
2. **`testSingleWindowTiledWithWindowInset`**:
   - Single window with `singleWindowMode = .tiled`, `outerGap = 10`, `windowInset = 2.5`.
   - Verify solved rect origin is $(12.5, 12.5)$ and dimensions are $(W - 25, H - 25)$.
3. **`testFullscreenToggledWindowBypassesWindowInset`**:
   - 2 windows in tree, window 1 toggled fullscreen (`tree.toggleFullscreen(windowID: 1)`).
   - Verify window 1 solved rect equals exact $1920 \times 1080$ (`tilingArea`) with zero inset.
   - Verify background window 2 retains its inset tiled geometry.
4. **`testZeroWindowInsetMatchesDefaultBehavior`**:
   - Verify `windowInset = 0.0` reproduces standard Dwindle layout exact pixel parity with existing tests.

### 5.2 New Test Suite: `HardwareBorderManagerScaleAndFocusTests` (`Tests/OmniCoreTests/HardwareBorderManagerScaleAndFocusTests.swift`)
1. **`testBackingScaleFromScreenCenter`**:
   - Create mock frames with centers positioned on primary display (scale 2.0) and simulated secondary display.
   - Verify `backingScale(for:)` returns appropriate scale factor.
2. **`testDriveBorderExclusivelyFromFocusChanged`**:
   - Instantiate `HardwareBorderManager` and `LiveWindowManager`.
   - Connect `wm.onFocusChanged` to `bm.focusWindow`.
   - Switch focus between window 101, 102, and 0.
   - Verify `currentlyFocusedWindowID` tracks active window and detaches on 0.
3. **`testHideBorderOnFullscreen`**:
   - Call `bm.focusWindow(id: 201, isFullscreen: true)`.
   - Verify `bm.activeBorderWindow?.isVisible == false` or ordered out.
   - Call `bm.focusWindow(id: 201, isFullscreen: false)`.
   - Verify `bm.activeBorderWindow?.isAttached == true`.
4. **`testColorFadeAnimationOnRimColor`**:
   - In `@MainActor` test, inspect `bm.activeBorderWindow?.borderView.rimLayer.animation(forKey: "rimColor")`.
   - Verify `CABasicAnimation` is attached with `keyPath == "rimColor"` and duration 0.15s.

### 5.3 Regression Audit Matrix
- `Tests/OmniCoreTests/DwindleTests.swift`: 100% pass (default `windowInset = 0.0`).
- `Tests/OmniCoreTests/Phase4Tests.swift`: 100% pass.
- `Tests/OmniCoreTests/SingleBorderEnforcementTests.swift`: 100% pass.
- `Tests/OmniCoreTests/SingleBorderAdversarialTests.swift`: 100% pass.
- `Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift`: 100% pass.

---

## 6. Implementation Checklist for Worker

1. [ ] Create `Sources/OmniCore/DwindleSettings.swift` with `GapInsets`, `SingleWindowMode`, and `DwindleSettings` (with `windowInset` and `Codable` decoding fallback).
2. [ ] In `Sources/OmniCore/DwindleTree.swift`:
   - Remove duplicate definitions of `GapInsets`, `SingleWindowMode`, `DwindleSettings`.
   - Update `solveInternal`: apply `windowInset` to single non-fullscreen windows.
   - Update `solveIterative`: apply `windowInset` to leaf nodes where `!node.isFullscreen`.
3. [ ] In `Sources/OmniCore/DwindleLayoutEngine.swift`:
   - Add `setWindowInset(_:)` and `setWindowInset(rimWidth:backingScale:)`.
4. [ ] In `Sources/OmniUI/HardwareBorderManager.swift`:
   - Implement `backingScale(for:)` from window frame center.
   - Implement `setFocusedColor(_:animated:)` with color fade.
   - Remove `appActivateObserver`, `handleAppActivated`, and all `CGWindowListCopyWindowInfo` references.
   - Add `isCurrentlyFullscreen` tracking and fullscreen suppression (`orderOut(nil)`).
   - Add `bind(to: LiveWindowManager)`.
5. [ ] In `Sources/OmniUI/HardwareBorderView.swift`:
   - Implement `applyStyles(animated:)` using explicit `CABasicAnimation` on `rimLayer.rimColor` and `rimLayer.rimOpacity`.
6. [ ] In `Sources/omniblackd/main.swift`:
   - Wire `windowInset` initialization from `BorderGeometry.clearance`.
   - Wire `wm.onFocusChanged` with `isWindowFullscreen` checks.
7. [ ] Implement test suites in `Tests/OmniCoreTests/` and run `swift test`.

# Compositor Responsibility 10: Desktop Shell, Menu Bar & Layer Shell Struts

**Subsystems**: `SkyLight.framework`, `ControlCenter.app`, `Dock.app`, `WindowManager.framework`  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Summary

The desktop shell comprises the persistent UI furniture surrounding managed application windows: the system menu bar, status bar items, Control Center, the Application Dock, and custom overlay panels. 

In a standalone compositor or tiling window manager, the desktop shell defines the **usable tiling frame**—the screen envelope available for tiling application surfaces. The compositor must reserve screen edges (struts) and synchronize layout margins without shrinking or warping application content.

This specification details:
1. **Menu Bar Reservation & Dimensions**: Dynamic retrieval of menu bar heights via `SLSGetDisplayMenubarHeight` and window level assignments (`kCGMainMenuWindowLevel` 24, `kCGStatusWindowLevel` 25).
2. **Status Items & Control Center Integration**: Status item slot allocation, dynamic spacing, and Mach/XPC protocols.
3. **Application Dock Strut Reservation**: Publishing and subscribing to reserved Dock frames via `SLSSetDockRectWithReason` (level 20).
4. **The 4-Edge Layer Shell Strut Model**: Computing usable desktop geometry under arbitrary edge reservations (top, bottom, left, right).

---

## 2. Desktop Shell Architecture & Stacking

The desktop shell elements reside in dedicated high-priority window levels:

```
+-----------------------------------------------------------------------------------------------+
| System Stacking Tiers for Desktop Shell Furniture                                             |
+-----------------------------------------------------------------------------------------------+
| Layer Level                     | Level Value | Description & Shell Elements                  |
+---------------------------------+-------------+-----------------------------------------------+
| kCGNormalWindowLevel            | 0           | Tiled Application Windows                     |
| kCGFloatingWindowLevel          | 3           | Floating Palettes & Command Palette           |
| kCGDockWindowLevel              | 20          | Apple Dock / Custom Taskbar                   |
| kCGMainMenuWindowLevel          | 24          | System Menu Bar & Application Menus           |
| kCGStatusWindowLevel            | 25          | Status Bar Items / Control Center Indicators  |
| kCGPopUpMenuWindowLevel         | 101         | Dropdown Menus & Submenus                     |
+---------------------------------+-------------+-----------------------------------------------+
```

---

## 3. Menu Bar Reservation & Notch Geometry

On modern Apple Silicon MacBooks, displays feature hardware camera notches that alter menu bar metrics:

### 3.1 Dynamic Menu Bar Height Retrieval
```c
CGFloat SLSGetDisplayMenubarHeight(CGDirectDisplayID did);
```
- Standard Displays: Returns `24.0` or `25.0` points.
- Notched Displays (e.g. 14" / 16" MacBook Pro): Returns `32.0` or `38.0` points (matching physical notch height).

### 3.2 Auxiliary Notch Margins
To prevent tiling windows from rendering behind the camera housing when fullscreen:
- The compositor queries `SLSGetDisplayBounds(did)` and `SLSGetDisplayMenubarHeight(did)`.
- The top boundary of the usable tiling frame is offset by `menubarHeight`.

---

## 4. Application Dock Struts (`SLSSetDockRectWithReason`)

The Apple Dock reserves screen space along one of the three screen edges (bottom, left, or right).

```
                      [ Dock Changes Orientation or Size ]
                                       │
                                       ▼
             [ SLSSetDockRectWithReason(cid, dockRect, reason) ]
                                       │
                                       ▼ WindowServer (PID 621)
             - Updates internal display reservation table
             - Subtracts dockRect from display usable bounds
             - Broadcasts notification across Mach IPC
                                       │
                                       ▼
             [ OmniBlack Layer Shell Strut Engine ]
             - Updates usable tiling frame for display
             - Re-evaluates Hyprland / Niri ribbon constraints
             - Smoothly transitions tiled windows into new bounds
```

### 4.1 C Function Signature
```c
CGError SLSSetDockRectWithReason(
    CGSConnectionID cid,
    CGRect dockRect,
    int32_t reason
);
```
- **`dockRect`**: Physical bounding box of the Dock in global coordinates.
- **`reason`**:
  * `0`: Standard Dock resize or orientation change.
  * `1`: Dock hidden (auto-hide active; zero strut reserved).
  * `2`: Dock unhidden (strut active).

### 4.2 Stage Manager Safe Area Strut Negotiation Matrix

When Stage Manager is engaged, the usable tiling frame must account for both the Apple Dock and the inactive thumbnail strip:

| Dock Placement | Dock Orientation Enum | Inactive Strip Edge | Stage Style Constant | 4-Edge Strut Assignment | Strip Auto-Hide Trigger |
|---|---|---|---|---|---|
| **Bottom** | `kCGSDockOrientationBottom` | Left Screen Edge | `WMStageStyleLeftStrip` (`1`) | `top = menubarHeight`<br>`bottom = dockHeight`<br>`left = stripWidth`<br>`right = 0` | Window distance to left edge $< 48.0\,\text{pt}$ |
| **Right** | `kCGSDockOrientationRight` | Left Screen Edge | `WMStageStyleLeftStrip` (`1`) | `top = menubarHeight`<br>`bottom = 0`<br>`left = stripWidth`<br>`right = dockWidth` | Window distance to left edge $< 48.0\,\text{pt}$ |
| **Left** | `kCGSDockOrientationLeft` | Right Screen Edge | `WMStageStyleRightStrip` (`2`) | `top = menubarHeight`<br>`bottom = 0`<br>`left = dockWidth`<br>`right = stripWidth` | Window distance to right edge $< 48.0\,\text{pt}$ |
| **Auto-Hidden** | (Any orientation, `reason == 1`) | Left Screen Edge | `WMStageStyleLeftStrip` (`1`) | `top = menubarHeight`<br>`bottom = 0`<br>`left = stripWidth`<br>`right = 0` | Window distance to left edge $< 48.0\,\text{pt}$ |

*Key Layout Rule*: If the Dock is placed on the **Left edge**, `WindowManager.app` automatically flips the inactive strip to the **Right edge** (`WMStageStyleRightStrip` = 2) to eliminate pointer ambiguity and hotzone collisions.

---

## 5. The 4-Edge Layer Shell Strut Model

In OmniBlack, edge reservations are modeled through an extensible 4-edge strut model:

```swift
public struct LayerShellStruts: Sendable, Equatable {
    public var top: CGFloat
    public var bottom: CGFloat
    public var left: CGFloat
    public var right: CGFloat
    
    public init(top: CGFloat = 0, bottom: CGFloat = 0, left: CGFloat = 0, right: CGFloat = 0) {
        self.top = top
        self.bottom = bottom
        self.left = left
        self.right = right
    }
    
    /// Computes the usable tiling rectangle given the raw display frame.
    public func apply(to displayBounds: CGRect) -> CGRect {
        CGRect(
            x: displayBounds.origin.x + left,
            y: displayBounds.origin.y + top,
            width: max(displayBounds.width - left - right, 0),
            height: max(displayBounds.height - top - bottom, 0)
        )
    }
}
```

### 5.1 Computing the Usable Tiling Frame
1. Start with full physical display bounds: `CGRect(x, y, w, h)`.
2. Add top strut: `SLSGetDisplayMenubarHeight(did)`.
3. Add Dock strut from `SLSSetDockRectWithReason` (bottom, left, or right edge).
4. Add Stage Manager strip strut ($W_{\text{strip}} \approx 190.0 \dots 210.0\,\text{pt}$) on left or right edge.
5. If an on-stage window encroaches within $< 48.0\,\text{pt}$ of the strip edge, collapse strip strut to `0.0` (auto-hidden).
6. Add user-configured window gap padding (e.g. 10pt outer gap).
7. Pass resulting `usableTilingBounds` to layout engines (Hyprland BSP or Niri Ribbon).

Tiled windows reflow within `usableTilingBounds` cleanly, while the Desktop Shell furniture floats undisturbed at higher levels.

# Compositor Responsibility 3: Scene Graph, Remote Layer Trees & Depth Ordering

**Subsystems**: `WindowServer` CoreAnimation Engine, `QuartzCore.framework`, `SkyLight.framework`  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Summary

In the macOS windowing architecture, visual composition is mediated by a multi-process, hardware-accelerated scene graph. Individual application processes render their user interfaces into a hierarchy of CoreAnimation layers (`CALayer`). These hierarchies are packaged into remote context records (`CAContext`) and hosted inside `WindowServer`'s global compositor scene graph via `CALayerHost`.

This specification details:
1. **The Remote Context Architecture**: `CAContext` creation, unique 32-bit context ID allocation, and cross-process connection tokens.
2. **Cross-Process Layer Embedding**: `CALayerHost` mechanics, remote transform propagation, and geometry bridging.
3. **Foreign Surface Clipping & Shaping**: Hardware-accelerated polygonal shape regions (Opcode `0x06`), continuous fragment shader corner radii (Opcode `0x69`), asymmetric 4-corner radii (Opcode `0x0D`), and corner selection masks (Opcode `0x1B`).
4. **Depth-Ordering Hierarchy**: The 18 system window level tiers governing global z-order and stacking guarantees.
5. **Atomic Window Group Restacking**: Hierarchical group reordering via `SLSTransactionOrderWindowGroup` (Opcode `0x0E`).

---

## 2. Remote Context Architecture (`CAContext`)

A `CAContext` represents the root container anchoring a client application's layer tree to `WindowServer`'s composition engine.

```
+---------------------------------------------------------------------------------------------------+
| Application Process (e.g. Safari UI / WebKit WebContent / AppKit / SwiftUI)                     |
+---------------------------------------------------------------------------------------------------+
|  Root CALayer (Model Tree)                                                                        |
|       │                                                                                           |
|       ▼                                                                                           |
|  CAContext (Allocated via +[CAContext contextWithCGSConnection:options:])                         |
|       │  - Binds to CGSConnectionID (cid)                                                         |
|       │  - Assigns 32-bit uint32_t contextId                                                      |
|       │  - Generates uint32_t hostingToken                                                        |
|       │                                                                                           |
|       ▼                                                                                           |
|  [CATransaction commit]                                                                           |
|       │                                                                                           |
|       ▼                                                                                           |
|  CA::Render::Encoder (Serializes layer commands into linear IPC stream)                           |
+---------------------------------------------------------------------------------------------------+
        │
        │ Mach Message (com.apple.CARenderServer, Routine 40004 / 40005)
        ▼
+---------------------------------------------------------------------------------------------------+
| WindowServer Process (PID 621)                                                                    |
+---------------------------------------------------------------------------------------------------+
|  CARenderServer Receiver                                                                          |
|       │                                                                                           |
|       ├─► Validates audit token: _CARenderContextGetAuditToken                                    |
|       ├─► Instantiates server-side context: _CARenderContextNew                                   |
|       ├─► Unpacks serialized CALayer nodes into CA::Render::Server scene graph                    |
|       └─► Maps contextId to native surface node                                                   |
+---------------------------------------------------------------------------------------------------+
```

### 2.1 Authoritative `CAContext` Creation & Options
In Objective-C / Swift, client contexts are instantiated via private QuartzCore SPIs:
```objc
NSDictionary *options = @{
    (id)kCAContextDisplayName: @"OmniBlackWindowRoot",
    (id)kCAContextAllowsCGSConnections: @YES,
    (id)kCAContextSecure: @NO
};
CAContext *context = [CAContext contextWithCGSConnection:cid options:options];
[context setLayer:rootLayer];
```

#### Key Properties:
- **`contextId`** (`uint32_t`): A globally unique integer across the entire operating system identifying this layer hierarchy.
- **`hostingToken`** (`uint32_t`): An opaque security capability token. Required when embedding secure contexts into foreign processes.
- **`level`** (`float`): Local stacking priority within the window's layer hierarchy.
- **`valid`** (`BOOL`): Indicates whether the connection to `CARenderServer` is active.

---

## 3. Cross-Process Layer Embedding (`CALayerHost`)

`CALayerHost` is a concrete subclass of `CALayer` that displays the layer tree of another context residing in the same or a different process.

```objc
CALayerHost *host = [[CALayerHost alloc] init];
host.contextId = remoteContextId;
host.resizesHostedContext = YES;
host.transformsToScreenSpace = YES;
[containerLayer addSublayer:host];
```

### 3.1 Structural Invariants
1. **Zero Client-Side Blitting**: `CALayerHost` contains no image pixel data in the host process. Its backing store is entirely maintained by the client process's `IOSurface`.
2. **Transform Composition**: When `transformsToScreenSpace = YES`, `WindowServer` multiplies the host layer's world transform matrix into the remote layer tree's root transform:
   $$\mathbf{M}_{\text{remote\_effective}} = \mathbf{M}_{\text{host\_world}} \times \mathbf{M}_{\text{remote\_local}}$$
3. **Clip Rect Intersection**: The remote content is clipped against the host layer's bounds before compositing onto the desktop.

---

## 4. Foreign Surface Clipping & Morphological Shaping

Under Universal Ownership, OmniBlack reshapes and clips foreign window surfaces without modifying client code or requiring client redraw. WindowServer executes clipping directly on the GPU in the Metal composition pass.

```
Window Surface Quad
+----------------------------------------------------------------------------------+
| (0, 0)                                                                           |
|   ┌────────────────────────────────────────────────────────────┐                 |
|   │ 1. Opcode 0x06: Shape Region (CGSRegionRef)                │                 |
|   │    - Binary polygonal mask / non-rectangular hole          │                 |
|   │                                                            │                 |
|   │ 2. Opcode 0x69: Continuous Corner Radius                   │                 |
|   │    - Evaluated in fragment shader:                         │                 |
|   │      d = length(max(abs(p - c) - (b - r), 0.0)) - r        │                 |
|   │                                                            │                 |
|   │ 3. Opcode 0x0D: Asymmetric Corner Radii                    │                 |
|   │    - Independent [TL, TR, BL, BR] curvature                │                 |
|   │                                                            │                 |
|   │ 4. Opcode 0x1B: Corner Selection Mask                      │                 |
|   │    - Selects which corners receive curvature               │                 |
|   └────────────────────────────────────────────────────────────┘                 |
+----------------------------------------------------------------------------------+
```

### 4.1 Authoritative Clipping Opcodes

| Opcode | C Function Prototype | Wire Payload Layout | Metal Compositor Execution |
|---|---|---|---|
| **`0x06`** | `SLSTransactionSetWindowShape(txn, wid, ox, oy, rgn)` | `[wid: u32] [ox: f32] [oy: f32] [rgn: u64]` | Binds a polygonal clipping region. Sub-rectangles outside the region are discarded via GPU stencil buffer or depth mask. |
| **`0x69`** | `SLSTransactionSetWindowCornerRadius(txn, wid, radius)` | `[wid: u32] [radius: f64]` | Applies uniform continuous hardware corner radius clip directly to window backing store in fragment shader using smooth analytical distance fields. |
| **`0x0D`** | `SLSTransactionSetWindowCornerRadii(txn, wid, tl, tr, bl, br)` | `[wid: u32] [tl: f64] [tr: f64] [bl: f64] [br: f64]` | Configures 4 independent corner radii. Enables modern asymmetric UI styling (e.g., rounded top, flat bottom). |
| **`0x1B`** | `SLSTransactionSetWindowCornerMask(txn, wid, mask)` | `[wid: u32] [mask: u32]` | Bitmask selecting corners: Bit 0=Top-Left, Bit 1=Top-Right, Bit 2=Bottom-Left, Bit 3=Bottom-Right. |

### 4.2 Fragment Shader Analytical Corner Distance Function
In WindowServer's Metal fragment shader, corner rounding is evaluated using signed distance fields:
$$\mathbf{p} = \text{pixel coordinate in local window bounds}$$
$$\mathbf{b} = \text{half-extents of window } (w/2, h/2)$$
$$\mathbf{c} = \text{center of window } (w/2, h/2)$$
$$d(\mathbf{p}) = \|\max(|\mathbf{p} - \mathbf{c}| - (\mathbf{b} - r), \mathbf{0})\|_2 - r$$
If $d(\mathbf{p}) > 0$, the fragment is discarded (`discard_fragment()`), achieving sub-pixel antialiased continuous curvature.

---

## 5. Depth-Ordering Hierarchy: The 18 Window Level Tiers

WindowServer partitions the global window z-order into 18 discrete, immutable priority tiers (`CGWindowLevel` / `CGSWindowLevel`):

```
+-----------------------------------------------------------------------------------------------+
| System Window Level Hierarchy (Ascending Priority: Lower numbers rendered behind higher)     |
+-----------------------------------------------------------------------------------------------+
| Level Constant                           | Value         | Primary Use / Compositor Target    |
+------------------------------------------+---------------+------------------------------------+
| kCGDesktopWindowLevel                    | -2,147,483,624| Desktop picture / wallpaper backing|
| kCGDesktopIconWindowLevel                | -2,147,483,604| Desktop icons / Finder workspace   |
| kCGBackstopMenuLevel                     | -20           | Auxiliary backstop                 |
| kCGNormalWindowLevel                     | 0             | Standard application documents     |
| kCGFloatingWindowLevel                   | 3             | Inspector panels, tool palettes    |
| kCGTornOffMenuWindowLevel                | 3             | Detached menus                     |
| kCGModalPanelWindowLevel                 | 8             | App-modal dialog sheets            |
| kCGUtilityWindowLevel                    | 19            | Floating utility panels            |
| kCGDockWindowLevel                       | 20            | Application Dock                   |
| kCGMainMenuWindowLevel                   | 24            | Native Menu Bar                    |
| kCGStatusWindowLevel                     | 25            | Top Status Items / Control Center  |
| kCGPopUpMenuWindowLevel                  | 101           | Active context menus               |
| kCGOverlayWindowLevel                    | 102           | Spotlight Search, Siri, HUD alerts |
| kCGHelpWindowLevel                       | 200           | Tooltips, hover cards              |
| kCGDraggingWindowLevel                   | 500           | Active drag-and-drop ghost image   |
| kCGScreenSaverWindowLevel                | 1,000         | Screen saver animation             |
| kCGAssistiveTechHighWindowLevel          | 1,500         | Accessibility overlays (VoiceOver) |
| kCGShieldWindowLevel                     | 2,147,483,600 | Display configuration shield       |
| kSLSSpaceAbsoluteLevelScreenLock         | 2,147,483,620 | Loginwindow Lock Screen Shield     |
+------------------------------------------+---------------+------------------------------------+
```

### 5.1 Z-Ordering Invariants
1. **Tier Inviolability**: A window in `kCGFloatingWindowLevel` (3) will **always** composite above all windows in `kCGNormalWindowLevel` (0), regardless of sub-ordering mode.
2. **Sub-Ordering Within Tiers**:
   - `SLSTransactionOrderWindow(txn, wid, mode, relWid)` (Opcode `0x03`):
     * `mode = +1`: Position `wid` immediately above `relWid` within the same level tier.
     * `mode = -1`: Position `wid` immediately below `relWid` within the same level tier.
     * `mode = 0`: Order `wid` out (hide from compositor scene graph).
   - If `relWid = 0`, ordering targets the top or bottom of the entire level tier.
3. **Cross-Tier Elevation**:
   - `SLSTransactionSetWindowSystemLevel(txn, wid, level)` (Opcode `0x0A`): Elevates or demotes `wid` across level tiers. Requires Universal Ownership to elevate above `kCGStatusWindowLevel`.

---

## 6. Atomic Window Group Ordering (`SLSTransactionOrderWindowGroup`, Opcode `0x0E`)

When an external window manager maintains auxiliary decoration surfaces (e.g. OmniUI's continuous hardware border panel), restacking the document window without atomically restacking its decoration produces transient visual tearing.

### 6.1 Opcode `0x0E` Mechanics
```c
SLSTransactionOrderWindowGroup(txn, masterWID, mode, relWID);
```
- **Wire Payload**: `[masterWID: u32] [mode: i32] [relWID: u32]`
- **Compositor Execution**: WindowServer traverses `masterWID`'s child window hierarchy (`CGXWindowGroup`), preserving their relative intra-group z-indices while restacking the entire group atomically relative to `relWID`.
- Zero intermediate frames are rendered where the border sits behind the window or desynchronizes from its parent.

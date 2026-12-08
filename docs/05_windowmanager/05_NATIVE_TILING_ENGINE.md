# macOS Native Window Tiling Engine (macOS 15 / macOS 27)

## 1. Architectural Overview

Starting in macOS 15 Sequoia (and macOS 27), Apple introduced an out-of-process, compositor-integrated window tiling subsystem. Historically, macOS window management lacked native tiling, forcing users to rely on third-party utilities (e.g., Rectangle, Magnet, yabai, Amethyst) that operated via unprivileged Accessibility (`AXUIElement*`) APIs or unauthorized code injection.

The native tiling engine is fully out-of-process and integrated across four system components:
1. **`WindowManager.framework`**: Hosts the public/private XPC proxy interfaces (`AgentXPCProxyServerInterface`), client connection wrappers (`AdminXPCConnection`), and serializable request container `WindowManager.WindowManagerXPCTilingPositionRequest`.
2. **`WindowManager.app`**: Daemon running as PID 636 hosting the core tiling layout engines (`WindowTilingRootModifier`, `WindowTilingHandleModifier`, and `WindowTilingHotzoneDragModifier`).
3. **`WindowManagement.framework`**: Encodes the foundational enumeration `WMWindowTilingPosition` (21 discrete cases), underlying `_WMWindowTilingState`, and transactional wire actions (`RequestTilingPosition`, `RestoreTilingState`).
4. **`WindowServer`**: Enforces zero-latency compositor rendering of preview overlays via dedicated window tags (`kCGSWindowTagTilingSnapPreview`) and commits atomic geometric updates via `SLSTransaction`.

---

## 2. Exhaustive Catalog of Tiling Positions (21 Discrete Cases)

The native subsystem defines tiling layouts across 21 discrete cases. In `WindowManagement.framework`, these cases are defined by the `WMWindowTilingPosition` enumeration (indices 1..21). In `WindowManager.framework`, the identical 21 cases are serialized as JSON key strings inside `WindowManager.WindowManagerXPCTilingPositionRequest`.

### 2.1 Authoritative Enumeration: `WMWindowTilingPosition`

Verified verbatim via `WindowManagement.framework` export `_NSStringFromWMWindowTilingPosition`:

```objc
typedef NS_ENUM(NSInteger, WMWindowTilingPosition) {
    WMWindowTilingPositionUnknown       = 0,
    WMWindowTilingPositionTop           = 1,   // Top Half Split
    WMWindowTilingPositionLeft          = 2,   // Left Half Split
    WMWindowTilingPositionBottom        = 3,   // Bottom Half Split
    WMWindowTilingPositionRight         = 4,   // Right Half Split
    WMWindowTilingPositionCenter        = 5,   // Centered Floating Window (Original Aspect Ratio)
    WMWindowTilingPositionFill          = 6,   // Maximized / Zoomed Full Screen Safe Area
    WMWindowTilingPositionUntile        = 7,   // Restores Unmanaged User Frame
    WMWindowTilingPositionTopLeft       = 8,   // Top-Left Quarter
    WMWindowTilingPositionTopRight      = 9,   // Top-Right Quarter
    WMWindowTilingPositionBottomLeft    = 10,  // Bottom-Left Quarter
    WMWindowTilingPositionBottomRight   = 11,  // Bottom-Right Quarter
    WMWindowTilingPositionLeftAndRight  = 12,  // Two-Up Split: Left Focused (Shared Interactive Divider)
    WMWindowTilingPositionRightAndLeft  = 13,  // Two-Up Split: Right Focused (Shared Interactive Divider)
    WMWindowTilingPositionTopAndBottom  = 14,  // Two-Up Stack: Top Focused
    WMWindowTilingPositionBottomAndTop  = 15,  // Two-Up Stack: Bottom Focused
    WMWindowTilingPositionQuarters      = 16,  // Four-Way Equal Grid (2x2)
    WMWindowTilingPositionRightQuarters = 17,  // Left Half Primary (50%) + Two Right Quarters (25% each)
    WMWindowTilingPositionLeftThreeUp   = 18,  // Three-Column Split: Left Primary (50%), Center (25%), Right (25%)
    WMWindowTilingPositionRightThreeUp  = 19,  // Three-Column Split: Right Primary (50%), Left (25%), Center (25%)
    WMWindowTilingPositionTopThreeUp    = 20,  // Three-Row Split: Top Primary (50%), Middle (25%), Bottom (25%)
    WMWindowTilingPositionBottomThreeUp = 21   // Three-Row Split: Bottom Primary (50%), Top (25%), Middle (25%)
};
```

### 2.2 Wire Key Mapping & Geometry Formulation

Let display safe area be $[X, Y, W, H]$ (display bounds subtracting dock and menu bar), and initial unmanaged window dimensions be $(w_0, h_0)$:

| Enum Value | Wire String (`WMXPCTILPOS`) | Geometry Formula $[x, y, width, height]$ |
|---|---|---|
| `WMWindowTilingPositionTop` (1) | `"top"` | $[X, Y, W, 0.5H]$ |
| `WMWindowTilingPositionLeft` (2) | `"left"` | $[X, Y, 0.5W, H]$ |
| `WMWindowTilingPositionBottom` (3) | `"bottom"` | $[X, Y + 0.5H, W, 0.5H]$ |
| `WMWindowTilingPositionRight` (4) | `"right"` | $[X + 0.5W, Y, 0.5W, H]$ |
| `WMWindowTilingPositionCenter` (5) | `"center"` | $[X + \frac{W - w_0}{2}, Y + \frac{H - h_0}{2}, w_0, h_0]$ |
| `WMWindowTilingPositionFill` (6) | `"fill"` | $[X, Y, W, H]$ |
| `WMWindowTilingPositionUntile` (7) | `"untile"` | $[x_{\text{unmanaged}}, y_{\text{unmanaged}}, w_0, h_0]$ |
| `WMWindowTilingPositionTopLeft` (8) | `"topLeft"` | $[X, Y, 0.5W, 0.5H]$ |
| `WMWindowTilingPositionTopRight` (9) | `"topRight"` | $[X + 0.5W, Y, 0.5W, 0.5H]$ |
| `WMWindowTilingPositionBottomLeft` (10) | `"bottomLeft"` | $[X, Y + 0.5H, 0.5W, 0.5H]$ |
| `WMWindowTilingPositionBottomRight` (11) | `"bottomRight"` | $[X + 0.5W, Y + 0.5H, 0.5W, 0.5H]$ |
| `WMWindowTilingPositionLeftAndRight` (12) | `"leftAndRight"` | $[X, Y, 0.5W, H]$ (active divider) |
| `WMWindowTilingPositionRightAndLeft` (13) | `"rightAndLeft"` | $[X + 0.5W, Y, 0.5W, H]$ (active divider) |
| `WMWindowTilingPositionTopAndBottom` (14) | `"topAndBottom"` | $[X, Y, W, 0.5H]$ (stacked split) |
| `WMWindowTilingPositionBottomAndTop` (15) | `"bottomAndTop"` | $[X, Y + 0.5H, W, 0.5H]$ (stacked split) |
| `WMWindowTilingPositionQuarters` (16) | `"quarters"` | Four-window $2 \times 2$ grid layout |
| `WMWindowTilingPositionRightQuarters` (17) | `"rightQuarters"` | $[X, Y, 0.5W, H]$ primary + 2 right quadrants |
| `WMWindowTilingPositionLeftThreeUp` (18) | `"leftThreeUp"` | Left 50% + Middle 25% + Right 25% columns |
| `WMWindowTilingPositionRightThreeUp` (19) | `"rightThreeUp"` | Right 50% + Left 25% + Middle 25% columns |
| `WMWindowTilingPositionTopThreeUp` (20) | `"topThreeUp"` | Top 50% + Mid 25% + Bottom 25% rows |
| `WMWindowTilingPositionBottomThreeUp` (21) | `"bottomThreeUp"` | Bottom 50% + Top 25% + Mid 25% rows |

---

## 3. Asynchronous Tiling Entry Point: `xpcTileWindow:completion:`

Native tiling is invoked via XPC through `com.apple.windowmanager.external`. It is governed by `AgentXPCProxyServerInterface`:

```objc
@protocol AgentXPCProxyServerInterface
...
/// Tiles the target window to the requested position asynchronously
- (void)xpcTileWindow:(id)request completion:(void (^)(NSError * _Nullable error))completion;
...
@end
```

### 3.1 Request Container: `WindowManager.WindowManagerXPCTilingPositionRequest`

The request object passed to `xpcTileWindow:completion:` is an instance of `WindowManager.WindowManagerXPCTilingPositionRequest`:
- Conforms to `NSSecureCoding`.
- Encodes target identity via key `"WMXPCTILTAR"` (JSON dictionary: `{"window": {"_0": <windowID>}}`).
- Encodes position via key `"WMXPCTILPOS"` (JSON dictionary: `{<positionKey>: {}}`).
- On the receiver side, `rawValue.getter` extracts a 6-byte value: `UInt32 targetWindowID` (bytes 0..3), `UInt8 targetTag` (byte 4), and `UInt8 positionTag` (byte 5).

### 3.2 Dual Entitlement Verification
The WindowManager daemon enforces strict entitlement gating before fulfilling any tiling request:
1. **Connection Gate**: `AdminXPCListener` checks that the client process possesses `com.apple.private.windowmanager`. Connections lacking this entitlement are immediately rejected.
2. **Operation Gate**: The `xpcTileWindow:completion:` dispatch handler verifies `com.apple.private.windowmanager.spacemanagement` on the caller's audit token.

### 3.3 End-to-End Pipeline & Disassembly Verification

```
┌─────────────────────────────────┐
│     Client Process / OmniBlack   │
│  (Holds WindowManager Entitlements)│
└───────────────┬─────────────────┘
                │ 1. NSXPCConnection ("com.apple.windowmanager.external")
                │    xpcTileWindow:completion:
                ▼
┌─────────────────────────────────┐
│ WindowManager.AdminXPCConnection │
│  (0x1d35018d0 -> 0x1d35013e0)   │
│  Unpacks 6-byte rawValue payload│
└───────────────┬─────────────────┘
                │ 2. Compute safe area geometry
                ▼
┌─────────────────────────────────┐
│       WindowManager.app         │
│  (0x10007d1d0 -> 0x10046e9a0)   │
│  Allocates _WMClientResizeRequest│
└───────┬─────────────────┬───────┘
        │                 │
        │ 3. AppKit IPC   │ 4. Atomic Compositor Batch
        ▼                 ▼
┌──────────────────┐ ┌──────────────────┐
│ Target AppKit App│ │   WindowServer   │
│ performResize... │ │ SLSTransaction   │
│ _setFrameCommon  │ │ SetLockedBounds  │
└──────────────────┘ └──────────────────┘
```

#### Disassembly: `AdminXPCConnection.xpcTileWindow:completion:` (Slid 0x1daba98d0)
```assembly
WindowManager`___lldb_unnamed_symbol_1d35018d0:
    0x1daba98d0 <+0>:   adrp   x16, 0
    0x1daba98d4 <+4>:   add    x16, x16, #0x3e0          ; ___lldb_unnamed_symbol_1d35013e0
    0x1daba98d8 <+8>:   mov    x17, #0x6338              ; PAC discriminator
    0x1daba98dc <+12>:  pacia  x16, x17
    0x1daba98e0 <+16>:  mov    x4, x16
    0x1daba98e4 <+20>:  b      0x1daba6ea4               ; Trampoline to async dispatch queue
```

#### Disassembly: Extracting 6-Byte Tuple (Slid 0x1daba9480)
```assembly
WindowManager`___lldb_unnamed_symbol_1d35013e0:
    0x1daba9480 <+160>: mov    sp, x28
    0x1daba9484 <+164>: sub    x8, x29, #0xd0
    0x1daba9488 <+168>: bl     0x1dabc75d4               ; WindowManagerXPCTilingPositionRequest.rawValue.getter
    0x1daba948c <+172>: ldur   w21, [x29, #-0xd0]        ; w21 = targetWindowID (UInt32)
    0x1daba9490 <+176>: ldurb  w23, [x29, #-0xcc]        ; w23 = targetTag (UInt8)
    0x1daba9494 <+180>: ldurb  w24, [x29, #-0xcb]        ; w24 = positionTag (UInt8, 1..21)
    0x1daba9510 <+304>: str    w21, [x0, #0x10]          ; Store targetWindowID
    0x1daba9514 <+308>: strb   w23, [x0, #0x14]          ; Store targetTag
    0x1daba9518 <+312>: strb   w24, [x0, #0x15]          ; Store positionTag
```

---

## 4. Drag Hotzones & Snap Preview Overlays

When dragging a window near the display boundaries, `WindowTilingHotzoneDragModifier` triggers visual snap previews:

```
┌────────────────────────────────────────────────────────────────────────┐
│ ◀- Top Edge: Fill Preview (Full Display Bounds)                      ▶ │
├──────────────┬──────────────────────────────────────────┬──────────────┤
│ ◀ Left Edge: │                                          │ Right Edge:▶ │
│   Left Half  │                                          │  Right Half  │
│   Preview    │                                          │  Preview     │
│              │                                          │              │
├──────────────┴──────────────────────────────────────────┴──────────────┤
│ ◀- Corners (Top-Left, Top-Right, Bottom-Left, Bottom-Right): Quarters -▶│
└────────────────────────────────────────────────────────────────────────┘
```

### 4.1 Snap Preview Window Properties
The translucent blue snap preview overlay is created by WindowServer with special tags:
- **Level**: `kCGFloatingWindowLevel + 5`
- **Tag**: `kCGSWindowTagTilingSnapPreview` (Bit 42: `0x0000040000000000ULL`)
- **Backdrop Filter**: Dynamic gaussian blur radius ($30.0\,\text{pt}$) and saturation multiplier ($1.8$).

---

## 5. Split-View Dividers & Interactive Resize Handshake

When two windows are tiled side-by-side (`.leftAndRight` / `.rightAndLeft`), WindowManager spawns a shared interactive divider:

### 5.1 Divider Components
- **`TilingHandleWindow`**: A narrow ($8\,\text{pt}$ hit-test width, $1\,\text{pt}$ visible stroke) borderless floating window positioned exactly between the tiled windows.
- **`TilingHandleContainerLayer`**: Houses the visual divider bar and handles mouse drag events.

### 5.2 Geometry Synchronization & Coalescing
As the user drags the divider:
1. `_WMWindowTilingState.normalizedSize` is modulated in real time (e.g. from $0.50$ to $0.65$).
2. WindowManager issues a `_WMClientResizeWindowRequest` to both participating client processes.
3. To avoid visual tearing while applications redraw at the new size, WindowServer applies `_CGSWindowSetResizeCoalesceTime` with a $250\,\text{ms}$ watchdog fence.

---

## 6. Native Keyboard Shortcuts

macOS 15 maps native keyboard combinations to tiling requests:

| Key Combination | Action Executed | Target Position |
|---|---|---|
| `Fn + Control + Left Arrow` | Tile Left Half | `WMWindowTilingPositionLeft` (2) |
| `Fn + Control + Right Arrow` | Tile Right Half | `WMWindowTilingPositionRight` (4) |
| `Fn + Control + Up Arrow` | Tile Top Half | `WMWindowTilingPositionTop` (1) |
| `Fn + Control + Down Arrow` | Tile Bottom Half | `WMWindowTilingPositionBottom` (3) |
| `Fn + Control + Shift + Left Arrow` | Tile Top-Left Quarter | `WMWindowTilingPositionTopLeft` (8) |
| `Fn + Control + Shift + Right Arrow`| Tile Top-Right Quarter| `WMWindowTilingPositionTopRight` (9) |
| `Fn + Control + Return` | Zoom / Fill Display | `WMWindowTilingPositionFill` (6) |
| `Fn + Control + C` | Center Window | `WMWindowTilingPositionCenter` (5) |
| `Fn + Control + R` | Restore Unmanaged Geometry | `WMWindowTilingPositionUntile` (7) |

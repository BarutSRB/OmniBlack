# macOS Spaces, Mission Control, and Window Management Architecture

Reverse engineering analysis of macOS Dock (`/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`), WindowServer, and SkyLight Private Framework (`SkyLight.framework`).

---

## 1. Overview and Core Philosophy

In macOS, window management is divided between three key subsystems:
1. **WindowServer (`com.apple.WindowServer`)**: The low-level compositing engine and display server that manages physical framebuffers, layers, window hierarchies, transforms, and hardware vblank synchronization.
2. **SkyLight Private Framework (`SkyLight.framework`)**: The C/ObjC API library through which clients communicate with WindowServer via connection IDs (`CGSConnectionID` / `SLSConnectionID`).
3. **Dock.app (`com.apple.dock`)**: The high-level window manager daemon responsible for Spaces, Mission Control, Fullscreen/Split View tile layouts, Stage Manager, app minimization, and the persistent dock bar.

Contrary to common assumptions, Dock does NOT send raw Mach messages directly to WindowServer for space changes. Instead:
- Dock communicates with user applications via its classical **MIG Mach IPC service** (`com.apple.dock.server`, MsgIDs 96500–96551).
- Dock communicates with high-level system components (e.g. ControlCenter, AppKit) via **XPC Mach services** (`com.apple.dock.spaces` and `com.apple.dock.fullscreen`).
- Dock executes all window and display mutations in WindowServer using **SkyLight batched transactions** (`SLSTransaction*`).

---

## 2. Spaces Hierarchy & Data Model

### 2.1 Managed Display Spaces Hierarchy
The WindowServer space tree is queried via `SLSCopyManagedDisplaySpaces(cid)`:
```
WindowServer Connection (cid)
  │
  ├── Managed Display: "30C9C10D-C731-4D38-A348-F0A267FC21E4" (Hardware Display 1)
  │     ├── "Current Space": ManagedSpaceID = 1, id64 = 1, type = 0, uuid = "..."
  │     └── "Spaces": [
  │           ├── ManagedSpaceID = 1 (type 0: Normal User Desktop)
  │           ├── ManagedSpaceID = 2 (type 0: Normal User Desktop)
  │           └── ManagedSpaceID = 3 (type 2: Fullscreen Space)
  │
  └── Managed Display: "BB2327F9-3D4F-FD8F-A0EA-B9745A0B818F" (External Display 2)
        ├── "Current Space": ManagedSpaceID = 4, id64 = 4, type = 0, uuid = "..."
        └── "Spaces": [ ... ]
```

### 2.2 Space Types
- **Type 0 (`kCGSSpaceUser`)**: Standard user desktop space where normal windows reside.
- **Type 2 (`kCGSSpaceFullscreen`)**: Dedicated full-screen space created when an application window enters native macOS full screen.
- **Type 4 (`kCGSSpaceTiled`)**: Tiled split-view space hosting two side-by-side or split application windows.

### 2.3 Window Assignment to Spaces
- Windows are identified by a 32-bit `CGWindowID` (`wid`).
- A window can belong to:
  - A single managed space.
  - Multiple managed spaces.
  - All spaces (sticky window, e.g. menu bar, floating utility panels, or windows with tag `0x800`).
- APIs for moving windows:
  - Immediate: `SLSMoveWindowsToManagedSpace(cid, [wid], targetSpaceID)`
  - Batched/Atomic: `SLSTransactionMoveWindowsToManagedSpace(txn, [wid], targetSpaceID)`

---

## 3. Mission Control State Machine (`WindowManagerExposeMode`)

Mission Control and Expose state transitions in `Dock.app` are governed by the `WindowManagerExposeMode` state machine in `DockCore/MissionControl.swift`:

```
                    ┌─────────────────────────┐
                    │           OFF           │
                    │  (Standard Desktop UI)  │
                    └────────────┬────────────┘
                                 │
     ┌───────────────────────────┼───────────────────────────┐
     │ Trigger: HotKey / Gesture │ Trigger: App Switch       │ Trigger: Hot Corner
     ▼                           ▼                           ▼
┌──────────────┐         ┌──────────────┐            ┌───────────────┐
│missionControl│         │  appExpose   │            │  showDesktop  │
│(All Windows  │         │(Active App   │            │(Windows Pushed│
│ Spread Out)  │         │ Windows Only)│            │ Off Screen)   │
└──────────────┘         └──────────────┘            └───────────────┘
```

### 3.1 Expose Modes
- **Mode 0 (`off`)**: Normal desktop interaction.
- **Mode 1 (`missionControl`)**: All open windows across the current space scale down and tile without overlapping; desktop spaces bar appears at top of screen.
- **Mode 2 (`appExpose`)**: Only windows belonging to the frontmost application are tiled; other applications dim.
- **Mode 3 (`showDesktop`)**: All windows animate outward toward screen borders, exposing the desktop file icons.

### 3.2 Transition Triggers (`WindowManagerMissionControlShownBy`)
1. `windowDrag`: User dragged a window toward top of screen.
2. `tile`: Triggered by dragging a window to screen edge for tiling.
3. `applet`: Triggered by Dock icon click or Dock bar action.
4. `hotKey`: F3 key or assigned keyboard shortcut.
5. `gesture`: 3-finger or 4-finger upward trackpad swipe.
6. `doubleTap`: Magic Mouse two-finger double tap.
7. `hotCorner`: Cursor entered configured screen hot corner.

### 3.3 Layout State Composition
When entering Expose or Mission Control, Dock computes a `WindowManagerLayoutState` containing:
- `windows`: Array of window frame geometries and scale transforms.
- `strips`: Stage Manager side strips (if Stage Manager is enabled).
- `spaces`: Display spaces bar tiles and thumbnails at top of display.

---

## 4. Window Levels and Ordering Hierarchy

WindowServer enforces a strict z-order stacking model defined by integer window levels (`CGWindowLevel`):

| Level Constant | Value | Description |
|---|---|---|
| `kCGBaseWindowLevel` | -2147483648 | Lowest possible level |
| `kCGDesktopWindowLevel` | -2147483603 | Desktop background / wallpaper layer |
| `kCGDesktopIconWindowLevel` | -2147483602 | Desktop file icons |
| `kCGBackstopMenuLevel` | -20 | Menu backstop |
| `kCGNormalWindowLevel` | 0 | Standard document and application windows |
| `kCGFloatingWindowLevel` | 3 | Floating inspector palettes and utility panels |
| `kCGTornOffMenuWindowLevel` | 3 | Torn-off application menus |
| `kCGModalPanelWindowLevel` | 8 | Modal dialog sheets |
| `kCGDockWindowLevel` | 20 | macOS Dock bar |
| `kCGMainMenuWindowLevel` | 24 | Top macOS Menu Bar |
| `kCGStatusWindowLevel` | 25 | Menu bar status items / Control Center |
| `kCGPopUpMenuWindowLevel` | 101 | Context menus and popups |
| `kCGOverlayWindowLevel` | 102 | Screen overlays and notification banners |
| `kCGHelpWindowLevel` | 200 | Help tooltips |
| `kCGScreenSaverWindowLevel` | 1000 | Lock screen and screensaver |
| `kCGMaximumWindowLevel` | 2147483647 | Hardware cursor |

### Ordering Modes (`CGSWindowOrderingMode`)
- `kCGSOrderAbove (1)`: Places window directly above reference window.
- `kCGSOrderBelow (-1)`: Places window directly below reference window.
- `kCGSOrderOut (0)`: Removes window from screen display (ordered out).

---

## 5. Window Movement and Ordering Groups

WindowServer provides native grouping primitives that allow multiple windows to be locked together:

### 5.1 Movement Groups (`CGSAddWindowToWindowMovementGroup`)
- **Signature**: `CGError CGSAddWindowToWindowMovementGroup(int32_t cid, uint32_t parentWid, uint32_t childWid)`
- **Mechanics**: Attaches `childWid` to `parentWid`. Any subsequent movement applied to `parentWid` (via `SLSMoveWindow` or `SLSTransactionMoveWindowWithGroup`) automatically translates `childWid` by the exact same delta `(dx, dy)`.
- **Detaching**: Call `CGSRemoveWindowFromWindowMovementGroup(cid, parentWid, childWid)`.

### 5.2 Ordering Groups (`CGSAddWindowToWindowOrderingGroup`)
- **Signature**: `CGError CGSAddWindowToWindowOrderingGroup(int32_t cid, uint32_t parentWid, uint32_t childWid, int32_t order)`
- **Mechanics**: Couples z-order operations so that bringing `parentWid` to front also brings `childWid` to front.
- **Detaching**: Call `CGSRemoveFromOrderingGroup(cid, wid)`.
- **Failure Safety**: Attempting to introduce cyclic grouping relationships returns `kCGErrorIllegalArgument`.

---

## 6. WindowServer Transaction Batching Mechanics

### 6.1 The Problem: Tearing and Compositor Flicker
When an application or window manager repositions multiple windows using individual immediate calls (`SLSMoveWindow`, `CGSOrderWindow`), WindowServer may composite intermediate states between calls, resulting in visible tearing, frame jitter, and layout flicker.

### 6.2 The Solution: `SLSTransaction` Batching Queue
SkyLight provides an atomic transaction pipeline:
```
   Client Process                                        WindowServer Compositor
┌──────────────────┐                                     ┌─────────────────────┐
│SLSTransaction    │                                     │                     │
│Create(cid)       │ ──> Allocates 16 KB Buffer          │                     │
│                  │                                     │                     │
│SLSTransaction    │                                     │                     │
│OrderWindow(...)  │ ──> Appends Opcode 0x01             │                     │
│                  │                                     │                     │
│SLSTransaction    │                                     │                     │
│SetTransform(...) │ ──> Appends Opcode 0x07             │                     │
│                  │                                     │                     │
│SLSTransaction    │                                     │                     │
│Commit(txn, sync) │ ──> Atomically flushes 16 KB buffer ──> Applies all state │
│                  │     over Mach IPC in single frame   │   mutations on next │
│                  │                                     │   vblank interval   │
└──────────────────┘                                     └─────────────────────┘
```

### 6.3 Transaction Step Lifecycle
1. **Creation**: `CFTypeRef txn = SLSTransactionCreate(cid)` allocates an internal 16,384-byte command queue buffer.
2. **Mutation Queueing**:
   - `SLSTransactionOrderWindow(txn, wid, order, relWid)`
   - `SLSTransactionSetWindowTransform(txn, wid, flags, 0, &transform)`
   - `SLSTransactionSetWindowAlpha(txn, wid, alpha)`
   - `SLSTransactionMoveWindowsToManagedSpace(txn, [wids], spaceID)`
3. **Atomic Flush**:
   - `SLSTransactionCommit(txn, 0)`: **Asynchronous commit**. Enqueues the buffer and returns immediately; WindowServer processes changes on the next vblank compositor tick.
   - `SLSTransactionCommit(txn, 1)`: **Synchronous commit**. Blocks the calling thread until WindowServer confirms frame swap completion.

### 6.4 Critical Calling Convention Pitfall: `CGAffineTransform*` Pointer Passing
- **Architecture ABI**: ARM64e / Apple Silicon.
- `CGAffineTransform` is a 48-byte structure consisting of 6 double-precision floats (`a, b, c, d, tx, ty`).
- `SLSTransactionSetWindowTransform` expects register `x4` to contain a **memory pointer** (`const CGAffineTransform *`), NOT register-spilled values.
- In Swift, invoking `@_silgen_name` must pass `UnsafePointer<CGAffineTransform>` or `inout CGAffineTransform`:
  ```swift
  var transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
  SLSTransactionSetWindowTransform(txn, wid, 0, 0, &transform)
  ```
  Passing by value compiles without warning in raw C/Swift headers but immediately crashes with `SIGSEGV` inside `_sigtramp` (`SLSTransactionSetWindowTransform + 184`) when WindowServer attempts to dereference register `x4`.

---

## 7. Swift 6 Memory-Safe Implementation Blueprint

For `dock_swift`:
1. **Low-Level Bridge (`DockBridge`)**:
   - Exposes clean C-ABI wrappers isolating Mach message structs and dynamic `dlsym` lookups.
   - Strictly enforces pointer passing for `CGAffineTransform` and `CGRect`.
2. **Safe Core (`DockCore`)**:
   - Implements `WindowServerConnection` providing sendable, thread-safe connection caching.
   - Implements `SpaceManager` for typed parsing of `SLSCopyManagedDisplaySpaces`.
   - Implements scoped transaction execution:
     ```swift
     try connection.withTransaction(synchronous: true) { txn in
         try txn.orderWindow(wid, mode: .above, relativeTo: 0)
         try txn.setAlpha(wid, alpha: 0.95)
     }
     ```

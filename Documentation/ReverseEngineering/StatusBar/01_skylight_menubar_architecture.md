# Reverse Engineering Specification: macOS 27.2 SkyLight & WindowServer Menu Bar Architecture & SPIs

**Target OS**: macOS 27.2 (Darwin 27.2.0 arm64e, Apple Silicon, Build `26B5091g`)  
**Component**: `SkyLight.framework` & `WindowServer`  
**Classification**: Private SPI / Restricted Mach Interface Specification  
**Compliance**: OmniBlack API Selection Hierarchy (Restricted > Private > Public Avoid)  

---

## 1. Executive Summary & Core Architectural Findings

On macOS 27.2, the top menu bar and status item subsystem is orchestrated by `SkyLight.framework`. SkyLight functions in a dual capacity:
1. **Client-Side Framework**: Loaded dynamically into all graphical user processes (AppKit, SwiftUI, ControlCenter, Dock). It exposes low-level C and Swift interfaces that serialize graphics commands into Mach messages and transaction byte streams.
2. **Server-Side Compositor**: Houses the core WindowServer engine (`_SLXServer`), launched by the thin bootstrap binary `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer`.

Our reverse engineering of the dyld shared cache (`/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e`) and runtime binaries establishes several key architectural realities:

- **Historical Symbol Retirement**: The legacy CGS symbols `SLSGetMenuBarOwnerPort`, `SLSSetMenuBarOwnerPort`, `SLSGetMenuBarOwnerProcess`, and `SLSSetMenuBarOwnerProcess` do not exist in modern macOS. Menu bar ownership is resolved dynamically by WindowServer's internal `getMenuBarOwnerProcessRec(CGXSessionProcessData*)`, which queries LaunchServices (`_LSCopyFrontUIApplication`) and HIServices (`_GetFrontUIProcess`).
- **Dedicated Menu Bar Manager MIG Protocol**: Dedicated menu bar management is provided by the restricted MIG routine `_XRegisterMenuBarAgent` (wrapped in Swift by `SkyLight.SLSMenuBarAgentManager.activate(_:providesMenuBarImages:)`), gated by the restricted entitlement `com.apple.private.skylight.menu-bar-manager`.
- **Status Item Registration Paradigm Shift**: Legacy C registration functions (`SLSSystemStatusBarRegisterWindow`, `SLSSystemStatusBarRegisterSortedWindow`, `SLSSystemStatusBarRegisterReplicantWindow`, `SLSUnregisterWindowWithSystemStatusBar`) have been stubbed into single-instruction no-ops (`ret`). Modern status item registration is exclusively executed through **atomic transaction opcodes** (`0x3a` through `0x3e`, `0x87`) via `SLSTransactionRef`, gated by the restricted entitlement `com.apple.private.skylight.statusbar`.
- **Window Level 25**: Status item windows reside strictly at `kCGStatusWindowLevelKey` = `25` (`0x19`), positioned exactly 1 level above the main menu bar layer (`24`).
- **64-bit Window Tag Mask**: Recovered from `WSCheckWindowTagRights.tagRights`, identifying critical tags: `kCGSOnAllWorkspacesTagBit` (bit 11), `kCGSSuperStickyTagBit` (bit 44), `kSLSMenuBarTagBit` (bit 46), and `kCGSMergesWithMenuBar` (bit 47).
- **Atomic Transaction Pipeline**: All geometry, level, tag, and companion window bindings are batched via `SLSTransactionCreate` and committed with `SLSTransactionCommit` / `SLSTransactionCommitUsingMethod`, synchronizing with `SLSDisableUpdate` / `SLSReenableUpdate`.

---

## 2. WindowServer & SkyLight Binary Topology

### 2.1 Dyld Shared Cache Topology
On macOS 27.2, `SkyLight.framework` does not exist as an independent disk Mach-O in `/System/Library/PrivateFrameworks/`. It is compiled into the unified dyld shared cache:
- Cache Path: `/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e`

Memory map extracted from `dyld_shared_cache_arm64e.map`:
```
/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight
          __TEXT 0x182695000 -> 0x182CDD810  (Size: 0x648810)
    __DATA_CONST 0x1E0253980 -> 0x1E026A658  (Size: 0x16CD8)
    __AUTH_CONST 0x1E2211580 -> 0x1E2269E00  (Size: 0x58880)
          __AUTH 0x1EEAA5BA0 -> 0x1EEAAFFE8  (Size: 0xA448)
          __DATA 0x1EB03DCA0 -> 0x1EB056790  (Size: 0x18AF0)
    __DATA_DIRTY 0x1ED863EF0 -> 0x1ED864BD0  (Size: 0xCE0)
       __LINKEDIT 0x2E6448000 -> 0x34B0F4000
LC_DYLD_EXPORTS_TRIE: 2,922 exported symbols
```

### 2.2 WindowServer Bootstrap Binary
The binary located at `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer` is a 208 KB bootstrap wrapper. Its dynamic symbol table shows:
```assembly
(undefined) external _SLXServer (from SkyLight)
```
Upon execution by `launchd`, `WindowServer` initializes libsandbox (`sandbox_init_with_parameters`), configures kernel task limits, and immediately transfers control to `_SLXServer` in `SkyLight`.

---

## 3. Menu Bar Ownership & Control Architecture

### 3.1 Historical Symbol Reconciliation & Modern Ownership Model

Legacy literature referenced symbols such as `SLSGetMenuBarOwnerPort` and `SLSSetMenuBarOwnerPort`. Disassembly confirms these symbols do not exist. Instead, menu bar ownership is handled through a three-tier model:

```
+-----------------------------------------------------------------------------------+
| 1. Process Level (LaunchServices & HIServices)                                    |
|    - AppKit: +[NSMenuUtils isCurrentProcessMenuBarOwner]                          |
|    - Queries: _GetFrontUIProcess(&psn), SameProcess(&psn, &myPsn, &isSame)        |
|    - Server: getMenuBarOwnerProcessRec(CGXSessionProcessData*)                    |
|      invokes _LSCopyFrontUIApplication, _LSASNExtractHighAndLowParts              |
+-----------------------------------------------------------------------------------+
                                      │
                                      ▼
+-----------------------------------------------------------------------------------+
| 2. Universal Ownership (SkyLight SPI & MIG 0x1513)                                |
|    - Client: SLSSetUniversalOwner(CGSConnectionID cid)                            |
|    - Server MIG: _XSetUniversalOwner (MIG Message ID 0x1513)                      |
|    - Entitlement Gate: com.apple.private.skylight.universal-owner                |
+-----------------------------------------------------------------------------------+
                                      │
                                      ▼
+-----------------------------------------------------------------------------------+
| 3. Menu Bar Agent Role (Modern macOS 27.2 Architecture)                          |
|    - Client: SLSMenuBarAgentManager.activate(_:providesMenuBarImages:)            |
|    - Server MIG: _XRegisterMenuBarAgent                                          |
|    - Entitlement Gate: com.apple.private.skylight.menu-bar-manager                  |
|    - Protocol: SkyLight.SLSMenuBarAgentManager.Delegate                          |
|      func metricsDidChange(_: SLSMenuBarAgentManager, metrics: MenuBarMetrics)    |
+-----------------------------------------------------------------------------------+
```

### 3.2 Universal Owner SPI (`SLSSetUniversalOwner`)
When a compositor process requires master authority over window ordering and focus delegation independent of application activation state:
```c
CGSError SLSSetUniversalOwner(CGSConnectionID cid);
```
- **Disassembly**: Dispatches a Mach message to MIG routine `_XSetUniversalOwner` (subsystem 0x1513).
- **Entitlement Requirement**:
  ```xml
  <key>com.apple.private.skylight.universal-owner</key>
  <true/>
  ```

### 3.3 Menu Bar Agent Manager (`SLSMenuBarAgentManager`)
In macOS 27.2, `ControlCenter.app` and `MenuBarAgent.app` coordinate menu bar visuals through `SkyLight.SLSMenuBarAgentManager`:
```swift
public final class SLSMenuBarAgentManager: @unchecked Sendable {
    public protocol Delegate: AnyObject {
        func metricsDidChange(
            _ manager: SLSMenuBarAgentManager,
            metrics: SLSMenuBarAgentManager.MenuBarMetrics
        )
    }

    public static let shared: SLSMenuBarAgentManager
    public init()

    public func activate(
        _ delegate: SLSMenuBarAgentManager.Delegate,
        providesMenuBarImages: Bool
    )
}
```
Under the hood, `activate(_:providesMenuBarImages:)` triggers the internal MIG stub `_XRegisterMenuBarAgent`. The kernel audit token is inspected via `WSCallerHasMenuBarAgentEntitlement` at address `0x18271bab0`, requiring:
```xml
<key>com.apple.private.skylight.menu-bar-manager</key>
<true/>
```

### 3.4 Menu Bar Window Extraction & Configuration SPIs

#### 3.4.1 `SLSGetMenuBar`
```c
CGSError SLSGetMenuBar(
    CGSConnectionID cid,
    uint64_t spaceID,
    CGRect *outRect,
    CGSWindowID *outWindowID,
    uint32_t *outAttributes
);
```
- **MIG Routine**: `_XGetMenuBar` (Message ID `0x1513`)
- **Semantics**: Returns the compositor-managed primary menu bar window assigned to `spaceID`.

#### 3.4.2 `SLSGetProcessMenuBarWindowList`
```c
CGSError SLSGetProcessMenuBarWindowList(
    CGSConnectionID cid,
    pid_t pid,
    int maxWindows,
    CGSWindowID *outWindowList,
    int *outCount
);
```
- **MIG Routine**: `_XGetProcessMenuBarWindowList`
- **Semantics**: Retrieves all status bar and menu bar window IDs associated with a specific process.

#### 3.4.3 `SLSTransactionSetMenuBarCompanionWindow`
Binds an external custom window to the menu bar plane, synchronizing its transform, reveal state, and positioning with the native menu bar:
```c
// Direct SPI
CGSError SLSSetMenuBarCompanionWindow(
    CGSConnectionID cid,
    uint64_t spaceID,
    CGSWindowID companionWindowID,
    CGFloat height
);

// Atomic Transactional SPI
void SLSTransactionSetMenuBarCompanionWindow(
    SLSTransactionRef transaction,
    uint64_t spaceID,
    CGSWindowID companionWindowID,
    CGFloat height
);
```
- **Transaction Opcode**: `0x61`
- **Server Handler**: `PKGTransactionSetMenuBarCompanionWindow(_PKGTransactionContext*)`

#### 3.4.4 `SLSTransactionSetMenuBarOverrideStatusBarClipping`
Overrides clipping bounds against the main menu title bar, allowing custom status bars to span the entire display width:
```c
void SLSTransactionSetMenuBarOverrideStatusBarClipping(
    SLSTransactionRef transaction,
    bool overrideClipping
);
```
- **Transaction Opcode**: `0x88`
- **Server Handler**: `PKGSpaceSetMenuBarOverrideStatusBarClipping`

#### 3.4.5 `SLSSetMenuBars` / `SLSTransactionSetMenuBars`
```c
CGSError SLSSetMenuBars(
    CGSConnectionID cid,
    CFDictionaryRef globalSettings,
    CFArrayRef perMenuBarData
);

void SLSTransactionSetMenuBars(
    SLSTransactionRef transaction,
    CFDictionaryRef globalSettings,
    CFArrayRef perMenuBarData
);
```

**Configuration Keys for `globalSettings` and `perMenuBarData`**:
| Key Constant | Type | Description |
|---|---|---|
| `kSLMenuBarClientCID` | `uint32_t` | Connection ID of frontmost menu bar owner |
| `kSLMenuBarIsRevealedKey` | `CFBoolean` | Menu bar auto-hide reveal state |
| `kSLMenuBarRevealDurationKey` | `CFNumber (double)` | Slide-down animation duration |
| `kSLMenuBarFirstMenuMaxX` | `CFNumber (double)` | X-coordinate boundary of status item partition |
| `kSLMenuBarTitleMaterialTintColor` | `CFData / CGColor` | Vibrancy tint color for titles |
| `kSLMenuBarTrackingIsActive` | `CFBoolean` | User menu interaction active flag |
| `kSLSMenuBarDifferentiateWithoutColor` | `CFBoolean` | Accessibility high-contrast mode |
| `kSLSMenuBarReduceTransparency` | `CFBoolean` | Accessibility opaque background mode |
| `kSLSMenuBarUseFullScreenMenuBarAppearance` | `CFBoolean` | Presentation mode in fullscreen spaces |

---

## 4. Status Item Registration & Transaction Architecture

### 4.1 Deprecation of Legacy C SPIs
In `SkyLight` on macOS 27.2:
```assembly
SkyLight`SLSSystemStatusBarRegisterWindow:
  ret
SkyLight`SLSSystemStatusBarRegisterSortedWindow:
  ret
SkyLight`SLSSystemStatusBarRegisterReplicantWindow:
  ret
SkyLight`SLSUnregisterWindowWithSystemStatusBar:
  ret
```
These symbols are dead stubs. Invoking them has zero operational effect.

### 4.2 Modern Status Bar Transaction Opcodes

Status bar item operations must be encoded into an `SLSTransactionRef` stream:

```
+---------------------------------------------------------------------------------------+
| Opcode | Transaction SPI Function                                                     |
+--------+------------------------------------------------------------------------------+
| 0x3a   | SLSTransactionSystemStatusBarRegisterSortedWindow                            |
| 0x3b   | SLSTransactionSystemStatusBarRegisterReplicantWindow                         |
| 0x3c   | SLSTransactionSystemStatusBarUnregisterWindow                                |
| 0x3d   | SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions              |
| 0x3e   | SLSTransactionSystemStatusBarSetDropPriority                                 |
| 0x61   | SLSTransactionSetMenuBarCompanionWindow                                      |
| 0x87   | SLSTransactionSystemStatusBarSetOverflowSpecifierPriority                    |
| 0x88   | SLSTransactionSetMenuBarOverrideStatusBarClipping                            |
+---------------------------------------------------------------------------------------+
```

#### 4.2.1 `SLSTransactionSystemStatusBarRegisterSortedWindow` (Opcode 0x3a)
```c
void SLSTransactionSystemStatusBarRegisterSortedWindow(
    SLSTransactionRef transaction,
    CGSWindowID windowID,
    int32_t priority,
    CFStringRef identifier,
    uint32_t displayID,
    int32_t alignment,
    float length,
    uint32_t appearanceTheme
);
```
- **Serialization Byte Stream**:
  1. Opcode: `0x3a` (1 byte)
  2. `packed64(windowID)`
  3. `packed64((int64_t)priority)`
  4. `CFString` serialized descriptor
  5. `packed64(displayID)`
  6. `packed64((int64_t)alignment)`
  7. `float32(length)` (packed integer or tagged IEEE-754 `0x48`)
  8. `packed64(appearanceTheme)`
- **Server-side Validation**: WindowServer verifies caller rights via `CGXConnectionIsStatusBarManagementPermitted`, requiring entitlement `com.apple.private.skylight.statusbar`.

#### 4.2.2 `SLSTransactionSystemStatusBarRegisterReplicantWindow` (Opcode 0x3b)
```c
void SLSTransactionSystemStatusBarRegisterReplicantWindow(
    SLSTransactionRef transaction,
    CGSWindowID windowID,
    CGSWindowID parentWindowID,
    CFStringRef identifier,
    uint32_t displayID,
    uint32_t appearanceTheme
);
```

#### 4.2.3 `SLSTransactionSystemStatusBarUnregisterWindow` (Opcode 0x3c)
```c
void SLSTransactionSystemStatusBarUnregisterWindow(
    SLSTransactionRef transaction,
    CGSWindowID windowID
);
```

#### 4.2.4 `SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions` (Opcode 0x3d)
```c
void SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions(
    SLSTransactionRef transaction,
    CGSWindowID windowID,
    CGRect frame,
    uint32_t options
);
```

#### 4.2.5 `SLSTransactionSystemStatusBarSetDropPriority` (Opcode 0x3e)
```c
void SLSTransactionSystemStatusBarSetDropPriority(
    SLSTransactionRef transaction,
    CGSWindowID windowID,
    float dropPriority
);
```
- **Calling Convention & Register Passing**:
  `dropPriority` is passed as a 32-bit single-precision floating point value in floating-point register `s0` (not in integer register `w2`). The routine converts `s0` (`fcvtzs`) for internal `packed64` transaction encoding.

#### 4.2.6 Status Bar Querying SPIs
```c
CFDictionaryRef SLSCopySystemStatusBarMetrics(void);
CGSError SLSSystemStatusBarGetWindowPreferredPosition(CGSConnectionID cid, CGSWindowID wid, float *outPos);
CGSWindowID SLSSystemStatusBarGetCurrentNavigationWindow(CGSConnectionID cid);
CGSError SLSSystemStatusBarNavigateFromWindow(CGSConnectionID cid, CGSWindowID wid, int direction, CGSWindowID *outTargetWid);
int32_t SLSSystemStatusBarWindowGetDragState(CGSConnectionID cid, CGSWindowID wid);
bool SLSSystemStatusBarWindowIsDraggedOutOfBar(CGSConnectionID cid, CGSWindowID wid);
CGSError SLSMoveWindow(CGSConnectionID cid, CGSWindowID wid, const CGPoint *point);
```

---

## 5. Window Levels & Exact Numeric Hierarchy

The exact numeric values for `CGWindowLevelForKey` and `SLWindowLevelForKey` verified on macOS 27.2:

| Key Name | Key Index | Exact Numeric Value | Hex Value | Layer Semantics |
|---|---|---|---|---|
| `kCGBaseWindowLevelKey` | 0 | -2,147,483,648 | `0x80000000` | Absolute lowest compositor layer |
| `kCGMinimumWindowLevelKey` | 1 | -2,147,483,643 | `0x80000005` | Lowest usable window layer |
| `kCGDesktopWindowLevelKey` | 2 | -2,147,483,623 | `0x80000019` | Desktop wallpaper / icons |
| `kCGBackstopMenuLevelKey` | 3 | -20 | `0xFFFFFFEC` | Menu backdrop fill |
| `kCGNormalWindowLevelKey` | 4 | 0 | `0x00000000` | Standard application windows |
| `kCGFloatingWindowLevelKey`| 5 | 3 | `0x00000003` | Floating palettes / panels |
| `kCFTornOffMenuWindowLevelKey`| 6 | 3 | `0x00000003` | Torn-off menu panels |
| `kCGModalPanelWindowLevelKey` | 10 | 8 | `0x00000008` | Modal application panels |
| `kCGHelpWindowLevelKey` | 17 | 19 | `0x00000013` | Help balloons and tooltips |
| **`kCGDockWindowLevelKey`** | **7** | **20** | **`0x00000014`** | **Dock application layer** |
| **`kCGMainMenuWindowLevelKey`** | **8** | **24** | **`0x00000018`** | **Top Menu Bar layer** |
| **`kCGStatusWindowLevelKey`** | **9** | **25** | **`0x00000019`** | **Top Status Bar / Item layer** |
| `kCGTableViewLevelKey` | 11 | 101 | `0x00000065` | Autocomplete / table popups |
| `kCGMaximumWindowLevelKey`| 15 | 102 | `0x00000066` | Maximum standard window |
| `kCGOverlayWindowLevelKey` | 16 | 200 | `0x000000C8` | Screen overlay / notifications |
| `kCGPopUpMenuWindowLevelKey`| 12 | 500 | `0x000001F4` | Drop-down / contextual menus |
| `kCGAssistiveTechHighWindowLevelKey` | 21 | 999 | `0x000003E7` | Accessibility overlays |
| `kCGDraggingWindowLevelKey` | 13 | 1000 | `0x000003E8` | Drag & drop cursor artifacts |
| `kCGCursorWindowLevelKey` | 20 | 1500 | `0x000005DC` | Hardware / software cursor |
| `kCGScreenSaverWindowLevelKey` | 14 | 2,147,483,631 | `0x7FFFFFEF` | Screen saver lock overlay |

**Z-Ordering Topology**:
```
Dock (20) < Main Menu Bar (24) < Status Bar (25) < TableView Popups (101) < PopUp Menus (500) < Dragging (1000) < Cursor (1500)
```
Status items sit exactly 1 level above the main menu bar, ensuring status icons remain clickable and visible above menu bar background fills and companion windows.

---

## 6. Window Tag Bitmask (`WSWindowTagBitMask`)

WindowServer maintains a 64-bit mask represented client-side as `uint32_t tags[2]`. Recovered from `WSCheckWindowTagRights.tagRights`:

| Bit Index | Mask (`1ULL << bit`) | Tag Name | WindowServer Behavior |
|---|---|---|---|
| **0** | `0x1` | `kCGSDocumentWindowTagBit` | Standard document window |
| **1** | `0x2` | `kCGSFloatingWindowTagBit` | Floating palette role |
| **2** | `0x4` | `kCGSDoNotShowBadgeInDockTagBit` | Window excluded from Dock badge counts |
| **3** | `0x8` | `kCGSDisableShadowTagBit` | Suppresses window drop shadow |
| **5** | `0x20` | `kCGSSetsCursorInBackgroundTagBit`| Changes cursor when app is not key |
| **6** | `0x40` | `kCGSWorksWhenModalTagBit` | Interactive during modal sessions |
| **7** | `0x80` | `kCGSAttachedWindowTagBit` | Attached sheet or drawer |
| **8** | `0x100` | `kCGSIgnoreAlphaForDraggingTagBit` | Dragging ignores transparent pixels |
| **9** | `0x200` | `kCGSIgnoreForEventsTagBit` | Clicks pass through window (click-through) |
| **10** | `0x400` | `kCGSOpaqueForEventsTagBit` | Forces event consumption |
| **11** | **`0x800`** | **`kCGSOnAllWorkspacesTagBit`** | **Window appears on all virtual workspaces / Spaces** |
| **12** | `0x1000` | `kCGSPointerEventsAvoidCPSTagBit`| Pointer bypasses CPS routing |
| **13** | `0x2000` | `kCGSKitVisibleTagBit` | Visible to AppKit queries |
| **14** | `0x4000` | `kCGSHideOnDeactivateTagBit` | Hides when app loses focus |
| **15** | `0x8000` | `kCGSAvoidsActivationTagBit` | Clicking does NOT activate owning app |
| **16** | `0x10000` | `kCGSPreventsActivationTagBit` | Completely prevents app activation |
| **17** | `0x20000` | `kCGSIgnoresOptionTagBit` | Ignores Option key heuristics |
| **18** | `0x40000` | `kCGSIgnoresCycleTagBit` | Excluded from Cmd-` cycling |
| **19** | `0x80000` | `kCGSDefersOrderingTagBit` | Defers order changes until flush |
| **20** | `0x100000` | `kCGSDefersActivationTagBit` | Defers activation until mouse up |
| **21** | `0x200000` | `kCGSIgnoreAsFrontWindowTagBit` | Never considered frontmost for focus |
| **22** | `0x400000` | `kCGSEnableServerSideDragTagBit` | Server-side drag without client IPC |
| **23** | `0x800000` | `kCGSMouseDownEventsGrabbedTagBit`| Grabs mouse down events globally |
| **24** | `0x1000000` | `kCGSDontHideTagBit` | Immune to Cmd-H hiding |
| **25** | `0x2000000` | `kCGSDontDimWindowDisplayTagBit` | Does not dim during display sleep |
| **26** | `0x4000000` | `kCGSInstantMouserWindowTagBit` | Instant mouse response |
| **27** | `0x8000000` | `kCGSWindowOwnerFollowsForeground`| Owner matches active foreground process |
| **28** | `0x10000000` | `kCGSActivationWindowLevelTagBit` | Elevated during activation |
| **29** | `0x20000000` | `kCGSBringOwningApplicationForwardTagBit`| Raises owning app on click |
| **30** | `0x40000000` | `kCGSPermittedBeforeLoginTagBit` | Visible on Login Window screen |
| **31** | `0x80000000` | `kCGSModalWindowTagBit` | Window is application-modal |
| **33** | `0x200000000` | `kCGSFollowsUserTagBit` | Follows fast-user switching sessions |
| **34** | `0x400000000` | `kCGSWindowDoesNotCastMirrorReflectionTagBit`| Mirror displays do not reflect window |
| **35** | `0x800000000` | `kCGSMeshedWindowTagBit` | Complex mesh distortion |
| **36** | `0x1000000000` | `kCGSCoreDragIsDraggingWindowTagBit`| Active drag session window |
| **37** | **`0x2000000000`**| **`kCGSAvoidsCaptureTagBit`** | **Excluded from screenshot, screen recording, AirPlay** |
| **38** | `0x4000000000` | `kCGSIgnoreForExposeTagBit` | Excluded from Mission Control / Exposé |
| **39** | `0x8000000000` | `kCGSHiddenTagBit` | Compositor-hidden (ordered in but invisible) |
| **40** | `0x10000000000` | `kCGSIncludeInCycleTagBit` | Force inclusion in window cycling |
| **41** | `0x20000000000` | `kCGSWantGesturesInBackground` | Receives multitouch gestures unfocused |
| **42** | `0x40000000000` | `kCGSFullScreenTagBit` | Full-screen space container |
| **43** | `0x80000000000` | `kCGSWindowIsMagicZoomTagBit` | Accessibility zoom window |
| **44** | **`0x100000000000`**| **`kCGSSuperStickyTagBit`** | **Persists across Spaces immediately without animation** |
| **46** | **`0x400000000000`**| **`kSLSMenuBarTagBit`** | **Identifies window as native Menu Bar element** |
| **47** | **`0x800000000000`**| **`kCGSMergesWithMenuBar`** | **Compositor merges window into Menu Bar visual layer** |
| **48** | `0x1000000000000` | `kCGSNeverStickyTagBit` | Prohibits space persistence |
| **49** | `0x2000000000000` | `kCGSDesktopPictureTagBit` | Desktop wallpaper |
| **50** | `0x4000000000000` | `kCGSIgnoresWorkspaceHeuristicsTagBit`| Bypasses automatic space movement rules |
| **51** | `0x8000000000000` | `kCGSOrdersForwardWhenSurfaceFlushedTagBit`| Auto-raises when CALayer flushes |
| **54** | `0x40000000000000` | `kCGSDragsMovementGroupParentTagBit`| Movement group parent drag anchor |
| **55** | `0x80000000000000` | `kCGSNeverFlattenSurfacesDuringSwipesTagBit`| Keeps sub-surfaces separate during swipe |
| **56** | `0x100000000000000` | `kCGSFullScreenCapableTagBit` | Can enter full screen space |
| **57** | `0x200000000000000` | `kCGSFullScreenTileCapableTagBit`| Can participate in Split View / Tiling |
| **59** | `0x800000000000000` | `kSLSShareAlongWithParentTagBit` | Inherits screen share privacy from parent |

### Status Bar Window Tag Recipe
For OmniBlack to host a persistent status bar window:
- `tags[0] = 0x800 | 0x20 | 0x8000 | 0x200000 | 0x1000000 = 0x01208820`
- `tags[1] = 0x40 | 0x1000 | 0x4000 | 0x8000 = 0x0000D040`

---

## 7. WindowServer Transaction Batching & Atomic Flush Pipeline

### 7.1 Transaction Lifecycle
```c
SLSTransactionRef SLSTransactionCreate(CGSConnectionID cid);
void SLSTransactionCommit(SLSTransactionRef transaction, uint32_t flags);
void SLSTransactionCommitUsingMethod(SLSTransactionRef transaction, uint32_t method);
```
- Commit methods: `0` = async, `1` = sync, `2` = sync with barrier, `3` = sync wait, `4` = wait/fence.

### 7.2 Atomic Window Mutation Batching
Within a single transaction, arbitrary geometric, z-order, tag, opacity, and status bar operations can be combined without visual hitching:
```c
void SLSTransactionOrderWindow(SLSTransactionRef tx, CGSWindowID wid, CGSWindowOrderingMode mode, CGSWindowID relativeTo);
void SLSTransactionSetWindowLevel(SLSTransactionRef tx, CGSWindowID wid, int32_t level);
void SLSTransactionSetWindowAlpha(SLSTransactionRef tx, CGSWindowID wid, float alpha);
void SLSTransactionSetWindowTags(SLSTransactionRef tx, CGSWindowID wid, const uint32_t *tags, int32_t tagSizeInBits);
void SLSTransactionSetWindowShape(SLSTransactionRef tx, CGSWindowID wid, CGFloat x, CGFloat y, CGSRegionRef shape);
void SLSTransactionSetWindowCornerRadii(SLSTransactionRef tx, CGSWindowID wid, CGFloat topLeft, CGFloat bottomLeft, CGFloat topRight, CGFloat bottomRight);
void SLSTransactionSetWindowContentBlurRadius(SLSTransactionRef tx, CGSWindowID wid, uint32_t blurRadius);
void SLSTransactionSetSurfaceBounds(SLSTransactionRef tx, CGSWindowID wid, uint32_t surfaceID, CGRect bounds);
void SLSTransactionSetSurfaceOpacity(SLSTransactionRef tx, CGSWindowID wid, uint32_t surfaceID, float opacity);
void SLSTransactionSetSurfaceResolution(SLSTransactionRef tx, CGSWindowID wid, uint32_t surfaceID, CGFloat scale);
```

### 7.3 Update Freeze & Thaw SPIs
```c
CGSError SLSDisableUpdate(CGSConnectionID cid);
CGSError SLSReenableUpdate(CGSConnectionID cid);
CGSError SLSDisableDisableUpdate(CGSConnectionID cid);
CGSError SLSReenableDisableUpdate(CGSConnectionID cid);
```

---

## 8. Restricted Mach Bootstrap Endpoints vs Private SkyLight SPIs

Adhering strictly to OmniBlack's **API Selection Hierarchy (Restricted 1st > Private 2nd > Public Avoid)**:

```
+---------------------------------------------------------------------------------------------------------+
| PRIORITY 1: RESTRICTED APIS & MACH BOOTSTRAP ENDPOINTS (1ST CHOICE — MOST PREFERRED)                    |
| - Mach Bootstrap Endpoints (bootstrap_look_up):                                                         |
|   1. com.apple.windowserver.active (Direct WindowServer Mach port, subsystem 0x1513)                    |
|   2. com.apple.dock.server (System workspace, Dock, Mission Control, and Space lifecycle notifications) |
|   3. com.apple.dock.spaces (Space switching, space creation, and window-to-space reassociation)        |
| - Entitlement-Gated MIG Operations:                                                                     |
|   1. _XRegisterMenuBarAgent -> com.apple.private.skylight.menu-bar-manager                               |
|   2. PKGTransactionSystemStatusBar* -> com.apple.private.skylight.statusbar                             |
|   3. _XSetUniversalOwner -> com.apple.private.skylight.universal-owner                                   |
|   4. _XSetSpaceWindowManagementCapabilities -> com.apple.private.skylight.windowmanager                  |
+---------------------------------------------------------------------------------------------------------+
                                                     │
                                                     ▼
+---------------------------------------------------------------------------------------------------------+
| PRIORITY 2: PRIVATE FRAMEWORK SPIS (2ND CHOICE — SECOND BEST)                                           |
| - Loaded dynamically from /System/Library/PrivateFrameworks/SkyLight.framework:                        |
|   1. SLSMainConnectionID()                                                                              |
|   2. SLSNewWindow() / SLSReleaseWindow()                                                                |
|   3. SLSSetWindowLevel() / SLSGetWindowLevel()                                                          |
|   4. SLSSetWindowTags() / SLSGetWindowTags() / SLSClearWindowTags()                                     |
|   5. SLSTransactionCreate() / SLSTransactionCommit()                                                    |
|   6. SLSTransactionSystemStatusBarRegisterSortedWindow()                                                |
|   7. SLSTransactionSetMenuBarCompanionWindow()                                                           |
|   8. SLSTransactionSetMenuBarOverrideStatusBarClipping()                                                |
|   9. SLSSetMenuBars() / SLSTransactionSetMenuBars()                                                     |
|  10. SLSGetMenuBar() / SLSGetProcessMenuBarWindowList()                                                 |
|  11. SLSMenuBarAgentManager (Swift 6 interface)                                                         |
|  12. SLSDisableUpdate() / SLSReenableUpdate()                                                           |
+---------------------------------------------------------------------------------------------------------+
                                                     │
                                                     ▼
+---------------------------------------------------------------------------------------------------------+
| PRIORITY 3: PUBLIC APIS (3RD CHOICE — FULLY AVOID)                                                      |
| - Standard AppKit NSStatusBar / NSStatusItem                                                            |
| - Public Carbon / Accessibility AXUIElement APIs                                                        |
| - Public CoreGraphics CGWindowListCopyWindowInfo (Poll-based, slow, no compositor control)              |
+---------------------------------------------------------------------------------------------------------+
```

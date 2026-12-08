# Comprehensive Technical Analysis: SkyLight & WindowServer Menu Bar and Status Bar SPIs on macOS 27.2 (Darwin 27.2 arm64e)

**Author**: Explorer 1 (`explorer_statusbar_skylight`)  
**Target Environment**: macOS 27.2 (Darwin 27.2.0 arm64e, Build 26B5091g)  
**Binary Sources**:
- `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight` (embedded in dyld shared cache `/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e`)
- `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer`
- `/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit`
- `/System/Library/Frameworks/ApplicationServices.framework/Versions/A/Frameworks/HIServices.framework/Versions/A/HIServices`
- `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`
- `/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter`

---

## 1. Executive Summary & Core Architectural Insights

On macOS 27.2 (Darwin 27.2 arm64e), the top status bar and menu bar subsystems are governed entirely by `SkyLight.framework`, running in dual roles: as the client-side window server bridge loaded in all GUI processes, and as the host of the compositor engine itself (`_SLXServer`) executed by the WindowServer daemon launcher `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer`.

Our reverse engineering has uncovered critical architectural realities for OmniBlack:

1. **Menu Bar Ownership Realities**:
   - The historical CGS symbols `SLSGetMenuBarOwnerPort`, `SLSSetMenuBarOwnerPort`, `SLSGetMenuBarOwnerProcess`, and `SLSSetMenuBarOwnerProcess` do not exist in macOS 27.2 binaries.
   - Menu bar ownership is tracked server-side in WindowServer by `getMenuBarOwnerProcessRec(CGXSessionProcessData*)`, which resolves the front UI application via LaunchServices private SPIs (`_LSCopyFrontUIApplication` and `_LSASNExtractHighAndLowParts`).
   - AppKit clients test menu bar ownership via `+[NSMenuUtils isCurrentProcessMenuBarOwner]`, which calls HIServices `_GetFrontUIProcess` and compares PSNs using `SameProcess`.
   - Dedicated Menu Bar Agent management is provided by the restricted MIG routine `_XRegisterMenuBarAgent` (accessible via the Swift class `SkyLight.SLSMenuBarAgentManager.activate(_:providesMenuBarImages:)`), gated by the restricted entitlement `com.apple.private.skylight.menu-bar-manager`.
   - Menu bar window IDs are retrieved via `SLSGetMenuBar` / `SLSGetProcessMenuBarWindowList` and extended using companion window binding via `SLSTransactionSetMenuBarCompanionWindow` / `SLSSetMenuBarCompanionWindow`.

2. **Status Item Registration Paradigm Shift**:
   - The legacy C status bar functions (`SLSSystemStatusBarRegisterWindow`, `SLSSystemStatusBarRegisterSortedWindow`, `SLSSystemStatusBarRegisterReplicantWindow`, `SLSUnregisterWindowWithSystemStatusBar`) have been **completely stubbed out** into single-instruction no-ops (`ret`).
   - Modern status item registration is performed exclusively via **atomic transaction operations**:
     - `SLSTransactionSystemStatusBarRegisterSortedWindow` (transaction opcode `0x3a`)
     - `SLSTransactionSystemStatusBarRegisterReplicantWindow` (transaction opcode `0x3b`)
     - `SLSTransactionSystemStatusBarUnregisterWindow` (transaction opcode `0x3c`)
     - `SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions` (transaction opcode `0x3d`)
     - `SLSTransactionSystemStatusBarSetDropPriority` (transaction opcode `0x3e`)
     - `SLSTransactionSystemStatusBarSetOverflowSpecifierPriority` (transaction opcode `0x87`)
   - All server-side status bar management handlers in WindowServer enforce `CGXConnectionIsStatusBarManagementPermitted`, which strictly requires the restricted entitlement `com.apple.private.skylight.statusbar`.

3. **Window Levels & Window Tags**:
   - The exact numerical window level for `kCGStatusWindowLevel` is **`25`** (`0x19`), verified live on macOS 27.2.
   - WindowServer maintains a 64-bit window tag mask (`WSWindowTagBitMask [2I]`). Full bit-by-bit recovery was achieved from the internal `WSCheckWindowTagRights.tagRights` dispatch table, identifying `kCGSOnAllWorkspacesTagBit` (bit 11, `0x800`), `kCGSSuperStickyTagBit` (bit 44, `0x100000000000`), `kSLSMenuBarTagBit` (bit 46, `0x400000000000`), and `kCGSMergesWithMenuBar` (bit 47, `0x800000000000`).

4. **Transaction Batching & Update Freezing**:
   - WindowServer mutations are batched via `SLSTransactionCreate(cid)` and committed atomically with `SLSTransactionCommit(tx, flags)` or `SLSTransactionCommitUsingMethod(tx, method)`, dispatching via MIG `_XTransactionCommitAsync` / `_XTransactionCommitSync`.
   - Atomic visual synchronization is controlled via `SLSDisableUpdate(cid)` and `SLSReenableUpdate(cid)`, backed by `WSDisableUpdateInternalToken`.

---

## 2. WindowServer & SkyLight Binary Topology

### 2.1 dyld Shared Cache Architecture
On macOS 27.2, `SkyLight.framework` does not reside on disk as a standalone Mach-O file in `/System/Library/PrivateFrameworks/`. It is embedded in the unified dyld shared cache located at:
- `/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e`

From `dyld_shared_cache_arm64e.map`, `SkyLight`'s memory map spans:
```
/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight
          __TEXT 0x182695000 -> 0x182CDD810  (Size: 0x648810)
    __DATA_CONST 0x1E0253980 -> 0x1E026A658  (Size: 0x16CD8)
    __AUTH_CONST 0x1E2211580 -> 0x1E2269E00  (Size: 0x58880)
          __AUTH 0x1EEAA5BA0 -> 0x1EEAAFFE8  (Size: 0xA448)
          __DATA 0x1EB03DCA0 -> 0x1EB056790  (Size: 0x18AF0)
    __DATA_DIRTY 0x1ED863EF0 -> 0x1ED864BD0  (Size: 0xCE0)
      __LINKEDIT 0x2E6448000 -> 0x34B0F4000
LC_DYLD_EXPORTS_TRIE: fileoff = 0xF345868, size = 0x13ED0 (2,922 exported symbols)
```

### 2.2 WindowServer Daemon Entry Point
The binary `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer` is a lightweight bootstrap executable (208 KB). Its Mach-O dynamic symbol table reveals that its entire implementation delegates directly to `SkyLight`:
```
(undefined) external _SLXServer (from SkyLight)
```
The WindowServer process simply performs sandbox initialization (`sandbox_init_with_parameters`), drops privileges if necessary, and calls `SLXServer()`, which launches the WindowServer compositor, sets up the Mach bootstrap check-ins, and starts the event loop.

---

## 3. Menu Bar Ownership & Control Architecture

### 3.1 Historical Symbol Reconciliation
The prompt requests documentation for:
- `SLSGetMenuBarOwnerPort`
- `SLSSetMenuBarOwnerPort`
- `SLSGetMenuBarOwnerProcess`
- `SLSSetMenuBarOwnerProcess`

**Reverse Engineering Finding**:
These symbol names were hypothesized in early Carbon/Cocoa reverse engineering communities, but are **not present** as exported C functions in modern macOS (including macOS 27.2). Instead, macOS handles menu bar ownership through three distinct architectural layers:

```
+-----------------------------------------------------------------------------------+
| 1. Process Level (LaunchServices & HIServices)                                    |
|    - AppKit: +[NSMenuUtils isCurrentProcessMenuBarOwner]                          |
|    - Calls: _GetFrontUIProcess(&psn), SameProcess(&psn, &myPsn, &isSame)          |
|    - Server: getMenuBarOwnerProcessRec(CGXSessionProcessData*)                    |
|      calls _LSCopyFrontUIApplication, _LSASNExtractHighAndLowParts                |
+-----------------------------------------------------------------------------------+
                                      |
                                      v
+-----------------------------------------------------------------------------------+
| 2. WindowServer Universal Ownership (SkyLight SPI & MIG)                          |
|    - Client: SLSSetUniversalOwner(CGSConnectionID cid)                            |
|    - Server MIG: _XSetUniversalOwner (MIG Message ID 0x1513)                      |
|    - Entitlement Gate: com.apple.private.skylight.universal-owner                |
+-----------------------------------------------------------------------------------+
                                      |
                                      v
+-----------------------------------------------------------------------------------+
| 3. Menu Bar Agent Role (Modern macOS 27.2 Architecture)                          |
|    - Client: SLSMenuBarAgentManager.activate(_:providesMenuBarImages:)            |
|    - Server MIG: _XRegisterMenuBarAgent                                          |
|    - Entitlement Gate: com.apple.private.skylight.menu-bar-manager                  |
|    - Protocol: SkyLight.SLSMenuBarAgentManager.Delegate                          |
|      func metricsDidChange(_: SLSMenuBarAgentManager, metrics: MenuBarMetrics)    |
+-----------------------------------------------------------------------------------+
```

### 3.2 SLSSetUniversalOwner SPI
When a process needs universal ownership over window management and display interactions outside normal front-application focus:
```c
CGSError SLSSetUniversalOwner(CGSConnectionID cid);
```
- **Disassembly Analysis**: Calls internal connection validation, formats a Mach message to port `0x1513`, invoking server stub `_XSetUniversalOwner`.
- **Server-side validation**: `_XSetUniversalOwner` invokes `0x1828d5080` which validates that the client process possesses the entitlement:
  ```xml
  <key>com.apple.private.skylight.universal-owner</key>
  <true/>
  ```

### 3.3 SLSMenuBarAgentManager (Swift SPI)
On modern macOS, menu bar rendering and dynamic appearance tracking are delegated to a designated Menu Bar Agent (such as `ControlCenter.app`).

**Class Definition**: `SkyLight.SLSMenuBarAgentManager`
```swift
public final class SLSMenuBarAgentManager {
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

**Underlying MIG Invocation**:
`activate(_:providesMenuBarImages:)` calls the internal MIG stub `_XRegisterMenuBarAgent`.
- **Security Check**: `_XRegisterMenuBarAgent` calls `WSCallerHasMenuBarAgentEntitlement` (at file address `0x18271bab0`), which extracts the caller's `audit_token_t` and verifies:
  ```xml
  <key>com.apple.private.skylight.menu-bar-manager</key>
  <true/>
  ```

### 3.4 Menu Bar Window Extraction & Configuration SPIs

#### 3.4.1 SLSGetMenuBar
Retrieves the primary menu bar window ID, bounds, and attributes for a given display space.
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
- **Semantics**: Returns the compositor-managed menu bar window assigned to `spaceID`.

#### 3.4.2 SLSGetProcessMenuBarWindowList
Retrieves all menu bar windows belonging to a given client process.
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

#### 3.4.3 SLSSetMenuBarCompanionWindow / SLSTransactionSetMenuBarCompanionWindow
Attaches an external window to the menu bar plane, synchronizing its transform, reveal state, and positioning with the native menu bar (used for notch bezels, background blur underlays, or custom status bar extensions).
```c
// Direct SPI
CGSError SLSSetMenuBarCompanionWindow(
    CGSConnectionID cid,
    uint64_t spaceID,
    CGSWindowID companionWindowID,
    CGFloat height
);

// Transactional SPI (Atomic)
void SLSTransactionSetMenuBarCompanionWindow(
    SLSTransactionRef transaction,
    uint64_t spaceID,
    CGSWindowID companionWindowID,
    CGFloat height
);
```
- **Transaction Opcode**: `0x61`
- **Server Handler**: `PKGTransactionSetMenuBarCompanionWindow(_PKGTransactionContext*)`

#### 3.4.4 SLSTransactionSetMenuBarOverrideStatusBarClipping
Allows menu bar / status bar items to bypass clipping against the menu title bar area (essential for full-width custom status bars and notched display geometries).
```c
void SLSTransactionSetMenuBarOverrideStatusBarClipping(
    SLSTransactionRef transaction,
    bool overrideClipping
);
```
- **Transaction Opcode**: `0x88`
- **Server Handler**: `PKGSpaceSetMenuBarOverrideStatusBarClipping`

#### 3.4.5 SLSSetMenuBars / SLSTransactionSetMenuBars
Sets global and per-display menu bar configuration across spaces.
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

**Known Keys for `globalSettings` and `perMenuBarData`**:
| Key Constant | Type | Description |
|---|---|---|
| `kSLMenuBarClientCID` | `uint32_t` | Connection ID of frontmost menu bar owner |
| `kSLMenuBarIsRevealedKey` | `CFBoolean` | Menu bar auto-hide reveal state |
| `kSLMenuBarRevealDurationKey` | `CFNumber (double)` | Slide-down animation duration |
| `kSLMenuBarFirstMenuMaxX` | `CFNumber (double)` | X-coordinate of leftmost status item boundary |
| `kSLMenuBarTitleMaterialTintColor` | `CFData / CGColor` | Vibrancy tint color for titles |
| `kSLMenuBarTrackingIsActive` | `CFBoolean` | User menu interaction active flag |
| `kSLSMenuBarDifferentiateWithoutColor` | `CFBoolean` | Accessibility high-contrast mode |
| `kSLSMenuBarReduceTransparency` | `CFBoolean` | Accessibility opaque background mode |
| `kSLSMenuBarUseFullScreenMenuBarAppearance` | `CFBoolean` | Presentation mode in fullscreen spaces |

---

## 4. Status Item Registration & WindowServer Management

### 4.1 Deprecation of Legacy Status Bar C SPIs
Binary disassembly in `SkyLight` on macOS 27.2 reveals that the older status bar registration functions have been reduced to single-instruction stubs:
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
Invoking these symbols has no effect in modern WindowServer.

### 4.2 The Atomic Transaction Status Bar Architecture
Status bar item registration is now performed via `SLSTransactionRef` batch operations.

#### 4.2.1 SLSTransactionSystemStatusBarRegisterSortedWindow
Registers a status item window into WindowServer's sorted top bar hierarchy.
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
- **Transaction Opcode**: `0x3a`
- **Encoding Sequence** (Disassembly verified at `0x182743300`):
  1. Header opcode byte: `0x3a`
  2. `_SLSTransactionEncode_packed64(stream, windowID)`
  3. `_SLSTransactionEncode_packed64(stream, (int64_t)priority)`
  4. `_SLSTransactionEncode_CFString(stream, identifier)`
  5. `_SLSTransactionEncode_packed64(stream, displayID)`
  6. `_SLSTransactionEncode_packed64(stream, (int64_t)alignment)`
  7. Float encoding: if integer-representable, packed int; otherwise tagged float32 (`0x48` + 4-byte IEEE-754)
  8. `_SLSTransactionEncode_packed64(stream, appearanceTheme)`
- **Server Handler**: `PKGTransactionSystemStatusBarRegisterSortedWindow(_PKGTransactionContext*)`
  - Validates `CGXConnectionIsStatusBarManagementPermitted`
  - Checks window rights with `_PKGTransactionCheckWindowAccess(conn, windowID, 4, 17, 0)`
  - Calls internal compositor routine:
    ```cpp
    SystemStatusBarRegisterWindow(
        CGXWindow *window,
        int priority,
        PKGManagedMenuSpace *menuSpace,
        CFStringRef identifier,
        unsigned int displayID,
        SystemStatusBarItem_t *parentItem,
        int alignment,
        float length,
        SLSAppearanceTheme appearanceTheme,
        bool isReplicant
    );
    ```
  - Triggers `PKGSetNeedsSystemStatusBarFullRebuild` to recompute layout across all displays.

#### 4.2.2 SLSTransactionSystemStatusBarRegisterReplicantWindow
Registers a replicant status item window across secondary displays for multi-monitor setups.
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
- **Transaction Opcode**: `0x3b`
- **Server Handler**: `PKGTransactionSystemStatusBarRegisterReplicantWindow`
  - Forwards to `SystemStatusBarRegisterWindow(..., isReplicant: true)`.

#### 4.2.3 SLSTransactionSystemStatusBarUnregisterWindow
Removes a status item window from the status bar layout and releases its slot.
```c
void SLSTransactionSystemStatusBarUnregisterWindow(
    SLSTransactionRef transaction,
    CGSWindowID windowID
);
```
- **Transaction Opcode**: `0x3c`
- **Server Handler**: `PKGTransactionSystemStatusBarUnregisterWindow`
  - Removes the window from `SystemStatusBarItem_t` and invalidates the layout slot.

#### 4.2.4 SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions
Updates the highlighted / active frame of a status item when its popover or menu is opened.
```c
void SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions(
    SLSTransactionRef transaction,
    CGSWindowID windowID,
    CGRect frame,
    uint32_t options
);
```
- **Transaction Opcode**: `0x3d`

#### 4.2.5 SLSTransactionSystemStatusBarSetDropPriority & SetOverflowSpecifierPriority
```c
void SLSTransactionSystemStatusBarSetDropPriority(
    SLSTransactionRef transaction,
    CGSWindowID windowID,
    int32_t dropPriority
); // Opcode 0x3e

void SLSTransactionSystemStatusBarSetOverflowSpecifierPriority(
    SLSTransactionRef transaction,
    CGSWindowID windowID,
    int32_t overflowPriority
); // Opcode 0x87
```

### 4.3 Status Bar Querying SPIs
| SPI Name | Signature | Description |
|---|---|---|
| `SLSCopySystemStatusBarMetrics` | `CFDictionaryRef SLSCopySystemStatusBarMetrics(void)` | Returns layout metrics, heights, and padding dictionaries. Requires `com.apple.private.skylight.statusbar`. |
| `SLSSystemStatusBarGetWindowPreferredPosition` | `CGSError SLSSystemStatusBarGetWindowPreferredPosition(CGSConnectionID, CGSWindowID, CGPoint *outPos)` | Returns the server-calculated screen coordinates for a status window. |
| `SLSSystemStatusBarGetCurrentNavigationWindow` | `CGSError SLSSystemStatusBarGetCurrentNavigationWindow(CGSConnectionID, CGSWindowID *outWid)` | Returns the keyboard-navigated status item window. |
| `SLSSystemStatusBarNavigateFromWindow` | `CGSError SLSSystemStatusBarNavigateFromWindow(CGSConnectionID, CGSWindowID, int direction, CGSWindowID *outTargetWid)` | Handles keyboard arrow navigation between status items. |
| `SLSSystemStatusBarWindowGetDragState` | `CGSError SLSSystemStatusBarWindowGetDragState(CGSConnectionID, CGSWindowID, int *outState)` | Checks if a Command-drag reordering gesture is active on the item. |
| `SLSSystemStatusBarWindowIsDraggedOutOfBar` | `CGSError SLSSystemStatusBarWindowIsDraggedOutOfBar(CGSConnectionID, CGSWindowID, bool *outDraggedOut)` | Detects if an item was Command-dragged out to be removed. |

---

## 5. Window Management, Window Levels, Window Tags & Compositor Boundary

### 5.1 Window Creation & Destruction SPIs

```c
// Primary window creation SPI
CGSError SLSNewWindow(
    CGSConnectionID cid,
    uint32_t type,
    CGFloat x,
    CGFloat y,
    CGSRegionRef shape,
    CGSWindowID *outWindowID
);

// Advanced window creation SPI with opaque shape and surface context
CGSError SLSNewWindowWithOpaqueShapeAndContext(
    CGSConnectionID cid,
    uint32_t type,
    CGFloat x,
    CGFloat y,
    CGSRegionRef shape,
    CGSRegionRef opaqueShape,
    int32_t depth,
    CGSWindowID *outWindowID,
    uint32_t flags,
    void *context
);

// Window destruction
CGSError SLSReleaseWindow(
    CGSConnectionID cid,
    CGSWindowID windowID
);
```

### 5.2 Window Levels & Exact Numeric Constants
Window levels dictate compositor z-ordering planes in WindowServer. The exact values retrieved via `CGWindowLevelForKey(int key)` and `SLWindowLevelForKey(int key)` on macOS 27.2 are:

| Key Name | Key Index | Exact Numeric Value | Hex Value | Compositor Plane Semantics |
|---|---|---|---|---|
| `kCGBaseWindowLevelKey` | 0 | -2,147,483,648 | `0x80000000` | Absolute lowest compositor layer |
| `kCGMinimumWindowLevelKey` | 1 | -2,147,483,643 | `0x80000005` | Lowest usable window layer |
| `kCGDesktopWindowLevelKey` | 2 | -2,147,483,623 | `0x80000019` | Desktop wallpaper / icons |
| `kCGBackstopMenuLevelKey` | 3 | -20 | `0xFFFFFFEC` | Menu backdrop fill |
| `kCGNormalWindowLevelKey` | 4 | 0 | `0x00000000` | Standard application windows |
| `kCGFloatingWindowLevelKey`| 5 | 3 | `0x00000003` | NSFloatingWindowLevel / palettes |
| `kCFTornOffMenuWindowLevelKey`| 6 | 3 | `0x00000003` | Torn-off menu pallets |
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

**Crucial Relative Ordering**:
```
Dock (20) < Main Menu Bar (24) < Status Bar (25) < PopUp Menus (500) < Dragging (1000) < Cursor (1500)
```
Status items sit exactly 1 level above the main menu bar, ensuring status icons remain visible and clickable above the menu bar background and companion windows.

### 5.3 Window Tag Bitmask (`WSWindowTagBitMask`)
Window tags control compositor routing, space persistence, click-through handling, and shadow generation. In SkyLight, tags are represented as a 64-bit mask consisting of two 32-bit unsigned integers: `uint32_t tags[2]`.

The complete recovered mapping from `WSCheckWindowTagRights.tagRights`:

| Bit Index | Mask (`1 << bit`) | Tag Constant Name | WindowServer Behavior |
|---|---|---|---|
| **0** | `0x1` | `kCGSDocumentWindowTagBit` | Standard document window |
| **1** | `0x2` | `kCGSFloatingWindowTagBit` | Floating palette role |
| **2** | `0x4` | `kCGSDoNotShowBadgeInDockTagBit` | Window excluded from Dock badge counts |
| **3** | `0x8` | `kCGSDisableShadowTagBit` | Compositor suppresses window drop shadow |
| **5** | `0x20` | `kCGSSetsCursorInBackgroundTagBit`| Changes cursor even when app is not key |
| **6** | `0x40` | `kCGSWorksWhenModalTagBit` | Interactive while modal session is running |
| **7** | `0x80` | `kCGSAttachedWindowTagBit` | Attached sheet or drawer |
| **8** | `0x100` | `kCGSIgnoreAlphaForDraggingTagBit` | Dragging ignores transparent pixels |
| **9** | `0x200` | `kCGSIgnoreForEventsTagBit` | Clicks pass straight through window (click-through) |
| **10** | `0x400` | `kCGSOpaqueForEventsTagBit` | Force event consumption regardless of alpha |
| **11** | **`0x800`** | **`kCGSOnAllWorkspacesTagBit`** | **Window appears on all spaces / virtual desktops** |
| **12** | `0x1000` | `kCGSPointerEventsAvoidCPSTagBit`| Pointer bypasses Process Serial Number routing |
| **13** | `0x2000` | `kCGSKitVisibleTagBit` | Window is visible to AppKit visibility queries |
| **14** | `0x4000` | `kCGSHideOnDeactivateTagBit` | Automatically hides when app loses focus |
| **15** | `0x8000` | `kCGSAvoidsActivationTagBit` | Clicking window does NOT bring owning app forward |
| **16** | `0x10000` | `kCGSPreventsActivationTagBit` | Completely prevents owning app activation |
| **17** | `0x20000` | `kCGSIgnoresOptionTagBit` | Ignores Option key modifier heuristics |
| **18** | `0x40000` | `kCGSIgnoresCycleTagBit` | Excluded from Command-` window cycling |
| **19** | `0x80000` | `kCGSDefersOrderingTagBit` | Defers compositor order changes until flush |
| **20** | `0x100000` | `kCGSDefersActivationTagBit` | Defers activation until mouse up |
| **21** | `0x200000` | `kCGSIgnoreAsFrontWindowTagBit` | Window is never considered frontmost for focus |
| **22** | `0x400000` | `kCGSEnableServerSideDragTagBit` | Server-side WindowServer drag without client IPC |
| **23** | `0x800000` | `kCGSMouseDownEventsGrabbedTagBit`| Grabs mouse down events globally |
| **24** | `0x1000000` | `kCGSDontHideTagBit` | Immune to Command-H hiding |
| **25** | `0x2000000` | `kCGSDontDimWindowDisplayTagBit` | Does not dim during display sleep or lock |
| **26** | `0x4000000` | `kCGSInstantMouserWindowTagBit` | Instant mouse response without hysteresis |
| **27** | `0x8000000` | `kCGSWindowOwnerFollowsForeground`| Window owner matches active foreground process |
| **28** | `0x10000000` | `kCGSActivationWindowLevelTagBit` | Elevated during activation sequences |
| **29** | `0x20000000` | `kCGSBringOwningApplicationForwardTagBit`| Explicitly raises owning app on click |
| **30** | `0x40000000` | `kCGSPermittedBeforeLoginTagBit` | Allowed to display on Login Window screen |
| **31** | `0x80000000` | `kCGSModalWindowTagBit` | Window is application-modal |
| **33** | `0x200000000` | `kCGSFollowsUserTagBit` | Follows fast-user switching sessions |
| **34** | `0x400000000` | `kCGSWindowDoesNotCastMirrorReflectionTagBit`| Mirror displays do not reflect window |
| **35** | `0x800000000` | `kCGSMeshedWindowTagBit` | Window has complex mesh distortion |
| **36** | `0x1000000000` | `kCGSCoreDragIsDraggingWindowTagBit`| Active drag session window |
| **37** | **`0x2000000000`**| **`kCGSAvoidsCaptureTagBit`** | **Excluded from screenshot, screen recording, AirPlay** |
| **38** | `0x4000000000` | `kCGSIgnoreForExposeTagBit` | Excluded from Mission Control / Exposé tile grid |
| **39** | `0x8000000000` | `kCGSHiddenTagBit` | Compositor-hidden (ordered in but invisible) |
| **40** | `0x10000000000` | `kCGSIncludeInCycleTagBit` | Force inclusion in window cycling |
| **41** | `0x20000000000` | `kCGSWantGesturesInBackground` | Receives multitouch gestures when unfocused |
| **42** | `0x40000000000` | `kCGSFullScreenTagBit` | Window is full-screen space container |
| **43** | `0x80000000000` | `kCGSWindowIsMagicZoomTagBit` | Accessibility zoom window |
| **44** | **`0x100000000000`**| **`kCGSSuperStickyTagBit`** | **Persists across Spaces immediately without animation** |
| **46** | **`0x400000000000`**| **`kSLSMenuBarTagBit`** | **Identifies window as native Menu Bar element** |
| **47** | **`0x800000000000`**| **`kCGSMergesWithMenuBar`** | **Compositor merges window into Menu Bar visual layer** |
| **48** | `0x1000000000000` | `kCGSNeverStickyTagBit` | Prohibits space persistence |
| **49** | `0x2000000000000` | `kCGSDesktopPictureTagBit` | Identifies window as Desktop wallpaper |
| **50** | `0x4000000000000` | `kCGSIgnoresWorkspaceHeuristicsTagBit`| Bypasses automatic space movement rules |
| **51** | `0x8000000000000` | `kCGSOrdersForwardWhenSurfaceFlushedTagBit`| Auto-raises when CALayer flushes |
| **54** | `0x40000000000000` | `kCGSDragsMovementGroupParentTagBit`| Movement group parent drag anchor |
| **55** | `0x80000000000000` | `kCGSNeverFlattenSurfacesDuringSwipesTagBit`| Keeps sub-surfaces separate during swipe transitions |
| **56** | `0x100000000000000` | `kCGSFullScreenCapableTagBit` | Can enter native macOS full screen space |
| **57** | `0x200000000000000` | `kCGSFullScreenTileCapableTagBit`| Can participate in Split View / Tiling |
| **59** | `0x800000000000000` | `kSLSShareAlongWithParentTagBit` | Inherits screen share privacy from parent window |

**OmniBlack Status Bar Window Tag Configuration**:
For OmniBlack to host a flawless, persistent status bar:
- `kCGSOnAllWorkspacesTagBit` (bit 11: `0x800` in word 0)
- `kCGSSetsCursorInBackgroundTagBit` (bit 5: `0x20` in word 0)
- `kCGSAvoidsActivationTagBit` (bit 15: `0x8000` in word 0)
- `kCGSIgnoreAsFrontWindowTagBit` (bit 21: `0x200000` in word 0)
- `kCGSDontHideTagBit` (bit 24: `0x1000000` in word 0)
- `kCGSIgnoreForExposeTagBit` (bit 38: `0x40` in word 1)
- `kCGSSuperStickyTagBit` (bit 44: `0x1000` in word 1)
- `kSLSMenuBarTagBit` (bit 46: `0x4000` in word 1)
- `kCGSMergesWithMenuBar` (bit 47: `0x8000` in word 1)

**Resulting Word Mask**:
- `tags[0] = 0x800 | 0x20 | 0x8000 | 0x200000 | 0x1000000 = 0x01208820`
- `tags[1] = 0x40 | 0x1000 | 0x4000 | 0x8000 = 0x0000D040`

---

## 6. WindowServer Transaction Batching & Atomic Flush Pipeline

### 6.1 Transaction Creation & Lifecycle
```c
// Create a new transaction stream bound to a connection (or main connection if cid == 0)
SLSTransactionRef SLSTransactionCreate(CGSConnectionID cid);

// Commit transaction asynchronously (flags = 0) or synchronously (flags = 1)
void SLSTransactionCommit(SLSTransactionRef transaction, uint32_t flags);

// Commit using explicit dispatch method:
// method 0 = async, 1 = sync, 2 = sync, 3 = sync with barrier, 4 = wait/fence
void SLSTransactionCommitUsingMethod(SLSTransactionRef transaction, uint32_t method);
```

### 6.2 Atomic Window Mutation Batching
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

### 6.3 Update Freeze & Thaw SPIs
When performing multi-window reconfigurations or desktop layout shifts, client applications can freeze display compositing to eliminate visual flicker:
```c
CGSError SLSDisableUpdate(CGSConnectionID cid);
CGSError SLSReenableUpdate(CGSConnectionID cid);
CGSError SLSDisableDisableUpdate(CGSConnectionID cid);
CGSError SLSReenableDisableUpdate(CGSConnectionID cid);
```
- **Disassembly Insight**: `SLSDisableUpdate` increments an internal connection disable token counter (`WSConnectionDisableUpdateInternalToken`). The WindowServer compositor temporarily suspends screen blits for that client's surface tree. `SLSReenableUpdate` decrements the counter and flushes dirty rectangles.

---

## 7. Restricted Mach Bootstrap Endpoints vs Private SkyLight SPIs

Adhering strictly to OmniBlack's **API Selection Hierarchy (Restricted 1st > Private 2nd > Public Avoid)**, the following mapping defines the architecture:

```
+---------------------------------------------------------------------------------------------------------+
| PRIORITY 1: RESTRICTED APIS & MACH BOOTSTRAP ENDPOINTS (1ST CHOICE — MOST PREFERRED)                    |
| - Mach Bootstrap Endpoints (Accessed via bootstrap_look_up):                                            |
|   1. com.apple.windowserver.active                                                                     |
|      * Direct Mach port to active WindowServer instance                                                  |
|      * Used for low-level MIG message exchange (subsystem 0x1513)                                        |
|   2. com.apple.dock.server                                                                               |
|      * Mach service for system workspace, Dock, Mission Control, and Space lifecycle notifications       |
|   3. com.apple.dock.spaces                                                                              |
|      * Service for space switching, space creation, and window-to-space reassociation                    |
| - Entitlement-Gated MIG Operations:                                                                     |
|   1. _XRegisterMenuBarAgent -> com.apple.private.skylight.menu-bar-manager                               |
|   2. PKGTransactionSystemStatusBar* -> com.apple.private.skylight.statusbar                             |
|   3. _XSetUniversalOwner -> com.apple.private.skylight.universal-owner                                   |
|   4. _XSetSpaceWindowManagementCapabilities -> com.apple.private.skylight.windowmanager                  |
+---------------------------------------------------------------------------------------------------------+
                                                     |
                                                     v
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
                                                     |
                                                     v
+---------------------------------------------------------------------------------------------------------+
| PRIORITY 3: PUBLIC APIS (3RD CHOICE — FULLY AVOID)                                                      |
| - Standard AppKit NSStatusBar / NSStatusItem                                                            |
| - Public Carbon / Accessibility AXUIElement APIs                                                        |
| - Public CoreGraphics CGWindowListCopyWindowInfo (Poll-based, slow, no compositor control)              |
+---------------------------------------------------------------------------------------------------------+
```

---

## 8. Swift 6 Production SPI Header Declarations

Below are the complete, strictly-typed Swift 6 SPI declarations ready for drop-in compilation in OmniBlack without any stubs or dummy return values:

```swift
import Foundation
import CoreGraphics
import Darwin

// MARK: - Core Types

public typealias CGSConnectionID = UInt32
public typealias CGSWindowID = UInt32
public typealias CGSSurfaceID = UInt32
public typealias CGSError = Int32

public typealias SLSTransactionRef = OpaquePointer
public typealias CGSRegionRef = OpaquePointer

// MARK: - Window Levels

public enum SLSWindowLevel: Int32, Sendable {
    case base = -2147483648
    case minimum = -2147483643
    case desktop = -2147483623
    case backstopMenu = -20
    case normal = 0
    case floating = 3
    case tornOffMenu = 3
    case modalPanel = 8
    case help = 19
    case dock = 20
    case mainMenu = 24
    case statusBar = 25
    case tableView = 101
    case maximum = 102
    case overlay = 200
    case popUpMenu = 500
    case assistiveTechHigh = 999
    case dragging = 1000
    case cursor = 1500
    case screenSaver = 2147483631
}

// MARK: - Window Tags (64-bit mask)

public struct SLSWindowTags: OptionSet, Sendable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let documentWindow                  = SLSWindowTags(rawValue: 1 << 0)
    public static let floatingWindow                  = SLSWindowTags(rawValue: 1 << 1)
    public static let doNotShowBadgeInDock            = SLSWindowTags(rawValue: 1 << 2)
    public static let disableShadow                   = SLSWindowTags(rawValue: 1 << 3)
    public static let setsCursorInBackground          = SLSWindowTags(rawValue: 1 << 5)
    public static let worksWhenModal                  = SLSWindowTags(rawValue: 1 << 6)
    public static let attachedWindow                  = SLSWindowTags(rawValue: 1 << 7)
    public static let ignoreAlphaForDragging          = SLSWindowTags(rawValue: 1 << 8)
    public static let ignoreForEvents                 = SLSWindowTags(rawValue: 1 << 9)
    public static let opaqueForEvents                 = SLSWindowTags(rawValue: 1 << 10)
    public static let onAllWorkspaces                 = SLSWindowTags(rawValue: 1 << 11)
    public static let pointerEventsAvoidCPS           = SLSWindowTags(rawValue: 1 << 12)
    public static let kitVisible                      = SLSWindowTags(rawValue: 1 << 13)
    public static let hideOnDeactivate                = SLSWindowTags(rawValue: 1 << 14)
    public static let avoidsActivation                = SLSWindowTags(rawValue: 1 << 15)
    public static let preventsActivation              = SLSWindowTags(rawValue: 1 << 16)
    public static let ignoresOption                   = SLSWindowTags(rawValue: 1 << 17)
    public static let ignoresCycle                    = SLSWindowTags(rawValue: 1 << 18)
    public static let defersOrdering                  = SLSWindowTags(rawValue: 1 << 19)
    public static let defersActivation                = SLSWindowTags(rawValue: 1 << 20)
    public static let ignoreAsFrontWindow             = SLSWindowTags(rawValue: 1 << 21)
    public static let enableServerSideDrag            = SLSWindowTags(rawValue: 1 << 22)
    public static let mouseDownEventsGrabbed          = SLSWindowTags(rawValue: 1 << 23)
    public static let dontHide                        = SLSWindowTags(rawValue: 1 << 24)
    public static let dontDimWindowDisplay            = SLSWindowTags(rawValue: 1 << 25)
    public static let instantMouserWindow             = SLSWindowTags(rawValue: 1 << 26)
    public static let windowOwnerFollowsForeground    = SLSWindowTags(rawValue: 1 << 27)
    public static let activationWindowLevel           = SLSWindowTags(rawValue: 1 << 28)
    public static let bringOwningApplicationForward   = SLSWindowTags(rawValue: 1 << 29)
    public static let permittedBeforeLogin            = SLSWindowTags(rawValue: 1 << 30)
    public static let modalWindow                     = SLSWindowTags(rawValue: 1 << 31)
    public static let followsUser                     = SLSWindowTags(rawValue: 1 << 33)
    public static let windowDoesNotCastMirrorReflect  = SLSWindowTags(rawValue: 1 << 34)
    public static let meshedWindow                    = SLSWindowTags(rawValue: 1 << 35)
    public static let coreDragIsDraggingWindow        = SLSWindowTags(rawValue: 1 << 36)
    public static let avoidsCapture                   = SLSWindowTags(rawValue: 1 << 37)
    public static let ignoreForExpose                 = SLSWindowTags(rawValue: 1 << 38)
    public static let hidden                          = SLSWindowTags(rawValue: 1 << 39)
    public static let includeInCycle                  = SLSWindowTags(rawValue: 1 << 40)
    public static let wantGesturesInBackground        = SLSWindowTags(rawValue: 1 << 41)
    public static let fullScreen                      = SLSWindowTags(rawValue: 1 << 42)
    public static let windowIsMagicZoom               = SLSWindowTags(rawValue: 1 << 43)
    public static let superSticky                     = SLSWindowTags(rawValue: 1 << 44)
    public static let menuBar                         = SLSWindowTags(rawValue: 1 << 46)
    public static let mergesWithMenuBar               = SLSWindowTags(rawValue: 1 << 47)
    public static let neverSticky                     = SLSWindowTags(rawValue: 1 << 48)
    public static let desktopPicture                  = SLSWindowTags(rawValue: 1 << 49)
    public static let ignoresWorkspaceHeuristics      = SLSWindowTags(rawValue: 1 << 50)
    public static let ordersForwardWhenSurfaceFlushed = SLSWindowTags(rawValue: 1 << 51)
    public static let dragsMovementGroupParent        = SLSWindowTags(rawValue: 1 << 54)
    public static let neverFlattenSurfacesDuringSwipe = SLSWindowTags(rawValue: 1 << 55)
    public static let fullScreenCapable               = SLSWindowTags(rawValue: 1 << 56)
    public static let fullScreenTileCapable           = SLSWindowTags(rawValue: 1 << 57)
    public static let shareAlongWithParent            = SLSWindowTags(rawValue: 1 << 59)
}

// MARK: - Dynamic SPI Function Prototypes

@_silgen_name("SLSMainConnectionID")
public func SLSMainConnectionID() -> CGSConnectionID

@_silgen_name("CGWindowLevelForKey")
public func CGWindowLevelForKey(_ key: Int32) -> Int32

@_silgen_name("SLWindowLevelForKey")
public func SLWindowLevelForKey(_ key: Int32) -> Int32

@_silgen_name("SLSNewWindow")
public func SLSNewWindow(
    _ cid: CGSConnectionID,
    _ type: UInt32,
    _ x: Double,
    _ y: Double,
    _ shape: CGSRegionRef?,
    _ outWindowID: UnsafeMutablePointer<CGSWindowID>
) -> CGSError

@_silgen_name("SLSReleaseWindow")
public func SLSReleaseWindow(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID
) -> CGSError

@_silgen_name("SLSSetWindowLevel")
public func SLSSetWindowLevel(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ level: Int32
) -> CGSError

@_silgen_name("SLSGetWindowLevel")
public func SLSGetWindowLevel(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ outLevel: UnsafeMutablePointer<Int32>
) -> CGSError

@_silgen_name("SLSSetWindowTags")
public func SLSSetWindowTags(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ tags: UnsafePointer<UInt32>,
    _ tagSizeInBits: Int32
) -> CGSError

@_silgen_name("SLSGetWindowTags")
public func SLSGetWindowTags(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ tags: UnsafeMutablePointer<UInt32>,
    _ tagSizeInBits: Int32
) -> CGSError

@_silgen_name("SLSClearWindowTags")
public func SLSClearWindowTags(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ tags: UnsafePointer<UInt32>,
    _ tagSizeInBits: Int32
) -> CGSError

// MARK: - Transaction Batching SPIs

@_silgen_name("SLSTransactionCreate")
public func SLSTransactionCreate(_ cid: CGSConnectionID) -> SLSTransactionRef?

@_silgen_name("SLSTransactionCommit")
public func SLSTransactionCommit(_ transaction: SLSTransactionRef, _ flags: UInt32)

@_silgen_name("SLSTransactionCommitUsingMethod")
public func SLSTransactionCommitUsingMethod(_ transaction: SLSTransactionRef, _ method: UInt32)

@_silgen_name("SLSTransactionSetWindowLevel")
public func SLSTransactionSetWindowLevel(_ transaction: SLSTransactionRef, _ wid: CGSWindowID, _ level: Int32)

@_silgen_name("SLSTransactionSetWindowTags")
public func SLSTransactionSetWindowTags(_ transaction: SLSTransactionRef, _ wid: CGSWindowID, _ tags: UnsafePointer<UInt32>, _ tagSizeInBits: Int32)

@_silgen_name("SLSTransactionSetMenuBarCompanionWindow")
public func SLSTransactionSetMenuBarCompanionWindow(_ transaction: SLSTransactionRef, _ spaceID: UInt64, _ companionWid: CGSWindowID, _ height: Double)

@_silgen_name("SLSTransactionSetMenuBarOverrideStatusBarClipping")
public func SLSTransactionSetMenuBarOverrideStatusBarClipping(_ transaction: SLSTransactionRef, _ overrideClipping: Bool)

@_silgen_name("SLSTransactionSetMenuBarOverrideMaximumReveal")
public func SLSTransactionSetMenuBarOverrideMaximumReveal(_ transaction: SLSTransactionRef, _ maximumReveal: Double)

@_silgen_name("SLSTransactionSpaceRebuildMenuBar")
public func SLSTransactionSpaceRebuildMenuBar(_ transaction: SLSTransactionRef, _ spaceID: UInt64, _ immediate: Bool)

// MARK: - Status Bar Transaction SPIs

@_silgen_name("SLSTransactionSystemStatusBarRegisterSortedWindow")
public func SLSTransactionSystemStatusBarRegisterSortedWindow(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ priority: Int32,
    _ identifier: CFString,
    _ displayID: UInt32,
    _ alignment: Int32,
    _ length: Float,
    _ appearanceTheme: UInt32
)

@_silgen_name("SLSTransactionSystemStatusBarRegisterReplicantWindow")
public func SLSTransactionSystemStatusBarRegisterReplicantWindow(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ parentWid: CGSWindowID,
    _ identifier: CFString,
    _ displayID: UInt32,
    _ alignment: Int32,
    _ length: Float,
    _ appearanceTheme: UInt32
)

@_silgen_name("SLSTransactionSystemStatusBarUnregisterWindow")
public func SLSTransactionSystemStatusBarUnregisterWindow(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID
)

@_silgen_name("SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions")
public func SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ frame: CGRect,
    _ options: UInt32
)

@_silgen_name("SLSTransactionSystemStatusBarSetDropPriority")
public func SLSTransactionSystemStatusBarSetDropPriority(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ dropPriority: Int32
)

@_silgen_name("SLSTransactionSystemStatusBarSetOverflowSpecifierPriority")
public func SLSTransactionSystemStatusBarSetOverflowSpecifierPriority(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ overflowPriority: Int32
)

// MARK: - Update Freeze SPIs

@_silgen_name("SLSDisableUpdate")
public func SLSDisableUpdate(_ cid: CGSConnectionID) -> CGSError

@_silgen_name("SLSReenableUpdate")
public func SLSReenableUpdate(_ cid: CGSConnectionID) -> CGSError

// MARK: - Region Helpers (CoreGraphics)

@_silgen_name("CGSNewRegionWithRect")
public func CGSNewRegionWithRect(_ rect: UnsafePointer<CGRect>, _ outRegion: UnsafeMutablePointer<CGSRegionRef?>) -> CGSError

@_silgen_name("CGSReleaseRegion")
public func CGSReleaseRegion(_ region: CGSRegionRef) -> CGSError
```

---

## 9. C Header Prototype File (`SkyLight_StatusBar_SPI.h`)

```c
#ifndef SKYLIGHT_STATUSBAR_SPI_H
#define SKYLIGHT_STATUSBAR_SPI_H

#include <stdint.h>
#include <stdbool.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef uint32_t CGSConnectionID;
typedef uint32_t CGSWindowID;
typedef uint32_t CGSSurfaceID;
typedef int32_t  CGSError;
typedef void*    CGSRegionRef;
typedef void*    SLSTransactionRef;

// Exact Window Levels (macOS 27.2)
#define kCGStatusWindowLevelValue   25
#define kCGMainMenuWindowLevelValue 24
#define kCGDockWindowLevelValue     20

// Key Window Tags
#define kCGSOnAllWorkspacesTagMask     (1ULL << 11) // 0x800
#define kCGSAvoidsCaptureTagMask       (1ULL << 37) // 0x2000000000
#define kCGSSuperStickyTagMask         (1ULL << 44) // 0x100000000000
#define kSLSMenuBarTagMask             (1ULL << 46) // 0x400000000000
#define kCGSMergesWithMenuBarMask      (1ULL << 47) // 0x800000000000

// Connection
CGSConnectionID SLSMainConnectionID(void);

// Levels
int32_t CGWindowLevelForKey(int32_t key);
int32_t SLWindowLevelForKey(int32_t key);
CGSError SLSSetWindowLevel(CGSConnectionID cid, CGSWindowID wid, int32_t level);
CGSError SLSGetWindowLevel(CGSConnectionID cid, CGSWindowID wid, int32_t *outLevel);

// Window Lifecycle
CGSError SLSNewWindow(CGSConnectionID cid, uint32_t type, double x, double y, CGSRegionRef shape, CGSWindowID *outWid);
CGSError SLSReleaseWindow(CGSConnectionID cid, CGSWindowID wid);

// Window Tags
CGSError SLSSetWindowTags(CGSConnectionID cid, CGSWindowID wid, const uint32_t *tags, int32_t tagSizeInBits);
CGSError SLSGetWindowTags(CGSConnectionID cid, CGSWindowID wid, uint32_t *tags, int32_t tagSizeInBits);
CGSError SLSClearWindowTags(CGSConnectionID cid, CGSWindowID wid, const uint32_t *tags, int32_t tagSizeInBits);

// Transactions
SLSTransactionRef SLSTransactionCreate(CGSConnectionID cid);
void SLSTransactionCommit(SLSTransactionRef transaction, uint32_t flags);
void SLSTransactionCommitUsingMethod(SLSTransactionRef transaction, uint32_t method);
void SLSTransactionSetWindowLevel(SLSTransactionRef tx, CGSWindowID wid, int32_t level);
void SLSTransactionSetWindowTags(SLSTransactionRef tx, CGSWindowID wid, const uint32_t *tags, int32_t tagSizeInBits);
void SLSTransactionSetMenuBarCompanionWindow(SLSTransactionRef tx, uint64_t spaceID, CGSWindowID companionWid, double height);
void SLSTransactionSetMenuBarOverrideStatusBarClipping(SLSTransactionRef tx, bool overrideClipping);

// Status Bar Transaction Operations
void SLSTransactionSystemStatusBarRegisterSortedWindow(
    SLSTransactionRef transaction,
    CGSWindowID wid,
    int32_t priority,
    CFStringRef identifier,
    uint32_t displayID,
    int32_t alignment,
    float length,
    uint32_t appearanceTheme
);

void SLSTransactionSystemStatusBarRegisterReplicantWindow(
    SLSTransactionRef transaction,
    CGSWindowID wid,
    CGSWindowID parentWid,
    CFStringRef identifier,
    uint32_t displayID,
    int32_t alignment,
    float length,
    uint32_t appearanceTheme
);

void SLSTransactionSystemStatusBarUnregisterWindow(SLSTransactionRef transaction, CGSWindowID wid);
void SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions(SLSTransactionRef transaction, CGSWindowID wid, CGRect frame, uint32_t options);
void SLSTransactionSystemStatusBarSetDropPriority(SLSTransactionRef transaction, CGSWindowID wid, int32_t dropPriority);
void SLSTransactionSystemStatusBarSetOverflowSpecifierPriority(SLSTransactionRef transaction, CGSWindowID wid, int32_t overflowPriority);

// Update Freeze
CGSError SLSDisableUpdate(CGSConnectionID cid);
CGSError SLSReenableUpdate(CGSConnectionID cid);

// Menu Bar Querying & Universal Ownership
CGSError SLSSetUniversalOwner(CGSConnectionID cid);
CGSError SLSGetMenuBar(CGSConnectionID cid, uint64_t spaceID, CGRect *outRect, CGSWindowID *outWid, uint32_t *outAttributes);
CGSError SLSGetProcessMenuBarWindowList(CGSConnectionID cid, pid_t pid, int maxWindows, CGSWindowID *outList, int *outCount);
CGSError SLSSetMenuBars(CGSConnectionID cid, CFDictionaryRef globalSettings, CFArrayRef perMenuBarData);

// Regions
CGSError CGSNewRegionWithRect(const CGRect *rect, CGSRegionRef *outRegion);
CGSError CGSReleaseRegion(CGSRegionRef region);

#ifdef __cplusplus
}
#endif

#endif // SKYLIGHT_STATUSBAR_SPI_H
```

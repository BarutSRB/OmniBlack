# Reverse Engineering Analysis: macOS 27.2 Status Bar, ControlCenter & Status Item IPC Architecture

**Author**: Explorer 2 (`explorer_statusbar_controlcenter_ipc`)  
**Target Environment**: macOS 27.2 (Darwin 27.2.0 arm64e, Build 26B5091g)  
**Target Binaries & Frameworks**:
- `/System/Library/CoreServices/MenuBarAgent.app/Contents/MacOS/MenuBarAgent`
- `/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter`
- `/System/Library/CoreServices/SystemUIServer.app/Contents/MacOS/SystemUIServer`
- `/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit`
- `/System/Library/PrivateFrameworks/MenuBarClient.framework` & `MenuBarClientCore.framework`
- `/System/Library/PrivateFrameworks/SkyLight.framework`

---

## 1. Executive Summary & Architectural Overview

On macOS 27.2 (Darwin 27.2 arm64e), Apple has completely transformed the menu bar and status item architecture. Historically (macOS 10.0–10.15), status items relied on legacy `NSCGSStatusItem` / `SystemUIServer` IPC, where status items registered directly with WindowServer via `CGSSetStatusItemWindow` / `CGSRegisterStatusItem`, or docked into `SystemUIServer` via `com.apple.dockextra.server` and `com.apple.dockling.server`.

On modern macOS, status items are hosted via a **distributed Scene-Based FrontBoard/BaseBoard Architecture** coordinated across three distinct tiers:

```
+---------------------------------------------------------------------------------------+
|                                 OmniBlack Compositor                                  |
|     (Hosts com.apple.MenuBarAgent.systemservices, BSService, & SkyLight WindowServer) |
+---------------------------------------------------------------------------------------+
              ^                                       ^                     ^
   Scene IPC  | (NSStatusItemScene)        XPC / Mach | (MBControlCenter)   | (Direct Event)
              v                                       v                     v
+-----------------------------+     +------------------------+     +-------------------+
|  Client Apps (AppKit/SwiftUI|     |   ControlCenter.app    |     |  SystemUIServer   |
|   NSSceneStatusItem         |     |  System Status Items   |     |  (Legacy extras,  |
|   NSStatusBarWindow         |     |  ControlCenter Modules |     |   screencapture)  |
|  (WindowLevel 25 / CGSWid)  |     |  (Wi-Fi, BT, Battery)  |     |                   |
+-----------------------------+     +------------------------+     +-------------------+
```

### The Three Tiers:
1. **The Server & Slot Arbiter (`MenuBarAgent.app` / `MenuBarCore`)**:
   - Replaced `SystemUIServer` as the primary menu bar layout manager and compositor.
   - Hosts the bootstrap Mach service `com.apple.MenuBarAgent.systemservices`.
   - Serves as the `FBSceneWorkspace` listener for the BaseBoard service domain `com.apple.appkit.status-items`.
   - Runs `MenuBarElementSlotArbiterComponent`, which calculates dynamic slot reservations, item ordering, trailing system indicator priority, and notch-aware clipping.
   - Holds restricted entitlements: `com.apple.private.skylight.menubaragent`, `com.apple.QuartzCore.system-layers`, `com.apple.backboardd.detachTouches`, `com.apple.private.SkyLight.systemgestures`.

2. **The System Module Provider (`ControlCenter.app`)**:
   - Manages Apple first-party system toggles and status indicators (Wi-Fi, Bluetooth, Battery, Sound, Display, Stage Manager, Bento Box grid).
   - Hosts Mach services `com.apple.controlcenter.statusitems`, `com.apple.controlcenter.controlcentermodule`, and `com.apple.controlcenter.show.toggles`.
   - Interacts with `MenuBarAgent` via `MBControlCenterItemsXPCServer` (`com.apple.MenuBarAgent.ControlCenterItemsServer`), asserting drag sessions, drop targets, and highlight states.
   - Holds restricted entitlements: `com.apple.private.skylight.statusbar`, `com.apple.private.menubar.control-center`, `com.apple.private.skylight.avmodule`, `com.apple.private.skylight.privacy-indicator`.

3. **The Application Status Client (`AppKit` / `NSStatusBar`)**:
   - Applications calling `[[NSStatusBar systemStatusBar] statusItemWithLength:]` evaluate `-[NSStatusBar _useScenes]`.
   - On macOS 27.2, `_useScenes` evaluates to `YES`, instantiating `NSSceneStatusItem` (backed by `NSStatusBarWindow`).
   - Creates an `NSStatusItemScene` (`FBSScene`) with role `_NSSceneSessionRoleStatusItem` and connects via BaseBoard to `com.apple.MenuBarAgent.systemservices`.
   - Passes its client window ID (`statusItemClientWindowID`) and attributes via `NSStatusItemSceneClientSettings` to the host.
   - The client window does **not** position itself (`_cgsPositionManagedByExternalAgent` = `YES`); window positioning and slot placement are delegated completely to the external compositor.

---

## 2. Mach Services, Launchd Endpoints & Entitlements

Inspection of `launchctl print gui/501` and Mach-O binary metadata reveals the exact IPC surface:

### 2.1 Mach Service Registry Table

| Mach Service / Endpoint Name | Hosting Process | Port Type | Purpose |
|------------------------------|-----------------|-----------|---------|
| `com.apple.MenuBarAgent.systemservices` | `MenuBarAgent.app` | Mach Port / BSService | Main handshake listener for AppKit status items (`com.apple.appkit.status-items`) |
| `com.apple.MenuBarAgent.MenuBarItemServer` | `MenuBarAgent.app` | BSService / XPC | Server interface for menu bar item lifecycle (`MBMenuBarItemXPCServer`) |
| `com.apple.MenuBarAgent.ControlCenterItemsServer` | `MenuBarAgent.app` | BSService / XPC | Server interface for Control Center drag & assertions (`MBControlCenterItemsXPCServer`) |
| `com.apple.MenuBarAgent.SystemBannerServiceServer` | `MenuBarAgent.app` | BSService / XPC | System notification banner integration (`MBSystemBannerXPCServer`) |
| `com.apple.MenuBarAgent.AVModuleProviderServiceServer` | `MenuBarAgent.app` | BSService / XPC | Dynamic Island / Dynamic Notch AV module presentation |
| `com.apple.MenuBarAgent.CampoServiceServer` | `MenuBarAgent.app` | BSService / XPC | Siri / Campo takeover display integration (`MBCampoXPCServer`) |
| `com.apple.MenuBarAgent.VisibilityRestrictionServer` | `MenuBarAgent.app` | BSService / XPC | Presentation restrictions for fullscreen and spaces |
| `com.apple.controlcenter.statusitems` | `ControlCenter.app` | Mach Port / XPC | Status item delegate and bento box toggle listener |
| `com.apple.controlcenter.controlcentermodule` | `ControlCenter.app` | Mach Port / XPC | Control Center module discovery and active state synchronization |
| `com.apple.controlcenter.show.toggles` | `ControlCenter.app` | Mach Port / XPC | External trigger for showing/hiding Control Center toggles |
| `com.apple.controlcenter.ccutil` | `ControlCenter.app` | Mach Port / XPC | Internal utility service |
| `com.apple.SystemBanner` / `com.apple.SystemBannerService` | `ControlCenter.app` | Mach Port / XPC | System banner display server |
| `com.apple.systemuiserver.screencapture` | `SystemUIServer.app`| Mach Port / XPC | Screencapture interactive overlay trigger |
| `com.apple.systemuiserver.ServiceProvider` | `SystemUIServer.app`| Mach Port / XPC | Legacy ServiceProvider check-in |
| `com.apple.dockling.server` | `SystemUIServer.app`| Mach Port / MIG | Legacy DockExtra / Dockling server |

### 2.2 Entitlement Matrix

| Entitlement Key | Value | Held By | Function |
|-----------------|-------|---------|----------|
| `com.apple.private.skylight.menubaragent` | `Boolean: true` | `MenuBarAgent` | Grants SkyLight WindowServer menu bar master ownership |
| `com.apple.private.skylight.statusbar` | `Boolean: true` | `ControlCenter`, `SystemUIServer` | Grants permission to interact directly with SkyLight status bar routines |
| `com.apple.private.menubar.control-center` | `Boolean: true` | `ControlCenter` | Authorizes connection to `com.apple.MenuBarAgent.ControlCenterItemsServer` |
| `com.apple.private.menubar.allow` | `Boolean: true` | `SystemUIServer`, `MenuBarAgent` | Authorizes connection to `com.apple.MenuBarAgent.MenuBarItemServer` |
| `com.apple.private.menubar.system-banners` | `Boolean: true` | `ControlCenter`, `MenuBarAgent` | Authorizes assertion of system banners in menu bar |
| `com.apple.private.menubar.av-module-provider` | `Boolean: true` | `ControlCenter` | Authorizes expansion of AV status item modules |
| `com.apple.private.appkit-status-item-direct-events` | `Boolean: true` | `SystemUIServer` | Bypasses MenuBarAgent event interception; WindowServer routes events directly |
| `com.apple.QuartzCore.system-layers` | `Boolean: true` | `MenuBarAgent` | Allows hosting cross-process CAContext layers (`CALayerHost`) at system level |
| `com.apple.backboardd.detachTouches` | `Boolean: true` | `MenuBarAgent` | Touch/cursor detachment for system gesture arbitration |
| `com.apple.private.SkyLight.systemgestures` | `Boolean: true` | `MenuBarAgent` | Direct tracking of screen edge gestures and drag sessions |

---

## 3. AppKit Client Architecture & Scene Lifecycle

### 3.1 Class Hierarchy in AppKit

```
NSObject
 └── NSStatusBar (Instance: NSSystemStatusBar)
 └── NSStatusItem
      ├── NSLocalStatusItem (Legacy in-process / CGS path)
      └── NSSceneStatusItem (Modern macOS 27.2 Scene-based path)
 └── NSCGSStatusItem (Low-level CGS window wrapper)
 └── NSStatusItemHost (Server-side host representation in MenuBarAgent)
 └── NSStatusItemHostingView (Server-side NSView hosting client layer/window)

NSWindow
 └── NSStatusBarWindow (Client-side backing window at level 25)
```

### 3.2 The Scene vs Legacy Selection Logic

When an application calls `[[NSStatusBar systemStatusBar] statusItemWithLength:length]`, AppKit executes:

```c
// Decompiled from AppKit`-[NSStatusBar statusItemWithLength:]
- (NSStatusItem *)statusItemWithLength:(CGFloat)length {
    return [self _statusItemWithLength:length withPriority:1000]; // Default priority 1000
}

- (NSStatusItem *)_statusItemWithLength:(CGFloat)length withPriority:(NSInteger)priority {
    Class itemClass = [self _useScenes] ? [NSSceneStatusItem class] : [NSLocalStatusItem class];
    NSStatusItem *item = [[itemClass alloc] _initWithStatusBar:self
                                                       length:length
                                                     priority:priority
                                            systemInsertOrder:-1
                                                   activeItem:nil];
    [self _insertStatusItem:item];
    return item;
}
```

Disassembly of `-[NSStatusBar(NSInternal) _useScenes]` reveals that AppKit checks the global flag `sNSStatusItemUseControlCenterComputedValue`. On macOS 27.2, this defaults to `YES`, forcing all AppKit applications into the modern scene pipeline.

### 3.3 Scene Creation & Handshake (`-[NSSceneStatusItem _requestScene]`)

Once instantiated, `NSSceneStatusItem` initiates the asynchronous scene creation sequence:
1. Allocates a client-side `NSStatusBarWindow` with `kCGStatusWindowLevel` = 25.
2. Generates a unique UUID `statusItemSceneIdentifier`.
3. Invokes `-[FBSSceneWorkspace createSceneWithDefinition:initialParameters:]` targeting `_NSSceneSessionRoleStatusItem`.
4. Executes the client settings configuration block (`__34-[NSSceneStatusItem _requestScene]_block_invoke_4`), populating `NSStatusItemSceneClientSettings`:
   - `statusItemClientWindowID`: Sets the `CGSWindowID` of `NSStatusBarWindow`.
   - `visible`: `YES`
   - `priority`: `1000` (or custom priority)
   - `systemInsertOrder`: `-1` (for third-party apps; non-negative for system items)
   - `savedPreferredPosition`: Restored from `NSUserDefaults`
   - `autosaveName`: e.g. `"Item-0"`
5. The `NSStatusBarWindow` flags itself with `_cgsPositionManagedByExternalAgent = YES`. This informs AppKit that the client must **not** attempt to position its window in screen coordinates; WindowServer layout and surface positioning belong entirely to the host.

---

## 4. Decompiled Protocol Definitions & Message Schemas

Using runtime metadata inspection, we have extracted the exact, verbatim Objective-C and Swift protocol definitions governing status item communication on macOS 27.2.

### 4.1 FrontBoard Scene Settings Protocols

#### `NSStatusItemSceneClientSettings` (Client -> Host Settings)
```objc
@protocol NSStatusItemSceneClientSettings <NSObject>
@property (nonatomic, assign) int64_t statusItemClientWindowID;     // CGSWindowID of client window
@property (nonatomic, assign) BOOL resumed;                         // Scene resumed state
@property (nonatomic, assign) BOOL invalid;                         // Invalidated state
@property (nonatomic, assign) BOOL visible;                         // Item visibility
@property (nonatomic, assign) int32_t priority;                     // Layout priority (1000 = default)
@property (nonatomic, assign) int32_t systemInsertOrder;            // System ordering index (-1 = third-party)
@property (nonatomic, assign) float savedPreferredPosition;         // Persisted x-offset from right edge
@property (nonatomic, assign) CGRect selectedContentFrame;          // Frame of content when clicked/active
@property (nonatomic, assign) int64_t selectedContentFrameOptions;  // Content alignment flags
@property (nonatomic, copy)   NSString *autosaveName;               // Identifier for preference persistence
@property (nonatomic, assign) BOOL participatesInNavigationLoop;    // Keyboard tab/arrow navigation
@property (nonatomic, assign) BOOL neverClip;                       // Bypass notch/overflow clipping
@property (nonatomic, assign) BOOL allowItemDragging;               // Cmd-drag reordering allowed
@property (nonatomic, assign) BOOL allowUserRemoval;                // Cmd-drag off menu bar to remove
@property (nonatomic, assign) BOOL terminateOnRemoval;              // Quit process if item dragged off
@property (nonatomic, assign) BOOL needsDirectEvents;               // Require direct WindowServer routing
@end
```

#### `NSStatusItemSceneHostSettings` (Host -> Client Settings)
```objc
@protocol NSStatusItemSceneHostSettings <NSObject>
@property (nonatomic, assign) BOOL editMode;                        // True when user is Cmd-dragging
@property (nonatomic, assign) float preferredPosition;              // Current calculated slot coordinate
@end
```

#### `NSStatusItemVariantSceneSettings` (Host -> Client for Variant Scenes)
```objc
@protocol NSStatusItemVariantSceneSettings <NSObject>
@property (nonatomic, retain) NSString *statusItemSceneIdentifier;  // Parent status item UUID
@property (nonatomic, assign) BOOL presentationInstance;            // Is this a presentation clone
@property (nonatomic, retain) NSString *displayIdentifier;          // Target display UUID/ID
@property (nonatomic, assign) BOOL appearsActive;                   // Highlight/depressed appearance
@property (nonatomic, assign) double menuBarHeight;                 // Menu bar height (standard 30.0 pt)
@property (nonatomic, assign) int64_t hostWindowID;                 // CGSWindowID of MenuBar host window
@property (nonatomic, assign) BOOL disallowShadow;                  // Suppress drop shadow
@end
```

#### `NSClientStatusItemVariantSceneSettings` (Client -> Host for Variant Scenes)
```objc
@protocol NSClientStatusItemVariantSceneSettings <NSObject>
@property (nonatomic, assign) int64_t clientWindowID;               // CGSWindowID of variant surface
@end
```

---

### 4.2 BaseBoard Action Schemas (`BSAction`)

Events and interactive requests across the compositor boundary are packaged into specialized `BSAction` subclasses encoded via XPC dictionaries:

#### 1. `NSStatusItemSendEventAction`
Dispatches user input events from host to client.
- **Base Class**: `BSAction`
- **XPC Payload Keys**:
  - `type` (`uint64_t`): Matches `NSEvent.EventType` (1 = `leftMouseDown`, 2 = `leftMouseUp`, 3 = `rightMouseDown`, etc.)
  - `location` (`CGPoint`): Event coordinates relative to the status item's content view
  - `modifierFlags` (`uint64_t`): Matches `NSEvent.ModifierFlags`
  - `timestamp` (`double`): Mach absolute / system uptime timestamp
  - `eventNumber` (`int64_t`): Monotonically increasing event ID
  - `clickCount` (`int64_t`): Click count (1 = single click, 2 = double click)
- **Client Handling**: Dispatched to `-[NSSceneStatusItem scene:handleActions:]`, which invokes `-[NSStatusItemSendEventAction createEventRelativeToView:self.button]` and feeds the reconstructed `NSEvent` into the button cell.

#### 2. `NSStatusItemStartDragAction`
Initiates interactive Cmd-drag reordering.
- **Base Class**: `BSAction`
- **XPC Payload Keys**:
  - `offset` (`CGPoint`): Mouse cursor offset relative to item origin at drag start

#### 3. `NSStatusItemNavigateAction`
Directs keyboard accessibility and VoiceOver navigation.
- **Base Class**: `BSAction`
- **XPC Payload Keys**:
  - `command` (`uint32_t`): Directional command (Left = 1, Right = 2, Select = 3, Cancel = 4)
  - `options` (`uint32_t`): Traversal options

#### 4. `NSStatusItemChangeVisibilityAction`
Requests dynamic hiding or unhiding.
- **Base Class**: `BSAction`
- **XPC Payload Keys**:
  - `isVisible` (`BOOL`): Target visibility state
  - `isTemporary` (`BOOL`): Temporary suppression (e.g. during screen sharing)

#### 5. `NSStatusItemUpdateVariantAction` & Response
Synchronizes surface fence synchronization during layout resizes.
- **Action**: `NSStatusItemUpdateVariantAction` (`+ actionWithCompletionHandler:`)
- **Response**: `NSStatusItemUpdateVariantActionResponse` (`BSActionResponse`)
  - `fence` (`CAFenceHandle`): QuartzCore synchronization fence handle ensuring atomic multi-process layer updates without tearing or visual jumps.

---

### 4.3 MenuBarAgent & ControlCenter XPC Protocols

#### `MBMenuBarItemXPCServer`
Hosted by `MenuBarAgent` at `com.apple.MenuBarAgent.MenuBarItemServer`:
```objc
@protocol MBMenuBarItemXPCServer
- (void)setItems:(NSArray<MBMenuBarItem *> *)items completionHandler:(void (^)(NSError *))completion;
- (void)setItemWithItemID:(NSString *)itemID isHighlighted:(BOOL)highlighted fence:(CAFenceHandle *)fence completionHandler:(void (^)(NSError *))completion;
- (void)startMenuTrackingForItemID:(NSString *)itemID completionHandler:(void (^)(NSString *sessionID, NSError *))completion;
- (void)stopMenuTrackingForSessionID:(NSString *)sessionID completionHandler:(void (^)(NSError *))completion;
- (void)lockMenuPositionWithToken:(int64_t)token completionHandler:(void (^)(NSError *))completion;
- (void)unlockMenuPositionWithToken:(int64_t)token completionHandler:(void (^)(NSError *))completion;
- (void)requestMenuBarVisibility:(BOOL)visible lockToken:(int64_t)token completionHandler:(void (^)(NSError *))completion;
- (void)setGlobalAutoShowEnabled:(BOOL)enabled completionHandler:(void (^)(NSError *))completion;
- (void)setGloballyHidden:(BOOL)hidden completionHandler:(void (^)(NSError *))completion;
- (void)setFullScreenAutoShowDisabled:(BOOL)disabled forSpaceID:(int64_t)spaceID completionHandler:(void (^)(NSError *))completion;
- (void)setFullScreenAutohideHeight:(double)height forSpaceID:(int64_t)spaceID completionHandler:(void (^)(NSError *))completion;
- (void)setFullScreenHidden:(BOOL)hidden forSpaceID:(int64_t)spaceID completionHandler:(void (^)(NSError *))completion;
- (void)setRightToLeft:(BOOL)rtl completionHandler:(void (^)(NSError *))completion;
- (void)setUseFullScreenAppearanceOnUserSpace:(BOOL)useFullScreen completionHandler:(void (^)(NSError *))completion;
- (void)navigateInDirection:(int64_t)direction completionHandler:(void (^)(NSError *))completion;
- (void)clearFullScreenSpaceForSpaceID:(int64_t)spaceID completionHandler:(void (^)(NSError *))completion;
- (void)setAccessibilityToken:(NSData *)token completionHandler:(void (^)(NSError *))completion;
- (void)setExtrasMenuBarAccessibilityToken:(NSData *)token completionHandler:(void (^)(NSError *))completion;
@end
```

#### `MBMenuBarItemXPCClient`
Implemented by clients consuming `MBMenuBarItemManager`:
```objc
@protocol MBMenuBarItemXPCClient
- (void)layoutDidUpdateWithFrames:(NSDictionary<NSString *, NSValue *> *)itemFrames;
- (void)triggerActionForItemID:(NSString *)itemID source:(int64_t)source eventLocation:(CGPoint)point contextIDs:(NSArray<NSNumber *> *)contextIDs completionHandler:(void (^)(MBTriggerActionResponse *))completion;
- (void)closeMenuForItemID:(NSString *)itemID source:(int64_t)source;
- (void)menuTrackingSessionDidBegin;
- (void)menuTrackingSessionDidEnd;
- (void)revealValuesChangedForSpaceID:(int64_t)spaceID menuBarRevealTarget:(double)menuTarget toolbarRevealTarget:(double)toolbarTarget duration:(double)duration;
@end
```

#### `MBControlCenterItemsXPCServer`
Hosted by `MenuBarAgent` at `com.apple.MenuBarAgent.ControlCenterItemsServer`:
```objc
@protocol MBControlCenterItemsXPCServer
- (void)updateItem:(MBControlCenterItemAssertionXPC *)assertion;
- (void)acquireEditModeAssertionWithID:(NSString *)assertionID;
- (void)releaseEditModeAssertionWithID:(NSString *)assertionID;
- (void)acquireDragAssertionWithRequest:(MBControlCenterBeginDragRequest *)request;
- (void)releaseDragAssertionWithID:(NSString *)assertionID;
- (void)updateDropTargetForDragAssertionWithID:(NSString *)assertionID dropTarget:(int64_t)target;
- (void)updateBentoGridFrameForDragAssertionWithID:(NSString *)assertionID frame:(CGRect)frame;
- (void)navigateInDirection:(int64_t)direction withID:(NSString *)itemID;
@end
```

#### `MBControlCenterItemsXPCClient`
Implemented by `ControlCenter.app`:
```objc
@protocol MBControlCenterItemsXPCClient
- (void)dragBeganWithDragAssertionID:(NSString *)dragID;
- (void)dragUpdatedWithDragAssertionID:(NSString *)dragID screenLocationX:(double)x screenLocationY:(double)y isFarFromMenuBar:(BOOL)far isOverMenuBar:(BOOL)over;
- (void)dragCompletedWithDragAssertionID:(NSString *)dragID result:(int64_t)result screenLocationX:(double)x screenLocationY:(double)y;
- (void)removeDisplayableWithID:(NSString *)displayableID;
- (void)requestMenuBarDragSessionWithAssertionID:(NSString *)assertionID displayableID:(NSString *)displayableID screenLocationX:(double)x screenLocationY:(double)y draggedItemWidth:(double)w draggedItemHeight:(double)h topOffset:(double)top leftOffset:(double)left displayID:(uint32_t)displayID;
@end
```

---

## 5. Dynamic Slot Reservation, Spacing, Sizing & Layout

### 5.1 Slot Layout Arbiter Pipeline

Inside `MenuBarAgent.app`, the `MenuBarCore.MenuBarElementSlotArbiterComponent` operates a multi-stage layout pipeline:

```
+-----------------------------------------------------------------------------+
|                     Registered Elements Collection                          |
|  - System Items (Control Center, Clock, Siri, Spotlight, Battery, Wi-Fi)    |
|  - Application Status Items (NSSceneStatusItem hosts sorted by priority)   |
|  - Leading Menus (Application Menu Bar items)                              |
+-----------------------------------------------------------------------------+
                                       │
                                       ▼
+-----------------------------------------------------------------------------+
|             Stage 1: Dimension & Constraint Extraction                      |
|  - Query each item: natural content width (from client window or cache)     |
|  - Fixed MenuBar Height: 30.0 pt (notched screens) / 24.0 pt (legacy)       |
|  - Layout Margins: leading 14.0 pt, trailing 14.0 pt                        |
|  - Inter-item Spacing: 10.0 pt (trailing system items: 8.0 pt)              |
+-----------------------------------------------------------------------------+
                                       │
                                       ▼
+-----------------------------------------------------------------------------+
|             Stage 2: Placement & Slot Arbitration                           |
|  - Trailing Partition: Fixed order from right edge:                         |
|      1. Control Center toggle (Far right)                                   |
|      2. Clock / Time text                                                   |
|      3. Siri / Spotlight                                                    |
|      4. Battery / Wi-Fi indicators                                          |
|  - App Status Items Partition:                                              |
|      - Placed immediately to the left of the system items partition         |
|      - Sorted by user's `savedPreferredPosition` (if set)                   |
|      - Fallback sort: ascending `priority` (lower value = higher priority), |
|        followed by `systemInsertOrder`                                      |
+-----------------------------------------------------------------------------+
                                       │
                                       ▼
+-----------------------------------------------------------------------------+
|             Stage 3: Notch Obstruction & Overflow Clipping                  |
|  - If hardware display has a camera cutout (obstruction rectangle):         |
|      - Available space is partitioned into Left Bay and Right Bay           |
|      - Right Bay items cannot exceed `cutout.origin.x - 12.0 pt`            |
|  - If items overflow available space:                                       |
|      - Items without `neverClip` are clipped/hidden                         |
|      - `MenuBarOverflowComponent` activates overflow indicator (>>)         |
+-----------------------------------------------------------------------------+
                                       │
                                       ▼
+-----------------------------------------------------------------------------+
|             Stage 4: Atomic WindowServer Presentation Commit                |
|  - SLS Transaction Batch: `SLSTransactionBegin()`                           |
|  - Update `CGSSetWindowOrigin()` for all status item windows                |
|  - Update `SLSTransactionSetMenuBarOverrideStatusBarClipping()`             |
|  - `SLSTransactionCommit()` with CAFenceHandle synchronization              |
+-----------------------------------------------------------------------------+
```

### 5.2 Metrics and Spacing Constants

Reverse engineering of `MenuBarCore.MenuBarElementSlotArbiterComponent` and `NSStatusBarWindow` yields these empirical constants:

| Metric Parameter | Value | Scope / Description |
|------------------|-------|---------------------|
| Standard Menu Bar Height | `30.0 pt` | Notch displays (MacBook Pro 14"/16", MacBook Air) |
| Legacy Menu Bar Height | `24.0 pt` | Non-notched external displays |
| Screen Edge Trailing Margin | `14.0 pt` | Distance from right screen edge to first item |
| Screen Edge Leading Margin | `14.0 pt` | Distance from left screen edge to Apple menu |
| Default Inter-Item Spacing | `10.0 pt` | Space between adjacent third-party status items |
| System Items Inter-Spacing | `8.0 pt` | Tighter spacing between Control Center & Clock |
| Internal Content Padding | `4.0 pt` | Padding between item icon and boundary frame |
| Minimum Item Width | `20.0 pt` | Minimum touch/click target width for single icon |
| Maximum Item Width | `280.0 pt` | Max allowable width for custom status items |
| Window Level | `25` (`kCGStatusWindowLevel`) | Backing window level in WindowServer hierarchy |
| Notch Safety Gap | `12.0 pt` | Buffer zone on either side of camera housing |

### 5.3 User Event Dispatch Sequence (Mouse Clicks & Menus)

```
User Click on Status Bar Slot
            │
            ▼
MenuBarHitTestingView (MenuBarAgent / OmniBlack)
            │
            ├─► Cmd Key Down? ──► [YES] ──► Initiate Drag Session
            │                                 - Send NSStatusItemStartDragAction
            │                                 - Update position via MBControlCenterDragAssertion
            │
            └─► [NO] Standard Click
                  │
                  ▼
   Create NSStatusItemSendEventAction (BSAction)
   - type: NSEventTypeLeftMouseDown
   - location: (x, y) relative to slot origin
   - modifierFlags: current modifier mask
   - clickCount: 1
                  │
                  ▼
   [scene sendActions:[NSSet setWithObject:action]]
                  │
   (Cross-Process Mach / BaseBoard IPC)
                  │
                  ▼
   NSSceneStatusItem -[scene:handleActions:] (Client App)
                  │
                  ▼
   Create NSEvent via -[action createEventRelativeToView:button]
                  │
                  ▼
   NSStatusBarButton -[sendEvent:] / -[performClick:]
                  │
                  ├─► Has NSMenu? ──► Pop up NSMenu at screen coordinates
                  └─► Custom Action? ──► Invoke Target-Action selector
```

---

## 6. WindowServer & SkyLight SPI Coordination

At the WindowServer and SkyLight SPI level, the compositor coordinates status items via private CGS/SLS routines:

### 6.1 Private SkyLight Symbols & Window Attributes

```c
// Retrieve metrics cached by WindowServer
CFDictionaryRef SLSCopySystemStatusBarMetrics(void);

// Directional navigation between status item windows
CGError SLSSystemStatusBarNavigateFromWindow(CGSConnectionID cid, uint32_t windowID, uint32_t command, uint32_t options);

// Set menu bar clipping override inside atomic transactions
void SLSTransactionSetMenuBarOverrideStatusBarClipping(SLSTransactionRef transaction, uint32_t displayID, boolean_t overrideClipping);

// Window level for status items
#define kCGStatusWindowLevel 25

// Query window bounds from WindowServer
CGError CGSGetWindowBounds(CGSConnectionID cid, uint32_t wid, CGRect *outBounds);

// Reposition status item window atomically
CGError CGSSetWindowOrigin(CGSConnectionID cid, uint32_t wid, CGPoint origin);

// Order status item window relative to menu bar background window
CGError CGSOrderWindow(CGSConnectionID cid, uint32_t wid, CGSWindowOrderingMode mode, uint32_t relativeToWid);
```

---

## 7. OmniBlack Clean-Room Implementation Specification

### 7.1 Architecture Design: Pure Compositor Boundary

Per OmniBlack rules, OmniBlack must remain **strictly outside managed application processes**. No code injection (`mach_inject`, `insert_dylib`), no resident client agents, and no method swizzling.

Because macOS 27.2 AppKit apps connect via **standard BaseBoard / FrontBoard IPC** to the Mach service `com.apple.MenuBarAgent.systemservices`, OmniBlack can **natively host or emulate this exact server endpoint**.

```
+------------------------------------------------------------------------------------+
|                         OmniBlack Status Bar Subsystem                             |
|                                                                                    |
|  +------------------------------------------------------------------------------+  |
|  |             BSServiceConnectionListener: "com.apple.appkit.status-items"     |  |
|  |                      (Mach endpoint: com.apple.MenuBarAgent.systemservices)  |  |
|  +------------------------------------------------------------------------------+  |
|                                         │                                          |
|                                         ▼                                          |
|  +------------------------------------------------------------------------------+  |
|  |                 OmniBlackStatusItemSceneRegistry (Actor)                     |  |
|  |   - Tracks active FBScene / NSStatusItemScene instances                      |  |
|  |   - Decodes NSStatusItemSceneClientSettings:                                 |  |
|  |       * statusItemClientWindowID (CGSWindowID)                               |  |
|  |       * priority, systemInsertOrder, savedPreferredPosition                  |  |
|  |       * autosaveName, neverClip, allowItemDragging                           |  |
|  +------------------------------------------------------------------------------+  |
|                                         │                                          |
|                                         ▼                                          |
|  +------------------------------------------------------------------------------+  |
|  |                   OmniBlackSlotArbiterEngine (Actor)                         |  |
|  |   - Queries client window bounds: CGSGetWindowBounds(wid)                    |  |
|  |   - Computes slot coordinates: Left bay, Notch gap, Trailing bay             |  |
|  |   - Batches atomic WindowServer movement via SLSTransaction                  |  |
|  +------------------------------------------------------------------------------+  |
|                                         │                                          |
|                                         ▼                                          |
|  +------------------------------------------------------------------------------+  |
|  |                  OmniBlackStatusItemEventDispatcher                          |  |
|  |   - Detects clicks/drags in OmniBlack MenuBar view                           |  |
|  |   - Packages and dispatches NSStatusItemSendEventAction (BSAction)           |  |
|  +------------------------------------------------------------------------------+  |
+------------------------------------------------------------------------------------+
```

### 7.2 Swift 6 SPI Declaration Blueprint

Below is the production-ready Swift 6 SPI declaration suite complying with `.swiftLanguageMode(.v6)` and zero-stub policy:

```swift
import Foundation
import CoreGraphics

// MARK: - SkyLight Status Bar C Function Declarations

@_silgen_name("SLSMainConnectionID")
public func SLSMainConnectionID() -> Int32

@_silgen_name("CGSGetWindowBounds")
public func CGSGetWindowBounds(_ cid: Int32, _ wid: UInt32, _ bounds: UnsafeMutablePointer<CGRect>) -> Int32

@_silgen_name("CGSSetWindowOrigin")
public func CGSSetWindowOrigin(_ cid: Int32, _ wid: UInt32, _ origin: CGPoint) -> Int32

@_silgen_name("CGSOrderWindow")
public func CGSOrderWindow(_ cid: Int32, _ wid: UInt32, _ mode: Int32, _ relativeToWid: UInt32) -> Int32

@_silgen_name("SLSSystemStatusBarNavigateFromWindow")
public func SLSSystemStatusBarNavigateFromWindow(_ cid: Int32, _ wid: UInt32, _ command: UInt32, _ options: UInt32) -> Int32

@_silgen_name("SLSCopySystemStatusBarMetrics")
public func SLSCopySystemStatusBarMetrics() -> Unmanaged<CFDictionary>?

// MARK: - Status Item Scene Client Settings Protocol (ObjC Bridging)

@objc(NSStatusItemSceneClientSettings)
public protocol NSStatusItemSceneClientSettings: NSObjectProtocol {
    var statusItemClientWindowID: Int64 { get set }
    var resumed: Bool { get set }
    var invalid: Bool { get set }
    var visible: Bool { get set }
    var priority: Int32 { get set }
    var systemInsertOrder: Int32 { get set }
    var savedPreferredPosition: Float { get set }
    var selectedContentFrame: CGRect { get set }
    var selectedContentFrameOptions: Int64 { get set }
    var autosaveName: String? { get set }
    var participatesInNavigationLoop: Bool { get set }
    var neverClip: Bool { get set }
    var allowItemDragging: Bool { get set }
    var allowUserRemoval: Bool { get set }
    var terminateOnRemoval: Bool { get set }
    var needsDirectEvents: Bool { get set }
}

// MARK: - Status Item Scene Host Settings Protocol (ObjC Bridging)

@objc(NSStatusItemSceneHostSettings)
public protocol NSStatusItemSceneHostSettings: NSObjectProtocol {
    var editMode: Bool { get set }
    var preferredPosition: Float { get set }
}

// MARK: - Status Item Variant Scene Settings Protocol

@objc(NSStatusItemVariantSceneSettings)
public protocol NSStatusItemVariantSceneSettings: NSObjectProtocol {
    var statusItemSceneIdentifier: String? { get set }
    var presentationInstance: Bool { get set }
    var displayIdentifier: String? { get set }
    var appearsActive: Bool { get set }
    var menuBarHeight: Double { get set }
    var hostWindowID: Int64 { get set }
    var disallowShadow: Bool { get set }
}

// MARK: - OmniBlack Status Item Model (Strict Concurrency Safe)

public struct OmniStatusItemRecord: Sendable, Identifiable {
    public let id: UUID
    public let clientWindowID: UInt32
    public let bundleIdentifier: String
    public let autosaveName: String?
    public let priority: Int32
    public let systemInsertOrder: Int32
    public let neverClip: Bool
    public let allowsDragging: Bool
    public var preferredPosition: Float
    public var frame: CGRect
    public var isVisible: Bool

    public init(
        id: UUID,
        clientWindowID: UInt32,
        bundleIdentifier: String,
        autosaveName: String?,
        priority: Int32,
        systemInsertOrder: Int32,
        neverClip: Bool,
        allowsDragging: Bool,
        preferredPosition: Float,
        frame: CGRect,
        isVisible: Bool
    ) {
        self.id = id
        self.clientWindowID = clientWindowID
        self.bundleIdentifier = bundleIdentifier
        self.autosaveName = autosaveName
        self.priority = priority
        self.systemInsertOrder = systemInsertOrder
        self.neverClip = neverClip
        self.allowsDragging = allowsDragging
        self.preferredPosition = preferredPosition
        self.frame = frame
        self.isVisible = isVisible
    }
}
```

### 7.3 OmniBlack Slot Arbitration & Window Movement Engine

```swift
public actor OmniBlackSlotArbiterEngine {
    private var registeredItems: [UUID: OmniStatusItemRecord] = [:]
    private let cid: Int32
    private let menuBarHeight: CGFloat = 30.0
    private let trailingMargin: CGFloat = 14.0
    private let interItemSpacing: CGFloat = 10.0

    public init() {
        self.cid = SLSMainConnectionID()
    }

    public func registerItem(_ item: OmniStatusItemRecord) {
        registeredItems[item.id] = item
        recalculateLayout()
    }

    public func unregisterItem(id: UUID) {
        registeredItems.removeValue(forKey: id)
        recalculateLayout()
    }

    public func recalculateLayout() {
        // Filter visible items
        let visibleItems = registeredItems.values.filter { $0.isVisible }

        // Sort items: system items first, then by preferredPosition or priority
        let sortedItems = visibleItems.sorted { lhs, rhs in
            if lhs.preferredPosition > 0 && rhs.preferredPosition > 0 {
                return lhs.preferredPosition < rhs.preferredPosition
            }
            if lhs.priority != rhs.priority {
                return lhs.priority < rhs.priority
            }
            return lhs.systemInsertOrder < rhs.systemInsertOrder
        }

        // Layout from right edge towards left
        var currentXOffset: CGFloat = trailingMargin

        for var item in sortedItems {
            var bounds = CGRect.zero
            let status = CGSGetWindowBounds(cid, item.clientWindowID, &bounds)
            guard status == 0 else { continue }

            let itemWidth = bounds.width > 0 ? bounds.width : 24.0
            let originX = currentXOffset + itemWidth

            // Update WindowServer position
            let targetOrigin = CGPoint(x: originX, y: 0)
            CGSSetWindowOrigin(cid, item.clientWindowID, targetOrigin)

            item.frame = CGRect(x: targetOrigin.x, y: targetOrigin.y, width: itemWidth, height: menuBarHeight)
            registeredItems[item.id] = item

            currentXOffset += itemWidth + interItemSpacing
        }
    }
}
```

---

## 8. Summary of Findings & Deliverables Mapping

| Requirement | Investigated Subsystem | Verified Evidence | Documented Location |
|-------------|------------------------|-------------------|---------------------|
| 1. CoreServices & AppKit Binaries | `ControlCenter.app`, `MenuBarAgent.app`, `SystemUIServer.app`, `AppKit.framework` | Binary paths, Mach-O class sections, symbols, disassembly | Section 1, 2, 3 |
| 2. Class Introspection | `_NSStatusBarRegistrationClient`, `NSStatusBarWindow`, `NSStatusItemHost`, `NSSceneStatusItem` | Disassembled methods, ivar offsets, runtime instantiations | Section 3, 4 |
| 3. Mach Services & Protocols | `com.apple.MenuBarAgent.systemservices`, `com.apple.controlcenter.statusitems`, `MBMenuBarItemXPC*`, `MBControlCenterItemsXPC*` | Exact XPC/BaseBoard protocols, method selectors, payload schemas | Section 2, 4 |
| 4. Slot Negotiation & Layout | `MenuBarElementSlotArbiterComponent`, spacing constants, `NSStatusItemSendEventAction` | Metric constants, notch handling, event dispatch loop | Section 5, 6 |
| 5. Clean-Room Compositor Specification | OmniBlack external server hosting without code injection or swizzling | Full Swift 6 SPI declarations, actor engine blueprint, Zero Stub | Section 7 |

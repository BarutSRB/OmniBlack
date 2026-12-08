# OmniBlack Clean-Room Implementation Blueprint: macOS Top Status Bar Architecture

**Target OS**: macOS 27.2 (Darwin 27.2.0 arm64e, Apple Silicon, Build `26B5091g`)  
**Project**: OmniBlack Window Manager & Compositor  
**Classification**: Production Architecture & Engineering Specification  
**Compliance**: Strict External Compositor Boundary, Zero Injection/Swizzling, Restricted > Private > Public API Priority  

---

## 1. Architectural Philosophy & OmniBlack Guidelines

### 1.1 The External Compositor Boundary
OmniBlack operates as an external, out-of-process window manager and compositor. Under no circumstances may OmniBlack employ:
- Dynamic library injection (`mach_inject`, `DYLD_INSERT_LIBRARIES`, `task_for_pid` code injection)
- Resident client agents living in target application address spaces
- Objective-C runtime swizzling or binary patching of external processes
- Direct mutation of client application heap memory

The macOS 27.2 status bar architecture reverse-engineered in this project proves that Apple's modern status bar (`NSSceneStatusItem`) is fundamentally **decoupled and scene-based**. Client applications do not own screen positioning; they instantiate a backing window at `kCGStatusWindowLevel` (`25`), mark it as `_cgsPositionManagedByExternalAgent = YES`, and negotiate layout and events via BaseBoard / FrontBoard IPC (`com.apple.appkit.status-items` on Mach service `com.apple.MenuBarAgent.systemservices`).

OmniBlack can natively host or proxy this exact BaseBoard service domain, taking complete clean-room control over status item layout, ordering, styling, and interactions without touching client address spaces.

### 1.2 API Selection Priority Hierarchy
When interacting with macOS subsystems:
1. **Restricted APIs (1st Choice — Most Preferred)**:
   - Mach bootstrap check-in and lookup (`com.apple.MenuBarAgent.systemservices`, `com.apple.dock.server`, `com.apple.notificationcenterui.menu`).
   - Entitlement-gated MIG routines (`_XRegisterMenuBarAgent`, `PKGTransactionSystemStatusBar*`, `_XSetUniversalOwner`).
2. **Private SPIs (2nd Choice — Second Best)**:
   - Dynamic SkyLight routines (`SLSMainConnectionID`, `SLSNewWindow`, `SLSSetWindowLevel`, `SLSSetWindowTags`, `SLSTransactionCreate`, `SLSTransactionCommit`).
   - Private BaseBoard/FrontBoard protocols (`NSStatusItemSceneClientSettings`, `NSStatusItemSendEventAction`).
3. **Public APIs (3rd Choice — Fully Avoid)**:
   - Avoid standard AppKit `NSStatusBar` APIs and Accessibility polling (`AXUIElement`), which lack atomic transaction control and introduce latency.

---

## 2. OmniBlack Status Bar Subsystem Architecture

The OmniBlack status bar architecture consists of five core actor-isolated subsystems:

```
+------------------------------------------------------------------------------------+
|                         OmniBlack Status Bar Subsystem                             |
|                                                                                    |
|  +------------------------------------------------------------------------------+  |
|  |             OmniBlackMenuBarServer (BSService / Mach Listener)               |  |
|  |  - Mach endpoint: com.apple.MenuBarAgent.systemservices                      |  |
|  |  - Service Domain: com.apple.appkit.status-items                             |  |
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
|                                         │                                          |
|                                         ▼                                          |
|  +------------------------------------------------------------------------------+  |
|  |                      OmniBlackCompositorPresenter                            |  |
|  |   - Creates status bar background & companion windows (Level 25)             |  |
|  |   - Binds companion windows via SLSTransactionSetMenuBarCompanionWindow      |  |
|  |   - Overrides menu bar clipping via SLSTransactionSetMenuBarOverrideStatusBar |  |
|  |   - Flushes atomic layout updates via SLSTransactionCommitUsingMethod(sync)  |  |
|  +------------------------------------------------------------------------------+  |
+------------------------------------------------------------------------------------+
```

---

## 3. Detailed Component Specifications

### 3.1 `OmniBlackMenuBarServer` (Mach & BaseBoard Handshake)
- **Role**: Emulates `MenuBarAgent.app`'s registration listener for AppKit status items.
- **Mach Service Name**: `com.apple.MenuBarAgent.systemservices`
- **BaseBoard Domain**: `com.apple.appkit.status-items`
- **Role Identifier**: `_NSSceneSessionRoleStatusItem`
- **Responsibilities**:
  1. Registers as Mach service via `bootstrap_check_in` or `BSServiceConnectionListener`.
  2. Receives incoming connection requests from third-party applications when they invoke `[[NSStatusBar systemStatusBar] statusItemWithLength:]`.
  3. Accepts and instantiates server-side `FBScene` handles for each status item client.
  4. Delegates client configuration updates to `OmniBlackStatusItemSceneRegistry`.

### 3.2 `OmniBlackStatusItemSceneRegistry` (Actor)
- **Role**: Thread-safe registry maintaining the lifecycle of all connected status item clients.
- **State**:
  - `activeScenes: [UUID: StatusItemSceneRecord]`
  - `windowToSceneMap: [CGSWindowID: UUID]`
- **Record Data Structure**:
  ```swift
  public struct StatusItemSceneRecord: Sendable {
      public let sceneID: UUID
      public let clientPID: pid_t
      public let bundleID: String
      public var clientWindowID: CGSWindowID
      public var priority: Int32
      public var systemInsertOrder: Int32
      public var savedPreferredPosition: Float
      public var autosaveName: String?
      public var neverClip: Bool
      public var allowsDragging: Bool
      public var isVisible: Bool
      public var frame: CGRect
  }
  ```
- **Client Settings Ingestion**:
  When a client pushes an updated `NSStatusItemSceneClientSettings`, the registry extracts:
  - `statusItemClientWindowID`
  - `priority` and `savedPreferredPosition`
  - `visible` and `neverClip` flags
  Then triggers `OmniBlackSlotArbiterEngine.recalculateLayout()`.

### 3.3 `OmniBlackSlotArbiterEngine` (Actor)
- **Role**: Computes layout geometry, slot reservations, spacing, and notch avoidance across all connected physical displays.
- **Layout Constants**:
  - `menuBarHeight`: `30.0 pt` (notched displays) / `24.0 pt` (external displays)
  - `trailingMargin`: `14.0 pt`
  - `leadingMargin`: `14.0 pt`
  - `interItemSpacing`: `10.0 pt` (app items) / `8.0 pt` (system items)
  - `notchSafetyGap`: `12.0 pt`
- **Layout Algorithm**:
  1. **Partitioning**:
     - Right Bay (Trailing): First-party system toggles (Control Center, Clock, Battery, Wi-Fi).
     - Middle Obstruction: Display camera cutout (notch) query via `CGDisplayBounds` / `NSScreen.auxiliaryTopLeftArea`.
     - Left Bay (Leading): Application status items, sorted by `savedPreferredPosition`, then ascending `priority`.
  2. **Geometry Computation**:
     - Queries client window bounds via `CGSGetWindowBounds(cid, wid, &bounds)` (sanitizing non-finite/negative widths).
     - Allocates slots right-to-left using strict weak ordering (system items first, then preferred position, then priority).
     - Enforces notch clearance: When `currentX - width < (notch.maxX + notchSafetyGap)` and `currentX > (notch.minX - notchSafetyGap)`, `currentX` jumps to `notch.minX - notchSafetyGap`, safely transitioning into the Left Bay without physical hardware occlusion.
     - Enforces leading margin: Items overflowing `currentX - width < leadingMargin` are clipped (`isClipped = true`, `frame = .zero`), while `neverClip` items clamp to `leadingMargin`.
  3. **Atomic Commit**:
     - Dispatches layout coordinates to `OmniBlackCompositorPresenter`.

### 3.4 `OmniBlackCompositorPresenter` (WindowServer Integration)
- **Role**: Coordinates atomic WindowServer surface updates using SkyLight SPIs.
- **Window Management**:
  - Creates the OmniBlack status bar host window using `SLSNewWindow`.
  - Sets window level to `kCGStatusWindowLevel` (`25`).
  - Configures window tags:
    - `tags[0] = 0x01208820` (`kCGSOnAllWorkspacesTagBit` | `kCGSSetsCursorInBackgroundTagBit` | `kCGSAvoidsActivationTagBit` | `kCGSIgnoreAsFrontWindowTagBit` | `kCGSDontHideTagBit`)
    - `tags[1] = 0x0000D040` (`kCGSIgnoreForExposeTagBit` | `kCGSSuperStickyTagBit` | `kSLSMenuBarTagBit` | `kCGSMergesWithMenuBar`)
  - Binds companion windows via `SLSTransactionSetMenuBarCompanionWindow`.
  - Enables full-width span with `SLSTransactionSetMenuBarOverrideStatusBarClipping`.
- **Transaction Pipeline**:
  ```swift
  let tx = SLSTransactionCreate(cid)
  for item in layoutPlan {
      var origin = item.origin
      SLSMoveWindow(cid, item.wid, &origin)
      CGSOrderWindow(cid, item.wid, 1 /* OrderAbove */, hostWindowID)
  }
  SLSTransactionCommitUsingMethod(tx, 1 /* Sync */)
  ```

### 3.5 `OmniBlackStatusItemEventDispatcher`
- **Role**: Intercepts pointer events over status item slots and routes them to client processes.
- **Event Flow**:
  1. Hit-tests incoming pointer location against allocated status item slots.
  2. If Command key is pressed:
     - Initiates Cmd-drag reordering session.
     - Updates visual slot during drag.
     - On release, persists new `savedPreferredPosition` and sends `NSStatusItemStartDragAction`.
  3. If normal click:
     - Constructs an `NSStatusItemSendEventAction` (`BSAction`) with `NSEventTypeLeftMouseDown`, relative coordinates, timestamp, and click count.
     - Dispatches action across the BaseBoard scene connection to the client process.
     - Client's `NSSceneStatusItem` reconstructs the `NSEvent` and triggers its menu or button action.

### 3.6 `OmniBlackWidgetBridge`
- **Role**: Bridges status bar triggers to native macOS widgets and notification surfaces.
- **Capabilities**:
  - Connects to `com.apple.notificationcenterui.menu` to trigger the native Notification Center slide-out when clicking the clock.
  - Hosts live widgets directly using `WidgetRenderer.framework` and `ChronoServices.framework` at window level 25.

---

## 4. Multi-Display & Notch Handling Strategy

### 4.1 Notched Screen Geometry
For displays featuring a camera housing (MacBook Pro 14"/16", MacBook Air):
- Menu bar height is fixed at `30.0 pt`.
- The display is partitioned into two disjoint horizontal bays:
  - **Left Bay**: `[0 ... notch.origin.x - 12.0]`
  - **Right Bay**: `[notch.origin.x + notch.size.width + 12.0 ... screen.width]`
- Items are strictly forbidden from rendering within the 12pt safety buffer surrounding the camera housing.

### 4.2 Multi-Monitor Spaces
- Each active `CGDirectDisplayID` maintains an independent slot layout arbiter.
- Multi-display replicant status items are registered via `SLSTransactionSystemStatusBarRegisterReplicantWindow` (opcode `0x3b`), referencing the primary display parent window ID.
- Display configuration changes (`CGDisplayRegisterReconfigurationCallback`) trigger an immediate full rebuild:
  ```c
  SLSTransactionSpaceRebuildMenuBar(tx, spaceID, true);
  ```

---

## 5. Resilience, Watchdog & Dead-Port Recovery

1. **Mach Port Death (`MACH_PORT_DEAD`)**:
   - Register for port death notifications (`mach_port_request_notification` with `MACH_NOTIFY_DEAD_NAME`) on all client window ports and BaseBoard connection ports.
   - Upon receiving dead-name notification, immediately unregister the corresponding status item, reclaim the slot, and trigger `recalculateLayout()` without crashing.
2. **Watchdog Backoff**:
   - If an AppKit client hangs or fails to respond to `NSStatusItemSendEventAction`, timeout after 250ms and release input focus back to the system.
3. **Compositor Re-attach**:
   - If WindowServer restarts (`launchd` restarts WindowServer), OmniBlack's watchdog detects connection invalidation, reacquires `SLSMainConnectionID()`, re-creates backing windows, and re-binds status items.

---

## 6. Implementation Rollout Plan

- **Phase 1: SPI Bridge & Headers** (Deliverables: `SkyLight_StatusBar_SPI.h`, `StatusBarSPI.swift`).
- **Phase 2: Live Verification Test Harness** (Deliverable: `StatusBarTestHarness.swift`): Verify window creation, level 25 assignment, tag application, transaction commit, and live discovery.
- **Phase 3: BaseBoard Service Hosting**: Implement `OmniBlackMenuBarServer` inside `OmniWM` / `OmniBlack` core daemon.
- **Phase 4: Slot Arbiter & Layout Engine**: Integrate notch-aware slot arbitration and preference persistence.
- **Phase 5: Input & Widget Bridge**: Connect `NSStatusItemSendEventAction` dispatch and ChronoServices widget embedding.

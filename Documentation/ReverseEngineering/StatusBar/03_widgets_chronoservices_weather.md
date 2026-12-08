# Reverse Engineering Specification: macOS 27.2 Status Bar Widgets, ChronoServices & Weather Invocation Pipeline

**Target OS**: macOS 27.2 (Darwin 27.2.0 arm64e, Apple Silicon, Build `26B5091g`)  
**Components**: `ChronoCore` (`chronod`), `ChronoServices.framework`, `WidgetRenderer.framework`, `NotificationCenter.app`, `WeatherMenu.app`, `weatherd`  
**Classification**: ExtensionKit, BaseBoard BSService & Remote Surface Composition Specification  
**Compliance**: OmniBlack API Selection Hierarchy (Restricted > Private > Public Avoid)  

---

## 1. Executive Architectural Overview & Component Map

On macOS 27.2, status bar widgets, control center modules, and notification center panels operate across a decoupled, multi-process architecture coordinated via **BaseBoard Services (`BSServiceDomains`)**, **Mach messaging**, and **restricted XPC endpoints**.

Unlike historical macOS releases where status bar popovers were simple in-process `NSMenu` or `NSPopover` instances:
1. **Menu Bar Status Items**:
   - System modules (Clock, Battery, Wi-Fi, Control Center) are owned and rendered by `/System/Library/CoreServices/ControlCenter.app`.
   - Standalone first-party items (such as the Weather status bar item) are managed by dedicated login-item helper apps—specifically `/System/Applications/Weather.app/Contents/Library/LoginItems/WeatherMenu.app` (`com.apple.weather.menu`).
2. **Notification Center & Desktop Widgets**:
   - Hosted, laid out, and animated by `/System/Library/CoreServices/NotificationCenter.app` (`com.apple.notificationcenterui`).
3. **Widget Timelines, Replication & Extension Lifecycle**:
   - Governed centrally by `/System/Library/PrivateFrameworks/ChronoCore.framework/Support/chronod` (`com.apple.chronod`), which coordinates with `/System/Library/Frameworks/ExtensionKit.framework` to execute sandboxed widget extension processes (`*.appex`).
4. **Widget View Rendering Engine**:
   - Decoupled through `/System/Library/PrivateFrameworks/WidgetRenderer.framework`, utilizing SwiftUI hosting controllers backed by **RenderBox** (`RBLayer`) and CoreAnimation remote hosting contexts (`CAContextID` / `CAFenceHandle`).

```
+----------------------------------------------------------------------------------------------------+
|                                         macOS Menu Bar / Status Bar                                 |
|                                                                                                    |
|  [Apple Menu] [App Menus] ... [Weather Status Item] ... [Control Center] [Clock / Date Item]       |
+---------------------------------------+---------------------------------------+--------------------+
                                        │                                       │
                   User Click           │                  User Click           │
                                        ▼                                       ▼
                     +----------------------------+          +-------------------------------------+
                     |      WeatherMenu.app       |          |          ControlCenter.app          |
                     |  (com.apple.weather.menu)  |          |       (com.apple.controlcenter)     |
                     +--------------+-------------+          +------------------+------------------+
                                    │                                           │
                                    │ AppKitPlugin.bundle                       │ XPC: com.apple.
                                    │ (TransparentPanel)                        │ notificationcenterui.menu
                                    ▼                                           ▼
                     +----------------------------+          +-------------------------------------+
                     |     Floating Surface       |          |       NotificationCenter.app        |
                     |  (Layer 25 / kCGStatus)    |          |   (NotificationCenterWindow)        |
                     +--------------+-------------+          +------------------+------------------+
                                    │                                           │
                 WidgetSyncManager  │                                           │ WidgetRenderer.framework
                 & WeatherDaemon    │                                           │ (LiveWidgetContentVC)
                                    ▼                                           ▼
                     +----------------------------+          +-------------------------------------+
                     |          weatherd          |          |          chronod (Daemon)           |
                     |   (WeatherCore / Data)     |          |       (ChronoCore / ChronoKit)      |
                     +----------------------------+          +------------------+------------------+
                                                                                │
                                                                                │ ExtensionKit / RunningBoard
                                                                                ▼
                                                              +-------------------------------------+
                                                              |         WeatherWidget.appex         |
                                                              |      (com.apple.weather.widget)     |
                                                              +-------------------------------------+
```

---

## 2. Framework & Daemon Introspection

### 2.1 ChronoCore Daemon (`chronod`)
- **Binary Path**: `/System/Library/PrivateFrameworks/ChronoCore.framework/Support/chronod`
- **LaunchAgent Plist**: `/System/Library/LaunchAgents/com.apple.chronod.plist`
- **Internal Startup**: `chronod` main function immediately invokes `static ChronoCore._ChronodStartupHelper.bootstrap()`.
- **Database / Metadata Storage**: Backed by `ChronoKit.framework` (`ChronoKit.ChronoMetadataStore`). It maintains SQLite-backed stores:
  - `ConfiguredWidgetStore`: Current widget instances placed in Notification Center and Desktop.
  - `HostConfigurationStore`: Host-specific layout and activation records (`CHSWidgetHost`).
  - `ExtensionStore`: Catalog of installed and discovered `com.apple.widgetkit-extension` providers.
  - `ReloadStateStore`: Timestamps, rate limits, and budgets for timeline evaluations.
- **Mach Services Registered**:
  - `com.apple.chronoservices`
  - `com.apple.chrono.controlcenter`
  - `com.apple.chrono.widgetcenterconnection`
  - `com.apple.chronod.replicator`
  - `com.apple.aps.chrono.PushNotifications`
- **BaseBoard Service Domains (`BSServiceDomains`)**:
  - Domain `com.apple.chrono`:
    - `com.apple.chrono.widget-service` (General widget catalog & host management)
    - `com.apple.chrono.widgetRenderer` (Live rendering and snapshot subscriptions)
    - `com.apple.chrono.activityRenderer` (Live Activity / Dynamic Island subscriptions)
    - `com.apple.chrono.controls` (Interactive Control Center control instances)
    - `com.apple.chrono.tool-service` (Developer tooling and simulation)
  - Domain `com.apple.chrono.accessoryLiveActivities`:
    - `com.apple.chrono.accessoryLiveActivities.app`
    - `com.apple.chrono.accessoryLiveActivities.device`

### 2.2 ChronoServices & ChronoUIServices Frameworks
- **Paths**:
  - `/System/Library/PrivateFrameworks/ChronoServices.framework`
  - `/System/Library/PrivateFrameworks/ChronoUIServices.framework`
- **Core Abstractions**:
  - `CHSWidget`: Value object identifying a specific widget extension (`extensionIdentity`), container (`containerBundleIdentifier`), kind (`kind`), and family (`CHSWidgetFamily`: `.systemSmall`, `.systemMedium`, `.systemLarge`, `.systemExtraLarge`, `.accessoryCircular`, `.accessoryRectangular`, `.accessoryInline`).
  - `CHSWidgetMetrics`: Physical layout metrics (size, corner radius, safe area insets).
  - `CHSWidgetHost`: Client-side handle representing a surface displaying widgets (e.g. Notification Center host, Desktop host). Controls activation state (`activate`, `deactivate`, `invalidate`) and configuration sync (`setConfiguration:`).
  - `CHSWidgetDescriptorProvider`: High-level discovery engine that queries `chronod` for available widgets and emits change events when extensions are added, removed, or modified.
  - `CHUISControlInstance`: Manages interactive control widgets (Buttons, Toggles, Pickers) introduced in macOS 15 / 27.2 for Control Center.

### 2.3 WidgetRenderer Framework
- **Path**: `/System/Library/PrivateFrameworks/WidgetRenderer.framework`
- **Purpose**: Client-side rendering and composition engine used by `NotificationCenter.app` and `ControlCenter.app`.
- **Key Classes**:
  - `WidgetRenderer.BaseWidgetContentViewController`: Root `NSViewController` subclass. Houses a SwiftUI `NSHostingController<AnyView>` and exposes an optional `RBLayer` (`RenderBox` layer) for ultra-high-performance metal rendering. Exposes `isContentTransparent`, `isUsingCoreAnimation`, and `consumeRenderStatistics()`.
  - `WidgetRenderer.LiveWidgetContentViewController`: Subclass managing live, animated widgets. Exposes `isForeground`, `isSnapshotting`, `areAnimationsPaused`, `hasAnimatableContent`, and `requestLaunch()`.
  - `WidgetRenderer.InProcessWidgetInstance`: Conforms to `ChronoUIServices.WidgetInstance`. Connects live view models (`LiveWidgetEntryViewModel`) with `WidgetRendererSessionSubscriptionRequest`.
  - `WidgetRenderer.WidgetArchiveEntry`: Encapsulates pre-rendered timeline snapshots (`ChronoKit.WidgetEntry`) for fast zero-cost display before live extensions activate.

### 2.4 Weather Subsystem (`WeatherMenu.app` & `WeatherWidget.appex`)
- **App Bundle**: `/System/Applications/Weather.app`
- **Status Bar App**: `/System/Applications/Weather.app/Contents/Library/LoginItems/WeatherMenu.app` (`com.apple.weather.menu`)
- **Widget Extension**: `/System/Applications/Weather.app/Contents/PlugIns/WeatherWidget.appex` (`com.apple.weather.widget`)
- **Backend Daemon**: `/System/Library/PrivateFrameworks/WeatherDaemon.framework/weatherd` (PID 1839)
- **Plugin**: `WeatherMenuAppKitPlugin.bundle` inside `WeatherMenu.app`, defining `TransparentPanel` and `AppKitPlugin`.

---

## 3. IPC Endpoints, Mach Services & Entitlements Matrix

| Service / Endpoint | Protocol / Mechanism | Provider Process | Consumer Process | Entitlement Required |
|---|---|---|---|---|
| `com.apple.chronoservices` | BaseBoard Services (`BSServiceDomains`) | `chronod` | `NotificationCenter`, `ControlCenter`, `WeatherMenu` | `com.apple.chronoservices` |
| `com.apple.chrono.widgetRenderer` | BaseBoard BSService (`WRWidgetRendererServiceXPCServer`) | `chronod` | `NotificationCenter.app` | `com.apple.chrono.widgetRenderer` |
| `com.apple.chrono.event-service` | BaseBoard BSService (`CHSWidgetEventServiceServerInterface`) | `chronod` | `NotificationCenter.app`, Widget Hosts | `com.apple.chrono.event-service-publisher` |
| `com.apple.chrono.controlcenter` | Mach / BSService | `chronod` | `ControlCenter.app` | `group.com.apple.chronod` |
| `com.apple.notificationcenterui.menu` | NSXPCConnection (`NCNotificationCenterMenu`) | `NotificationCenter.app` | `ControlCenter.app` (Clock Item) | `com.apple.private.notificationcenter.menu` |
| `com.apple.dock.notificationcenter` | Mach / NSXPCConnection | `Dock.app` | `NotificationCenter.app` | `com.apple.dock.notificationcenter` |
| `com.apple.weather.widget` | ExtensionKit / RunningBoard XPC Service | `WeatherWidget.appex` | `chronod` | `com.apple.developer.extension-host.widget-extension` |
| `group.com.apple.weather` | POSIX Shared Memory / File Coordination | `weatherd` | `WeatherMenu.app`, `WeatherWidget.appex` | `com.apple.security.application-groups: ["group.com.apple.weather"]` |

---

## 4. Decompiled SPIs, Classes, and Protocol Declarations

### 4.1 Status Bar Clock -> Notification Center Trigger Protocol (`NCNotificationCenterMenu`)

Disassembled from `NotificationCenter.app` and `ControlCenter.app`:

```objc
// Mach Service: "com.apple.notificationcenterui.menu"
// Required Entitlement: com.apple.private.notificationcenter.menu

@protocol NCNotificationCenterMenu <NSObject>
// Invoked when user presses mouse down on the Clock status item in the menu bar
- (void)ncMenuMouseDown;

// Invoked when user releases mouse on the Clock status item
- (void)ncMenuMouseUp;

// Toggles Do Not Disturb mode directly from the status item
- (void)ncMenuDNDToggle;

// Queries the initial visual and toggle state of Notification Center
- (void)ncMenugetInitialState:(void (^)(NSDictionary *state))completion;

// Requests space reservation for menu bar encroachment
- (void)ncReserveSpace:(double)space forHostIdentifier:(NSString *)hostIdentifier;

// Liveness ping
- (void)ncPing:(void (^)(BOOL active))completion;
@end

@protocol NCNotificationCenterMenuClient <NSObject>
// Sent back from NotificationCenter to ControlCenter to navigate focus
- (void)ncMenuNavigateInDirection:(long long)direction;
@end
```

### 4.2 Dock / Space Coordination Protocol (`NCDockCommunication`)

Extracted from `NCDockCommunication` in `NotificationCenter.app`:

```objc
// Mach Service: "com.apple.dock.notificationcenter"

@interface NCDockCommunication : NSObject
@property (nonatomic, weak) id<NCDockCommunicationDelegate> delegate;
@property (nonatomic, readonly) uint64_t notificationSpaceID;
@property (nonatomic, readonly) NSSet<NSNumber *> *dockControlledWIDs;
@property (nonatomic, readonly) uint32_t alertWID;

// Toggles Notification Center presentation on a specific physical display ID
- (void)ncToggleNotificationCenterOnDisplay:(int)displayID;

// Closes Notification Center immediately without slide-out animation
- (void)ncCloseNotificationCenterImmediately;

// Alerts and banners presentation
- (void)ncMakeKeyAlert:(id)alert completion:(void (^)(void))completion;
- (void)ncReleaseKeyAlert:(id)alert;
- (void)ncDismissAlert:(id)alert withAnimation:(BOOL)animated completion:(void (^)(void))completion;
@end
```

### 4.3 BaseBoard Widget Service (`CHSChronoWidgetServiceSpecification`)

Extracted via runtime introspection from `ChronoServices.framework`:

```objc
// BaseBoard Domain: "com.apple.chrono"
// Mach Service: "com.apple.chronoservices"
// Service Identifier: "com.apple.chrono.widget-service"

@protocol CHSChronoWidgetServiceServerInterface <NSObject>
// Extension discovery and subscriptions
- (void)subscribeToExtensionsWithProviderOptions:(CHSWidgetExtensionProviderOptions *)options
                                      completion:(void (^)(CHSWidgetExtensionsBox *extensions, BSAction *action, NSError *error))completion;

- (oneway void)fetchDescriptorsForContainerBundleIdentifier:(NSString *)bundleID
                                                 completion:(void (^)(CHSWidgetDescriptorsBox *descriptors, NSError *error))completion;

- (oneway void)reloadDescriptorsForContainerBundleIdentifier:(NSString *)bundleID
                                                  completion:(void (^)(CHSWidgetDescriptorsBox *descriptors, NSError *error))completion;

// Host management
- (oneway void)setWidgetConfiguration:(CHSWidgetConfiguration *)configuration
                      activationState:(NSNumber *)state
            forWidgetHostWithIdentifier:(NSString *)hostIdentifier;

- (oneway void)setActivationState:(NSNumber *)state
      forWidgetHostWithIdentifier:(NSString *)hostIdentifier;

- (oneway void)removeWidgetHostWithIdentifier:(NSString *)hostIdentifier;

- (oneway void)allWidgetConfigurationsByHostWithCompletion:(void (^)(CHSWidgetConfigurationHostsBox *hosts, NSError *error))completion;

// Timeline reload & assertions
- (void)reloadTimeline:(CHSTimelineReloadRequest *)request error:(out id *)error;

- (oneway void)acquireLifetimeAssertionForWidget:(CHSWidget *)widget
                                         metrics:(CHSWidgetMetrics *)metrics
                                        prewarm:(NSNumber *)prewarm
                                        timeout:(NSNumber *)timeout
                                     completion:(void (^)(BSAction *action, NSError *error))completion;

- (BSAction *)acquireKeepAliveAssertionForExtensionBundleIdentifier:(NSString *)bundleID
                                                             reason:(NSString *)reason
                                                              error:(out id *)error;

// AppIntents connection
- (oneway void)getAppIntentsXPCListenerEndpointForBundleIdentifier:(NSString *)bundleID
                                                        completion:(void (^)(NSXPCListenerEndpoint *endpoint, NSData *auditToken, NSError *error))completion;

- (BOOL)remoteWidgetsEnabled;
@end

@protocol CHSChronoWidgetServiceClientInterface <NSObject>
- (oneway void)widgetExtensionsDidChange:(CHSWidgetExtensionsBox *)extensions;
- (oneway void)timelineEntryRelevanceDidChange:(CHSTimelineEntryRelevanceBox *)relevance;
- (oneway void)nearbyDevicesDidChange:(CHSRemoteDevicesBox *)devices;
- (oneway void)activityDidUpdate:(NSString *)activityID payloadID:(NSString *)payloadID;
- (oneway void)handleWidgetRelevanceEvent:(CHSWidgetRelevanceServiceEvent *)event;
@end
```

### 4.4 Live Widget Rendering Protocol (`WRWidgetRendererServiceXPCServer`)

Extracted via runtime introspection from `WidgetRenderer.framework`:

```objc
// BaseBoard Domain: "com.apple.chrono"
// Mach Service: "com.apple.chronoservices"
// Service Identifier: "com.apple.chrono.widgetRenderer"
// Required Entitlement: "com.apple.chrono.widgetRenderer"

@protocol WRWidgetRendererServiceXPCServer <NSObject>
// Subscribes a rendering host to live timeline snapshots for a specific widget session
- (oneway void)subscribe:(WidgetRendererSessionSubscriptionRequest *)request
               completion:(void (^)(WidgetRendererSessionSubscriptionResponse *response, NSError *error))completion;

- (oneway void)unsubscribe:(id)session;

- (oneway void)reloadWidget:(CHSWidget *)widget
                contentType:(CHSWidgetContentType)contentType
                     reason:(NSString *)reason;

- (oneway void)reloadWidgetIfFailed:(CHSWidget *)widget
                        contentType:(CHSWidgetContentType)contentType
                             reason:(NSString *)reason;

- (oneway void)setEnvironmentModifiers:(id)modifiers forSession:(id)session;
- (oneway void)setVisiblySettled:(BOOL)settled forSession:(id)session;
- (oneway void)setWidgetTaskPriority:(long long)priority forSession:(id)session;

// Interactive widget button/toggle tap handling
- (oneway void)handleInteraction:(id)interaction
             authenticationPolicy:(id)policy
                           action:(id)action
                          handler:(void (^)(id result))handler;
@end

@protocol WRWidgetRendererServiceXPCClient <NSObject>
- (oneway void)initializeConnection:(id)connection;
- (oneway void)timelinesDidChange:(id)timelines;
- (oneway void)snapshotsDidChange:(id)snapshots;
- (oneway void)placeholdersDidChange:(id)placeholders;
- (oneway void)extensionsDidChange:(id)extensions;
- (oneway void)clientConfigurationsDidChange:(id)configurations forHost:(NSString *)host;
- (oneway void)systemEnvironmentDidChange:(id)environment;
- (oneway void)captureRendererState:(void (^)(id state))completion;
- (oneway void)flushPowerlog;
@end
```

### 4.5 Weather Status Item & Floating Surface (`WeatherMenuAppKitPlugin`)

Decompiled from `/System/Applications/Weather.app/Contents/Library/LoginItems/WeatherMenu.app/Contents/PlugIns/WeatherMenuAppKitPlugin.bundle`:

```objc
// Floating popover window anchored below the status bar icon
@interface TransparentPanel : NSPanel
@property (nonatomic, readonly) BOOL _windowManagerAware; // Returns YES
@property (nonatomic, readonly) BOOL canBecomeKeyWindow;   // Returns YES
@property (nonatomic, readonly) BOOL canBecomeMainWindow;  // Returns YES
@property (nonatomic, readonly) BOOL _hasActiveAppearance; // Returns YES
@end

@interface AppKitPlugin : NSObject
// Status item session lifecycle
- (void)statusItem:(NSStatusItem *)statusItem didBeginExpandedInterfaceSession:(id)session;
- (void)statusItemDidEndExpandedInterfaceSession:(NSStatusItem *)statusItem animated:(BOOL)animated;

// Menu bar button live weather updates
- (void)updateTemperature:(NSString *)temp temperatureUnit:(NSString *)unit;
- (void)updateConditionIcon:(NSImage *)icon;
- (void)updateAccessibilityDescription:(NSString *)description;

// Window management
- (void)closeMenuView;
- (void)statusBarButtonLongPressedWithRecognizer:(NSPressGestureRecognizer *)recognizer;
- (void)configureMainWindowForSceneIdentifier:(NSString *)scene delegate:(id)delegate;
- (void)windowDidResignKey:(NSNotification *)notification;
- (BOOL)isWeatherRunning;
@end
```

---

## 5. End-to-End Invocation Pipelines

### Pipeline A: Weather Status Bar Item Click -> Floating Forecast Surface

```
[User Clicks Weather Icon]
          │
          ▼
AppKitPlugin.statusBarButtonLongPressedWithRecognizer: / Action
          │
          ▼
AppKitPlugin.statusItem:didBeginExpandedInterfaceSession:
          │
          ├──> MenuBarNotificationTracker.beginMenuTrackingNotification
          │
          ▼
Instantiate TransparentPanel (NSPanel subclass)
          │  - Window Level: kCGStatusWindowLevel (25)
          │  - Style Mask: Borderless, NonactivatingPanel
          │  - Backing: Buffered, Opaque = NO, HasShadow = YES
          │  - Geometry: X=Anchor.X, Y=ScreenTop - 29pt, Width=332pt
          │
          ▼
WeatherMenuRoot / MenuViewModel (SwiftUI / Catalyst NSHostingView)
          │
          ├──> WeatherCoreCurrentLocationMonitor (CoreLocation)
          │
          └──> WeatherKitWeatherDataController
                    │
                    ▼  XPC IPC
               weatherd (/System/Library/PrivateFrameworks/WeatherDaemon.framework/weatherd)
                    │  - Evaluates local cache / coherence data
                    │  - Queries Apple Weather Service over network if stale
                    ▼
               Return Weather Data Models:
               - HourlyForecastBannerViewModel
               - DailyForecastViewModel
               - NextHourPrecipitationShift
               - AirQualityIndex & UV
                    │
                    ▼
          SwiftUI Renders Visual Tree in TransparentPanel
                    │
                    ▼
WidgetSyncManager checks if widget timeline needs alignment:
          │
          └──> WeatherCore.WidgetUtilities.reloadWidget(reason: "MenuPresented")
                    │
                    ▼  BaseBoard BSService
               chronod (com.apple.chronoservices)
                    └──> Invalidate & Reload WeatherWidget.appex Timeline
```

---

### Pipeline B: Status Bar Clock Click -> Notification Center & Interactive Widgets

```
[User Clicks Menu Bar Clock]
          │
          ▼
ControlCenter.app (MenuBarCustomItem / MenuClickCoordinator)
          │
          ▼  NSXPCConnection (com.apple.notificationcenterui.menu)
NotificationCenterController
          │
          ├──> -[NCNotificationCenterMenu ncMenuMouseDown]
          └──> -[NCNotificationCenterMenu ncMenuMouseUp]
                    │
                    ▼
NotificationCenter.app (NCMenuConnection)
          │
          ├──> NCDockCommunication.ncToggleNotificationCenterOnDisplay:
          │         │
          │         ▼  XPC to Dock.app (com.apple.dock.notificationcenter)
          │    Dock moves _notificationSpaceID to front of display
          │
          ▼
NotificationCenterWindow Slides In
          │  - Window Level: kCGStatusWindowLevel (25) / kCGDockWindowLevel (20)
          │  - Animation: WindowManager.NotificationCenterSystemGesture (Fluid Spring)
          │
          ▼
WidgetsView / WidgetsGridView Layout
          │
          ▼
For Each Configured Widget (e.g. WeatherWidget):
WidgetsController creates LiveWidgetContentViewController
          │
          ├──> Display cached snapshot from ChronoKit.WidgetArchiveEntry
          │
          ▼  BaseBoard BSService (com.apple.chrono.widgetRenderer)
WRWidgetRendererServiceXPCServer.subscribe:completion:
          │
          ▼
chronod (ChronoCore)
          │
          ├──> Check ChronoMetadataStore.ReloadStateStore
          │
          ▼  If Timeline Expired:
Launch/Wake ExtensionKit Service:
WeatherWidget.appex (com.apple.weather.widget)
          │  - Arguments: {"serviceName":"com.apple.weather.widget"}
          │  - Entitlement: com.apple.developer.extension-host.widget-extension
          │
          ▼
WeatherWidget.WeatherTimelineProvider.getTimeline(in:completion:)
          │
          ├──> WeatherDataService -> weatherd
          │
          └──> EntryFactory builds [InstantWeatherViewModel]
                    │
                    ▼  XPC Response
               chronod receives timeline entries
                    │
                    ▼  WRWidgetRendererServiceXPCClient.timelinesDidChange:
NotificationCenter.app receives new entries
          │
          ▼
LiveWidgetContentViewController updates AnyView / RBLayer
          │
          ▼
[User Clicks Weather Widget Tile]
          │
          ▼
InteractiveWidgetSetupViewModifier / LiveWidgetEntryLaunchHandlingModifier
          │
          ▼
LiveWidgetContentViewController.requestLaunch()
          │
          ▼  BaseBoard BSService (com.apple.chrono.event-service)
CHSWidgetEventServiceServerInterface.handleOpenEventWithURL:
          │
          ▼
chronod / LaunchServices activates /System/Applications/Weather.app
```

---

## 6. OmniBlack Clean-Room Integration Modes

OmniBlack has two viable architectural modes to own, trigger, or host status bar widgets, adhering to the **API Selection Hierarchy (Restricted SPI > Private SPI > Public API)** and maintaining the **External Compositor Boundary**:

### Mode 1: OmniBlack Native Status Bar Trigger Engine (Controlling System UI)
When OmniBlack renders its own custom top status bar and replaces the Apple menu bar:

1. **Entitlements Required** (`OmniBlack.entitlements`):
   ```xml
   <key>com.apple.private.notificationcenter.menu</key>
   <true/>
   <key>com.apple.private.menubar.allow</key>
   <true/>
   <key>com.apple.security.temporary-exception.mach-lookup.global-name</key>
   <array>
       <string>com.apple.notificationcenterui.menu</string>
       <string>com.apple.dock.notificationcenter</string>
   </array>
   ```

2. **Swift 6 Strict Concurrency Trigger Actor**:
   ```swift
   import Foundation

   public actor OmniNotificationCenterTrigger: Sendable {
       private var connection: NSXPCConnection?

       public init() {}

       public func connect() {
           let conn = NSXPCConnection(machServiceName: "com.apple.notificationcenterui.menu", options: [])
           conn.remoteObjectInterface = NSXPCInterface(with: NCNotificationCenterMenu.self)
           conn.resume()
           self.connection = conn
       }

       public func triggerNotificationCenterToggle() {
           guard let proxy = connection?.remoteObjectProxyWithErrorHandler({ error in
               // Auto-reconnect on crash
           }) as? NCNotificationCenterMenu else { return }

           proxy.ncMenuMouseDown()
           proxy.ncMenuMouseUp()
       }

       public func invalidate() {
           connection?.invalidate()
           connection = nil
       }
   }
   ```

### Mode 2: OmniBlack Embedded Native Widget Host (Direct In-Process Widget Rendering)
To host live Weather, Clock, Battery, or third-party widgets directly inside OmniBlack's own status bar popovers or desktop panels:

1. **Entitlements Required** (`OmniBlack.entitlements`):
   ```xml
   <key>com.apple.chronoservices</key>
   <true/>
   <key>com.apple.chrono.widgetRenderer</key>
   <true/>
   <key>com.apple.private.chrono-extension-host</key>
   <true/>
   <key>com.apple.developer.extension-host.widget-extension</key>
   <true/>
   <key>com.apple.private.security.restricted-application-groups</key>
   <array>
       <string>group.com.apple.chronod</string>
   </array>
   <key>com.apple.security.temporary-exception.mach-lookup.global-name</key>
   <array>
       <string>com.apple.chronoservices</string>
   </array>
   ```

2. **Swift 6 Widget Host Engine Architecture**:
   - Link dynamically against `/System/Library/PrivateFrameworks/ChronoServices.framework` and `/System/Library/PrivateFrameworks/WidgetRenderer.framework`.
   - Query installed descriptors via `CHSWidgetDescriptorProvider`.
   - Bind host configuration via `CHSWidgetHost`.
   - Embed `WidgetRenderer.LiveWidgetContentViewController` into OmniBlack's floating panel at `kCGStatusWindowLevel` (`25`).
   - Timelines and execution are managed automatically and asynchronously by `chronod` across the sandbox boundary.

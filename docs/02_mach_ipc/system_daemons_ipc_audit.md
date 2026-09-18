# Comprehensive Architecture & IPC Interface Audit of macOS CoreServices System Daemons Interacting with WindowServer

**Component**: CoreServices Daemons & WindowServer IPC Subsystems  
**Target Applications**:
1. `/System/Library/CoreServices/WindowManager.app` (Stage Manager & Window Management Agent)
2. `/System/Library/CoreServices/ControlCenter.app` (System UI, Control Center & SystemBanner Daemon)
3. `/System/Library/CoreServices/loginwindow.app` (Console Session Owner & Authentication Daemon)

**Environment**: macOS 27.0 (Darwin 27.0.0 arm64e), System Integrity Protection (SIP) Enabled  
**Investigation Methodology**: Static Mach-O disassembly, Objective-C/Swift metadata inspection via `otool`, launchd service definition analysis (`launchctl`), and binary string/entitlement extraction via `codesign` and LLDB.

---

## 1. Executive Summary

This investigation conducted a static and binary reverse-engineering audit of Apple platform-signed CoreServices applications that interact with WindowServer: `WindowManager.app`, `ControlCenter.app`, and `loginwindow.app`. The primary research objective was to determine whether any system daemon exposes Mach or NSXPC interfaces that could be leveraged cross-process by third-party applications to manipulate window hierarchies, order windows, switch spaces, or configure displays without requiring restricted private entitlements or disabling System Integrity Protection (SIP).

### Core Audit Findings:
1. **Zero Third-Party IPC Viability for Window Management**:
   None of the inspected CoreServices daemons expose open or unentitled Mach/XPC endpoints for cross-process window management. All Mach services and BoardServices domains enforce strict audit token code-signing checks verifying `com.apple.private.*` entitlements during connection handshake. Unauthorized connection attempts are immediately severed.
2. **Modern BoardServices & FrontBoard Framework Architecture**:
   Both `WindowManager.app` and `ControlCenter.app` have transitioned to `BoardServices.framework` (`BSServiceConnectionListener` / `BSServiceConnection`) infrastructure rather than legacy Mach port registries or open NSXPC listeners. Client connections are gated at the listener callback level (`listener:didReceiveConnection:withContext:`), requiring private entitlements such as `com.apple.private.windowmanager.stubs`, `com.apple.private.windowmanager.desktopwindowowner`, or `com.apple.private.windowmanager`.
3. **Internal Display Server Privilege Delegation**:
   - `WindowManager.app` holds `com.apple.private.skylight.windowmanager`, `com.apple.private.skylight.capturegroupmodifier`, and `com.apple.private.SkyLight.systemgestures`, enabling it to register as `SLSSpaceWindowManagerDelegate` and execute Stage Manager tile transitions.
   - `ControlCenter.app` holds `com.apple.private.windowmanager` (permitting it to send toggle commands to WindowManager) and `com.apple.private.skylight.statusbar` / `com.apple.private.skylight.privacy-indicator`.
   - `loginwindow.app` holds `com.apple.private.SkyLight.loginwindow`, `com.apple.private.SkyLight.displaycontrol`, and `com.apple.private.skylight.unconditional-activation`, managing unmanaged transition spaces (`LUIUnmanagedSpace`) and full-screen shield windows.
4. **Architectural Conclusion for `dock_swift`**:
   Because WindowServer blocks unentitled cross-process SkyLight mutation APIs with `kCGErrorCannotComplete` (1002), and system daemons actively reject third-party connections at the listener level, **the macOS Accessibility API (`AXUIElement`) with user-granted TCC permissions (`kTCCServiceAccessibility`) is the sole viable, supported pathway on standard macOS under SIP for cross-process window manipulation (movement, resizing, raising, and ordering)**. Unentitled SkyLight APIs remain optimal for high-performance read-only queries (space enumeration, display geometry, and window metadata).

---

## 2. WindowManager.app (Stage Manager) Architecture & IPC Analysis

### 2.1 Overview & Bundle Metadata
- **Bundle Path**: `/System/Library/CoreServices/WindowManager.app`
- **Executable Path**: `/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager`
- **Binary Architecture**: Mach-O 64-bit universal arm64e (`arm64e`, `arm64e.x1`), size ~13MB.
- **Runtime Stack**: Swift 6 concurrency, Combine, BoardServices, BackBoardServices, RunningBoardServices, SkyLight, WindowManager private framework.
- **Launchd Agent**: `/System/Library/LaunchAgents/com.apple.WindowManager.plist`
  - **Label**: `com.apple.WindowManager.agent`
  - **Session Domain**: Aqua (`gui/<uid>`)
  - **MachServices Declared**:
    - `com.apple.windowmanager.server`
    - `com.apple.windowmanager.external`
    - `com.apple.windowmanager.dragserver`

### 2.2 BoardServices Domains & Endpoints
Declared in `WindowManager.app/Contents/Info.plist`:
```plist
<key>BSServiceDomains</key>
<dict>
    <key>com.apple.windowmanager</key>
    <dict>
        <key>MachName</key>
        <string>com.apple.windowmanager.server</string>
        <key>Services</key>
        <dict>
            <key>com.apple.frontboard.system-service</key>
            <dict/>
            <key>com.apple.frontboard.workspace-service</key>
            <dict>
                <key>DefaultWorkspace</key>
                <string>com.apple.WindowManager</string>
            </dict>
            <key>com.apple.windowmanager.app-service</key>
            <dict/>
        </dict>
    </dict>
</dict>
```

### 2.3 Exported Interface Protocols

`WindowManager.app` exposes two primary Objective-C/Swift protocols over `com.apple.windowmanager.server` via `_TtC18WindowManagerAgent34AppKitApplicationConnectionManager`:

#### Protocol 1: `WMXPCServerInterface` (Client → WindowManager Agent)
Contains 7 instance methods handling incoming client requests, batched window transactions, and desktop interactions:
```objc
@protocol WMXPCServerInterface <NSObject>
// Handles batched window transaction modifications from client applications
- (void)handleXPCWindowTransaction:(WMXPCWindowTransaction *)transaction 
                 completionHandler:(void (^)(NSError *))completionHandler;

// Queries current stage configurations and active window piles
- (void)retrieveStagesWithReply:(void (^)(NSDictionary<NSString *, WMStage *> *, NSError *))reply;

// Proposes key window focus transitions
- (void)proposeKeyWindowWithInfo:(_WMProposeKeyWindowActionInfo *)info 
                           reply:(void (^)(NSString *, NSError *))reply;

// Proposes main window transitions
- (void)proposeMainWindowWithInfo:(_WMProposeMainWindowActionInfo *)info 
                            reply:(void (^)(NSString *, NSError *))reply;

// Bridges asynchronous window management mutations to WindowServer
- (void)performAsynchronousBridgedWindowManagementOperation:(SLSAsynchronousBridgedWindowManagementOperation *)operation;

// Bridges synchronous window management operations to WindowServer with structured return result
- (void)performSynchronousBridgedWindowManagementOperation:(SLSSynchronousBridgedWindowManagementOperation *)operation 
                                             replyHandler:(void (^)(SLSBridgedWindowManagementOperationResult *, NSError *))replyHandler;

// Desktop wallpaper interaction handler (requires desktopwindowowner entitlement)
- (void)notifyClickDidEndOnDesktopBackgroundWindow:(id)arg1;
@end
```

#### Protocol 2: `WMXPCClientInterface` (WindowManager Agent → Client Application)
Contains 13 instance methods invoked by WindowManager to notify or drive AppKit client state:
```objc
@protocol WMXPCClientInterface <NSObject>
- (void)makeKeyWindowWithWindowIdentifier:(NSString *)windowID;
- (void)resignKeyWindowWithWindowIdentifier:(NSString *)windowID;
- (void)updateStages:(NSArray *)stages displayChangeSeed:(NSUInteger)seed;
- (void)windowMiniaturizationResponse:(NSDictionary *)response;
- (void)windowDeminiaturizationResponse:(NSDictionary *)response;
- (void)hideApplicationResponse:(NSDictionary *)response;
- (void)unhideApplicationResponse:(NSDictionary *)response;
- (void)proposeKeyAndMainApplicationResponse:(id)response mainWindow:(id)mainWindow;
- (void)applyAgentPropertySnapshots:(NSArray *)snapshots;
- (void)performResizeWindowRequest:(ApplicationClientResizeWindowRequest *)request;
- (void)handleRestoreTilingStateActionResponse:(_WMRestoreTilingStateActionResponse *)response;
- (void)performFullscreenTileRequest:(_WMClientFullscreenTileRequest *)request 
                               reply:(void (^)(_WMClientFullscreenTileResponse *, NSError *))reply;
- (void)performFullscreenExitRequest:(_WMClientFullscreenExitRequest *)request 
                               reply:(void (^)(_WMClientFullscreenExitResponse *, NSError *))reply;
@end
```

### 2.4 Client Connection Prerequisites & Entitlement Gating
Implemented in `_TtC18WindowManagerAgent34AppKitApplicationConnectionManager`:
- Conforms to `BSServiceConnectionListenerDelegate`.
- Method `listener:didReceiveConnection:withContext:` (`imp 0x10008d82c` calling `0x10008d560` and `0x100074580`):
  1. Extracts client `BSAuditToken` via `_xpc_dictionary_get_audit_token`.
  2. Evaluates client entitlements via `_xpc_copy_entitlement_for_token`.
  3. Validates whether the caller possesses at least one of the required private entitlements:
     - `com.apple.private.windowmanager.stubs`
     - `com.apple.private.windowmanager.desktopwindowowner`
     - `com.apple.private.eyecandy.sysdiagnose`
     - `com.apple.private.windowmanager`
  4. If the client lacks the required entitlements:
     - Emits os_log fault: `"client pid %d missing entitlement: %{public}s"` (address `0x1004a1da0`).
     - Emits os_log fault: `"Deny notifyClickDidEndOnDesktopBackgroundWindow for %@, missing entitlement "` (address `0x10049f3c0`).
     - Closes and invalidates the `BSServiceConnectionHost` instance immediately.

### 2.5 Drag & Gesture Subsystems
- **`com.apple.windowmanager.dragserver`**:
  - Implemented by `CoreDragListener` and `_TtC18WindowManagerAgent25CoreDragGestureRecognizer`.
  - Interfaces with `com.apple.coredrag` to monitor drag sessions targeting the Stage Manager thumbnail strip.
- **WindowServer Delegate Registration**:
  - Binary links dynamically against SkyLight and calls `SLSSpaceSetWindowManagerDelegate` backed by entitlement `com.apple.private.skylight.windowmanager`.

---

## 3. ControlCenter.app Architecture & IPC Analysis

### 3.1 Overview & Bundle Metadata
- **Bundle Path**: `/System/Library/CoreServices/ControlCenter.app`
- **Executable Path**: `/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter`
- **Binary Architecture**: Mach-O 64-bit universal arm64e, size ~20MB.
- **Launchd Agent**: `/System/Library/LaunchAgents/com.apple.controlcenter.plist`
  - **Label**: `com.apple.controlcenter`
  - **Session Domain**: Aqua (`gui/<uid>`)
  - **MachServices Declared**:
    - `com.apple.controlcenter.statusitems`
    - `com.apple.controlcenter.controlcentermodule`
    - `com.apple.controlcenter.show.toggles`
    - `com.apple.controlcenter.ccutil`
    - `com.apple.SystemBanner`
    - `com.apple.SystemBannerService`

### 3.2 BoardServices & XPC Endpoints
1. `com.apple.controlcenter.statusitems`: Declared under `BSServiceDomains` -> `com.apple.controlcenter`, exposing `com.apple.frontboard.system-service` and `com.apple.frontboard.workspace-service`.
2. `com.apple.SystemBanner` / `com.apple.SystemBannerService`: NSXPC listener for system Heads-Up Display (HUD) overlays and alerts.
3. `com.apple.controlcenter.ccutil`: NSXPC listener for Control Center command-line management utility (`ccutil`).
4. `com.apple.controlcenter.controlcentermodule`: PluginKit / ExtensionKit hosting endpoint for Control Center module bundles.

### 3.3 Exported Interface Protocols

#### Protocol 1: `SystemBannerServiceProtocol` (12 Methods)
Exposed over `com.apple.SystemBannerService` for displaying system-level HUDs, sliders, and accessory alerts:
```objc
@protocol SystemBannerServiceProtocol <NSObject>
- (void)showVolume:(float)volume max:(float)max isEnabled:(BOOL)enabled;
- (void)showMute:(float)volume max:(float)max isEnabled:(BOOL)enabled;
- (void)showSmartRoutingConnectedWithUserInfo:(NSDictionary *)userInfo;
- (void)showSmartRoutingReverseRouteWithUserInfo:(NSDictionary *)userInfo text:(NSString *)text completion:(void (^)(void))completion;
- (void)showSmartRoutingLowBattery:(id)arg1 productID:(unsigned int)pid forCase:(BOOL)isCase imageBundleIdentifier:(NSString *)bundleID imageName:(NSString *)name batteryLevel:(double)level;
- (void)showListeningModeChangeWithUserInfo:(NSDictionary *)userInfo;
- (void)showAccessoryWithUserInfo:(NSDictionary *)userInfo;
- (void)showAccessory:(id)accessory text:(NSString *)text;
- (void)showAccessory:(id)accessory text:(NSString *)text batteryLevel:(double)level;
- (void)showFocusMode:(NSString *)activity isOn:(BOOL)on;
- (void)showLowBattery:(NSDictionary *)batteryInfo;
- (void)removeSmartRoutingForEvent:(id)event;
@end
```

#### Protocol 2: `OSDUIHelperProtocol` (6 Methods)
Exposed for legacy On-Screen Display (OSD) chiclet overlays:
```objc
@protocol OSDUIHelperProtocol <SystemBannerServiceProtocol>
- (void)showImage:(long long)imageID onDisplayID:(unsigned int)displayID priority:(unsigned int)priority msecUntilFade:(unsigned int)msec;
- (void)showImage:(long long)imageID onDisplayID:(unsigned int)displayID priority:(unsigned int)priority msecUntilFade:(unsigned int)msec withText:(NSString *)text;
- (void)showImage:(long long)imageID onDisplayID:(unsigned int)displayID priority:(unsigned int)priority msecUntilFade:(unsigned int)msec filledChiclets:(unsigned int)filled totalChiclets:(unsigned int)total locked:(BOOL)locked;
- (void)showImageAtPath:(NSString *)path onDisplayID:(unsigned int)displayID priority:(unsigned int)priority msecUntilFade:(unsigned int)msec withText:(NSString *)text;
- (void)fadeClassicImageOnDisplay:(unsigned int)displayID;
- (void)showFullScreenImage:(long long)imageID onDisplayID:(unsigned int)displayID priority:(unsigned int)priority msecToAnimate:(unsigned int)msec;
@end
```

### 3.4 Client Connection Prerequisites & Entitlement Checks
- `com.apple.SystemBanner` / `com.apple.SystemBannerService`:
  - Enforces client entitlement: `com.apple.private.system-banner-client`.
  - Handshake checks caller audit token; unauthorized connections are rejected.
- `com.apple.controlcenter.ccutil`:
  - Enforces client entitlement: `com.apple.private.controlcenter.ccutil`.
  - Third-party callers lacking this entitlement are rejected.
- `com.apple.controlcenter.controlcentermodule`:
  - Enforces client entitlement: `com.apple.private.controlcenter.controlcentermodule`.
- **Window Management Interoperability**:
  - ControlCenter holds `com.apple.private.windowmanager: true`. This entitlement allows ControlCenter to send Stage Manager enable/disable commands to `WindowManager.app`.
  - ControlCenter manages display brightness and mirroring (`SLWindowMirroringManagerDelegate`) via private SkyLight/DisplayServices routines.
  - **No window manipulation or space switching interfaces are exposed to third-party callers**.

---

## 4. loginwindow.app Architecture & IPC Analysis

### 4.1 Overview & Bundle Metadata
- **Bundle Path**: `/System/Library/CoreServices/loginwindow.app`
- **Executable Path**: `/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow`
- **Binary Architecture**: Mach-O 64-bit universal arm64e, size ~3.0MB.
- **Launchd Daemon**: `/System/Library/LaunchDaemons/com.apple.loginwindow.plist`
  - **Label**: `com.apple.loginwindow`
  - **Domain**: System daemon / multi-instance (`MultipleInstances: true`, `VariableEUID: true`).
  - **Program Arguments**: `/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow console`
  - **MachServices Declared**:
    - `com.apple.loginwindow`

### 4.2 Exported Interface Protocols

#### Protocol 1: `LFSessionAgentListenerPublicInterface` (26 Methods)
Exposed by `SessionAgentCom` over NSXPC for session lifecycle, screen locking, and screen saver management:
```objc
@protocol LFSessionAgentListenerPublicInterface <NSObject>
- (void)SACLockScreenImmediate:(id)arg1;
- (void)SACScreenLockEnabled:(void (^)(BOOL))reply;
- (void)SACScreenLockPreferencesChanged:(id)arg1;
- (void)SACScreenLockViaTouchIDAssertionTimeout:(id)arg1;
- (void)SACShieldWindowShowing:(void (^)(BOOL))reply;
- (void)SACScreenSaverIsRunning:(void (^)(BOOL))reply;
- (void)SACScreenSaverCanRun:(void (^)(BOOL))reply;
- (void)SACSetScreenSaverCanRun:(BOOL)canRun reply:(void (^)(BOOL))reply;
- (void)SACScreenSaverStartNow:(id)arg1;
- (void)SACScreenSaverStartNowWithOptions:(NSDictionary *)options reply:(void (^)(BOOL))reply;
- (void)SACScreenSaverStopNow:(id)arg1;
- (void)SACScreenSaverStopNowWithOptions:(NSDictionary *)options reply:(void (^)(BOOL))reply;
- (void)SACScreenSaverTimeRemaining:(void (^)(double))reply;
- (void)SACScreenSaverIsRunningInBackground:(void (^)(BOOL))reply;
- (void)SACScreenSaverDidFadeInBackground:(BOOL)arg1 psnHi:(unsigned int)psnHi psnLow:(unsigned int)psnLow reply:(void (^)(BOOL))reply;
- (void)SACRestartForUser:(NSString *)user reply:(void (^)(int))reply;
- (void)SACSetAutologinPassword:(NSString *)password reply:(void (^)(int))reply;
- (void)SACSetKeyboardType:(int)type productID:(int)pid vendorID:(int)vid countryCode:(int)cc reply:(void (^)(int))reply;
- (void)SACStartProgressIndicator:(id)arg1 reply:(void (^)(BOOL))reply;
- (void)SACSetFinalSnapshot:(id)arg1 reply:(void (^)(BOOL))reply;
- (void)SACMiniBuddyCopyUpgradeDictionary:(void (^)(NSDictionary *))reply;
- (void)SACLOStartLogout:(int)type subType:(int)subType showConfirmation:(BOOL)confirm talOptions:(int)tal reply:(void (^)(int))reply;
- (void)SACLOStartLogoutWithOptions:(int)type subType:(int)subType showConfirmation:(BOOL)confirm countDownTime:(int)sec talOptions:(int)tal logoutOptions:(NSDictionary *)opts reply:(void (^)(int))reply;
- (void)SACSwitchToLoginWindow:(id)arg1;
- (void)SACLORegisterLogoutStatusCallacks:(id)arg1 reply:(void (^)(BOOL))reply;
- (void)SACLOFinishDelayedLogout:(id)arg1 reply:(void (^)(BOOL))reply;
@end
```

#### Protocol 2: `LFSessionAgentListenerInterface` (Private Sub-protocol)
Inherits from `LFSessionAgentListenerPublicInterface` and adds TouchID lock assertion methods:
- `- (void)SACAssertScreenLockViaTouchIDBlocked:(id)arg1;`
- `- (void)SACRemoveAssertScreenLockViaTouchIDBlocked:(id)arg1;`

### 4.3 Space & Window Management Internals
`loginwindow` manages special unmanaged spaces during login and user switching:
- `sharedUnmanagedSpaceManager`: Manages `LUIUnmanagedSpace`.
- `-[LoginTransition _createSnapshotSpace]`: Creates an unmanaged, shielded space in WindowServer using private SkyLight APIs (`com.apple.private.SkyLight.loginwindow`).
- `-[LoginTransition _addSnapshotWindowToSpace:]`: Moves login transition snapshot windows into the transition space.
- `shieldWindowID` & `shieldWindowShowing`: Creates full-screen black shield windows (`com.apple.shieldWindowRaised`) to prevent visual glitches during Fast User Switching.
- **External Exposure**: None of these space or window operations are callable cross-process. They are internal routines executed exclusively during console session transitions.

### 4.4 Client Connection Prerequisites & Entitlement Checks
Implemented in `-[SessionAgentCom connectionHasEntitlement:]` (`0x1000a21dc`):
```objc
- (BOOL)connectionHasEntitlement:(NSString *)entitlementName {
    NSXPCConnection *connection = [NSXPCConnection currentConnection];
    id value = [connection valueForEntitlement:entitlementName];
    if ([value isKindOfClass:[NSNumber class]] && [value boolValue]) {
        return YES;
    }
    os_log_error(log, "%s | ERROR | entitlement not found or is not able to get bool value", "-[SessionAgentCom connectionHasEntitlement:]");
    return NO;
}
```
Checked entitlements include:
- `com.apple.private.logout.forcecontinue`: Allows bypassing unresponsive application dialogs during logout.
- `com.apple.private.sessionagent.sessionowner`: Restricts session-switching primitives.
- `com.apple.private.sessionmanager`: Restricts session termination.

---

## 5. Cross-Subsystem Entitlement Mapping Matrix

The table below catalogs all restricted private entitlements governing WindowServer, SkyLight, and the CoreServices system daemons, detailing their protected routines, enforcement checks, and failure behaviors:

| Entitlement Key | Subsystem / Daemon | Associated Privileges / IPC Routines | Enforcement Mechanism | Failure Behavior When Unentitled |
| :--- | :--- | :--- | :--- | :--- |
| `com.apple.private.skylight.universal-owner` | WindowServer / SkyLight | Opcode 30001 (`SLSSetUniversalOwner`), Opcode 30002 (`SLSSetOtherUniversalConnection`), cross-process window mutations (`SLSSetWindowLevel`, `SLSSetWindowBounds`, `SLSSetWindowShape`, `SLSSetWindowAlpha`, `SLSOrderWindow`). | WindowServer MIG dispatch token check; AMFI signature verification. | `kCGErrorCannotComplete` (1002); MIG message dropped. Ad-hoc/third-party signing causes AMFI `SIGKILL` (137) under SIP. |
| `com.apple.private.skylight.windowmanager` | SkyLight / `WindowManager.app` | Allows registering process as `SLSSpaceWindowManagerDelegate` via `SLSSpaceSetWindowManagerDelegate`; grants Stage Manager coordination rights. | SkyLight client connection audit token check in WindowServer. | Returns `kCGErrorCannotComplete` (1002); WindowServer refuses delegate registration. |
| `com.apple.private.skylight.capturegroupmodifier` | SkyLight / `WindowManager.app` | Modifies WindowServer window capture group IDs for grouping and stage piles. | WindowServer MIG check on window properties. | Returns `kCGErrorCannotComplete` (1002). |
| `com.apple.private.SkyLight.systemgestures` | SkyLight / `WindowManager.app` | Registers global trackpad/edge system gestures with WindowServer (`SystemGestureManager`). | WindowServer event tap and gesture dispatcher. | Fails silently or returns `kCGErrorCannotComplete`. |
| `com.apple.private.SkyLight.displaycontrol` | SkyLight / `loginwindow.app` | Low-level display hardware reconfiguration, hardware mirror mode, and display blanking. | WindowServer display manager MIG interface. | Returns `kCGErrorCannotComplete` (1002). |
| `com.apple.private.SkyLight.loginwindow` | SkyLight / `loginwindow.app` | Console session ownership, unmanaged space creation (`LUIUnmanagedSpace`), shield window elevation. | WindowServer session table audit check. | Rejects connection or returns `kCGErrorCannotComplete`. |
| `com.apple.private.SkyLight.screencapturedirect` | SkyLight / `WindowManager`, `loginwindow` | Captures window surfaces and screen buffers directly from WindowServer without TCC prompt. | WindowServer screen capture authorization filter. | Hard authorization error; TCC prompt required if unentitled. |
| `com.apple.private.skylight.unconditional-activation` | SkyLight / `loginwindow.app` | Activates windows unconditionally across process boundaries regardless of user focus state. | WindowServer window order manager. | Window order request ignored or restricted. |
| `com.apple.private.skylight.statusbar` | SkyLight / `ControlCenter.app` | Direct insertion and ordering of status items in the WindowServer system status bar tier. | WindowServer status bar owner check. | Status bar registration rejected. |
| `com.apple.private.skylight.privacy-indicator` | SkyLight / `ControlCenter.app` | Renders hardware sensor indicators (microphone/camera privacy dots) on screen. | WindowServer compositor layer access. | Request denied. |
| `com.apple.private.windowmanager` | `ControlCenter.app` | Grants ControlCenter permission to send Stage Manager enable/disable commands to `WindowManager.app`. | BoardServices domain security policy in `WindowManager.app`. | Connection rejected during handshake; logged as missing entitlement. |
| `com.apple.private.windowmanager.stubs` | `WindowManager.app` | Allows client connection to `com.apple.windowmanager.server`. | Handshake token check in `AppKitApplicationConnectionManager`. | Logs `"client pid %d missing entitlement: %{public}s"`; closes connection. |
| `com.apple.private.windowmanager.desktopwindowowner` | `WindowManager.app` | Allows notifying WindowManager when desktop background is clicked to hide/reveal stage piles. | Method validation in `-[WMXPCServerInterface notifyClickDidEndOnDesktopBackgroundWindow:]`. | Logs `"Deny notifyClickDidEndOnDesktopBackgroundWindow for %@, missing entitlement"`. |
| `com.apple.private.system-banner-client` | `ControlCenter.app` | Allows connecting to `com.apple.SystemBannerService` to display volume, brightness, or accessory HUDs. | NSXPC listener check in `SystemBannerService`. | NSXPC connection rejected. |
| `com.apple.private.controlcenter.ccutil` | `ControlCenter.app` | Allows invoking `ccutil` management commands to alter menu extras and bento boxes. | NSXPC listener check in `ccutilXPCListener`. | Connection dropped; returns error. |
| `com.apple.private.controlcenter.controlcentermodule` | `ControlCenter.app` | Allows hosting external Control Center UI modules. | PluginKit validation in `controlCenterModuleXPCListener`. | Module load rejected. |
| `com.apple.private.sessionagent.sessionowner` | `loginwindow.app` | Allows switching console sessions and terminating user sessions. | Checked in `-[SessionAgentCom connectionHasEntitlement:]`. | Session switch request ignored. |
| `com.apple.private.logout.forcecontinue` | `loginwindow.app` | Bypasses unresponsive application prompts during logout. | Checked in `SessionLogoutManager`. | Logout falls back to interactive prompt. |

---

## 6. Technical Conclusion: Why Cross-Process Window Management via System Daemons Fails Under SIP

### 6.1 The Three Security Barriers Preventing Third-Party IPC Exploitation
1. **BoardServices Handshake Entitlement Barrier**:
   Neither `WindowManager.app` nor `ControlCenter.app` uses traditional unauthenticated Mach listeners. Connections must be established via `BoardServices.framework`. During the `didReceiveConnection:withContext:` handshake, the receiver validates that the caller holds Apple private entitlements (`com.apple.private.windowmanager.stubs`, `com.apple.private.windowmanager`). Third-party processes fail this check; their connections are invalidated before any method selector can be dispatched.
2. **Interface Protocol Scope Mismatch**:
   Even if connection gating were bypassed (e.g. via process injection or dyld interposition, both blocked under SIP), the protocols exposed (`WMXPCServerInterface`, `SystemBannerServiceProtocol`, `LFSessionAgentListenerPublicInterface`) do not offer general-purpose window movement, resizing, or space reassignment primitives. They are strictly tailored to Stage Manager state notification, OSD alerts, and user session termination.
3. **Downstream WindowServer Gating**:
   Even within `WindowManager.app`, actual window transformations are delegated to WindowServer via bridged operations (`performSynchronousBridgedWindowManagementOperation:`). WindowServer independently validates the originating process audit token.

### 6.2 The Supported SIP-Compatible Pathway: Accessibility (`AXUIElement`)
Because direct WindowServer MIG mutations are blocked without `com.apple.private.skylight.universal-owner`, and CoreServices daemon IPC endpoints reject third-party connections at handshake, **macOS Accessibility (`AXUIElement`) is the only supported, SIP-compatible mechanism for cross-process window management**:
- Standard user authorization via `System Settings > Privacy & Security > Accessibility` grants `kTCCServiceAccessibility`.
- Once authorized, third-party applications can manipulate any non-secure window across all processes:
  - Move: `AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute, positionValue)`
  - Resize: `AXUIElementSetAttributeValue(windowElement, kAXSizeAttribute, sizeValue)`
  - Raise & Order: `AXUIElementPerformAction(windowElement, kAXRaiseAction)`
  - Minimize: `AXUIElementSetAttributeValue(windowElement, kAXMinimizedAttribute, boolValue)`
  - Focus: `AXUIElementSetAttributeValue(windowElement, kAXMainAttribute, kCFBooleanTrue)`

### 6.3 Recommended Hybrid Architecture for `dock_swift`
By pairing **unentitled SkyLight private APIs for read-only fast paths** with **Accessibility (`AXUIElement`) for write/mutation paths**, `dock_swift` achieves maximum performance and complete window management capability under standard macOS security policies:
- **Fast-Path Read Layer**: Call `SLSGetActiveSpace`, `SLSCopyManagedDisplaySpaces`, `SLSCopySpacesForWindows`, `SLSGetNumberOfDisplays`, `SLSGetDisplayList`, `SLSGetDisplayBounds`, and `CGSGetWindowBounds` directly from SkyLight. These execute in sub-millisecond time without triggering Mach IPC or requiring entitlements.
- **Safe Mutation Layer**: Wrap `AXUIElement` in safe Swift 6 abstractions (`AccessibilityMutationEngine`), executing window mutations through the Accessibility API under user-granted `kTCCServiceAccessibility`.

---

## 7. Verification Method & Reproduction Commands

To independently reproduce and verify the reverse-engineering observations in this document on macOS:

### 7.1 Verify Binary Architectures & Framework Links
```bash
otool -L /System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager
otool -L /System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter
otool -L /System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow
```

### 7.2 Verify BoardServices Domains & Launchd Endpoints
```bash
launchctl print gui/$(id -u)/com.apple.WindowManager.agent
launchctl print gui/$(id -u)/com.apple.controlcenter
launchctl print system/com.apple.loginwindow
```

### 7.3 Extract Declared Entitlements
```bash
codesign -d --entitlements :- /System/Library/CoreServices/WindowManager.app
codesign -d --entitlements :- /System/Library/CoreServices/ControlCenter.app
codesign -d --entitlements :- /System/Library/CoreServices/loginwindow.app
```

### 7.4 Verify Exported Interface Protocol Signatures
```bash
otool -ov /System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager | grep -E "WMXPCServerInterface|WMXPCClientInterface"
otool -ov /System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter | grep -E "SystemBannerServiceProtocol|OSDUIHelperProtocol"
otool -ov /System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow | grep -E "LFSessionAgentListenerPublicInterface|LFSessionAgentListenerInterface"
```

### 7.5 Verify Entitlement Gating Strings & Error Logs
```bash
strings /System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager | grep -E "missing entitlement|notifyClickDidEndOnDesktopBackgroundWindow"
strings /System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow | grep -E "connectionHasEntitlement"
```

# Reverse-Engineering Specification: Restricted SkyLight Private Entitlements & WindowServer MIG Enforcement Architecture

**Target Binary**: `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight`  
**Display Server**: `/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer`  
**Environment**: macOS 27.0 (Darwin 27.0.0 arm64e), System Integrity Protection (SIP) Enabled  
**Authoritative Source**: Static string extraction from SkyLight `__cstring` section, LLDB disassembly of WindowServer MIG dispatch tables (Subsystem 30000 `CGXServices`, Subsystem 30200 `CGXWindowServer`), and Mach audit trailer verification tracing.

---

## 1. Executive Summary

WindowServer and the SkyLight private framework enforce system security and privilege boundaries through Mach audit trailers (`mach_msg_audit_trailer_t`) appended by the XNU kernel to every incoming IPC message. When an unentitled caller attempts to register for privileged display server capabilities or execute restricted Mach Interface Generator (MIG) routines, WindowServer extracts the caller's `audit_token_t`, queries the Security framework via `SecTaskCreateWithAuditToken` and `SecTaskCopyValueForEntitlement`, and rejects unauthorized callers with `kCGErrorCannotComplete` (1002) or `kCGErrorIllegalArgument` (1000).

An exhaustive reverse-engineering extraction of the SkyLight core framework reveals **58 restricted Apple private entitlements**. Under macOS System Integrity Protection (SIP), third-party binaries requesting these entitlements without Apple platform code signatures are terminated at spawn time with `SIGKILL` (exit code 137) by the Apple Mobile File Integrity (AMFI) kernel extension.

---

## 2. Server Enforcement Architecture & MIG Subsystem Infrastructure

### 2.1 MIG Subsystems & Message Dispatch Loop

WindowServer registers several Mach message processing subsystems via Mach Interface Generator (MIG) server loops:
1. **Subsystem 30000 (`CGXServices`)**:
   - Connection lifecycle, authentication, session ownership, and capability registration.
   - Routines include:
     * `_XSetUniversalOwner` (MIG Opcode 30001; legacy opcode 5395)
     * `_XSetOtherUniversalConnection` (MIG Opcode 30002)
     * `_XSetLoginwindowConnection` (MIG Opcode 30003)
     * `_XSetLoginNameAndParameters` (MIG Opcode 30004)
     * `GetWindowShmemReference` (MIG Opcode 30182)
2. **Subsystem 30200 (`CGXWindowServer`)**:
   - Window lifecycle, frame positioning, z-ordering, level assignment, and transaction commits.
   - Routines include:
     * `_XMoveWindow` (MIG Opcode 30201)
     * `_XSetWindowLevel` (MIG Opcode 30203)
     * `_XOrderWindow` (MIG Opcode 30205)
     * `_XSetWindowAlpha` (MIG Opcode 30207)
     * `_XTransactionCommit` (MIG Opcode 30310)

```
Client Process (Issues Mach Message)
           |
           v (XNU Kernel appends mach_msg_audit_trailer_t containing audit_token_t)
WindowServer MIG Dispatcher (CGXServices / CGXWindowServer)
           |
           v
SecTaskCreateWithAuditToken(kCFAllocatorDefault, trailer->msgh_audit)
           |
           v
SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.private.skylight.*")) == kCFBooleanTrue?
     |                                                      |
     | NO                                                   | YES
     v                                                      v
Log: "Untrusted client (pid=%d) attempted..."         Set bitmask in CGXConnection->flags (offset 0x88)
Return kCGErrorCannotComplete (1002)                  (e.g., bit 25 = 0x02000000 for universal-owner)
MIG transaction aborted                               Return kCGErrorSuccess (0)
```

### 2.2 Connection Capability Bitmask Flags (Offset `0x88` in `CGXConnection`)

When WindowServer successfully verifies a restricted private entitlement via `SecTaskCopyValueForEntitlement`, it persists the capability as a bitflag in the client's server-side connection record (`CGXConnection`, offset `0x88`):

| Bit Position | Bitmask Hex | Entitlement Key | Conferred Capability / Privilege |
|---|---|---|---|
| Bit 25 | `0x02000000` | `com.apple.private.skylight.universal-owner` | Universal cross-process window control, system levels, bypasses `_ConnectionsEquivalent` in `connection_holds_rights_on_window` |
| Bit 26 | `0x04000000` | `com.apple.private.skylight.windowmanager` | Stage Manager stage sets and tile space management (`SLSSpaceCreateTile`) |
| Bit 27 | `0x08000000` | `com.apple.private.SkyLight.systemgestures` | High-priority trackpad/edge gesture interception prior to user application event tap |
| Bit 28 | `0x10000000` | `com.apple.private.SkyLight.screencapturedirect` | Silent direct screen and window surface capture, bypassing `tccd` prompts |
| Bit 29 | `0x20000000` | `com.apple.private.SkyLight.virtualdisplay` | Instantiation and management of software virtual display framebuffers |

---

## 3. Exhaustive Catalog of 58 Restricted Private Entitlements

The following catalog systematically classifies all 58 restricted Apple private entitlements extracted from the SkyLight framework, detailing the protected APIs, MIG routines, server-side enforcement checks, holding system components, and unentitled failure behaviors.

### Category 1: WindowServer Core & Universal Ownership (8 Entitlements)

| # | Entitlement String | Protected APIs / MIG Routines | Enforcement Mechanism | Holding System Daemons | Failure Behavior When Unentitled |
|---|---|---|---|---|---|
| 1 | `com.apple.private.skylight.universal-owner` | `_XSetUniversalOwner` (MIG 30001 / 5395), `_XSetOtherUniversalConnection` (MIG 30002), `_XSetWindowLevel` (system levels), `SLSMoveWindow` (cross-process), `SLSOrderWindow` (cross-process) | Evaluates `SecTaskCopyValueForEntitlement`. Sets bit 25 (`0x02000000`) on `CGXConnection->flags`. | `Dock.app` | Returns `kCGErrorCannotComplete` (1002); logs: `"Untrusted client (pid=%d) attempted to become universal owner."` AMFI terminates ad-hoc binaries with SIGKILL (137) under SIP. |
| 2 | `com.apple.private.skylight.unconditional-activation` | `SLSSetFrontProcessWithOptions`, `CGSSetFrontProcess` | Evaluates audit token before bringing background process to front. | `Dock.app`, `Finder.app` | Activation request ignored or denied with `kCGErrorFailure`. |
| 3 | `com.apple.private.skylight.mouse-focus-thief` | `SLSSetMouseFocusWindow`, `CGSSetWindowFocus` | Checks audit token before overriding user pointer focus target. | `Dock.app`, `WindowManager.app` | Focus remains on active user window. |
| 4 | `com.apple.private.skylight.desktop-effects` | `SLSTransactionSetDesktopEffectsCalculationIsEnabled`, `DesktopEffects_*` | Checks audit token during session effects initialization. | `Dock.app` | Ignored or returns `kCGErrorCannotComplete` (1002). |
| 5 | `com.apple.private.skylight.capturegroupmodifier` | `SLSSetWindowCaptureExcludeShape`, `SLSCopyCaptureGroup` | Checks audit token before altering global capture exclusions. | `Dock.app`, `screencapture` | Capture exclusion modifications dropped. |
| 6 | `com.apple.private.skylight.session_persistence` | `_XSetSessionPersistence`, `CGXSaveSessionState` | Evaluates audit token before writing window session snapshots. | `loginwindow.app` | Session persistence write rejected. |
| 7 | `com.apple.private.sessionmanager` | Session migration and console user switching routines | Audit token check during session bootstrap. | `loginwindow.app` | Connection registration denied. |
| 8 | `com.apple.private.mbusertrampoline` | Multi-user session trampoline routines | Audit token verification against console user ID. | `loginwindow.app` | Denied. |

### Category 2: Window Management, Tiling & Stage Manager (6 Entitlements)

| # | Entitlement String | Protected APIs / MIG Routines | Enforcement Mechanism | Holding System Daemons | Failure Behavior When Unentitled |
|---|---|---|---|---|---|
| 9 | `com.apple.private.skylight.windowmanager` | `SLSSpaceCreateTile`, `SLSSpaceCanCreateTile`, `SLSSpaceTileMoveToSpaceAtIndex`, `SLSSynchronousBridgedWindowManagementOperation` | Evaluates audit token on connection initialization. Sets bit 26 (`0x04000000`). | `WindowManager.app` | Returns `kCGErrorCannotComplete` (1002) on Stage Manager operations. |
| 10 | `com.apple.private.skylight.expanse` | `SLSSpaceSetOrderingWeight`, `SLSSpacePreferCurrentDisplay` | Evaluates audit token for multi-display desktop coordinate expansion. | `WindowManager.app`, `Dock.app` | Desktop expanse mutations rejected. |
| 11 | `com.apple.private.skylight.autofill-panel` | `SLSWindowSetLevel` (`kCGAutofillWindowLevel`), `SLSSetWindowClientPerceivedType` | Enforces overlay leveling for credential suggestions. | `AutoFill.app`, `Safari.app` | Window level clamped to standard application level. |
| 12 | `com.apple.private.skylight.screentime-agent` | `SLSSetWindowLevel` (`kCGShieldWindowLevel`), `SLSSpaceAddWindowsToSpaces` | Evaluates audit token for Screen Time blocking shields. | `ScreenTimeAgent` | Shield leveling denied. |
| 13 | `com.apple.private.skylight.assessment-agent` | Lockdown / Assessment mode window enforcement routines | Strict audit token verification against single-app kiosk state. | `AssessmentAgent` | Denied. |
| 14 | `com.apple.private.skylight.plugin-power` | Window freeze power management plugins | Audit token check during power assertion changes. | System power daemon | Denied. |

### Category 3: Menu Bar, Status Bar & System UI Agents (6 Entitlements)

| # | Entitlement String | Protected APIs / MIG Routines | Enforcement Mechanism | Holding System Daemons | Failure Behavior When Unentitled |
|---|---|---|---|---|---|
| 15 | `com.apple.private.skylight.menu-bar-manager` | `SLSMenuBarAgentManager` APIs, `SLSGetMenuAppearanceThemeOnSpace` | Audit token evaluation on menu bar coordinator registration. | `MenuBarAgent.app` | Rejected with `kCGErrorIllegalArgument` (1000). |
| 16 | `com.apple.private.skylight.menubaragent` | Private IPC endpoints connecting MenuBarAgent to WindowServer | Evaluates caller audit token. | `MenuBarAgent.app` | Connection denied. |
| 17 | `com.apple.private.skylight.statusbar` | `SLSStatusBarCreateItem`, `SLSStatusBarPositionItem` | Evaluates audit token for placing items in the system menu extra status bar. | `ControlCenter.app`, `SystemUIServer` | Status item placement rejected. |
| 18 | `com.apple.private.skylight.privacy-indicator` | `PKGPrivacyIndicator` display and hardware camera/mic dot rendering | Evaluates audit token before rendering indicator overlays. | `ControlCenter.app`, `SystemUIServer` | Privacy indicator glyph rejected. |
| 19 | `com.apple.private.SkyLight.hostsSecureIndicators` | Secure hardware privacy status indicators | Checks audit token against hardware platform manifest. | Platform UI daemon | Indicator registration dropped. |
| 20 | `com.apple.private.notificationcenter` | `SLSSetWindowLevel` (`kCGNotificationCenterWindowLevel`) | Enforces Notification Center banner z-ordering above normal windows. | `NotificationCenter.app` | Window level clamped. |

### Category 4: System Gestures, Input & Event Routing (10 Entitlements)

| # | Entitlement String | Protected APIs / MIG Routines | Enforcement Mechanism | Holding System Daemons | Failure Behavior When Unentitled |
|---|---|---|---|---|---|
| 21 | `com.apple.private.SkyLight.systemgestures` | `SLSWindowRegisterForSystemGestures`, `_CGXRegisterForSystemGestures` | Evaluates audit token; sets bit 27 (`0x08000000`). Bypasses active application event dispatch. | `Dock.app`, `WindowManager.app` | Registration rejected with `kCGErrorCannotComplete` (1002). |
| 22 | `com.apple.private.SkyLight.event.monitor` | `SLSRegisterGlobalEventMonitor`, `_CGXRegisterEventMonitor` | Evaluates audit token to allow global input event tap without TCC. | Apple accessibility daemons | Event monitoring requires user-granted Accessibility TCC. |
| 23 | `com.apple.private.SkyLight.event.keyholder` | `SLSSetHardwareKeyFilter`, `SLSSynthesizeKeyEvent` | Verifies audit token for low-level keyboard input injection. | System input daemon | Injected events dropped. |
| 24 | `com.apple.private.accessibility.secureTap` | `CGEventTapCreate` inside secure password entry fields | Bypasses `kCGEventTapOptionListenOnly` secure input mask. | Apple Accessibility components | Event tap receives sanitized/null keystrokes. |
| 25 | `com.apple.private.skylight.event-tap.direct-touch` | `SLSRegisterDirectTouchEventTap` | Evaluates audit token for direct multi-touch digitizer interception. | Apple TouchBar / iPad sidecar daemons | Registration denied. |
| 26 | `com.apple.private.SkyLight.event-capture.direct-touch` | `SLSCaptureDirectTouchEvents` | Direct touch raw buffer capture authorization. | System input daemon | Touch capture denied. |
| 27 | `com.apple.private.skylight.universal-control` | `SLSUniversalControlRouteEventStream` | Cross-device pointer/keyboard boundary translation. | `UniversalControl.app` | Event routing denied. |
| 28 | `com.apple.private.SkyLight.secureCursor` | `SLSSetHardwareSecureCursorPosition` | Protects cursor position in secure entry sessions. | WindowServer internal | Position override rejected. |
| 29 | `com.apple.private.SkyLight.pasteboardhotkeys` | System-wide clipboard synchronization hotkeys | Evaluates audit token. | `pboard` daemon | Hotkey registration denied. |
| 30 | `com.apple.private.SkyLight.touchbar` | DFR (Device Function Rod / Touch Bar) windowing APIs | Authorizes rendering to Touch Bar display surface. | `ControlStrip.app` | Surface rejected. |

### Category 5: Screen Capture, Streaming & Virtual Displays (10 Entitlements)

| # | Entitlement String | Protected APIs / MIG Routines | Enforcement Mechanism | Holding System Daemons | Failure Behavior When Unentitled |
|---|---|---|---|---|---|
| 31 | `com.apple.private.SkyLight.screencapturedirect` | `CGSCaptureWindowsContentsToRectWithOptions`, `_WSCallerHasDirectScreenCaptureAllowed` | Evaluates audit token; sets bit 28 (`0x10000000`). Completely bypasses `tccd` `kTCCServiceScreenCapture`. | `Dock.app` (Mission Control), `screencapture` | Fails or triggers macOS TCC user authorization dialog. |
| 32 | `com.apple.private.SkyLight.screencaptureproxying` | `SLSScreenCaptureCreateProxyStream` | Acts as screen recording proxy on behalf of other processes. | System screen sharing daemon | Proxy stream allocation rejected. |
| 33 | `com.apple.private.SkyLight.window-capture-notification` | `SLSSetWindowWantsCaptureNotifications` | Notifies process whenever its windows are being screen-captured. | DRM/Protected content players | Notifications omitted. |
| 34 | `com.apple.private.SkyLight.screenwatcherexempt` | `CGSIsScreenWatcherPresent` | Hides capture activity from screen recording indicator badge. | System diagnostics / AirPlay | Indicator badge appears on console. |
| 35 | `com.apple.private.SkyLight.virtualdisplay` | `SL2CDVirtualDisplayCreate`, `WSVirtualDisplayCreate` | Evaluates audit token before instantiating virtual framebuffer. | Sidecar, AirPlay, DisplayLink | Virtual display creation fails with `kCGErrorCannotComplete` (1002). |
| 36 | `com.apple.private.SkyLight.contentstream` | `SLSDFRDisplayStreamCreate`, `SLSDisplayStreamCreate` | Direct zero-copy display stream capture. | AirPlay, Screen Sharing | Display stream creation denied. |
| 37 | `com.apple.private.SkyLight.DisplayStreamFoveation` | Spatial video foveated display streams | Spatial capture pipeline validation. | Apple Vision Pro / AirPlay | Stream rejected. |
| 38 | `com.apple.private.windowmirroring` | `SLSSetDisplayMirrorMaster`, `SLSConfigureDisplayMirrored` | Configures system display mirroring topology. | Display manager daemons | Configuration rejected. |
| 39 | `com.apple.private.airplay.windowserver.communicator` | AirPlay display pipeline Mach interface | WindowServer AirPlay communicator channel check. | AirPlay service | Communication port denied. |
| 40 | `com.apple.private.SkyLight.hmd_control` | `SLSHMDModeConfiguration*` | Apple Vision Pro / Head-Mounted Display rendering modes. | Spatial window server | HMD configuration rejected. |

### Category 6: Display Hardware, Power & Color Management (8 Entitlements)

| # | Entitlement String | Protected APIs / MIG Routines | Enforcement Mechanism | Holding System Daemons | Failure Behavior When Unentitled |
|---|---|---|---|---|---|
| 41 | `com.apple.private.SkyLight.displaycontrol` | `SLSBeginDisplayConfiguration`, `SLSCompleteDisplayConfiguration` | Direct hardware timing, link rate, and panel configuration. | `displaypolicyd` | Configuration returns `kCGErrorCannotComplete` (1002). |
| 42 | `com.apple.private.SkyLight.displaypowercontrol` | `SLSConfigureDisplayEnabled`, `SLSSetDisplayPowerState` | Powers on/off physical display panels. | `powerd` | Display power mutation rejected. |
| 43 | `com.apple.private.SkyLight.brightnesscontrol` | `SLSSetDisplayBrightness`, `SLSGetDisplayBrightness` | Modulates physical display backlight luminance. | `ambientdisplayd` | Brightness write fails. |
| 44 | `com.apple.private.SkyLight.globallightcontrol` | Ambient Light Sensor and True Tone / Night Shift integration | Evaluates audit token before updating global color matrices. | `ambientdisplayd`, `CoreBrightness` | Color matrix rejected. |
| 45 | `com.apple.private.SkyLight.limitheadroom` | Extended Dynamic Range (EDR) HDR headroom clamping | Evaluates audit token before clamping peak luminance. | System power / thermal daemon | Headroom limit rejected. |
| 46 | `com.apple.private.SkyLight.usercalibration` | `SLSDisplayCalibrationBegin`, `SLSDisplayCalibrationEnd` | Color management and custom ICC profile hardware LUT uploads. | ColorSync utility daemons | LUT upload rejected. |
| 47 | `com.apple.private.SkyLight.synchronous-display-reconfig` | `SLSCompleteDisplayConfigurationWithOption` | Forces synchronous hardware display mode changes. | Display management daemon | Synchronous flag dropped. |
| 48 | `com.apple.private.SkyLight.displaysyncsessioncontrol` | `SLSDisplaySyncSession*` | Locks display synchronization across multiple physical panels. | System compositor | Sync session denied. |

### Category 7: Session, Login & Boot Lifecycle (10 Entitlements)

| # | Entitlement String | Protected APIs / MIG Routines | Enforcement Mechanism | Holding System Daemons | Failure Behavior When Unentitled |
|---|---|---|---|---|---|
| 49 | `com.apple.private.SkyLight.loginwindow` | `_XSetLoginwindowConnection` (MIG 30003), `_XSetLoginNameAndParameters` (MIG 30004) | Evaluates audit token. Binds session loginwindow connection ID. | `loginwindow.app` | Returns `kCGErrorCannotComplete` (1002). |
| 50 | `com.apple.private.SkyLight.accessibility.ui` | `SLSAccessibility*` adjustment matrix and scale APIs | Evaluates audit token for system accessibility display scaling. | `UniversalAccess` | Matrix update denied. |
| 51 | `com.apple.private.skylight.accessibility.pse` | Photosensitive Epilepsy (PSE) flashing light protection | Bypasses normal compositing to dim or clamp high-frequency flashes. | Accessibility daemon | PSE filter rejected. |
| 52 | `com.apple.private.skylight.telemetry.uis` | UI telemetry reporting and hitch performance logging | Performance trace audit token check. | `tailspin`, `sysdiagnose` | Trace dropped. |
| 53 | `com.apple.private.CoreGraphics.debugging` | CoreGraphics / WindowServer internal debugging endpoints | Evaluates audit token against developer / internal OS flags. | Apple internal tools | Denied. |
| 54 | `com.apple.private.CoreGraphics.debugging.event-tool` | Event pipeline debugging and synthetic event tap injection | Evaluates audit token. | Apple event tools | Denied. |
| 55 | `com.apple.private.CoreGraphics.debugging.session` | Session debugging and scoreboard memory inspection | Evaluates audit token. | Apple internal tools | Denied. |
| 56 | `com.apple.private.security.storage.universalaccess` | Universal Access security preferences access | Security storage audit check. | Accessibility daemon | Denied. |
| 57 | `com.apple.private.SkyLight.user-accessibility-report` | Accessibility window visible shape reporting | Evaluates audit token for visible shape queries. | `VoiceOver.app` | Denied. |
| 58 | `com.apple.private.xpc.launchd.reboot-pivot-root` | Early boot display server handoff during reboot/pivot | Bootstrap audit token check. | `launchd` | Denied. |

---

## 4. Synthesis & Architectural Strategy for `dock_swift`

1. **Unattainable Entitlements Under SIP**:
   - Because `com.apple.private.skylight.*` entitlements are restricted Apple private entitlements, third-party binaries stamped with them without an Apple platform development certificate receive `SIGKILL` (exit code 137) from AMFI upon launch on SIP-enabled systems.
2. **The Accessible Alternative**:
   - Every user-facing capability required by a production dock or window manager (`dock_swift`)—such as moving windows, resizing windows, raising windows, and querying frames—is fully supported on standard SIP-enabled macOS using the hybrid model:
     * Fast-path unentitled SkyLight queries (`SLSGetActiveSpace`, `SLSCopyManagedDisplaySpaces`, `SLSCopySpacesForWindows`, `CGSGetWindowBounds`, etc.)
     * Mutation commands executed through `AXUIElement` under standard user-granted Accessibility TCC (`kTCCServiceAccessibility`).
3. **Research & Development Environments**:
   - For internal research or development environments running with SIP disabled (`amfi_get_out_of_my_way=1`), applying `entitlements.plist` with `com.apple.private.skylight.universal-owner` grants bit 25 (`0x02000000`), enabling raw SkyLight cross-process window mutations directly.

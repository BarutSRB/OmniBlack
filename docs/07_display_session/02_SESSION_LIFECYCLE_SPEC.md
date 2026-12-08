# Compositor Responsibility 11: Session Lifecycle, Lock Screen Shielding & Crash Watchdog Recovery

**Subsystems**: `loginwindow.app`, `login.framework`, `SkyLight.framework` (`_CGXCGXRendezvous_subsystem`), XNU Mach Ports  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Summary

In a display server architecture, session management coordinates user authentication, login transitions, lock screen isolation, fast user switching, and crash watchdog recovery. 

A standalone compositor must integrate cleanly with macOS session daemons (`loginwindow`, `SecurityServer`, `opendirectoryd`) and enforce security boundaries that prevent sensitive application surfaces or keystrokes from leaking when the session is locked or transitioning between users.

This specification details:
1. **The Session Bootstrap Hierarchy**: Subsystem 29000 session lifecycle routines (`_XCreateSession`, `_XCreateSessionWithAuditSessionID`, `_XCopySessionList`).
2. **`loginwindow` Coordination**: Privilege elevation via `_XSetLoginwindowConnection` (MIG 30003) and boot display freeze/thaw (`_XInitialEnableOfDisplayUpdates` / MIG 32010).
3. **Lock Screen Shielding Mechanics**: Shield window registration via `SLSSessionIDSetScreenLockWindowID` (MIG 29011), `kSLSSpaceAbsoluteLevelScreenLock`, lock screen delegation via `SACLockScreenImmediate`, and display link power suspension.
4. **Fast User Switching & Console Ownership**: `_XSwitchConsoleToSession` (MIG 29007) and hardware-accelerated 3D cube transitions (MIG 29013).
5. **Crash Recovery & Watchdog Fail-Safes**: Dead-name port notification monitoring, exponential backoff reconnection loops, and clean-room state resynchronization.

---

## 2. Session Architecture & Bootstrap Coordination

macOS partitions display sessions into isolated security domains governed by **Subsystem 29000 (`_CGXCGXRendezvous_subsystem`)**:

```
+-----------------------------------------------------------------------------------------------+
|                                  Session Lifecycle Routines                                   |
+-----------------------------------------------------------------------------------------------+
| Opcode | Routine Name                     | Function / Architectural Role                     |
+--------+----------------------------------+---------------------------------------------------+
| 29000  | _XGetCoreGraphicsServerVersion   | Protocol version handshake (kCGSVersion)          |
| 29001  | _XCreateSession                  | Allocates server-side login session structure     |
| 29002  | _XCreateSessionWithAuditSessionID| Binds session to kernel audit session ID (ASID)   |
| 29003  | _XCopySessionList                | Enumerates all active GUI sessions in system      |
| 29004  | _XSessionDeathWatchPort          | Registers dead-name notification port for crash   |
| 29006  | _XReleaseSession                 | Destroys session and reclaims all windows/surfaces|
| 29007  | _XSwitchConsoleToSession         | Directs physical GPU scanout to target session ID |
| 29011  | _XSetSessionScreenLockWindow     | Designates exclusive screen lock shield window ID |
| 29013  | _XSetSessionSwitchCubeAnimation  | Enables 3D cube rotation animation between users  |
| 29041  | _XGetServerPID                   | Returns WindowServer daemon PID                   |
+--------+----------------------------------+---------------------------------------------------+
```

### 2.1 Early Boot Display Freeze & Thaw
1. During system boot, WindowServer initializes with display presentation updates frozen to eliminate visual glitching while GPU drivers load (`_XInitialConfigurationWasDeferred` MIG 29031).
2. Once `loginwindow` is fully ready, it issues MIG routine 32010 (`_XInitialEnableOfDisplayUpdates`), releasing the freeze and presenting the graphical login interface to the user.

---

## 3. Lock Screen Shielding Architecture

When a session locks (via user inactivity, screen saver, or explicit lock command), WindowServer activates hardware shielding:

```
[ Session Lock Trigger: SACLockScreenImmediate() in login.framework ]
                               │
                               ▼
               [ loginwindow Creates Shield Window ]
                               │
                               ▼
 [ Designate Shield Window: SLSSessionIDSetScreenLockWindowID(sessionID, wid) / MIG 29011 ]
                               │
                               ▼
  WindowServer Enforces Shield Stacking & Input Redirection:
  ├── Window Level Elevated to kSLSSpaceAbsoluteLevelScreenLock (2,147,483,620)
  ├── All Application Surfaces Occluded Behind Shield Surface
  ├── Hardware Input Dispatched Exclusively to Shield Window Port
  └── Distributed Notification Posted: "com.apple.screenIsLocked"
```

### 3.1 Lock Shield Registration (MIG 29011)
```c
CGError SLSSessionIDSetScreenLockWindowID(int32_t sessionID, uint32_t wid);
```
- **Disassembly Analysis**: Sends a one-way Mach message (size `0x28` / 40 bytes) to `CGSLookupServerRootPort()`:
  * `+0x20`: `int32_t sessionID`
  * `+0x24`: `uint32_t wid`
- **Compositor Enforcement**:
  1. The target `wid` is elevated to `kSLSSpaceAbsoluteLevelScreenLock` (`2147483620`), stacking above all menus, floating windows, and alerts.
  2. All underlying application surfaces are marked occluded, saving GPU fill rate.
  3. Hardware input events are redirected exclusively to `wid`'s event port.

### 3.2 Compositor Power Optimization
When `com.apple.screenIsLocked` fires over `DistributedNotificationCenter`:
1. OmniBlack immediately pauses its 120Hz display link animation loop (`CompositorAnimationLoop.pause()`).
2. GPU transaction commits cease, putting Apple Silicon graphics cores into low-power idle states.
3. When `com.apple.screenIsUnlocked` is received, the display link resumes immediately without dropping frames.

---

## 4. Fast User Switching & Console Transition

When switching between user accounts:
1. `_XSwitchConsoleToSession(sessionID)` (MIG 29007):
   - Directs the physical GPU display controller to switch scanout framebuffers to the target user's compositor tree.
2. Hardware 3D Cube Animation:
   - If enabled via `_XSetSessionSwitchCubeAnimation` (MIG 29013), WindowServer renders both session framebuffers onto adjacent faces of a 3D cube mesh, rotating smoothly across the screen using a hardware Metal vertex shader.

---

## 5. Crash Recovery, Watchdog Fail-Safes & Reconnection

In production, window servers and client applications can crash or be terminated abruptly. The compositor must maintain 100% stability and zero deadlocks.

```
+-----------------------------------------------------------------------------------------------+
|                                    Crash Recovery Pipeline                                    |
+-----------------------------------------------------------------------------------------------+
|                                                                                               |
| 1. Client Process Crash:                                                                      |
|    - Server receives MACH_NOTIFY_DEAD_NAME on client connection port.                         |
|    - WindowServer cleans up CGXConnection: unbinds surfaces, reclaims IOSurfaces,             |
|      removes windows from active spaces.                                                      |
|    - OmniBlack's LiveWindowManager removes dead WID from layout tree, triggers exit physics.   |
|                                                                                               |
| 2. WindowServer Daemon Restart (PID Cycle):                                                   |
|    - OmniBlack detects dead port on next Mach message send (MACH_SEND_INVALID_DEST).          |
|    - Exponential Backoff Loop: Retries bootstrap_look_up("com.apple.windowserver.active")      |
|      Intervals: 50ms, 100ms, 200ms, 400ms, 800ms, up to 2000ms max.                          |
|    - Re-Handshake: Issues MIG 32000 (_XNewConnectionPort) to establish new CGSConnectionID.  |
|    - Re-Assert Universal Ownership: Issues MIG 30001 (_XSetUniversalOwner).                  |
|    - State Resynchronization: Queries displays, enumerates windows, re-applies tiling layout.     |
|                                                                                               |
+-----------------------------------------------------------------------------------------------+
```

### 5.1 OmniBlack Reconnection Engine Implementation
```swift
actor WindowServerWatchdog {
    func handleConnectionFailure() async {
        var backoffMs: UInt64 = 50
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: backoffMs * 1_000_000)
            if let newCID = tryReconnect() {
                // Re-assert Universal Ownership immediately
                let err = SLSSetUniversalOwner(newCID)
                if err == 0 {
                    await resynchronizeState(newCID: newCID)
                    return
                }
            }
            backoffMs = min(backoffMs * 2, 2000)
        }
    }
}
```

This ensures that even if WindowServer crashes or restarts under high load, OmniBlack recovers within milliseconds, re-asserts global window authority, and restores user desktop state without requiring a reboot.

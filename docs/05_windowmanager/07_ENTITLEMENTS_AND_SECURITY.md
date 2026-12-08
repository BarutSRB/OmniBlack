# Window Management Entitlements & Security Architecture

## 1. Overview & Privilege Model

On macOS, window management capabilities are strictly protected by **System Integrity Protection (SIP)**, Code Signing validation, and **Entitlement-gated Mach connection flags**.

To prevent malicious applications from intercepting keystrokes, capturing window surfaces, or repositioning arbitrary windows, WindowServer and WindowManager enforce an authorization model rooted in kernel audit tokens (`audit_token_t`).

```
┌────────────────────────────────────────────────────────────────────────┐
│                        Kernel Task & Audit Layer                       │
│    Mach Message Trailer: mach_msg_audit_trailer_t (PID, UID, Audit)   │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │ SecTaskCreateWithAuditToken()
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│                     Entitlement Validation Engine                      │
│   Evaluates: com.apple.private.skylight.* / com.apple.private.dock.*   │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
          ┌─────────────────────────┴─────────────────────────┐
          ▼                                                   ▼
┌───────────────────────────────────┐   ┌────────────────────────────────┐
│   WindowServer Connection Flags   │   │     BoardServices Security     │
│  Bit 25: Universal Owner (0x02M)  │   │  Domain: com.apple.windowmgr   │
│  Bit 26: WindowManager   (0x04M)  │   │  Requires private entitlements │
└───────────────────────────────────┘   └────────────────────────────────┘
```

---

## 2. Complete Entitlement Catalog

The following entitlements govern macOS window management across `WindowManager.app`, `Dock.app`, and `WindowServer`:

| Entitlement Key | Value Type | Target Process | Security Tier | Description & Functionality |
|---|---|---|---|---|
| `com.apple.private.skylight.windowmanager` | Boolean (`true`) | `WindowManager.app` | **Restricted (Tier 1)** | Sets WindowServer connection flag bit 26 (`0x04000000`). Grants authoritative space window manager status (`SLSSpaceWindowManager`). |
| `com.apple.private.skylight.universal-owner` | Boolean (`true`) | `Dock.app` | **Restricted (Tier 1)** | Sets WindowServer connection flag bit 25 (`0x02000000`). Allows ordering, positioning, and transforming windows owned by other processes. |
| `com.apple.private.dock.spaces` | Boolean (`true`) | `WindowManager.app` | **Restricted (Tier 1)** | Permits bidirectional XPC communication with `com.apple.dock.spaces` and `com.apple.dock.fullscreen`. |
| `com.apple.private.windowmanager` | Boolean (`true`) | `Dock.app`, clients | **Restricted (Tier 1)** | Authorizes connection to `com.apple.windowmanager.server` and invocation of `AgentXPCProxyServerInterface`. |
| `com.apple.private.skylight.capturegroupmodifier` | Boolean (`true`) | `WindowManager.app` | **Restricted (Tier 1)** | Allows mutating compositor capture groups and backdrop blur hierarchies. |
| `com.apple.private.SkyLight.systemgestures` | Boolean (`true`) | `Dock.app`, `WM.app` | **Restricted (Tier 1)** | Authorizes registration of low-level multi-touch trackpad and mouse gestures via `SystemGestureManager`. |
| `com.apple.private.SkyLight.screencapturedirect` | Boolean (`true`) | `Dock.app`, `WM.app` | **Restricted (Tier 1)** | Grants zero-copy hardware surface capture for Stage Manager live thumbnail strips and Dock previews. |
| `com.apple.private.SkyLight.displaycontrol` | Boolean (`true`) | `Dock.app` | **Restricted (Tier 1)** | Permits display reconfiguration, hardware resolution modulation, and arrangement changes. |
| `com.apple.runningboard.windowmanager` | Boolean (`true`) | `WindowManager.app` | **Restricted (Tier 1)** | Grants RunningBoard process assertions to manage application lifecycle during window transitions. |
| `com.apple.runningboard.assertions.frontboard` | Boolean (`true`) | `WindowManager.app` | **Restricted (Tier 1)** | Grants FrontBoard assertion manipulation for window lifecycle events. |
| `com.apple.chrono.controls` | Boolean (`true`) | `Dock.app`, `WM.app` | Private SPI | Authorizes ChronoServices / WidgetKit interactions for desktop widgets. |
| `com.apple.private.biome.writer` | Array (`String`) | `WindowManager.app` | Private SPI | Telemetry / Biome intelligence events (`WindowManager.StageManager.Toggled`). |

---

## 3. WindowServer Connection Flag Bits (Bit 25 & Bit 26)

When a client application calls `CGSNewConnection()` or `SLSNewConnection()`, WindowServer allocates an internal C++ connection record `CGXConnection`.

### 3.1 Connection Flag Memory Layout
Within `CGXConnection`, the connection flags are stored as a 32-bit bitfield:

```c
typedef struct {
    uint32_t connection_id;       /* 0x00..0x03 */
    mach_port_t client_port;      /* 0x04..0x07 */
    pid_t client_pid;             /* 0x08..0x0B */
    /* ... intermediate fields ... */
    uint32_t flags;               /* Offset 0x48: Connection Privilege Flags */
} CGXConnection;
```

### 3.2 The Critical Flag Bits

```
Bit 31                                                  Bit 0
 ┌───┬───┬───┬───┬───┬───┬───┬───┬───────────────┬───┬───┬───┐
 │   │   │   │   │   │ 26│ 25│   │      ...      │   │   │   │
 └───┴───┴───┴───┴───┴─┬─┴─┬─┴───┴───────────────┴───┴───┴───┘
                       │   │
                       │   └─► Bit 25 (0x02000000): kCGXConnectionFlagUniversalOwner
                       └─────► Bit 26 (0x04000000): kCGXConnectionFlagWindowManager
```

1. **Bit 25 (`0x02000000` — `kCGXConnectionFlagUniversalOwner`)**:
   - Evaluated during `SLSTransactionCommit` (Opcodes `0x01`–`0x8E`).
   - If an unprivileged client attempts to transform or order a window owned by a different PID, WindowServer drops the opcode and returns `kCGErrorIllegalArgument` (1001).
   - When Bit 25 is active, the connection can reposition, transform, hide, or restyle any window on any display regardless of PID ownership.
2. **Bit 26 (`0x04000000` — `kCGXConnectionFlagWindowManager`)**:
   - Evaluated during `SLSSpaceWindowManager` registration.
   - Authorizes the connection to declare itself the system space window manager.
   - Cleared upon reception of `SLSDisconnectWindowManager` (Mach msgID `0x776d`).

### 3.3 Audit Token Verification Logic
WindowServer extracts the sender's audit token from the Mach message trailer:
```c
audit_token_t audit_token;
mach_msg_audit_trailer_t *trailer = (mach_msg_audit_trailer_t *)(msg + msg->msgh_size);
audit_token = trailer->msgh_audit;

SecTaskRef task = SecTaskCreateWithAuditToken(kCFAllocatorDefault, audit_token);
CFTypeRef val = SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.private.skylight.universal-owner"), NULL);
if (val && CFBooleanGetValue((CFBooleanRef)val)) {
    connection->flags |= (1 << 25);
}
```

---

## 4. System Integrity Protection (SIP) & Conclave Boundaries

### 4.1 Cryptex Filesystem Layout
On modern macOS, system daemons and private frameworks are signed with Apple's root platform authority and protected within Cryptex system disk images (`/System/Library/Cryptexes/OS/System/Library/PrivateFrameworks/`).

### 4.2 Task Conclaves (`kern.task_conclave`)
macOS 15 introduces task conclave isolation for platform binaries. Binaries marked with platform attributes execute in hardened enclave domains, preventing `task_for_pid()` or runtime thread injection even by the `root` superuser unless SIP is specifically disabled.

---

## 5. OmniBlack Clean-Room Deployment Strategies

To adhere strictly to OmniBlack's **Restricted > Private > Public API Priority Hierarchy**:

### 5.1 Deployment Mode A: Development / SIP-Disabled Environment
In development or on machines with SIP disabled (`csrutil disable`):
1. OmniBlack compiles with an embedded entitlements dictionary:
   ```xml
   <dict>
       <key>com.apple.private.skylight.universal-owner</key>
       <true/>
       <key>com.apple.private.skylight.windowmanager</key>
       <true/>
       <key>com.apple.private.dock.spaces</key>
       <true/>
       <key>com.apple.private.windowmanager</key>
       <true/>
       <key>com.apple.private.SkyLight.systemgestures</key>
       <true/>
   </dict>
   ```
2. Ad-hoc signed: `codesign --force --sign - --entitlements entitlements.plist OmniBlack`.
3. In this mode, WindowServer honors the entitlements and enables Connection Flag Bits 25 and 26, allowing OmniBlack to act as the authoritative external compositor with native performance.

### 5.2 Deployment Mode B: Standard / SIP-Enabled Production Environment
When deployed on standard consumer systems where private entitlements cannot be self-granted:
1. OmniBlack establishes a client session with `com.apple.windowmanager.external` or `com.apple.windowmanager.server`.
2. Utilizes `-[AgentXPCProxyServerInterface xpcTileWindow:completion:]` via `com.apple.windowmanager.external` and `WMWindowTransaction` through runtime dynamic linking (`dlopen` / `dlsym`).
3. For unsupported custom transformations, OmniBlack falls back to batched `_CGSWindowSetResizeCoalesceTime` client handshakes and external window transactions that respect the application boundary.
4. **Zero Injection Policy**: OmniBlack never attempts process memory patching, swizzling, or code injection.

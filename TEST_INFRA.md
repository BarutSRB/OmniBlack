# OmniBlack Test Infrastructure & 4-Tier Empirical Validation Framework

**Target Platform**: macOS 27.2 (Darwin 27.2.0, Build 26B5091g), Apple Silicon ARM64e  
**Language Standard**: Swift 6 Strict Concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`)  
**Specification Reference**: `ORIGINAL_REQUEST.md` (Section `## 2026-09-26T06:06:36Z`)  
**Ownership**: `worker_test_probes`

---

## 1. Architectural Overview & Testing Philosophy

OmniBlack operates as an **external compositor and display server manager** residing entirely outside foreign application processes. Because it does not rely on in-process code injection, dynamic library hooking, or memory patching, its correctness and stability depend upon absolute binary wire fidelity with macOS kernel and WindowServer subsystems:
- **Zero Stub Policy**: Production paths (`Sources/`) must contain genuine, functional implementations. No dummy `KERN_SUCCESS` blankets or simulated structures.
- **Empirical Grounding**: Every interface contract, struct alignment, and error return code is verified directly against live macOS 27.2 daemons (PID 414 `WindowServer`, `com.apple.dock.server`, `com.apple.CARenderServer`).
- **Swift 6 Strict Concurrency**: All test suites and production actors adhere to compile-time actor isolation, sendability checking, and zero data-race guarantees.

To guarantee complete verification without destabilizing active user sessions, OmniBlack organizes testing across a **4-Tier Methodology**, bridged by a dedicated suite of live **Empirical Probes**.

---

## 2. The 4-Tier Test Methodology

```
+----------------------------------------------------------------------------------------------------+
|                                    4-TIER TEST ARCHITECTURE                                        |
+----------------------------------------------------------------------------------------------------+
|  TIER 1: FEATURE COVERAGE                                                                          |
|  - Unit & Functional test suites for each reverse-engineered subsystem                             |
|  - MIG 29000, 30000, 32000, 33000, 34000, 35000, 96500 message deserialization                     |
|  - CARenderServer port resolution, CAContext creation, IOSurface property validation               |
|  - CGSScoreboard 0x3E reading, cursor position queries, symbolic hotkey inspection                 |
|  - Display mode enumeration, multi-display bounds, menubar struts, session shield window           |
+----------------------------------------------------------------------------------------------------+
|  TIER 2: BOUNDARY & CORNER CASES                                                                   |
|  - Hostile boundaries: Hotkey ID 265 (> 264) returning kCGErrorIllegalArgument (1007)              |
|  - Unentitled caller rejection: MIG 30001 (Universal Owner) returning 1002 without entitlement    |
|  - Degenerate geometries: NaN, Infinity, negative dimensions in WindowVisualTransform              |
|  - Dead-name Mach port invalidation, port leak detection across 1,000 churn cycles                 |
|  - AppKit geometry negotiation clamping via -[NSWindow _confirmSize:force:]                        |
+----------------------------------------------------------------------------------------------------+
|  TIER 3: CROSS-FEATURE COMBINATIONS                                                                |
|  - Universal Owner delegation (MIG 30002) + atomic SLSTransactionCommitAsync (MIG 30429)           |
|  - SecureEventInput active flag (0x3E) + CGEventTap symmetric mask (0x1C00) isolation              |
|  - CARenderServer context hosting + VBlank display link timebase synchronization                   |
|  - Multi-monitor topology reconfiguration during in-flight physics animation                       |
|  - Mouse-focus-thief (MIG 30088) targeting combined with window re-ordering (Opcode 0x03)          |
+----------------------------------------------------------------------------------------------------+
|  TIER 4: REAL-WORLD APPLICATION SCENARIOS                                                          |
|  - External hosting of AppKit, SwiftUI, WebKit/Safari, Chromium/Electron clients                   |
|  - Client resize negotiation via _WMClientResizeWindowRequest and AX Mach routine 860005           |
|  - Dual client cache invalidation audit (SkyLight shape cache & AppKit frame cache)                |
|  - Crash recovery and watchdog supervisor fail-safe under launchd                                  |
+----------------------------------------------------------------------------------------------------+
```

---

## 3. Tier 1: Feature Coverage Specifications

Tier 1 validates that every single reverse-engineered subsystem exhibits correct wire protocol parsing, message deserialization, and C SPI binding.

### 3.1 Mach MIG IPC Subsystems
- **Subsystem 29000 (`_CGXCGXRendezvous_subsystem`)**:
  * Routines 29000–29041 (42 routines).
  * Validates server versioning (`_XGetCoreGraphicsServerVersion`), session registration (`_XCreateSession`), console switching (`_XSwitchConsoleToSession`), screen lock window binding (`_XSetSessionScreenLockWindow`), and server PID queries (`_XGetServerPID`).
- **Subsystem 30000 (`_CGXCGXServices_subsystem`)**:
  * Routines 30000–30647 (648 routines).
  * Validates Universal Owner gating (`_XSetUniversalOwner` MIG 30001, `_XSetOtherUniversalConnection` MIG 30002), window transforms (`_XSetWindowTransform` 30033), order modes (`_XOrderWindow` 30010), window lists (`_XGetWindowList` 30067), space management (`_XCopySpaces` 30324, `_XSpaceCreate` 30328), and transaction commits (`_XTransactionCommitAsync` 30429, `_XTransactionCommitSync` 30430).
- **Subsystem 32000 (`_CGXCGXWindowServer_subsystem`)**:
  * Routines 32000–32073 (74 routines).
  * Validates connection handshake (`_XNewConnectionPort` 32000), client PID/version (`_XConnectionGetPIDAndVersion` 32001), input event shared memory (`_XGetEventShmem` 32006), display shmem (`_XGetRealtimeDisplayInfoShmem` 32007), symbolic hotkeys (`_XGetSymbolicHotKeyValue` 32011, `_XSetSymbolicHotKeyEnabled` 32014, `_XGetSymbolicHotKeyValuesAndStates` 32015), event taps (`_XPlaceTap` 32028), and timebase queries (`_XGetWindowServerTimebase` 32063).
- **Subsystem 33000 (`_WSXServicesRelocated_subsystem`)**:
  * Routines 33000–33028 (29 routines).
  * Validates display configuration completion (`_XCompleteDisplayConfiguration` 33009), brightness (`_XSetDisplayBrightness` 33011), and hardware ProMotion refresh timing queries (`_XDisplayGetRefreshTiming` 33023).
- **Subsystem 34000 (`_WSXServerRelocated_subsystem`)**:
  * Routines 34000–34009 (10 routines).
  * Validates GPU accelerator connection (`_XAcceleratorForDisplayNumber` 34005) and display shmem mapping (`_XGetDisplayShmem` 34006).
- **Subsystem 35000 (`_DDXCGXHMD_subsystem`)**:
  * Routines 35000–35004 (5 routines).
  * Validates spatial display drawables (`_XHMDNextDrawable` 35000) and present timing (`_XHMDGetRefreshTiming` 35003).
- **Subsystem 96500 (`com.apple.dock.server`)**:
  * Routines 96500–96551 (52 routines).
  * Validates dock ping (96500), bounce requests (96501), window minimize/order (96509), and wallpaper path descriptors (96547, 96548).

### 3.2 Compositor & Scene Graph Surfaces
- **CARenderServer**: Service lookup via Mach bootstrap (`bootstrap_look_up`) and `_CARenderServerGetServerPort()`. Validates non-null Mach send right.
- **CAContext**: Context allocation bound to active `CGSConnectionID`, verification of unique 32-bit global `contextId`, and root `CALayer` hierarchy attachment.
- **IOSurface**: Hardware surface allocation via `IOSurfaceCreate`, verifying 64-byte row alignment, `'BGRA'` (`0x42475241`) pixel format, allocation size calculation, and global handle resolution via `IOSurfaceLookup`.

### 3.3 Input Pipeline & Display Integration
- **Scoreboard Memory**: Direct verification of `CGSScoreboard` offset `0x3E` via ARM64 instruction analysis (`ldrb w8, [x8, #0x3e]`) and runtime evaluation of `SLSIsSecureEventInputSet()`.
- **Cursor State**: Verification of `SLSGetCurrentCursorLocation()`, `SLSCursorIsVisible()`, and `SLSCurrentCursorSeed()`.
- **Display Modes**: Enumeration of display modes via `SLDisplayCopyAllDisplayModes(did)`, inspecting logical width/height, physical pixel dimensions, and ProMotion refresh frequencies (up to 144Hz).
- **Session Shielding**: Verification of `SACLockScreenImmediate` in `login.framework` and screen lock window designation (`SLSSessionIDSetScreenLockWindowID`).

---

## 4. Tier 2: Boundary & Corner Cases Specifications

Tier 2 exposes the display server abstractions to pathological inputs, malformed packets, and OS security limits.

### 4.1 Boundary Enforcements
- **Symbolic Hotkey Upper Bound**: Calling `SLSSetSymbolicHotKeyEnabled` with hotkey ID `265` (`> 0x108` bound) must be rejected immediately with `kCGErrorIllegalArgument` (`1007`).
- **Universal Owner Entitlement Gating**: Calling MIG routine 30001 (`_XSetUniversalOwner`) without `com.apple.private.skylight.universal-owner` must return status `1002` (`kCGErrorCannotComplete`) without mutating connection flags.
- **Mach Port Lifecycle & Dead-Name Leaks**: Iterative churn test executing 1,000 consecutive port allocation, right moving, and deallocation cycles must preserve net port counts (`portDelta <= 5`).
- **Mathematical Matrix Singularities**: `WindowVisualTransform` must clamp extreme aspect ratios, subnormal floats, and negative coordinates without producing `NaN` or `Infinity` in affine matrix parameters.
- **AppKit Native Geometry Clamping**: Commanding an `NSWindow` to resize below `minSize` (e.g. 150x100 for a 400x300 min window) via internal negotiation `-[NSWindow _confirmSize:force:]` must strictly clamp the resulting frame to `minSize`, proving that client view layout reflow cannot be forced below minimums without hardware downscaling.

---

## 5. Tier 3: Cross-Feature Combinations Specifications

Tier 3 exercises inter-module concurrency, multi-subsystem synchronization, and composite state invariants.

### 5.1 Concurrency & Synchronization Scenarios
- **Universal Owner Delegation + Transaction Commits**: An entitled parent process delegates Bit 25 (`0x02000000`) to an unentitled child connection via MIG 30002 (`_XSetOtherUniversalConnection`), enabling the child to issue atomic `SLSTransactionCommitAsync` calls against foreign application windows.
- **Secure Input Isolation + Event Tapping**: When `SecureEventInput` is asserted (offset `0x3E == 1`), global event taps configured with mask `0x1C00` (KeyDown, KeyUp, FlagsChanged) receive sanitized empty events, preventing credential theft while allowing window management hotkeys to function.
- **CARenderServer + Hardware VBlank Fence**: Client-side layer commits synchronize with WindowServer's 120Hz display link loop via `CAFenceHandle`, preventing visual tearing and ensuring atomic multi-surface presentations.
- **Multi-Monitor Topology Reconfiguration Under Animation**: While a ribbon swipe animation is active across displays, a display origin shift or display disconnect transaction (`SLSCompleteDisplayConfiguration`) recalculates coordinate envelopes without deadlock or visual stutter.

---

## 6. Tier 4: Real-World Application Scenarios Specifications

Tier 4 validates the external compositor boundary against production macOS applications without resident code injection.

### 6.1 Native Client Life Cycle & Layout Compatibility
- **Client Geometry Negotiation**: When OmniBlack repositions and resizes foreign applications (AppKit, SwiftUI, WebKit/Safari, Chromium/Electron):
  1. WindowServer presentation bounds are updated atomically via `SLSTransactionSetWindowLockedBounds` (Opcode `0x04`).
  2. Native client view layout reflow is commanded via `_WMClientResizeWindowRequest` over BoardServices or AX Mach routine 860005.
  3. Client-side caching obstacles (SkyLight shape cache skip and AppKit `NSCGSWindow.frame` cached flags) are accounted for through explicit frame synchronization.
  4. Applications with strict `minSize` constraints are managed via **Clamped Tiling** (Strategy A) or **Hardware Transform Downscaling** (Strategy B, applying $S \times T$ via Opcode `0x01`).
- **Watchdog Supervisor & Fail-Safe Recovery**: If WindowServer terminates or restarts, OmniBlack's watchdog supervisor catches `MACH_SEND_INVALID_DEST`, applies exponential backoff, reconnects to `com.apple.windowserver.active`, and re-asserts Universal Ownership cleanly.

---

## 7. Standalone Empirical Probes Catalog

The empirical probe scripts in `scripts/probes/` provide standalone, non-destructive execution against the live host:

| Probe Script | Target Subsystem | Validated Invariants | Safety Invariant |
|---|---|---|---|
| `probe_mig_subsystems.py` | WindowServer & Dock MIG (29000..35000, 96500) | 64-bit struct layouts (32B header, 40B desc), 860 routines cataloged, live Mach request/reply roundtrip (96500 -> 96600, 36B), live WindowServer PID. | Read-only / ping messages; zero state disruption. |
| `probe_compositor_surfaces.py` | `CARenderServer` & `IOSurface` | `_CARenderServerGetServerPort` Mach send right, `CAContext` creation with 32-bit `contextId`, `IOSurfaceCreate` 64-byte row alignment, `'BGRA'` format, `IOSurfaceLookup`. | Local context creation; instant cleanup via CFRelease. |
| `probe_input_scoreboard.py` | `CGSScoreboard` & Input Pipeline | Disassembly verification of `ldrb w8, [x8, #0x3e]` in `SLSIsSecureEventInputSet`, cursor coordinates, hotkeys 32..80, boundary rejection of ID 265 with error 1007. | Read-only inspection; non-destructive bounds check. |
| `probe_display_session.py` | Display Engine & Session Shield | `SLDisplayCopyAllDisplayModes` (100 modes verified), multi-monitor bounds, menubar strut (30pt), `SACLockScreenImmediate`, screen lock window SPI. | Read-only introspection; no display modes altered. |
| `probe_native_geometry.py` | AppKit Geometry Engine | `-[NSWindow _confirmSize:force:]` underflow clamping (150x100 -> 400x300), overflow clamping (1600x1200 -> 1000x800), resize increments. | In-process test window; destroyed immediately. |
| `run_all_empirical_probes.sh` | Orchestrator Runner | Sequential execution of all 5 probes, execution time measurement, WindowServer PID stability monitoring. | Halts immediately if WindowServer PID changes. |

---

## 8. Verification Invocations

### Running Empirical Probes
```bash
# Execute the complete empirical test probe suite
./scripts/probes/run_all_empirical_probes.sh

# Or run individual probes directly
/usr/bin/python3 scripts/probes/probe_mig_subsystems.py
/usr/bin/python3 scripts/probes/probe_compositor_surfaces.py
/usr/bin/python3 scripts/probes/probe_input_scoreboard.py
/usr/bin/python3 scripts/probes/probe_display_session.py
/usr/bin/python3 scripts/probes/probe_native_geometry.py
```

### Running Swift 6 Unit & Integration Tests
```bash
# Run all unit and integration tests under Swift 6 strict concurrency
swift test

# Run specific functional test suites
swift test --filter MachIPCTests
swift test --filter WindowVisualTransformTests
swift test --filter LiveWindowManagerTests
swift test --filter WatchdogSupervisorBackoffTests
```

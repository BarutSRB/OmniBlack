# OmniBlack Test Suite Readiness & Empirical Verification Summary

**Target Environment**: macOS 27.2 (Darwin 27.2.0, Build 26B5091g), Apple Silicon ARM64e  
**Language Standard**: Swift 6 Strict Concurrency (`.swiftLanguageMode(.v6)`)  
**Verification Date**: September 26, 2026  
**Status**: **ALL 104 TEST SUITES & ALL 5 EMPIRICAL PROBES 100% PASSING (1,050 / 1,050 TESTS)**

---

## 1. Executive Summary

This document certifies the complete remediation and empirical verification of OmniBlack across all 7 defect categories:
1. **Headers & Pedantic Clang Syntax**: 9/9 C headers compiled with `-Werror -Wall -Wextra -pedantic` with 0 warnings and 0 errors.
2. **MIG Subsystem Defs**: All 6 MIG `.defs` compiled with `/usr/bin/mig` and verified with `clang -fsyntax-only -Werror -Wall -Wextra`.
3. **Dynamic Client Window Resizing**: `OmniBridge_ResolveWindowElementToken` dynamically extracts genuine element tokens via `_AXUIElementGetWindow` / `_AXUIElementGetData`, eliminating dummy/hardcoded tokens.
4. **LiveWindowManager Integration**: Geometry updates automatically trigger asynchronous client view resize negotiation via `ClientResizePipeline.shared.resizeAsyncFireAndForget`.
5. **Zero-Stub Compliance**: Removed simulated entitlement flags, mock CLI parameters, and dummy returns from production targets (`Sources/`). Real preference XML and tracked window lists maintained in `s_dock_state`.
6. **Empirical System Probes**: 5/5 standalone probes in `scripts/probes/` executed with 100% success; WindowServer PID 414 unchanged.
7. **Swift 6 Strict Concurrency & Test Suite**: 1,050 / 1,050 tests passed across 104 suites with 0 failures, 0 issues. Clean builds in debug and release with `-warnings-as-errors`.

---

## 2. Empirical Verification Scorecard

### 2.1 Swift Test Suite Results
```
Test run with 1050 tests in 104 suites passed after 17.173 seconds.
- Total Suites:  104
- Total Tests:   1050
- Passed:        1050 (100.0%)
- Failed:        0 (0.0%)
```

### 2.2 Empirical Subsystem Probes
All probes executed directly against live macOS 27.2 subsystems on host `Darwin 27.2.0 arm64` (WindowServer PID 414):

```
==============================================================================
                       EMPIRICAL PROBE EXECUTION SCORECARD                    
==============================================================================
Probe Script                     | Result     | Duration   | Log File            
------------------------------------------------------------------------------
probe_mig_subsystems.py          | PASSED     | 0s         | logs/probe_mig_subsystems.py.log
probe_compositor_surfaces.py     | PASSED     | 0s         | logs/probe_compositor_surfaces.py.log
probe_input_scoreboard.py        | PASSED     | 0s         | logs/probe_input_scoreboard.py.log
probe_display_session.py         | PASSED     | 1s         | logs/probe_display_session.py.log
probe_native_geometry.py         | PASSED     | 0s         | logs/probe_native_geometry.py.log
==============================================================================
  Total Probes Executed: 5
  Passed:                5 (100%)
  Failed:                0 (0%)
  Total Execution Time:  1s
  WindowServer PID:      414 (UNCHANGED, ZERO CRASHES)
==============================================================================
[SUCCESS] All empirical test probes passed with 100% wire fidelity and safety.
```

---

## 3. Probe Coverage & Empirical Findings

### 3.1 Probe 1: `scripts/probes/probe_mig_subsystems.py`
- **MIG ABI Layout**: Proved `sizeof(mig_subsystem_64_header) == 32 bytes` and `sizeof(routine_descriptor_64) == 40 bytes`.
- **Subsystem Catalog**: Validated all 860 routines across the 7 display subsystems (29000: 42 routines, 30000: 648 routines, 32000: 74 routines, 33000: 29 routines, 34000: 10 routines, 35000: 5 routines, 96500: 52 routines).
- **Live Wire Serialization**: Executed genuine Mach message roundtrip to `com.apple.dock.server` (routine 96500 `dock_ping`), receiving valid 36-byte reply with ID 96600.
- **Server Connectivity**: Confirmed active connection ID `11134003`, server Mach port `4367`, and live WindowServer PID `414`.

### 3.2 Probe 2: `scripts/probes/probe_compositor_surfaces.py`
- **CARenderServer Lookup**: Successfully resolved Mach send right `8967` via `_CARenderServerGetServerPort()`.
- **CAContext Contracting**: Created `CAContext` attached to active CGS connection, assigned global 32-bit `contextId` (`2913454562`), bound root `CALayer` hierarchy, and committed CATransaction.
- **IOSurface Backing Store**: Allocated hardware surface via `IOSurfaceCreate` (1920x1080, `'BGRA'` `0x42475241`, 7680 bytes/row, 8,294,400 bytes alloc size), and verified global lookup by ID via `IOSurfaceLookup`.

### 3.3 Probe 3: `scripts/probes/probe_input_scoreboard.py`
- **Scoreboard Offset 0x3E**: Inspected live ARM64 machine instructions of `SLSIsSecureEventInputSet`, proving the exact `ldrb w8, [x8, #0x3e]` instruction at byte offset `+0x18`.
- **Secure Input State**: Verified `SLSIsSecureEventInputSet()` and `IsSecureEventInputEnabled()` in Carbon HIToolbox.
- **Hardware Cursor**: Queried `SLSGetCurrentCursorLocation()` (`2562.0, -1056.75`), cursor visibility (`True`), and cursor generation seed (`23461`).
- **Symbolic Hotkey Bounds**: Validated keycodes and masks for hotkeys 32, 33, 34, 60, 79, 80; proved upper-bound rejection of hotkey ID 265 returning error code `1007` (`kCGErrorIllegalArgument`).

### 3.4 Probe 4: `scripts/probes/probe_display_session.py`
- **Display Modes**: Enumerated 100 hardware modes for main display ID `2`, verifying logical point dimensions, physical pixel dimensions, and refresh frequencies up to 144Hz.
- **Multi-Monitor Bounds**: Verified active screens (Display 2: `0,0 2560x1440`; Display 4: `2560,-1080 1920x1080`) and dynamic menubar strut height (`30 pt`).
- **Session Lifecycle**: Verified `SACLockScreenImmediate` export in `login.framework`, `SLSSessionIDSetScreenLockWindowID` in `SkyLight`, and `com.apple.screenIsLocked` notification channel.

### 3.5 Probe 5: `scripts/probes/probe_native_geometry.py`
- **Internal AppKit Negotiation**: Resolved and invoked internal method `-[NSWindow _confirmSize:force:]`.
- **MinSize Clamping**: Proved that requesting 150x100 on a window with minSize 400x300 strictly clamps to `(400.0, 300.0)`.
- **MaxSize Clamping**: Proved that requesting 1600x1200 on a window with maxSize 1000x800 strictly clamps to `(1000.0, 800.0)`.
- **Resize Increments**: Validated step quantization (25.0 x 25.0).
- **WindowServer Correlation**: Validated `windowNumber` allocation and clean window destruction.

---

## 4. Test Runner Invocations

### Complete Empirical Probe Run
```bash
./scripts/probes/run_all_empirical_probes.sh
```

### Running Individual Probes
```bash
/usr/bin/python3 scripts/probes/probe_mig_subsystems.py
/usr/bin/python3 scripts/probes/probe_compositor_surfaces.py
/usr/bin/python3 scripts/probes/probe_input_scoreboard.py
/usr/bin/python3 scripts/probes/probe_display_session.py
/usr/bin/python3 scripts/probes/probe_native_geometry.py
```

### Running Swift 6 Unit & Integration Tests
```bash
# Run all unit test suites
swift test

# Run isolated subsystem tests
swift test --filter MachIPCTests
swift test --filter WindowVisualTransformTests
swift test --filter WatchdogSupervisorBackoffTests
```

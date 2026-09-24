# Project: OmniBlack WindowServer & SkyLight Reverse Engineering & Runtime Probing (Gen 12)

## Architecture
OmniBlack combines deep reverse engineering of macOS WindowServer, SkyLight framework, and Dock Mach MIG subsystems in a SIP-disabled arm64e research environment with a modern Swift 6 strict concurrency window manager architecture:
- **Mach MIG IPC Subsystems**: Complete mapping of 6 SkyLight MIG subsystems (29000 Rendezvous, 30000 Services, 32000 WindowServer, 33000 ServicesRelocated, 34000 ServerRelocated, 35000 DDXCGXHMD; 808 routines), 1 Dock MIG subsystem (96500; 52 routines), 10 launchd bootstrap registration points (`com.apple.windowserver`, `com.apple.windowserver.active`, `com.apple.CARenderServer`), connection elevation (`_XNewConnectionPort`), and transaction dispatch (`_XTransactionCommitAsync`).
- **SkyLight Transactions & Universal Owner**: Wire protocol serialization (linear byte stream, LEB128 packed integers, 48B affine matrix structs, UUIDs), absolute transform geometry ($Screen \to Surface$, $T(-fx, -fy) \neq \mathbf{I}$), layer ordering (18 window levels), and dual-barrier security (`com.apple.private.skylight.universal-owner` and bit 25 `0x02000000` delegation via MIG 30002).
- **Catalogs & Clean Interface Bindings**: Machine-readable JSON and Markdown catalogs, clean compilable C headers (`OmniBridge_MachMIG.h`, `OmniBridge_SkyLightTransactions.h`, `OmniBridge.h`), and Swift 6 strictly concurrent bindings in `OmniBridge` / `OmniCore`.
- **Dynamic Introspection & Runtime Probing Toolchain**: Verified non-blocking DTrace scripts (`trace_mach_ipc.d`, `trace_transactions.d`), non-stopping LLDB automation scripts (`ws_probe.py`, `lldb_dump_mig.py`), and dynamic Mach interposers (`libmach_interposer.dylib`) executing live against WindowServer (PID 621) with zero watchdog stalls and zero panics.
- **OmniBridge**: C/ObjC interop module binding SkyLight CGS/SLS private symbols (`_SLSMoveWindow`, `_SLSMoveWindowWithGroup`, `_SLSSetWindowShape`, `_CGSNewRegionWithRect`, `_SLPSSetFrontProcessWithOptions`, `SLSTransaction*`), `MultitouchSupport.framework`, and `com.apple.dock.server` Mach MIG routines.
- **OmniCore**: Core window management logic, dual-mode layout engines (Hyprland Dwindle BSP and Niri horizontal scrolling column ribbon), constraint solvers, spring physics & animation curves, special workspace / scratchpad manager, window rules v2 matching engine, UNIX domain socket IPC server, and configuration engine.
- **OmniUI**: Layer-backed hardware border window (`NSPanel`), continuous corner radius rim presentation, and color animations.
- **omniblackd**: Daemon entrypoint, 120Hz display link compositor loop, live window tracking, diagnostic probes, and CLI subcommands (`omniblackd msg ...`).

## Feature Inventory
| # | Feature | Description | Milestone | Source |
|---|---------|-------------|-----------|--------|
| 1 | RestrictedSPI_MoveSizing | Private SkyLight `SLSTransactionSetWindowLockedBounds`, `SLSTransactionSetWindowTransform`, `SLSMoveWindow`, and `SLSMoveWindowWithGroup` | Gen 8 M1 | ORIGINAL_REQUEST §R1 |
| 2 | RestrictedSPI_FocusActivation | Private `_SLPSSetFrontProcessWithOptions(&psn, wid, kCPSUserGenerated)` and `SLSSpaceSetFrontPSN` | Gen 8 M1 | ORIGINAL_REQUEST §R1 |
| 3 | RestrictedSPI_Classification | Private `SLSWindowIteratorGetTags` + `SLSGetWindowLevel` replacing `AXUIElementCopyAttributeValue` | Gen 8 M1 | ORIGINAL_REQUEST §R1 |
| 4 | RestrictedSPI_BridgeBindings | Dynamic symbol bindings in `OmniBridge.c` / `OmniBridge.h` for `_SLSMoveWindow`, `_SLSMoveWindowWithGroup`, `_SLSSetWindowShape`, etc. | Gen 8 M1 | ORIGINAL_REQUEST §R1 |
| 5 | RestrictedSPI_ZeroAXPolicy | Elimination of public `AXUIElement` and `AppKit` window mutations from production execution paths | Gen 8 M1 | ORIGINAL_REQUEST §R1 |
| 6 | Niri_Models | `ColumnWidth` (.proportion, .fixed, presets 1/3, 1/2, 2/3, 1/1), `ColumnDisplayMode` (.normal, .tabbed), `NiriColumn`, `NiriRibbon` | Gen 8 M2 | ORIGINAL_REQUEST §R2 |
| 7 | Niri_AxisSolver | 2-pass vertical constraint solver distributing column heights under min/max constraints and weights | Gen 8 M2 | ORIGINAL_REQUEST §R2 |
| 8 | Niri_LayoutEngine | Multi-workspace ribbon registry, display-specific usable tiling bounds, centering policies, and viewport offset calculation | Gen 8 M2 | ORIGINAL_REQUEST §R2 |
| 9 | Niri_DynamicOperations | Window consumption into adjacent columns (`consumeWindow`), window expulsion (`expelWindow`), column tab mode, preset width cycling | Gen 8 M2 | ORIGINAL_REQUEST §R2 |
| 10 | Niri_TrackpadGestures | 120Hz continuous trackpad gesture scrolling via `MultitouchSupport.framework` contact frames, `RibbonSwipeCoordinator` | Gen 8 M2 | ORIGINAL_REQUEST §R2 |
| 11 | Niri_MultiDisplay | Per-display active ribbon tracking, display-local view offsets, and cross-display window migration | Gen 8 M2 | ORIGINAL_REQUEST §R2 |
| 12 | Hyprland_AnimationStyles | Parameterized `AnimationStyle` (.popin, .slide, .slideFade, .fade, .gnomed) and `WindowAnimationGeometry` | Gen 8 M3 | ORIGINAL_REQUEST §R3 |
| 13 | Hyprland_ExitPhysics | Unmapping / dying window pipeline in `LiveWindowManager` stepping exit physics to completion | Gen 8 M3 | ORIGINAL_REQUEST §R3 |
| 14 | Hyprland_SpecialWorkspaces | `SpecialWorkspaceManager` supporting named scratchpads (`special:<name>`), floating level stacking, toggle transitions | Gen 8 M3 | ORIGINAL_REQUEST §R3 |
| 15 | Hyprland_WindowRulesV2 | Regex-backed `WindowRuleV2Engine` matching app and window metadata, applying static/dynamic property overrides | Gen 8 M3 | ORIGINAL_REQUEST §R3 |
| 16 | Hyprland_ConfigIntegration | TOML parser and serializer support in `OmniConfig.swift` for `[[rules.v2]]`, `windowrulev2 = [...]`, and `[niri]` | Gen 8 M3 | ORIGINAL_REQUEST §R3 |
| 17 | IPC_CLI_Subcommands | Extended JSON-RPC socket protocol and `omniblackd msg` CLI subcommands | Gen 8 M4 | ORIGINAL_REQUEST §R4 |
| 18 | IPC_SplitRatio | Dynamic split ratio adjustments plumbed from `DwindleTree.adjustSplitRatio` to `LiveWindowManager` and IPC | Gen 8 M4 | ORIGINAL_REQUEST §R4 |
| 19 | Comprehensive_Verification_Gen8 | Swift 6 strict concurrency build, 850 unit/integration tests passing (100%), `omniblackd --probe-primitives` validation | Gen 8 M5 | ORIGINAL_REQUEST §Acceptance Criteria |
| 20 | MIG_Subsystem_Catalog | Complete extraction of all 7 MIG subsystems (860 routines: 29000-29041, 30000-30647, 32000-32073, 33000-33028, 34000-34009, 35000-35004, 96500-96551) with routine IDs, argument/reply payload structures | Gen 12 M1 | ORIGINAL_REQUEST §R1 |
| 21 | Mach_Bootstrap_Ports | Documented 10 launchd bootstrap endpoints and registration call chains in SkyLight (`com.apple.windowserver`, `com.apple.windowserver.active`, etc.) | Gen 12 M1 | ORIGINAL_REQUEST §R1 |
| 22 | SkyLight_Transaction_Pipeline | Wire serialization, opcode dispatch (0x01–0x0C, 0x1C–0x2C), VBlank sync, atomicity, LEB128 encoding | Gen 12 M1 | ORIGINAL_REQUEST §R2 |
| 23 | Window_Transform_Math | Screen-to-Surface math, absolute semantics ($T \times S$), resting transform invariant $T(-fx, -fy) \neq \mathbf{I}$ | Gen 12 M1 | ORIGINAL_REQUEST §R2 |
| 24 | Universal_Owner_Pipelines | Dual barrier checks, `com.apple.private.skylight.universal-owner`, bit 25 `0x02000000`, delegation via MIG 30002 | Gen 12 M1 | ORIGINAL_REQUEST §R2 |
| 25 | Actionable_Catalogs | Publication-grade JSON and Markdown catalogs detailing all 860 routines, symbols, offsets | Gen 12 M1 | ORIGINAL_REQUEST §R3 |
| 26 | Clean_C_Swift_Headers | Compilable C and Swift 6 interface headers adhering to Restricted > Private > Public hierarchy (`OmniBridge_MachMIG.h`, `OmniBridge_SkyLightTransactions.h`) | Gen 12 M1 | ORIGINAL_REQUEST §R3 |
| 27 | Runtime_Probing_Toolchain | Executable DTrace, non-stopping LLDB python harnesses, and Mach interposer executing live against WindowServer | Gen 12 M1 | ORIGINAL_REQUEST §R4 |
| 28 | Live_Execution_Verification | Empirical execution of runtime probe against live WindowServer recording events safely without watchdog crashes | Gen 12 M1 | ORIGINAL_REQUEST §R4 |
| 29 | Comprehensive_Verification_Gen12 | Swift 6 strict concurrency (`swift build`), `clang -fsyntax-only`, 100% test pass (`swift test`), Forensic Audit | Gen 12 M1 | ORIGINAL_REQUEST §Acceptance Criteria |
| 30 | macOS27_2_Transaction_Opcodes | `SLSTransactionSetWindowTrustedForObscuring` (0x8C), `SLSTransactionSetWindowTouchCornerResizeRegion` (0x8E, `kPkgCornerTouchResizeRegion`), `SLSTransactionSetWindowTransform3D` | Gen 13 M1 | macOS 27.2 RE §SkyLight |
| 31 | ZeroPublicAPI_CleansedCopies | Elimination of public `CGWindowListCopyWindowInfo` via `_SLSWindowDescriptionDictionaryCreateCleansedCopy` and `_SLSWindowDescriptionArrayCreateCleansedCopy` | Gen 13 M1 | macOS 27.2 RE §ZeroAXPolicy |
| 32 | Modern_SystemGestureContext | Replacement of deprecated `TimeScheduler` with `WindowManager.SystemGestureContext` and `SystemGesturePreferencesController` with configurable touch hotzone paddings | Gen 13 M1 | macOS 27.2 RE §WindowManager |
| 34 | Test_Baseline_Remediation | Fix Task MainActor deferral in exit physics, eliminate synthetic WID 103 collisions | Gen 15 M0 | ORIGINAL_REQUEST §Baseline |
| 35 | Push_Event_Stream_IPC | Asynchronous push stream over `socket2` with initial full snapshot and delta events | Gen 15 M1 | ORIGINAL_REQUEST §R1 |
| 36 | Window_Specific_Raise | Chaining `_SLPSSetFrontProcessWithOptions` with `SLPSPostEventRecordTo` for targeted window activation | Gen 15 M2 | ORIGINAL_REQUEST §R2 |
| 37 | Symbolic_Hotkey_Tiling_Disarm | Disarming conflicting Mission Control hotkeys via `SLSSetSymbolicHotKeyEnabled` and native tiling via `com.apple.WindowManager` | Gen 15 M2 | ORIGINAL_REQUEST §R3 |
| 38 | Event_Tap_Chord_Engine | Mask expansion to `0x1C00`, symmetric keyUp suppression, repeat/release triggers, modifier tracking, chords/submaps | Gen 15 M3 | ORIGINAL_REQUEST §R4 |
| 39 | Multi_Monitor_Arrangement | Persistent display identity (`UUID + EDID`), arrangement via `SLSBeginDisplayConfiguration` pipeline | Gen 15 M4 | ORIGINAL_REQUEST §R5 |
| 40 | Hardware_Window_Snapshot | Private hardware capture via `SLSCaptureWindowsContentsToRectWithOptions` to `IOSurfaceRef`, ghost exit animations | Gen 15 M5 | ORIGINAL_REQUEST §R6 |
| 41 | Exclusive_Struts_Layer_Shell | Dynamic `SLSGetDisplayMenubarHeight`, 4-edge struts, publishing reserved area via `SLSSetDockRectWithReason` | Gen 15 M4 | ORIGINAL_REQUEST §R7 |
| 42 | Server_Side_FFM_Pointer_Warp | Server-side mouse focus (`SLSSetMouseFocusWindow`, `SLSTakeMouseFocusTracking`) and `SLSWarpCursorPosition` | Gen 15 M3 | ORIGINAL_REQUEST §R8 |
| 43 | Power_Idle_Session_Management | Session lock delegation (`SACLockScreenImmediate:`), idle tracking (`SLSSecondsSinceLastInputEvent`), DPMS, sleep | Gen 15 M6 | ORIGINAL_REQUEST §R9 |
| 44 | Effect_Parity_Server_Shading | Atomic corner radius (`0x69`), content blur (`0x86`), brightness (`0x04`), overlay rim fallback | Gen 15 M5 | ORIGINAL_REQUEST §R10 |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| Gen 8 M1–M5 | Foundation & Features | Features 1–19 (Restricted SPI, Niri Ribbon, Hyprland Animations, CLI/IPC, Verification) | none | DONE |
| Gen 12 M0–M3 | MIG IPC & Probes | Features 20–29: Catalogs, C/Swift headers, docs, runtime probes | Gen 8 M5 | DONE |
| Gen 13 M1 | macOS 27.2 RE & API Modernization | Features 30–33: SkyLight opcodes 0x8C/0x8E, Cleansed Copies, SystemGestureContext, PAC hardening | Gen 12 M3 | DONE |
| Gen 14 M1 | Animation Pipeline & Compositor | `.relativeToFrame` transform semantics, zero snap-and-reverse, DisplayLink concurrency | Gen 13 M1 | DONE |
| Gen 15 M0 | Survey & Test Baseline Remediation | Features 34: 3 parallel survey explorers, exit physics fix, test baseline green | Gen 14 M1 | DONE |
| Gen 15 M1 | IPC Stream, Window Raise & Hotkey Disarm | Features 35, 36, 37 (R1, R2, R3): socket2 push stream, window raise, symbolic disarm | Gen 15 M0 | DONE |
| Gen 15 M2 | Event Tap, Chords, FFM & Pointer Warp | Features 38, 42 (R4, R8): tap mask 0x1C00, symmetric keyUp, chords, warp cursor, server FFM | Gen 15 M1 | DONE |
| Gen 15 M3 | Multi-Monitor, Struts & Layer Shell | Features 39, 41 (R5, R7): composite identity, display config, dynamic menubar, dock rect | Gen 15 M2 | DONE |
| Gen 15 M4 | HW Snapshot, Ghosting, Shading & Session | Features 40, 43, 44 (R6, R9, R10): IOSurface capture, ghosting, blur/radius, lock/idle/power | Gen 15 M3 | DONE |
| Gen 15 M5 | System Integration, Adversarial Verification & Forensic Audit | Verification across all 11 requirements, Swift 6 0 warnings, 100% tests pass, Forensic Audit | Gen 15 M4 | IN_PROGRESS |

## Interface Contracts

### Mach MIG Subsystem Interface (`OmniBridge_MachMIG.h`)
- Compilable Mach message structs for LP64 / arm64e:
  - `CGXNewConnectionRequest` / `CGXNewConnectionReply` (MIG 32000)
  - `CGXSetUniversalOwnerRequest` (MIG 30001)
  - `CGXSetOtherUniversalConnectionRequest` (MIG 30002)
  - `CGXMoveWindowRequest` (MIG 30006)
  - `CGXOrderWindowRequest` (MIG 30010)
  - `CGXSetWindowLevelRequest` (MIG 30012)
  - `CGXSetWindowTransformRequest` (MIG 30033)
  - `CGXTransactionCommitAsyncRequest` (MIG 30429)
  - `CGXSpaceCreateRequest` / `CGXSpaceCreateReply` (MIG 30328)
  - `CGXMoveWindowsToSpaceRequest` (MIG 30374)
  - `CGXRegisterSystemGesturesRequest` (MIG 30645)
  - `DockBounceAppTileRequest`, `DockMinimizeWindowRequest`, `DockRestoreWindowRequest`, `DockGetRectAndOrientationReply` (MIG 96500–96551)
- Subsystem base IDs and complete routine constants:
  - `CGX_RENDEZVOUS_BASE_ID` (29000, 42 routines)
  - `CGX_SERVICES_BASE_ID` (30000, 648 routines)
  - `CGX_WINDOWSERVER_BASE_ID` (32000, 74 routines)
  - `CGX_SERVICES_RELOCATED_BASE_ID` (33000, 29 routines)
  - `CGX_SERVER_RELOCATED_BASE_ID` (34000, 10 routines)
  - `CGX_HMD_BASE_ID` (35000, 5 routines)
  - `DOCK_MIG_BASE_ID` (96500, 52 routines)

### SkyLight Transactions Interface (`OmniBridge_SkyLightTransactions.h`)
- Binary opcodes:
  - `kSLSTransactionOpcodeSetWindowTransform` (0x01)
  - `kSLSTransactionOpcodeSetWindowAlpha` (0x02)
  - `kSLSTransactionOpcodeOrderWindow` (0x03)
  - `kSLSTransactionOpcodeSetWindowLockedBounds` (0x04)
  - `kSLSTransactionOpcodeClearWindowLockedBounds` (0x05)
  - `kSLSTransactionOpcodeSetWindowShape` (0x06)
  - `kSLSTransactionOpcodeSetWindowSystemAlpha` (0x08)
  - `kSLSTransactionOpcodeSetWindowSystemLevel` (0x0A)
  - `kSLSTransactionOpcodeMoveWindowWithGroup` (0x0C)
  - `kSLSTransactionOpcodeOrderWindowGroup` (0x0E)
  - `kSLSTransactionOpcodeMoveWindowsToManagedSpace` (0x12)
  - `kSLSTransactionOpcodeSetSpaceTransform` (0x1C)
  - `kSLSTransactionOpcodeSetSpaceShape` (0x1D)
  - `kSLSTransactionOpcodeSetSpaceOrderingWeight` (0x1E)
  - `kSLSTransactionOpcodeSetSpaceAbsoluteLevel` (0x1F)
  - `kSLSTransactionOpcodeSetSpaceAlpha` (0x20)
  - `kSLSTransactionOpcodeWillSwitchSpaces` (0x23)
  - `kSLSTransactionOpcodeSetManagedDisplayCurrentSpace` (0x2A)
  - `kSLSTransactionOpcodeSetManagedDisplayIsAnimating` (0x2B)
  - `kSLSTransactionOpcodeSetSpaceReveal` (0x2C)
  - `kSLSTransactionOpcodeSetWindowTrustedForObscuring` (0x8C)
  - `kSLSTransactionOpcodeSetWindowTouchCornerResizeRegion` (0x8E)
- Core function declarations with correct pointer ABIs:
  - `SLSTransactionCreate(int32_t cid) -> CFTypeRef`
  - `SLSTransactionCommit(CFTypeRef transaction, int32_t synchronous) -> CGError`
  - `SLSTransactionCommitUsingMethod(CFTypeRef transaction, uint32_t method) -> CGError`
  - `SLSTransactionSetWindowTransform(CFTypeRef txn, uint32_t wid, uint32_t flags, int32_t reserved, const CGAffineTransform *transform) -> CGError`
  - `SLSTransactionSetWindowTransform3D(CFTypeRef txn, uint32_t wid, const CATransform3D *transform3D) -> void`
  - `SLSTransactionSetWindowLockedBounds(CFTypeRef txn, uint32_t wid, CGRect bounds) -> CGError`
  - `SLSTransactionClearWindowLockedBounds(CFTypeRef txn, uint32_t wid) -> CGError`
  - `SLSTransactionOrderWindow(CFTypeRef txn, uint32_t wid, int32_t mode, uint32_t relWid) -> CGError`
  - `SLSTransactionSetWindowAlpha(CFTypeRef txn, uint32_t wid, float alpha) -> CGError`
  - `SLSTransactionSetWindowSystemAlpha(CFTypeRef txn, uint32_t wid, float alpha) -> CGError`
  - `SLSTransactionSetWindowSystemLevel(CFTypeRef txn, uint32_t wid, int32_t level) -> CGError`
  - `SLSTransactionMoveWindowWithGroup(CFTypeRef txn, uint32_t wid, CGPoint delta) -> CGError`
  - `SLSTransactionMoveWindowsToManagedSpace(CFTypeRef txn, CFArrayRef windowIDs, uint64_t spaceID) -> void`
  - `SLSTransactionSetWindowTrustedForObscuring(CFTypeRef txn, uint32_t wid, bool isTrusted) -> void`
  - `SLSTransactionSetWindowTouchCornerResizeRegion(CFTypeRef txn, uint32_t wid, CFTypeRef region) -> void`

### Runtime Probes (`scripts/probes/`)
- `scripts/probes/trace_mach_ipc.d`: Non-blocking DTrace script for live Mach IPC trapping.
- `scripts/probes/trace_transactions.d`: DTrace script for measuring `SLSTransactionCommit` latency.
- `scripts/probes/ws_probe.py`: Non-stopping LLDB Python script with auto-continue breakpoints.
- `scripts/probes/lldb_dump_mig.py`: Standalone LLDB target parser extracting MIG tables offline.
- `scripts/probes/mach_interposer.c` & `libmach_interposer.dylib`: Dynamic library interposing `mach_msg`.

## Code Layout
- `Sources/OmniBridge/include/OmniBridge.h`: Umbrella header integrating all OmniBridge components.
- `Sources/OmniBridge/include/OmniBridge_MachMIG.h`: Mach message structs, subsystem descriptors, routine IDs.
- `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`: `SLSTransaction` wire protocol, opcodes, matrix structs.
- `Sources/OmniBridge/OmniBridge.c`: Private SkyLight symbol bindings, CGS/SLS calls, `MultitouchSupport` touch callbacks, Mach MIG demuxers.
- `Sources/OmniCore/`: Swift 6 core window management, Niri layout, Hyprland physics, animation curves, window rules v2, IPC socket server.
- `Sources/omniblackd/`: Daemon entrypoint, compositor loop, live window tracking, probe primitives.
- `scripts/probes/`: Dynamic introspection and runtime probing toolchain.
- `docs/01_windowserver/`: WindowServer, SkyLight transaction architecture, Universal Owner security model.
- `docs/02_mach_ipc/`: Complete Mach MIG dispatch maps, subsystem catalogs (Markdown & JSON).
- `Tests/`: Unit, integration, and stress test suites under Swift 6 strict concurrency.

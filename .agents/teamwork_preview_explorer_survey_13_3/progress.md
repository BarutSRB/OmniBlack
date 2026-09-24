# Progress Log — explorer_survey_13_3

## 2026-09-22T19:25:30Z
- Initialized workspace, DISPATCH.md, BRIEFING.md, and progress.md.
- Read ORIGINAL_REQUEST.md (## 2026-09-22T19:21:56Z) and AGENTS.md.
- Beginning Phase 1: Codebase examination of `WindowTransaction.swift:137-146`, `docs/02_mach_ipc/mach_mig_dispatch_map.md`, `Sources/OmniBridge/include/OmniBridge_MachMIG.h`, and `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`.
- Last visited: 2026-09-22T19:25:30Z

## 2026-09-22T19:32:00Z
- Completed exhaustive reverse-engineering of SkyLight exports (2,922 exported symbols cataloged from dyld shared cache).
- Disassembled and analyzed `SLSPostNotificationToConnection` (MIG 30123 `_XPostNotificationToConnection`) and `SLSTransactionPostNotificationToConnection`.
- Deployed dynamic DYLD interposer (`libcgs_tracer.dylib`) on AppKit runtime: verified that AppKit registers for 26 CGS notification types, but NEVER registers for 806 (`WindowMoved`) or 807 (`WindowResized`).
- Analyzed `NSEvent.h` and confirmed `NSEventTypeAppKitDefined = 13` has only `windowMoved = 4` and NO `windowResized` subtype.
- Discovered and verified window ownership resolution: `SLSGetWindowOwner` returns target connection ID (CID), and `SLSConnectionGetPID` resolves target PID.
- Empirically benchmarked `SLSPostNotificationToConnection(807)` against live targets:
  - Chrome (PID 24881, WID 1085, CID 1068723): Latency 114 ticks, bounds unchanged.
  - Safari (PID 24825, WID 1108, CID 915555): Latency 236 ticks, bounds unchanged.
  - Calendar (PID 25044, WID 1137, CID 968731): Latency 204 ticks, bounds unchanged.
  - Commander One (PID 9068, WID 906, CID 703619): Latency 124 ticks, bounds unchanged.
- Validated that `SLSSetWindowShape` and `SLSTransactionSetWindowLockedBounds` only modify compositor-side clipping/positioning in WindowServer scene graph, leaving client backing stores (`IOSurface`/`CAMetalLayer`) unallocated and view hierarchies un-reflowed.
- Preparing comprehensive `survey.md` and `handoff.md`.
- Last visited: 2026-09-22T19:32:00Z

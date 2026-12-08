## 2026-09-26T06:25:00Z

Task Assignment:
Worker 2: Clean-Room C Headers & MIG Defs Specialist.
Working directory: /Users/barut/OmniBlack/.agents/teamwork/worker_headers_mig
Project root: /Users/barut/OmniBlack

Deliver modular, compilable clean-room C headers and MIG .defs for all reverse-engineered interfaces:
1. Create clean-room MIG .defs in MIG/:
   - CGXRendezvous.defs (subsystem 29000 - connection registration, session lock window 29011, session switch 29007, event signature verification 29038)
   - CGXServices.defs (subsystem 30000 - core server routines: 30000 keepalive, 30001 universal owner, 30002 other universal owner, 30003 loginwindow, 30006 move window, 30010 order window, 30012 window level, 30014 find window, 30033 window transform, 30088 mouse focus window, 30124 warp cursor, 30224 warp cursor position, 30310/30429/30430 transaction commits, 30328 space create, 30374 move windows to space, 30645 system gestures)
   - CGXWindowServer.defs (subsystem 32000 - connection handshake 32000, configuration data 32008, symbolic hotkeys 32014, backing store override resolution 32065)
   - ServicesRelocated.defs (subsystem 33000 - display configuration complete 33009, refresh timing 33023)
   - ServerRelocated.defs (subsystem 34000)
   - DDXCGXHMD.defs (subsystem 35000)
2. Expand and refine C interface headers in Sources/OmniBridge/include/:
   - OmniBridge_MachMIG.h: Complete request/reply structs for all core WindowServer routines with exact ARM64e LP64 memory alignment (#pragma pack(push, 4) / #pragma pack(push, 8)).
   - OmniBridge_SkyLightTransactions.h: Wire protocol opcodes (0x01–0x0C, 0x1C–0x2C, 0x69, 0x0D, 0x86, 0x8C, 0x8E), C declarations with correct pointer ABIs.
   - OmniBridge_SurfaceCompositor.h: CARenderServer SPIs, CAContext, IOSurface handoff declarations, surface lifecycle prototypes (_SLSAddSurface, _SLSBindSurface, _SLSOrderSurface, _SLSSetSurfaceBounds, _SLSFlushSurfaceWithOptions, _slglsTexImageIOSurface2D).
   - OmniBridge_InputDisplay.h: Focus tracking (SLSSetMouseFocusWindow), pointer warping (SLSWarpCursorPosition), CGSScoreboard declarations, display mode enumeration, display transaction prototypes.
   - OmniBridge.h: Clean umbrella header.
   - Dynamic symbol bindings in Sources/OmniBridge/OmniBridge.c.
3. Validation: Verify that all C headers compile cleanly under clang -fsyntax-only with zero errors and zero warnings, and swift build passes.

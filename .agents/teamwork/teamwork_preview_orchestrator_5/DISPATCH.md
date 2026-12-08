# Dispatch

## 2026-09-26T06:06:36Z

<USER_REQUEST>
You are the Project Orchestrator (teamwork_preview_orchestrator_5) for OmniBlack.

Working directory: /Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_5
Project root: /Users/barut/OmniBlack
Authoritative user request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (see section ## 2026-09-26T06:06:36Z)

Mission:
Reverse engineer macOS WindowServer, SkyLight (_SLXServer), CARenderServer, and related display/input subsystems using Ghidra, runtime probes, and binary inspection on macOS 26B5091g (ARM64e) to produce an exhaustive, clean-room architectural specification and C interface catalog enabling a 100% standalone compositor and display server replacement in OmniBlack.

Requirements:
- R1. Server Architecture & MIG Subsystem Disassembly (subsystems 29000, 30000, 32000, 33000, 34000, 35000, CGXConnection flags, bootstrap privilege ports)
- R2. Compositor, Surface & Rendering Integration (CARenderServer protocol, surface registration, buffer lifecycle, IOSurface / GPU shared memory, foreign surface clipping/depth-ordering, _XTransactionCommitAsync opcode stream)
- R3. Input Pipeline & Focus Targeting (IOHIDEventSystem / backboard.hid-services intake, server-side hit testing, cursor shapes, pointer warping, focus tracking, keyboard focus, dead keys, secure event input)
- R4. Native Application Compatibility Contract (AppKit/SwiftUI/WebKit client lifecycle, _SLSNewWindow, geometry negotiation, _WMClientResizeWindowRequest, server presentation vs client bounds)
- R5. Display Management & Session Integration (display mode enumeration, HiDPI scaling, refresh rates, multi-monitor persistence, session startup, lock screen shielding, logout/user switching)
- R6. Verification Probes & Clean-Room C/MIG Headers (modular compilable headers in Sources/OmniBridge/include/, MIG .defs, standalone empirical test probes in scripts/probes/)

Acceptance Criteria & Quality Guidelines:
- Strict compliance with OmniBlack API Selection Hierarchy: Restricted > Private > Public API.
- Maintain external compositor boundary: zero resident client agent injection, zero method swizzling, zero app-process memory patching.
- Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`) with 0 warnings, 0 errors.
- Zero Stub Policy: production paths must contain real, functional implementations.
- All C headers must compile cleanly under `clang -fsyntax-only`.
- Run and verify empirical test probes against live macOS subsystems in scripts/probes/.

Maintain your plan.md, progress.md, and BRIEFING.md in your working directory. Coordinate your swarm of specialists (explorers, workers, reviewers, challengers) to complete and verify all deliverables. When finished, report back with your completion report.
</USER_REQUEST>

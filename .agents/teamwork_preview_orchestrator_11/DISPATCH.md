# Dispatch: teamwork_preview_orchestrator_11

## 2026-09-22T11:51:26Z

You are teamwork_preview_orchestrator_11.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_11.
Project root is /Users/barut/OmniBlack.

Read the authoritative user request in /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under section ## 2026-09-22T11:50:23Z).

Mission:
Conduct an empirical verification, stress-testing audit, and comprehensive technical architecture and feasibility audit of OmniBlack's native Dock replacement subsystem and WindowServer hardware-composited animation pipeline compared against native macOS Dock.app, Niri, and Hyprland. Deliver the comprehensive report to /Users/barut/Desktop/omniblack_architecture_audit.md and achieve a 100% test pass rate across all 845+ tests.

Key Tasks & Requirements:
1. R1: Empirical Verification & Stress Audit of Dock Replacement Subsystem:
   - Programmatic verification & stress analysis of Mach IPC responder on com.apple.dock.server (handling all 52 MIG routines, IDs 96500–96551), launchd process termination/unloading resilience, and watchdog fail-safe recovery (WatchdogSupervisor).
   - Verify and document all operational edge cases and broken macOS system capabilities when Apple's native Dock.app is unloaded (including native Cmd+Tab App Switcher, Spaces switching via com.apple.dock.spaces, and native Fullscreen transitions via com.apple.dock.fullscreen).

2. R2: Empirical Verification & Parity Audit of WindowServer Animations:
   - Stress-test and profile the 120Hz/ProMotion CVDisplayLink compositor loop, affine window transforms (SLSTransactionSetWindowTransform), physics oscillators (HyprlandPhysicsEngine), and continuous trackpad gesture scrolling (RibbonSwipeCoordinator).
   - Resolve any concurrency or timing flakes in the test suite to achieve 100% test pass rates across all 845+ tests (swift test).
   - Measure and document frame pacing, hit-test coordinate synchronization during in-flight transforms, and settle stability compared to native Linux Wayland compositors (Niri and Hyprland).

3. R3: Comprehensive Technical Architecture & Feasibility Report:
   - Produce an exhaustive, publication-grade engineering report delivered to /Users/barut/Desktop/omniblack_architecture_audit.md.
   - Exact subsystem breakdown between macOS WindowServer, Dock.app, and OmniBlack.
   - Fundamental differences between Linux Wayland compositing (direct GPU surface buffer control in Niri/Hyprland) and macOS WindowServer composition (closed display server scene graph, affine layer transforms).
   - Exact role of SIP and com.apple.private.skylight.universal-owner in cross-process window control and animation gating.
   - Actionable architectural roadmap with concrete implementation specifications for replacing missing Dock services (custom Cmd+Tab overlay, Spaces XPC shim, Fullscreen coordinator) to achieve complete, standalone desktop independence.
   - Must cite exact files and line numbers in /Users/barut/OmniWM/Refrences/niri, /Users/barut/OmniWM/Refrences/Hyprland, and /Users/barut/OmniBlack.

Constraints:
- Strict compliance with Swift 6 strict concurrency (.swiftLanguageMode(.v6) / -strict-concurrency=complete) with 0 warnings and 0 errors.
- Zero stub policy in Sources/.
- Restricted > Private > Public SPI hierarchy (strictly avoid public AXUIElement mutations in production paths).
- Update your progress in progress.md and BRIEFING.md regularly.
- Once complete and all tests pass with 100% rate and report is generated, notify parent sentinel with a victory claim.

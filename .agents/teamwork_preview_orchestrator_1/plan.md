# OmniBlack Codebase Verification & Audit Plan

## Objective
Execute an exhaustive, source-code-grounded audit of the OmniBlack codebase against the architectural milestones and tasks in `PLAN.md` (Phases 0 through 5), verify build and test results programmatically, catalogue all stubs, empty functions, dummy returns, incomplete MIG routines, and mocked logic, and produce an authoritative verification matrix with exact file paths and line numbers.

## Work Tracks
1. **Track A: Build Status & Test Execution Verification**
   - Execute `swift build` (debug and release `-c release`).
   - Execute `swift test` across all suites (record total test count, suites, execution time, pass/fail status).
   - Verify compiler flags (`-O`, `-whole-module-optimization`, Swift 6 concurrency flags).
   - Check script execution capabilities (`scripts/build_and_sign.sh`, `scripts/dock_unload.sh`, `scripts/install.sh`).

2. **Track B: Groundwork, Scaffolding & Mach IPC / Universal Ownership (Phase 0 & Phase 1)**
   - Audit Phase 0 tasks: directory structure, documentation files in `docs/01_windowserver/`, `docs/02_mach_ipc/`, `docs/03_mission_control/`, `docs/04_hardware_borders/`, `analysis/` Ghidra scripts, `Package.swift` targets and dependency configuration.
   - Audit Phase 1 tasks: `bootstrap_check_in` implementation for `com.apple.dock.server`, Mach dummy demuxer (`OmniBridge_DockMachDemux`), MIG routines 96500-96551 handling, specific handlers for 96501, 96507/96508, 96509, 96519, 96547/96548, watchdog process (`omniblack-watchdog`), dock unload/restore scripts.

3. **Track C: Atomic GPU Compositor & Tiling Layout Engine (Phase 2)**
   - Audit Phase 2 tasks: `DwindleTree`, `BinarySpacePartitionTree` (BSP), split ratios, Fibonacci spiral solver, spatial directional navigation (`moveInDirection`), floating window exclusions.
   - Atomic compositor batching: `applyLayout`, `WindowTransactionContext.setLockedBounds`, `HyprlandPhysicsEngine`, SkyLight private symbol bindings and transactions.

4. **Track D: Physical Dynamics, Gestures & Hardware UI Shell (Phase 3 & Phase 4)**
   - Audit Phase 3 tasks: Multi-touch raw trackpad event ingestion (`MultitouchSupport.framework`), 3/4-finger swipe gestures, C0/C1 velocity continuity handoff, Mission Control curves and damping ($\zeta = 1.0$), Spaces Bar dual-rate spring settling, 120Hz / VBlank animation loop using `CVDisplayLink` and `SLSTransaction`.
   - Audit Phase 4 tasks: `CALayer.rimColor` native borders, `HardwareBorderWindow`, `HardwareBorderManager`, `CGSAddWindowToWindowMovementGroup`, status bar window (`StatusBarWindow`) at `kCGStatusWindowLevel`, multi-display desktop wallpaper window (`DesktopShellWindow`, `DesktopShellManager`) at `kCGDesktopWindowLevel`.

5. **Track E: Forensic Integrity & Production Hardening (Phase 5, Stubs & Fakes Across Codebase)**
   - Audit Phase 5 tasks: Integration tests (`Phase5IntegrationTests.swift`), Mach IPC stress tests, watchdog supervisor recovery, codesigning scripts, installer script, Swift 6 strict concurrency compliance.
   - Codebase-wide forensic search: detect empty functions, hardcoded dummy returns (e.g. `return 0`, `return CGRectZero`, simulated success without action), incomplete MIG routines, missing private symbol bindings, unloaded dylibs, mocked or simulated logic in production targets.

6. **Track F: Synthesis, Matrix Generation & Reporting**
   - Consolidate evidence from all tracks into a comprehensive verification matrix and report.
   - Compare claimed status in `PLAN.md` vs reality.
   - Write final report and deliver results to Sentinel / user.

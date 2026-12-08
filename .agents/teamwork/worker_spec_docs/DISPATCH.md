# Dispatch Log

## 2026-09-26T06:25:22Z

You are Worker 1: Architecture & Specification Documentation Specialist.
Working directory: /Users/barut/OmniBlack/.agents/teamwork/worker_spec_docs
Project root: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (specifically section ## 2026-09-26T06:06:36Z).

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Context & Inputs:
- Review survey reports:
  - /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig/survey_report.md
  - /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_compositor_native/survey_report.md
  - /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_input_display/spec_report.md
  - /Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_5/SYNTHESIS.md
- File Ownership: You exclusively own `docs/` and `/Users/barut/OmniBlack/PROJECT.md`. Do NOT touch `Sources/OmniBridge/` or `scripts/probes/`.

Objective:
Produce an exhaustive, publication-grade clean-room architectural specification across all 11 core compositor responsibilities enabling a 100% standalone compositor and display server replacement in OmniBlack:
1. Decompile and document the 11 core compositor responsibilities in clean, modular markdown documents in `docs/`:
   - 1. Window authority (`docs/01_windowserver/` - privilege dropping, sandbox, Universal Owner, audit token gating, `_XSetUniversalOwner`, `_XSetOtherUniversalConnection`, capability bits)
   - 2. Layout policy (`docs/01_windowserver/` / `docs/03_compositor_surfaces/` - absolute vs relative frames, Screen-to-Surface math, non-identity resting transform $T(-fx, -fy) \ne \mathbf{I}$, multi-monitor bounds)
   - 3. Scene graph (`docs/03_compositor_surfaces/` - `CAContext`, `CALayerHost`, remote layer tree, foreign surface clipping & depth-ordering across 18 window levels)
   - 4. Visibility & hit testing (`docs/04_input_pipeline/` - server-side spatial hit-testing `_XFindWindow`, window occlusion, `kCGWindowIsOnscreen`)
   - 5. Input routing (`docs/04_input_pipeline/` - `IOHIDEventSystem` / `backboard.hid-services` intake, event authentication MIG 29038, cursor shapes, pointer warping, Focus-Follows-Mouse via `SLSSetMouseFocusWindow` with mouse-focus-thief, dead keys, secure event input)
   - 6. Native compatibility (`docs/06_native_compatibility/` - AppKit/SwiftUI/WebKit client lifecycle, `_SLSNewWindow`, `_SLSReleaseWindow`, geometry negotiation via `_WMClientResizeWindowRequest`, clamping via `-[NSWindow _confirmSize:force:]` `force = false` at unslid `0x1872C56E8`/`0x1872C57E0`, dual client-side cache bypass)
   - 7. Surface rendering (`docs/03_compositor_surfaces/` - `CARenderServer`, surface registration, buffer lifecycle, `IOSurface` unified memory zero-copy GPU handoff, Metal texture binding `_slglsTexImageIOSurface2D`)
   - 8. Frame scheduling (`docs/03_compositor_surfaces/` - `_XTransactionCommitAsync` MIG 30429 opcode stream handler, cross-process fencing `CAFenceHandle`, 120Hz/60Hz ProMotion VBlank timebase)
   - 9. Display management (`docs/07_display_session/` - display mode enumeration, HiDPI scaling, refresh rates, multi-monitor configuration persistence via `SLSCompleteDisplayConfiguration` keyed to composite identity)
   - 10. Desktop shell (`docs/05_windowmanager/` - menu bar reservation, status items, dock reservation via `SLSSetDockRectWithReason`, layer shell struts)
   - 11. Session lifecycle (`docs/07_display_session/` - `loginwindow` coordination, `SLSSessionIDSetScreenLockWindowID`, `SACLockScreenImmediate`, fast user switching, crash watchdog recovery)
2. Create `docs/08_standalone_compositor_spec.md`: The complete technical architecture for hosting native clients and replacing WindowServer entirely.
3. Create `docs/MASTER_REVERSE_ENGINEERING_INDEX.md`: Master index tying every single component directly to its corresponding Ghidra decompilation notes and live probe verification results.
4. Update `/Users/barut/OmniBlack/PROJECT.md` with the updated Feature Inventory, milestone statuses, and interface contracts.

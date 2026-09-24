## 2026-09-19T06:49:01Z
You are teamwork_preview_explorer_m1_gen6_3.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_3
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Also refer to the Phase 0 survey reports at:
/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_1/survey_report.md and /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_3/survey_report.md

OBJECTIVE:
Design the implementation for:
1. Sources/OmniBridge/include/OmniBridge.h and Sources/OmniBridge/OmniBridge.c:
   - Expose OmniBridge_CopyWindowCornerRadii(uint32_t wid, double radii[4]) using SLSWindowIteratorGetResolvedCornerRadii.
2. Sources/OmniCore/WindowServerEventObserver.swift:
   - Subscribe to SkyLight notifications 806 (moved), 807 (resized), 808 (ordered), and 1508 (focus/space).
   - Coalescing mailbox / event loop integration.
3. Tests & Existing Tests Audit:
   - Design BorderGeometryTests (clearance, surface expansion, pixel rounding, zero width).
   - Design WindowServerEventObserverTests (event dispatch, mailbox coalescing).
   - Audit and specify updates for Phase4Tests and SingleBorderConcurrencyAndLeakStressTests (adapting to windowFrame vs surfaceFrame and rimLayer).

SCOPE BOUNDARIES:
Read-only exploration and design. Do NOT modify source files. Write ONLY to your working directory.

OUTPUT REQUIREMENTS:
Write your full specification to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_3/spec.md and summary to handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e.

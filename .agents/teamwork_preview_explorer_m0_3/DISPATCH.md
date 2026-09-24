## 2026-09-19T06:33:26Z

You are teamwork_preview_explorer_m0_3.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_3
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Also refer to the Gen6 survey report at:
/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_3/survey_report.md

OBJECTIVE:
Design the complete test suite specification for Tests/OmniCoreTests/WindowVisualTransformTests.swift.
- Test absolute semantics coordinate mapping.
- Test resting translation: assert restingTransform for physical rect (500, 300, 800, 600) yields tx = -500.0, ty = -300.0 (in absolute semantics).
- Test scale concatenation: Translation * Scale.
- Test degenerate rect safety: zero width, negative height, NaN/infinite values clamping to safe positive minimum.
- Ensure tests use Swift Testing or XCTest cleanly with Swift 6 strict concurrency checks.

SCOPE BOUNDARIES:
Read-only exploration and design. Do NOT modify source files. Write ONLY to your working directory.

OUTPUT REQUIREMENTS:
Write your full test specification to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_3/spec.md and provide a summary in handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e.

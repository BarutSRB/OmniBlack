## 2026-09-19T06:27:12Z
You are teamwork_preview_explorer_survey_gen6_3.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_3
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z) and /Users/barut/OmniBlack/AGENTS.md.

OBJECTIVE:
Survey configuration, IPC, hot reload, CLI arguments, and test architecture (R3 & Acceptance Criteria).

INVESTIGATION DETAILS:
1. Inspect Sources/OmniCore/OmniConfig.swift: how to extend with AnimationConfig ([animations], [animations.beziers], [animations.springs]) and update BorderConfig with order and follow_window_radius.
2. Inspect Sources/omniblackd/main.swift: CLI flags parsing (--probe-primitives [--target <wid>], --no-animations, --check-env), hot reload wiring for curves, motion policy, border order/fade, and window inset.
3. Inspect IPC socket server in Sources/OmniCore/: get_state reporting animation state, set_animations command, and CLI msg subcommand integration.
4. Inspect Tests/ directory: review all existing test suites in Tests/OmniCoreTests/ and assess needed updates to Phase4Tests, SingleBorderConcurrencyAndLeakStressTests, HardwareDownscaleAdversarialTests, OmniConfigTests, LiveTilingAndCompositorStressTests.
5. Plan new test suites: BorderGeometryTests, WindowVisualTransformTests, DisplayLinkTimebaseTests, AnimationCurveTests, AnimatedLayoutCommitTests, WindowServerEventObserverTests.
6. Verify Swift 6 strict concurrency implications (.swiftLanguageMode(.v6) / -strict-concurrency=complete) across all planned modifications.

SCOPE BOUNDARIES:
Read-only exploration. Do NOT write or modify source code files. Write ONLY to your working directory.

OUTPUT REQUIREMENTS:
Write your full findings and implementation blueprint to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_3/survey_report.md and provide a structured handoff in handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e with a summary and reference to the report.

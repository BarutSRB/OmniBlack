## 2026-09-19T07:59:09Z
You are teamwork_preview_worker_m3.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z, requirement R3), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Carefully review the complete design specifications prepared by the 3 M3 Explorers:
- Explorer 1 (OmniConfig & Tests): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1/spec.md
- Explorer 2 (Hot-Reloading Wiring): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/spec.md
- Explorer 3 (IPC Animation Control & Query): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_3/spec.md

WRITE OWNERSHIP (Exclusively owned by you):
1. Sources/OmniCore/OmniConfig.swift
2. Sources/OmniCore/IPCSocketServer.swift
3. Sources/omniblackd/main.swift
4. Tests/OmniCoreTests/OmniConfigTests.swift
5. Tests/OmniCoreTests/IPCSocketTests.swift (or new M3 IPC test files)

OBJECTIVE (Milestone M3: Configuration, IPC & Hot Reload):
1. Implement `AnimationConfig` and `BorderConfig` updates in Sources/OmniCore/OmniConfig.swift:
   - `AnimationConfig`: `enabled`, `beziers: [String: CubicBezierConfig]`, `springs: [String: SpringConfiguration]`, `window_open`, `window_close`, `window_move`, `workspaces`, `overview`, `resolveCurve(for:)`.
   - `BorderConfig`: `order: BorderOrder` (`.belowWindow` default, `.aboveWindow`), `follow_window_radius: Bool` (default true), `fade_duration: Double` (default 0.15).
   - TOML parsing: parse `[animations]`, `[animations.beziers]`, `[animations.springs]`, and new border keys with robust fallbacks and defensive clamping.
   - TOML serialization: `serializeToTOML()` outputting clean tables.
2. Implement Hot-Reloading Wiring in Sources/omniblackd/main.swift:
   - POSIX SIGHUP signal listener (`DispatchSourceSignal` on `.main` with `signal(SIGHUP, SIG_IGN)`).
   - Dynamic update on config reload:
     - `MotionPolicy.Settings`: update `configEnabled` from `reloaded.animations.enabled`.
     - Physics engine curves: update spring/bezier curves.
     - `HardwareBorderManager`: update `orderMode` (triggering atomic `SLSTransactionOrderWindow` reordering), `fadeDuration`, `rimWidth`, `focusedColor`/`unfocusedColor`, and `followWindowRadius`.
     - `DwindleSettings.windowInset`: recalculate `BorderGeometry.clearance(width: config.border.width, scale: scale)`, update engine, and re-solve layout via `applyLayoutToAllDisplays(animated: true)` without snapping.
3. Implement IPC Animation Control & Query in Sources/OmniCore/IPCSocketServer.swift & main.swift:
   - Extend `get_state` response with `animations_enabled`, `motion_policy_state`, `compositor`, `border`.
   - Add `set_animations` command handling: dynamically toggles `enabled` or updates curve mappings live.
   - Support CLI `omniblackd msg get_state` and `omniblackd msg set_animations ...`.
4. Implement Test Suites:
   - Comprehensive tests in `Tests/OmniCoreTests/OmniConfigTests.swift` covering all new animation/border configs, TOML parsing/serialization, and edge cases.
   - IPC tests in `Tests/OmniCoreTests/IPCSocketTests.swift` (or dedicated test suite) testing `get_state` animation schema and `set_animations` execution.

VERIFICATION REQUIRED:
- Run `swift build` and `swift build -c release` — verify 0 warnings under Swift 6 strict concurrency (.swiftLanguageMode(.v6)).
- Run `swift test --filter OmniConfigTests`
- Run `swift test --filter IPCSocketTests`
- Run full `swift test --no-parallel` — verify 100% pass across all existing and new test suites with zero regressions.
- Verify CLI `swift run omniblackd --check-env` and `swift run omniblackd --probe-primitives`.
- Document build & test outputs in your handoff report.

OUTPUT:
Write your implementation report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3/handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e.

# BRIEFING — 2026-09-19T07:57:30Z

## Mission
Design complete specification for extending `OmniConfig.swift` (Feature 20) and tests (Feature 23) covering AnimationConfig, BorderConfig updates, TOML parsing/serialization, and test cases.

## 🔒 My Identity
- Archetype: teamwork explorer
- Roles: explorer, investigator, synthesizer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1
- Original parent: 8653fecb-0ead-471b-a436-434589bc065e
- Milestone: M3 (Feature 20 & Feature 23)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement in production/test sources
- Write ONLY to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1
- Swift 6 strict concurrency compliance (`Sendable`, immutable value types)
- Zero stub policy in design specifications (exact code proposals, exact test definitions)

## Current Parent
- Conversation ID: 8653fecb-0ead-471b-a436-434589bc065e
- Updated: 2026-09-19T07:54:51Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniCore/OmniConfig.swift` (lines 1-1870)
  - `Tests/OmniCoreTests/OmniConfigTests.swift` (lines 1-652)
  - `Sources/OmniCore/AnimationCurve.swift` (lines 1-334)
  - `Sources/OmniCore/Models.swift` (WindowOrderMode)
  - `Sources/OmniCore/MotionPolicy.swift` (Settings, disabledReasons)
  - `Sources/OmniUI/HardwareBorderWindow.swift` (reorder, windowOrderMode)
  - `Sources/OmniUI/HardwareBorderManager.swift` (orderMode, rimWidth, cornerRadius)
  - `Sources/omniblackd/main.swift` (configWatcher, onConfigReloaded)
  - `Tests/OmniCoreTests/OmniConfigAdversarialTests.swift`
- **Key findings**:
  - `AnimationCurve.swift` already provides `CubicBezierConfig`, `SpringConfiguration`, and `AnimationCurve` presets (`hyprlandSnappy`, `hyprlandEasy`, `criticallyDamped`, `missionControl`, etc.).
  - `WindowOrderMode` in `Models.swift` has `.above` (1), `.below` (-1), and `.out` (0).
  - Existing `TOMLParser` seamlessly supports sub-tables (`[animations.beziers]`, `[animations.springs.<name>]`) and arrays (`[x1, y1, x2, y2]`).
  - Round-trip serialization idempotency requires preserving exact physical parameters `(stiffness, damping, mass)` alongside modal parameters.
  - Adding `animations: AnimationConfig` with default value preserves 100% source-compatibility.
- **Unexplored areas**: None for Feature 20 / 23 scope.

## Key Decisions Made
- Designed `BorderOrder` enum with cases `.belowWindow` and `.aboveWindow`, with mapping to `WindowOrderMode`.
- Extended `BorderConfig` with `order: BorderOrder`, `followWindowRadius: Bool`, and `fadeDuration: Double`.
- Created `AnimationConfig` with `enabled`, `beziers`, `springs`, `windowOpen`, `windowClose`, `windowMove`, `workspaces`, `overview`, and curve resolver methods.
- Designed 15 exhaustive test cases for `OmniConfigTests.swift`.
- Completed `spec.md`.

## Artifact Index
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1/DISPATCH.md — Dispatch log
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1/BRIEFING.md — Situational awareness
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1/progress.md — Progress and heartbeat
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1/spec.md — Complete technical specification
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1/handoff.md — 5-component handoff report

## 2026-09-22T04:05:53Z
You are teamwork_preview_worker_m3_gen9.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_gen9
Authoritative user request: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T03:40:31Z)
Authoritative feature roadmap: /Users/barut/OmniBlack/PROJECT.md
Priority reference documentation: /Users/barut/OmniBlack/docs/macosspacesrev/

Detailed architectural and specification reports prepared for you:
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_1/analysis.md & handoff.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_spec_miner_m3_gen9_1/analysis.md & handoff.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_2/analysis.md & handoff.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Your Mission:
Implement Milestone M3: Hyprland Dynamic Animations & Special Workspaces (Features 12, 13, 14, 15, 16).

Exclusive File Write Ownership:
- Sources/OmniCore/AnimationStyle.swift
- Sources/OmniCore/SpecialWorkspaceManager.swift
- Sources/OmniCore/WindowRuleV2.swift
- Sources/OmniCore/WindowRuleV2Engine.swift
- Sources/OmniCore/OmniConfig.swift (extend TOML parser/serializer for [niri], [[rules.v2]], and windowrulev2 = [...])
- Sources/OmniCore/LiveWindowManager.swift (plumb dyingWindows exit physics, special workspace integration, rule v2 evaluation)
- Tests/OmniCoreTests/AnimationStyleTests.swift
- Tests/OmniCoreTests/SpecialWorkspaceManagerTests.swift
- Tests/OmniCoreTests/WindowRuleV2Tests.swift
- Tests/OmniCoreTests/OmniConfigM3Tests.swift

Detailed Requirements:
1. Feature 12 (Hyprland_AnimationStyles):
   - `AnimationStyle`: Sendable, Equatable, Codable with cases `.popin(minPercent: Double)`, `.slide(direction: SlideDirection)`, `.slideFade(direction: SlideDirection)`, `.fade`, `.gnomed`.
   - `SlideDirection`: Sendable, Equatable, Codable with cases `.auto`, `.top`, `.bottom`, `.left`, `.right`.
   - `WindowAnimationGeometry`: `makeEntrance(...)` and `makeExit(...)` computing initial/target visual frames and alphas.
   - Closest monitor-edge detection: evaluates Manhattan distances from window center to the 4 edges of the display area.
2. Feature 13 (Hyprland_ExitPhysics):
   - In `LiveWindowManager`: implement unmapping exit physics pipeline (`dyingWindows: [WindowID: DyingWindowState]`).
   - When a window closes or unmaps, remove from tiling/ribbon tree immediately so remaining windows retile smoothly, but keep window in `dyingWindows`.
   - Step exit animation physics to completion (shrink/slide + fade out).
   - On settle, atomically order out via `SLSTransactionOrderWindow(..., .out)`, clear locked bounds, and purge from `dyingWindows`.
3. Feature 14 (Hyprland_SpecialWorkspaces):
   - `SpecialWorkspaceManager`: manage named scratchpads (`special:<name>`).
   - WindowServer level stacking at floating level (`kCGFloatingWindowLevel = 3`) via `SLSTransactionSetWindowSystemLevel`.
   - Slide/popin toggle transitions, backdrop dimming panel at level 2 (`styleMask = [.borderless, .nonactivatingPanel]`, `canBecomeKey = false`), display migration, and focus restoration to pre-toggle window.
   - Methods: `toggleSpecialWorkspace`, `moveToSpecialWorkspace`.
4. Feature 15 (Hyprland_WindowRulesV2):
   - `WindowRuleCriteria`: Sendable, Equatable, Codable matching `appID`, `appName`, `title`, `initialTitle`, `isFloating`, `isFullscreen`, `workspace`, `tag`.
   - `WindowRuleEffects`: Sendable, Equatable, Codable with properties: `floating`, `workspace`, `size`, `position`, `center`, `noInitialFocus`, `splitRatio`, `columnWidth`, `animationStyle`, `noAnim`, `opacity`, `inactiveOpacity`, `borderWidth`, `borderColor`, `noBorder`, `tag`, `ignore`.
   - `WindowRuleV2Engine`: thread-safe with pre-compiled regex cache, `addRule`, `setRules`, `parseRule(string:)`, `evaluate(...) -> WindowRuleEffects`. Plumb into `LiveWindowManager` for window creation and state updates.
5. Feature 16 (Hyprland_ConfigIntegration):
   - Extend `OmniConfig.swift`:
     - Support `[niri]` section (gap, default_width, center_mode, window_inset).
     - Support `[[rules.v2]]` table arrays.
     - Support `windowrulev2 = [...]` string arrays.
     - Round-trip serialization and deserialization.
6. Verification & Concurrency:
   - Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with ZERO warnings and ZERO errors.
   - Zero public AXUIElement mutations in production paths (strictly restricted/private SPIs via SLSTransaction and OmniBridge).
   - Write comprehensive tests for all new features.
   - Run `swift build`, `swift build -c release`, and `swift test`. Ensure 100% pass across all new and existing suites.
   - Document commands, results, and implementation details in `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_gen9/handoff.md`.
   - Send completion message to parent when done.

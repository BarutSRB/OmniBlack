## 2026-09-22T04:29:19Z
You are teamwork_preview_worker_m3_it2.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_it2
Authoritative user request: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (§## 2026-09-22T03:40:31Z)
Authoritative feature roadmap: /Users/barut/OmniBlack/PROJECT.md
Reviewer 2 Findings Report: /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_gen9_2/handoff.md
Challenger 2 Findings Report: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_gen9_2/handoff.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Mission:
Remediate all issues identified by Reviewer 2 and Challenger 2 for Milestone M3.

Target Files to Fix:
- Sources/OmniCore/SpecialWorkspaceManager.swift
- Sources/OmniCore/LiveWindowManager.swift
- Sources/OmniCore/OmniConfig.swift
- Tests/OmniCoreTests/RestrictedSPIParityTests.swift
- Tests/OmniCoreTests/Milestone1NegativeBoundaryChallengerTests.swift

Detailed Remediation Tasks:
1. Backdrop Dimming Integration at Level 2:
   - In `LiveWindowManager.swift`, instantiate and manage `SpecialWorkspaceBackdropPanel` (level 2) per display during scratchpad operations.
   - On `toggleSpecialWorkspace` case `.open`: show and order the backdrop panel at level 2 (`backdropWindowLevel`) across the display bounds, with dim alpha 0.4.
   - On `toggleSpecialWorkspace` case `.close`: order out and dismiss the backdrop panel.
   - When migrating across displays, move/update the backdrop panel accordingly.
   - In `LiveWindowManager.toggleSpecialWorkspace`, ensure fallback rect `CGRect(x: 100, y: 100, width: 800, height: 600)` is provided if `curRect` is missing for an opening window.
2. `OmniConfig.swift` Serialization & Roundtrip Idempotency:
   - Disambiguate `effects.tag` vs `criteria.tag`:
     - In `serialize()`: write `effects.tag` as `apply_tag = "..."` (keep `tag = "..."` for `criteria.tag`).
     - In `decode()`: decode `effects.tag` from `apply_tag`, `target_tag`, or `set_tag`. Only fall back to `tag` if `criteria.tag` is not present.
   - Prevent duplicate rule multiplication:
     - In `serialize()`: do NOT re-emit `[[rules.v2]]` tables for rules that originated from `rules.windowRuleV2Strings`.
   - In `serialize()`: write `effects.borderColor` (e.g. `border_color = "0x..."` or `#...`) in `[[rules.v2]]`.
   - In `serialize()`: write `preset_column_widths` in `[niri]`.
   - In `serialize()`: emit `windowrulev2 = [...]` before any `[[rules]]` array tables so it is never scoped under an array table element.
3. `SpecialWorkspaceManager.swift` Thread Safety & Stale Focus:
   - In `displayHostingSpecial(_:)` (lines 139-145): wrap body in `lock.lock()` and `defer { lock.unlock() }`.
   - In `removeWindow(wid:)`: if `previousFocusedNormalWindow == wid`, clear `previousFocusedNormalWindow = nil`.
4. Headless Test Assertion Updates:
   - In `Tests/OmniCoreTests/RestrictedSPIParityTests.swift:389-397` and `Tests/OmniCoreTests/Milestone1NegativeBoundaryChallengerTests.swift:162-166`: update the assertion predicates for `OmniBridge_SetFrontProcessWithOptions` to accept negative error codes / failures that occur when tests run in non-interactive/headless environments (e.g. `userResult.rawValue < 0 || userResult == .success || userResult == .cannotComplete || userResult == .notImplemented`).
5. Verification:
   - Run `swift build` and `swift build -c release` under Swift 6 strict concurrency (0 warnings, 0 errors).
   - Run `swift test --filter Milestone3RulesAndScratchpadChallengerTests` (all 19 tests must pass).
   - Run `swift test` (all tests across the entire repository must pass).
   - Write your handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_it2/handoff.md`.
   - Send completion message to parent.

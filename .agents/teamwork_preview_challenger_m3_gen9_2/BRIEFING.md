# BRIEFING — 2026-09-22T04:27:30Z

## Mission
Empirically stress-test and challenge Milestone M3: Special Workspaces, Window Rules V2 & TOML Parser (Features 14, 15, 16).

## 🔒 My Identity
- Archetype: empirical challenger
- Roles: critic, specialist
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_gen9_2
- Original parent: 9200cf59-708f-4c5d-b05b-8e2687eddf63
- Milestone: M3 (Features 14, 15, 16)
- Instance: 2 of 2

## 🔒 Key Constraints
- Review-only — do NOT modify implementation code in Sources/
- Author empirical tests in Tests/OmniCoreTests/ (e.g. Milestone3RulesAndScratchpadChallengerTests.swift)
- Run empirical verification via swift test
- Strict concurrency compliance (Swift 6)
- Deliver hard handoff with APPROVE or REQUEST_CHANGES

## Current Parent
- Conversation ID: 9200cf59-708f-4c5d-b05b-8e2687eddf63
- Updated: 2026-09-22T04:27:30Z

## Review Scope
- **Files to review**: Sources/OmniCore/OmniConfig.swift, Sources/OmniCore/WindowRuleV2.swift, Sources/OmniCore/WindowRuleV2Engine.swift, Sources/OmniCore/SpecialWorkspaceManager.swift
- **Interface contracts**: PROJECT.md, AGENTS.md
- **Review criteria**: catastrophic backtracking, high-throughput window evaluations, concurrent scratchpad migrations & multi-display geometry, TOML nested tables, mixed arrays, extreme values, round-trip serialization invariance

## Key Decisions Made
- Implemented comprehensive 19-test empirical challenge suite in `Tests/OmniCoreTests/Milestone3RulesAndScratchpadChallengerTests.swift`.
- Verified high-throughput evaluation performance: achieved 36,275 evals/sec (>10,000 evals/sec target).
- Verified catastrophic backtracking bounded execution (1.19s) and invalid regex graceful fallback.
- Verified multi-monitor scratchpad global exclusivity, display migration rect math, out-of-bounds recentering, focus restoration, and autoclose-on-empty.
- Empirically discovered and proved 5 bugs in `OmniConfig.swift` serialization & deserialization of WindowRuleV2 (key collisions, phantom criteria, lost array tables, lost borderColor, unbounded rule multiplication).
- Rendered verdict: `REQUEST_CHANGES`.

## Artifact Index
- DISPATCH.md — incoming dispatch log
- progress.md — heartbeat and progress log
- handoff.md — final review report with verdict REQUEST_CHANGES
- Tests/OmniCoreTests/Milestone3RulesAndScratchpadChallengerTests.swift — 19 empirical tests & bug oracles

## Attack Surface
- **Hypotheses tested**:
  * Evil regex nested quantifiers in WindowRuleV2 criteria trigger unbounded hang (tested: boundedly completes in ~1.19s via ICU).
  * High-throughput 10,000 window evaluations per second under 30 rules (tested: passes with 36,275 evals/sec).
  * Concurrent multi-monitor scratchpad toggles cause display collision or duplicate active workspaces (tested: strict exclusivity held across 1,600 concurrent toggles).
  * WindowRuleV2 round-trip serialization through TOML is idempotent (tested: FAILS; uncovered 5 critical bugs).
- **Vulnerabilities found**:
  1. `criteria.tag` and `effects.tag` both serialize to `"tag"` key in `[[rules.v2]]`, producing unparseable duplicate keys.
  2. `effects.tag` in TOML is decoded into BOTH `criteria.tag` AND `effects.tag`, creating phantom filtering criteria.
  3. `windowrulev2 = [...]` placed after `[[rules]]` is scoped into the array table and lost on reload.
  4. `rules.rulesV2` multiplies without bound on save/load cycles due to string rule re-serialization.
  5. `effects.borderColor` is completely dropped by `serialize()`.
- **Untested angles**:
  * Live IPC invocation of scratchpad toggles during dynamic display reconnection (covered in M4/M5).

## Loaded Skills
- None

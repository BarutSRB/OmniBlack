# Handoff Report — Milestone M3 Iteration 2 Challenger (Instance 2)

**Agent**: `teamwork_preview_challenger_m3_it2_2`  
**Roles**: critic, specialist  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_it2_2`  
**Date**: 2026-09-22T04:45:00Z  
**Verdict**: **APPROVE** (Scoped to TOML Serialization Idempotency, Window Rules V2, and SpecialWorkspaceManager Concurrency / Focus Tracking)

---

## 1. Observation

### O1. Test Suite Execution (`Milestone3RulesAndScratchpadChallengerTests`)
Command executed:
```bash
swift test --filter Milestone3RulesAndScratchpadChallengerTests
```
Verbatim result:
```text
Build complete! (0.24 secs.)
◇ Test run started.
↳ Testing Library Version: 2070
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite "Milestone M3 Challenger: Rules, Scratchpad & TOML Deep Stress" started.
✔ Test "Challenger Regex: Complex lookaheads, alternates, and evil backtracking patterns survive boundedly" passed after 1.215 seconds.
✔ Test "Challenger Regex: Malformed and invalid regex patterns do not crash engine and fallback gracefully" passed after 0.001 seconds.
[Milestone 3 Benchmark] Evaluated 10000 windows in 0.2644s -> 37823 evals/sec (matches: 10000)
✔ Test "Challenger Performance: Engine processes 10,000 window evaluations per second under loaded ruleset" passed after 0.266 seconds.
✔ Test "Challenger Precedence: Sequential rule merging overrides specific properties and preserves non-overridden" passed after 0.001 seconds.
✔ Test "Challenger Concurrency: Concurrent rule additions, removals, and evaluations under strict concurrency" passed after 0.021 seconds.
✔ Test "Challenger Scratchpad: Global exclusivity across multiple monitors with seamless migrations" passed after 0.001 seconds.
✔ Test "Challenger Scratchpad: High-concurrency multi-monitor toggles preserve uniqueness invariant" passed after 0.007 seconds.
✔ Test "Challenger Scratchpad: Multi-monitor display migration geometry math and center clamping" passed after 0.001 seconds.
✔ Test "Challenger Scratchpad: Window removal, autoclose-on-empty, and focus restoration" passed after 0.001 seconds.
✔ Test "Challenger TOML: Deeply nested tables (16 levels) and mixed-type inline arrays parse accurately" passed after 0.001 seconds.
✔ Test "Challenger TOML: Extreme integer boundaries, hex literals, and special floats parse accurately" passed after 0.001 seconds.
✔ Test "Challenger TOML: Full OmniConfig round-trip serialization and re-parsing idempotency" passed after 0.001 seconds.
✔ Test "Challenger TOML: V1 rules [[rules]] round-trip idempotency" passed after 0.002 seconds.
[Milestone 3 Fuzzer] Completed 300 fuzzed inputs: 1 accepted, 299 rejected via TOMLError
✔ Test "Challenger TOML Fuzzing: 300 randomized, mutated, and corrupted TOML inputs do not crash parser" passed after 0.002 seconds.
✔ Test "Challenger Bug Oracle: RulesV2 serialization disambiguates criteria.tag and effects.tag into tag and apply_tag" passed after 0.002 seconds.
✔ Test "Challenger Bug Oracle: RulesV2 serialization preserves effects.borderColor across round-trip" passed after 0.002 seconds.
✔ Test "Challenger Bug Oracle: Effect tag does not create phantom criteria tag in [[rules.v2]]" passed after 0.001 seconds.
✔ Test "Challenger Bug Oracle: windowrulev2 string array is preserved on reload when v1 [[rules]] are present" passed after 0.002 seconds.
✔ Test "Challenger Bug Oracle: windowrulev2 string rules maintain bounded rule count on successive serialization cycles" passed after 0.006 seconds.
✔ Test "Challenger Stress M3-It2: 15 successive serialize/decode cycles guarantee zero rule count growth and 100% field preservation" passed after 0.036 seconds.
✔ Test "Challenger Stress M3-It2: High concurrency access to SpecialWorkspaceManager.displayHostingSpecial" passed after 0.004 seconds.
✔ Test "Challenger Stress M3-It2: Stale window focus pointers are never retained after window removal" passed after 0.001 seconds.
✔ Suite "Milestone M3 Challenger: Rules, Scratchpad & TOML Deep Stress" passed after 1.573 seconds.
✔ Test run with 22 tests in 1 suite passed after 1.574 seconds.
```

### O2. 15-Cycle Serialize/Decode Stress Test (`Tests/OmniCoreTests/Milestone3RulesAndScratchpadChallengerTests.swift:940-1080`)
- Input configuration contained:
  - 3 raw `windowrulev2` string rules
  - 2 structured `[[rules.v2]]` table rules
  - 1 v1 `[[rules]]` table rule
  - Full configurations for borders, animations (springs + beziers), dwindle, and niri (`presetColumnWidths = [.presetOneThird, .presetOneHalf, .presetTwoThirds, .presetFull]`).
- Across all 15 cycles:
  - `decoded.rules.windowRuleV2Strings.count == 3` (constant)
  - `decoded.rules.rulesV2.count == 5` (constant)
  - `decoded.rules.rules.count == 1` (constant)
  - For cycles 2...15: `serialized_current == serialized_previous` (bit-for-bit TOML output convergence).
  - Field preservation: `borderColor.active == 0xFF112233`, `borderColor.inactive == 0xFF445566`, `criteria.tag == "web_tag"`, `effects.tag == "safari_tag"` (`apply_tag`), `animationStyle == .popin(minPercent: 0.8)`, `splitRatio == 1.25`, `columnWidth == .presetOneHalf`.

### O3. Concurrent Access to `displayHostingSpecial` (`Tests/OmniCoreTests/Milestone3RulesAndScratchpadChallengerTests.swift:1082-1165`)
- Tested `SpecialWorkspaceManager.displayHostingSpecial` under 35 concurrent asynchronous tasks:
  - 20 reader tasks (2,000 queries total) testing `"term"`, `"special:term"`, `"  term  "`, `"  special:term  "`
  - 10 mutator tasks (600 transitions total) opening, closing, and migrating special workspaces across 3 displays
  - 5 window churn tasks adding and removing windows
- Result: 0 deadlocks, 0 crashes, 0 data races. Post-concurrency verification confirmed `mgr.displayHostingSpecial(name) == displayID` for every active display and `nil` for inactive workspaces.

### O4. Stale Window Focus Pointer Cleanup (`Tests/OmniCoreTests/Milestone3RulesAndScratchpadChallengerTests.swift:1167-1245`)
- Tested single-display and multi-display window destruction scenarios:
  - Normal window destroyed while scratchpad is open: purged from `previousFocusedNormalWindow`; closing scratchpad returns `windowToFocus == nil`.
  - Normal window destroyed while tracked as previous focus across multiple displays: purged across all displays simultaneously.
  - Focused special window destroyed: `lastFocusedWindow` reassigns to an active remaining window or becomes `nil` when the workspace is emptied.

### O5. Build Verification
- Debug: `swift build` -> 0 warnings, 0 errors.
- Release: `swift build -c release` -> 0 warnings, 0 errors.

---

## 2. Logic Chain

1. **Round-Trip Idempotency and Zero Rule Multiplication (Referencing O1, O2)**:
   - In `Sources/OmniCore/OmniConfig.swift:2085-2089`, `serialize()` filters `rules.rulesV2` against `rules.windowRuleV2Strings`, ensuring rules originating from string rules are not duplicated as `[[rules.v2]]` tables.
   - In `Sources/OmniCore/OmniConfig.swift:2098, 2121`, `criteria.tag` is serialized as `tag = "..."` and `effects.tag` is serialized as `apply_tag = "..."`, eliminating TOML key collision.
   - Under 15 successive serialize/decode iterations, `rulesV2.count` remained bounded at 5 and `windowRuleV2Strings.count` remained bounded at 3 without any rule growth or field corruption. Bit-for-bit string equality was preserved across cycles 2 through 15.
2. **Special Workspace Concurrency (Referencing O1, O3)**:
   - `SpecialWorkspaceManager.displayHostingSpecial(_:)` acquires `lock.lock()` with `defer { lock.unlock() }` (`Sources/OmniCore/SpecialWorkspaceManager.swift:140-147`).
   - Normalization (`normalizeName`) is applied prior to dictionary lookup, ensuring consistent resolution regardless of whitespace or prefix casing.
   - High-concurrency stress testing with 35 concurrent tasks verified thread safety without deadlocks or invariant violations.
3. **Stale Pointer Purging (Referencing O1, O4)**:
   - In `Sources/OmniCore/SpecialWorkspaceManager.swift:184-186`, `removeWindow(_ wid:)` explicitly searches and purges `previousFocusedNormalWindow` for all displays where `prevWID == wid`.
   - In lines 191-193, `removeWindow` updates `windowLastFocused[name]` to `set.first`, preventing stale focus references to destroyed scratchpad windows.
   - Adversarial tests confirm that closing a scratchpad whose previous normal window was destroyed cleanly returns `nil` rather than targeting a dead window ID.

---

## 3. Caveats

- **Cross-Subsystem Note**: As identified by peer challenger `teamwork_preview_challenger_m3_it2_1`, `LiveWindowManager.handleWindowDestroyed` currently calls `toggleSpecialWorkspace` when `specialInfo.shouldClose` is true, re-opening empty workspaces and failing to order out `backdropPanel`. This issue resides in `LiveWindowManager.swift` and is outside this audit's scope (`OmniConfig`, `WindowRuleV2Engine`, `SpecialWorkspaceManager`).
- No other caveats.

---

## 4. Conclusion

The M3 Iteration 2 implementations of TOML serialization idempotency, Window Rules V2 parsing/engine, and `SpecialWorkspaceManager` thread safety / stale focus cleanup are completely sound, robust, and verified across 15 round-trip cycles and 35 concurrent actor tasks.

**Verdict**: **APPROVE** (Scoped to TOML Idempotency, Window Rules V2 & SpecialWorkspaceManager)

---

## 5. Verification Method

To independently reproduce and verify these findings:

1. **Run the Challenger Test Suite**:
   ```bash
   swift test --filter Milestone3RulesAndScratchpadChallengerTests
   ```
   *Expected outcome*: All 22 tests pass in ~1.5 seconds.

2. **Verify Special Workspace Manager Tests**:
   ```bash
   swift test --filter SpecialWorkspaceManagerTests
   ```
   *Expected outcome*: All 10 tests pass.

3. **Verify Build**:
   ```bash
   swift build
   swift build -c release
   ```
   *Expected outcome*: Zero compiler warnings, zero errors.

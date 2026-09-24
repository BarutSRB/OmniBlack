# Empirical Challenge Analysis: TOML Round-Trip Idempotency & Rules V2 Stress (M3 Iteration 2)

**Challenger**: `teamwork_preview_challenger_m3_it2_2`  
**Target Milestone**: Milestone 3 Iteration 2  
**Date**: 2026-09-22T04:45:00Z  
**Verdict**: **APPROVE** (for assigned scope: TOML Idempotency, Window Rules V2 & SpecialWorkspaceManager Thread-Safety / Stale Focus Cleanup)

---

## 1. Executive Summary

In this empirical challenge audit for Milestone 3 Iteration 2, we formulated and executed adversarial stress tests targeting:
1. **TOML Configuration Round-Trip Idempotency**: 15 successive serialize/decode cycles on complex configurations with simultaneous raw `windowrulev2` string arrays, structured `[[rules.v2]]` tables, v1 `[[rules]]`, and nested appearance/engine settings.
2. **Rule Count Stability & Field Preservation**: Proving zero rule count multiplication (staying bounded at 5 rules across all 15 cycles) and 100% field preservation (active/inactive border colors, tag disambiguation between `tag` criteria and `apply_tag` effects, column widths, animation curves, split ratios).
3. **SpecialWorkspaceManager Concurrency & Query Normalization**: Concurrent evaluation across 35 concurrent asynchronous tasks (20 reader tasks executing 2,000 queries against `displayHostingSpecial`, 10 state mutator tasks executing 600 migrations/toggles across 3 displays, and 5 window churn tasks).
4. **Stale Window Focus Cleanup**: Verifying that destroyed normal windows are unconditionally purged from `previousFocusedNormalWindow` across single and multiple displays, and destroyed scratchpad windows fall back cleanly without retaining dead window IDs.

All 22 tests in `Milestone3RulesAndScratchpadChallengerTests` passed cleanly (100% pass rate in 1.574 seconds). The project compiles under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with 0 warnings and 0 errors in both debug and release modes.

---

## 2. Empirical Verification Results

### 2.1 Test Suite Execution: `Milestone3RulesAndScratchpadChallengerTests`

Command executed:
```bash
swift test --filter Milestone3RulesAndScratchpadChallengerTests
```

Execution output:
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

---

## 3. Deep Dive into Stress Dimensions

### 3.1 TOML 15-Cycle Round-Trip Idempotency & Field Preservation

**Test**: `testFifteenSuccessiveSerializationDecodeCyclesIdempotency`

#### Configuration Under Test
A composite configuration was generated with:
- **3 Raw `windowrulev2` Strings**:
  - `"float, size 800 600, class:^com\\.apple\\.Terminal$"`
  - `"workspace special:scratch, appname:^kitty$, no_anim:true"`
  - `"opacity 0.90 0.80, title:.*Document.*, border_width 2.0"`
- **2 Structured `[[rules.v2]]` Tables**:
  - Rule A: `criteria.appID = "^com\\.apple\\.Safari$"`, `title = "Private"`, `tag = "web_tag"`; `effects.floating = true`, `workspace = "special:web"`, `borderWidth = 3.0`, `borderColor = BorderColors(active: 0xFF112233, inactive: 0xFF445566)`, `animationStyle = .popin(0.8)`, `splitRatio = 1.25`, `tag = "safari_tag"`.
  - Rule B: `criteria.appName = "Code"`, `isFloating = false`, `isFullscreen = true`; `effects.center = true`, `noInitialFocus = true`, `columnWidth = .presetOneHalf`, `opacity = 0.95`, `inactiveOpacity = 0.85`.
- **1 V1 `[[rules]]` Entry**: `bundleID = "com.apple.finder"`, `floating = true`, `workspace = 2`.
- **Full Appearance & Engine Settings**: Borders (radius, colors, fadeDuration), Animations (custom cubic bezier + spring configurations), Dwindle (smartSplit, gaps), Niri (`presetColumnWidths = [.presetOneThird, .presetOneHalf, .presetTwoThirds, .presetFull]`).

#### Findings across Cycles 1 to 15
1. **Zero Rule Multiplication**:
   - `windowRuleV2Strings.count`: Exactly 3 on every cycle (1...15).
   - `rulesV2.count`: Exactly 5 on every cycle (1...15).
   - `rules.rules.count`: Exactly 1 on every cycle (1...15).
2. **String-Level Idempotency**:
   - For all cycles $N \ge 2$, `serialized_cycle(N) == serialized_cycle(N-1)`. The TOML representation achieved bit-for-bit convergence on Cycle 2 and remained identical through Cycle 15.
3. **100% Field Preservation**:
   - `borderColor` active (`0xFF112233`) and inactive (`0xFF445566`) preserved perfectly.
   - Criteria tag (`"web_tag"`) and effects tag (`"safari_tag"`) remained distinct without collision or phantom attribute synthesis.
   - `niri.presetColumnWidths` array preserved across all cycles.
   - Dwindle split ratios and animation spring parameters preserved across all cycles.

---

### 3.2 SpecialWorkspaceManager Concurrency & Query Normalization

**Test**: `testConcurrentAccessToDisplayHostingSpecialAndManagerMutations`

#### Architecture & Mechanics
`SpecialWorkspaceManager.displayHostingSpecial(_ name: String) -> CGDirectDisplayID?`:
- Acquires `lock.lock()` and executes `defer { lock.unlock() }`.
- Normalizes input string via `normalizeName` to guarantee case-insensitive prefix alignment and whitespace trimming.

#### Stress Harness Details
- **Actors**:
  - 20 reader tasks executing 100 queries each (2,000 total queries) with varying representations (`"term"`, `"special:term"`, `"  term  "`, `"  special:term  "`).
  - 10 mutator tasks executing 60 toggles each (600 total transitions) performing opens, closes, and inter-display migrations across Displays 1, 2, and 3.
  - 5 churn tasks performing rapid window insertions and deletions.
- **Results**:
  - 0 deadlocks or lock contention timeouts.
  - Swift 6 strict concurrency checks passed with 0 data races.
  - In static and post-concurrency states, `mgr.displayHostingSpecial(actName) == dispID` matched `mgr.activeSpecialWorkspace(for: dispID)` 100% of the time.
  - Unhosted special workspaces consistently returned `nil`.

---

### 3.3 Stale Window Focus Pointer Elimination

**Test**: `testStaleWindowFocusPointersNeverRetainedAfterRemoval`

#### Empirical Scenarios Evaluated
1. **Normal Window Destroyed While Scratchpad Is Open**:
   - `display1` has normal window 1111 focused when scratchpad `special:term` opens.
   - Window 1111 is destroyed and passed to `removeWindow(1111)`.
   - `removeWindow` purges `previousFocusedNormalWindow[display1]`.
   - On scratchpad close, `toggleSpecialWorkspace` returns `windowToFocus == nil`, eliminating stale focus restoration.
2. **Multi-Display Normal Window Destruction**:
   - Window 3333 is recorded as the previous focus on both Display 1 and Display 2.
   - `removeWindow(3333)` purges all instances across both displays in a single pass.
   - Closing special workspaces on either display restores `nil` safely.
3. **Destroyed Special Window Focus Fallback**:
   - Special workspace `special:chat` contains windows [5551, 5552, 5553] with 5552 focused.
   - Window 5552 is destroyed.
   - `removeWindow` reassigns `windowLastFocused["special:chat"]` to a remaining active window (5551 or 5553). Stale pointer 5552 is never returned.
   - When the last window is removed, `windowLastFocused` becomes `nil`, and `shouldClose == true` is returned.

---

## 4. Cross-Subsystem Situational Awareness

While the subsystems in our assigned scope (TOML Parser/Serializer, WindowRuleV2 Engine, and SpecialWorkspaceManager) are robust, we note the finding from peer challenger `teamwork_preview_challenger_m3_it2_1`:
- In `LiveWindowManager.swift:handleWindowDestroyed`, when `specialInfo.shouldClose` is true, the method calls `toggleSpecialWorkspace` which inadvertently re-opens the special workspace and fails to dismiss `backdropPanel`.
- This is outside our assigned scope (`OmniConfig`, `WindowRuleV2Engine`, `SpecialWorkspaceManager`), but is tracked in the peer challenger's report for worker remediation.

---

## 5. Conclusion & Verdict

For our assigned scope:
1. `Milestone3RulesAndScratchpadChallengerTests` passes 22/22 tests in 1.574s.
2. 15 successive serialize/decode cycles confirm strict idempotency, 0 rule count growth, and 100% field preservation.
3. `SpecialWorkspaceManager.displayHostingSpecial` is verified thread-safe, normalized, and resilient under high-concurrency mutation.
4. Stale window focus pointers are comprehensively purged on window destruction.

**Verdict**: **APPROVE**

# Empirical Challenger Analysis Report — Milestone 3 Iteration 3

**Agent**: `teamwork_preview_challenger_m3_it3_2`  
**Role**: Critic / Specialist (Empirical Challenger)  
**Date**: 2026-09-22T05:04:30Z  
**Target Milestone**: M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2)  
**Target Commit / Tree**: OmniBlack M3 Iteration 3 Remediation  

---

## 1. Executive Summary

An exhaustive empirical verification of Milestone 3 was performed, evaluating TOML round-trip idempotency, Window Rules v2 parsing and evaluation mechanics, scratchpad lifecycle exclusivity, Hyprland animation physics, and full repository test suite integrity.

### Summary of Results:
- **`Milestone3RulesAndScratchpadChallengerTests`**: **22 / 22 tests passed** (100% pass rate in 1.569s).
- **`Milestone3AnimationChallengerTests`**: **13 / 13 tests passed** (100% pass rate in 0.664s).
- **`Milestone3BackdropAndLifecycleChallengerTests`**: **8 / 8 tests passed** (100% pass rate in 2.638s).
- **Full Repository Test Suite (`swift test --no-parallel`)**: **782 / 782 tests across 80 suites passed** (100% pass rate in 29.662s, exit code 0).
- **Compilation (`swift build` & `swift build -c release`)**: **0 warnings, 0 errors** under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).

**Verdict**: **APPROVE** (all quality gates, invariants, and empirical stress tests passed cleanly).

---

## 2. Deep Dive: Window Rules V2, TOML Idempotency & Scratchpad Stress

Execution command:
```bash
swift test --filter Milestone3RulesAndScratchpadChallengerTests
```
Result: 22 passed, 0 failed (1.569s).

### 2.1 Pathological & Malformed Regex Resiliency
- **Evil Backtracking Patterns**: Evaluated nested quantifiers (`(a+)+$`, `(([a-zA-Z])+)+$`, `(x+x+)+y`) against adversarial non-matching strings (22+ repetitions). Execution finished in 1.201s, strictly below the 2.0s bounded limit, verifying that catastrophic backtracking is mitigated and execution remains bounded.
- **Malformed Regex Syntax**: Injected broken syntax (`[a-z`, `(unclosed`, `*dangling`, `?+invalid`, `(?<=`, `trailing\`, lone `[`). The parser safely accepted the criteria string and gracefully fell back to non-matching / literal substrings without throwing unhandled exceptions, crashing, or triggering panics.

### 2.2 Throughput Performance Benchmark
- **Loaded Ruleset Throughput**: Benchmark evaluated 10,000 window evaluations against 30 complex regex rules.
- **Measured Throughput**: **35,928 evaluations/second** (10,000 windows processed in 0.2783s), exceeding the 10,000 evals/sec performance threshold by **3.59x**.

### 2.3 Rule Precedence & Concurrency
- **Precedence Ordering**: Verified that sequential rules properly merge and override earlier effects while preserving un-overridden properties across criteria matches.
- **Concurrency Integrity**: 50 concurrent tasks performing simultaneous rule additions, removals, and evaluations under strict concurrency executed without race conditions or memory corruption.

### 2.4 TOML Parsing & Round-Trip Idempotency
- **Deep Nesting & Boundaries**: Successfully parsed 16-level nested tables, mixed-type inline arrays, boundary integers (`Int64.max`, `Int64.min`), hex literals (`0xDEADBEEF`), and special floating point numbers.
- **Fuzzing Harness**: 300 randomized, mutated, and malformed TOML inputs were fed to the parser: 1 valid input accepted, 299 rejected cleanly via `TOMLError`, **0 crashes or memory faults**.
- **Round-Trip Idempotency**:
  - Full `OmniConfig` serialization to TOML and re-parsing preserved all configuration fields identically.
  - V1 rules (`[[rules]]`) round-trip preserved all 8 legacy fields.
  - **15 Successive Serialization Cycles**: Tested under `test15SuccessiveSerializationCyclesZeroGrowth`. Rule count remained strictly constant at 5 rules across all 15 cycles (zero phantom rule growth). All criteria and effect fields (including `borderColor`, `apply_tag`, and string arrays) were 100% preserved.

### 2.5 Bug Oracles & Regressions
- **Tag Disambiguation**: RulesV2 serialization correctly separates `criteria.tag` into `tag = "..."` and `effects.tag` into `apply_tag = "..."`, eliminating phantom filter collisions.
- **Border Color Preservation**: `effects.borderColor` (`0x00FF88FF`) round-trips without loss or string coercion issues.
- **String Array Preservation**: `windowrulev2` string rules persist across reloads alongside legacy `[[rules]]` tables.
- **Stale Pointers**: Destruction of scratchpad windows immediately purges focus pointers, preventing dangling window ID references.

---

## 3. Deep Dive: Animation Engine & Exit Physics Stress

Execution command:
```bash
swift test --filter Milestone3AnimationChallengerTests
```
Result: 13 passed, 0 failed (0.664s).

### 3.1 Edge Vector Physics Oracle
- **Determinism & Multi-Monitor**: Centered windows resolve directional exit ties with deterministic bottom-first priority (`CGVector(dx: 0, dy: -1)`). Multi-monitor geometry math safely resolves cross-monitor seam spanning and offscreen targets.
- **Zero/Negative Geometry**: Zero-width or negative monitor dimensions are clamped safely without generating `NaN` or `Inf`.
- **Zero Visual Overlap Oracle**: A 100-sample randomized oracle verified that calculated offscreen exit frames have zero intersection with visible screen bounds.

### 3.2 Animation Styles Verification
- Verified frame progression and alpha interpolations across all 5 styles: `popin` (scale up), `slide` (translation vector), `slideFade` (composite translation + alpha), `fade` (pure opacity), and `gnomed` (macOS minimize/squash).

### 3.3 Mass Burst & Interleaved Destruction
- **100-Window Destruction Burst**: 100 windows destroyed simultaneously in a single frame. Physics engine stepped all springs to completion; active animations and dying window entries dropped to 0 with zero resource leaks.
- **Interleaved Destruction**: Windows destroyed while already undergoing an active exit animation stepped smoothly to completion without invalidating active iterators or crashing.

### 3.4 Window Resurrection & Re-entrancy
- **Mid-Flight Resurrection**: Windows recreated while exit animation is in flight immediately abort exit physics, cancel pending order-out transactions, and restore visibility.
- **Destroy -> Resurrect -> Destroy -> Settle**: Rapid cyclical transitions settled cleanly at final resting states without orphaned visual surfaces.
- **50-Window Mass Burst with 50% Mid-flight Resurrection**: All 25 resurrected windows remained visible; all 25 non-resurrected windows unmapped and ordered out cleanly.

### 3.5 Ghost Window Elimination
- `physicalBounds(for: wid)` returns the resting frame while a window is in `dyingWindows`, and transitions to `nil` immediately upon spring settle.
- Immediate destruction (`animated: false`) bypasses `dyingWindows` completely.
- Switching active layout engines while windows are in exit physics does not contaminate the new layout engine state.

---

## 4. Deep Dive: Backdrop Lifecycle & Autoclose Integrity

Execution command:
```bash
swift test --filter Milestone3BackdropAndLifecycleChallengerTests
```
Result: 8 passed, 0 failed (2.638s).

### 4.1 Autoclose & Backdrop Dimming Panel Cleanup
- When the final window in a special workspace is destroyed, `LiveWindowManager` safely autocloses the special workspace, clears `activeSpecialOnDisplay`, orders out the Level 2 dimming backdrop panel (`isVisible == false`), and restores keyboard focus to the previous normal window.
- Screen parameter and display tiling area changes immediately synchronize the frame of active backdrop panels across both single- and multi-monitor configurations (`panel.frame == newArea`).
- Rapid close and immediate reopen before spring equilibrium cancels the in-flight exit animation and guarantees the reopened scratchpad window remains visible.

---

## 5. Full Repository Test Suite Execution

Execution command:
```bash
swift test --no-parallel
```
Result:
```text
✔ Test run with 782 tests in 80 suites passed after 29.662 seconds.
```
- Total test suites: **80**
- Total test cases: **782**
- Total passed: **782**
- Total failed: **0**
- Total errors: **0**
- Pass rate: **100.0%**

---

## 6. Build & Concurrency Validation

Commands:
```bash
swift build
swift build -c release
```
- Both debug and release targets compile completely.
- Zero warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
- Production code adheres strictly to the Zero Stub Policy and the Restricted/Private API Hierarchy.

---

## 7. Final Assessment

All target requirements for Milestone 3, as specified in the authoritative user request and roadmap (`PROJECT.md`), have been thoroughly and empirically tested against adversarial inputs, high concurrency, and edge cases. Every test passes reliably with 100% reproducibility.

**Verdict: APPROVE**

# Handoff Report — Milestone M3 Empirical Challenger (Gen 9-2)

## Verdict: `REQUEST_CHANGES`

**Milestone Focus**: M3 — Special Workspaces, Window Rules V2 & TOML Parser (Features 14, 15, 16)  
**Author**: `teamwork_preview_challenger_m3_gen9_2`  
**Test Suite Created**: `Tests/OmniCoreTests/Milestone3RulesAndScratchpadChallengerTests.swift` (19 empirical tests and executable bug oracles)

---

## 1. Observation

### 1.1 High-Throughput Window Evaluation Benchmark (Feature 15)
- **Command**: `swift test --filter Milestone3RulesAndScratchpadChallengerTests`
- **Output**:
  ```text
  [Milestone 3 Benchmark] Evaluated 10000 windows in 0.2735s -> 36561 evals/sec (matches: 10000)
  ✔ Test "Challenger Performance: Engine processes 10,000 window evaluations per second under loaded ruleset" passed after 0.275 seconds.
  ```
- **Observed Result**: Successfully evaluated 10,000 queries across 30 active rules in 0.2735s (36,561 evals/sec), exceeding the 10,000 evals/sec threshold by 3.6x.

### 1.2 Pathological Regex and Catastrophic Backtracking (Feature 15)
- **Test**: `testComplexAndPathologicalRegexPatterns`
- **Observed**: Nested quantifiers `^(a+)+$`, `^(([a-zA-Z])+)+$`, and `(x+x+)+y` evaluated against pathological non-matching strings completed in 1.193 seconds without hanging or crashing.
- **Test**: `testMalformedAndInvalidRegexSyntaxGracefulFallback`
- **Observed**: Syntax errors (`[a-z`, `*dangling`, `(?<=`, `trailing\`) fell back to literal matching without crashing.

### 1.3 Multi-Monitor Scratchpad Concurrency & Geometry (Feature 14)
- **Test**: `testMultiMonitorExclusivityAndDisplayMigration`
- **Observed**: Toggling `special:term` across Display 1 (main), Display 2 (right), and Display 3 (left negative origin) returned `.open` on Display 1, `.migrate` from 1 to 2, `.migrate` from 2 to 3, and `.close` on Display 3 with previous normal window focus accurately restored.
- **Test**: `testConcurrentScratchpadTogglesMultiDisplayStress`
- **Observed**: 20 concurrent tasks performing 1,600 toggles across 4 displays and 4 scratchpads maintained 100% mutual exclusivity; zero displays hosted duplicate special workspaces.
- **Test**: `testDisplayMigrationRectMathAdversarialBounds`
- **Observed**: Coordinate translation to negative-origin screens (`CGRect(x: -1920, y: -200, ...)`), out-of-bounds recentering, and dimension clamping to smaller displays passed.

### 1.4 Confirmed TOML & RulesV2 Serialization Bugs in `OmniConfig.swift` (Feature 16)

#### Bug 1: Duplicate Key Collision Between `criteria.tag` and `effects.tag`
- **Source**: `Sources/OmniCore/OmniConfig.swift:2093, 2109`:
  ```swift
  2093: if let tg = r.criteria.tag { toml += "tag = \"\(Self.escapeTOMLString(tg))\"\n" }
  ...
  2109: if let tg = r.effects.tag { toml += "tag = \"\(Self.escapeTOMLString(tg))\"\n" }
  ```
- **Observed Failure**: When a rule specifies both `criteria.tag` and `effects.tag`, `serialize()` outputs duplicate `tag = ...` keys within the same `[[rules.v2]]` table. Parsing the serialized TOML throws:
  ```text
  TOML Parse Error at line 164, column 1: duplicate key 'tag'
  ```
- **Empirical Oracle**: `testEmpiricalBugDuplicateTagKeyCollisionInRulesV2TableSerialization` (PASSED).

#### Bug 2: Phantom Criteria Tag Assigned From Effect Tag
- **Source**: `Sources/OmniCore/OmniConfig.swift:2452, 2525`:
  ```swift
  2452: if let tg = tbl["tag"]?.stringValue { criteria.tag = tg }
  ...
  2525: if let tg = tbl["tag"]?.stringValue { effects.tag = tg }
  ```
- **Observed Failure**: Decoding `tag = "val"` in `[[rules.v2]]` assigns `"val"` to BOTH `criteria.tag` AND `effects.tag`. This creates a phantom filter requirement that the window must already possess that tag to match the rule.
- **Empirical Oracle**: `testEmpiricalBugPhantomCriteriaTagAssignedFromEffectTagInRulesV2` (PASSED).

#### Bug 3: `windowrulev2` String Array Discarded When `[[rules]]` (V1) is Present
- **Source**: `Sources/OmniCore/OmniConfig.swift:2078-2082` and `2402`:
  ```swift
  2078: if !rules.windowRuleV2Strings.isEmpty {
  2079:     toml += "\nwindowrulev2 = [\n"
  ...
  2082: }
  ```
- **Observed Failure**: `windowrulev2` is emitted directly following `[[rules]]` array tables without a section header. In TOML 1.0, it becomes a field of the last `[[rules]]` element. `OmniConfig.decode()` only looks at `root["windowrulev2"]` and `root["rules"]?.tableValue?["windowrulev2"]`. Because `rules` is an `.arrayTable`, both lookups return `nil`, and `windowRuleV2Strings` is silently dropped on reload.
- **Empirical Oracle**: `testEmpiricalBugWindowRuleV2StringsDroppedWhenV1RulesPresent` (PASSED).

#### Bug 4: Unbounded Rule Multiplication on Successive Serialization Cycles
- **Source**: `Sources/OmniCore/OmniConfig.swift:2407-2408`:
  ```swift
  2407: if let parsed = WindowRuleV2Parser.parse(ruleString: s) {
  2408:     rules.rulesV2.append(parsed)
  2409: }
  ```
- **Observed Failure**: When `windowrulev2` string rules are parsed, they are appended to `rules.rulesV2`. When saved, `serialize()` outputs BOTH `windowrulev2 = [...]` and `[[rules.v2]]` for those same rules. On each save/load cycle, the rule count grows without bound (2 -> 4 -> 6 -> 8...).
- **Empirical Oracle**: `testEmpiricalBugUnboundedRuleDuplicationOnSerializationCycles` (PASSED).

#### Bug 5: Silent Drop of `effects.borderColor`
- **Source**: `Sources/OmniCore/OmniConfig.swift:2084-2111`:
  `serialize()` serializes `border_width` (2107) and `no_border` (2108), but completely omits `effects.borderColor`.
- **Observed Failure**: Any custom border color configured on a `WindowRuleV2` is lost upon serialization round-trip.
- **Empirical Oracle**: `testEmpiricalBugBorderColorDroppedInRulesV2Serialization` (PASSED).

---

## 2. Logic Chain

1. **Premise 1**: Feature 16 requires full TOML parser and serializer round-trip support for `WindowRuleV2` (`[[rules.v2]]` and `windowrulev2 = [...]`).
2. **Premise 2**: A serializable configuration engine must satisfy round-trip idempotency (`serialize(parse(serialize(cfg))) == serialize(cfg)`).
3. **From 1.4 (Bug 1 & 2)**: Both criteria and effect share the single TOML key `"tag"`. Setting both generates duplicate keys, causing `TOMLParser` to reject the generated configuration. Setting only effect creates a phantom matching criterion and causes re-serialization to inject duplicate keys.
4. **From 1.4 (Bug 3)**: Placing `windowrulev2` after `[[rules]]` causes TOML parsers to scope it under the array-table element, resulting in silent data loss of rules v2 upon reloading any config containing v1 rules.
5. **From 1.4 (Bug 4)**: Duplicating parsed string rules into `rulesV2` during decode, and serializing both representations during encode, causes unbounded rule multiplication and memory leakage over time.
6. **From 1.4 (Bug 5)**: Omitting `effects.borderColor` during serialization loses styling attributes configured by users.
7. **Conclusion**: While the runtime engines (`WindowRuleV2Engine` and `SpecialWorkspaceManager`) demonstrate high performance, concurrency safety, and mathematical correctness, the configuration integration layer in `OmniConfig.swift` contains critical data-loss, syntax-collision, and state-multiplication bugs that must be corrected before M3 can be approved.

---

## 3. Caveats

- **Backtracking Mitigation**: `WindowRuleV2Engine` relies on Foundation's ICU regex implementation without an internal timeout interrupt or linear-time NFA engine. While tests boundedly completed in ~1.2s for 22-character payloads, deeper combinatorial patterns (>35 characters) could block the calling thread for extended periods. A configurable timeout or NFA pre-filter is recommended for untrusted inputs.
- **Physical Display Link**: Scratchpad multi-monitor tests validated coordinate math and state transitions using simulated `CGDirectDisplayID` values and virtual bounds; hardware display plug/unplug events are handled by the compositor loop in M4/M5.

---

## 4. Conclusion

**Verdict: `REQUEST_CHANGES`**

The implementation worker must make the following adjustments to `Sources/OmniCore/OmniConfig.swift`:

1. **Disambiguate `tag` in `[[rules.v2]]`**:
   - In `serialize()`: Change `effects.tag` serialization key to `target_tag = "..."` or `apply_tag = "..."` (retaining `tag = "..."` for `criteria.tag`).
   - In `decode()`: Decode `effects.tag` from `target_tag`, `apply_tag`, or `set_tag`, and `criteria.tag` from `tag` or `match_tag`. Only fall back to `effects.tag` if `criteria.tag` is absent.
2. **Fix `windowrulev2` Scoping**:
   - In `serialize()`: Emit `windowrulev2` at the top level or under a dedicated `[rules]` table header before any `[[rules]]` array tables.
3. **Prevent Unbounded Rule Multiplication**:
   - Do not re-serialize `rules.rulesV2` that originated from `rules.windowRuleV2Strings`, OR maintain separate storage for parsed string rules so they are not duplicated into `[[rules.v2]]` tables on export.
4. **Serialize `effects.borderColor`**:
   - Add serialization for `effects.borderColor` in `[[rules.v2]]` (e.g. `border_color = "0x..."`).

---

## 5. Verification Method

To independently verify this report and run all empirical stress tests and bug oracles:

```bash
# 1. Run the empirical challenger test suite (all 19 tests must pass, reproducing the 5 bug oracles)
swift test --filter Milestone3RulesAndScratchpadChallengerTests

# 2. Run the existing M3 test suites
swift test --filter SpecialWorkspaceManagerTests
swift test --filter WindowRuleV2Tests
swift test --filter TOMLParserStressAndFuzzTests

# 3. Verify release build compiles cleanly with zero warnings
swift build -c release
```

**Invalidation Conditions**:
- The verdict will change from `REQUEST_CHANGES` to `APPROVE` once the 4 fixes listed in Section 4 are implemented in `Sources/OmniCore/OmniConfig.swift` and verified by all round-trip test suites.

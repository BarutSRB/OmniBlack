# Milestone M3 Independent Review & Adversarial Critic Report

## Review Summary

**Verdict**: `REQUEST_CHANGES`
**Milestone**: M3 (Hyprland Dynamic Animations & Special Workspaces)
**Reviewer**: `teamwork_preview_reviewer_m3_gen9_2`
**Date**: 2026-09-22T04:23:30Z

---

## 1. Observation

### O1. Build System & Compilation Checks
- Command: `swift build`
  - Output: `Build complete! (2.71 secs.)` with 0 errors and 0 warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
- Command: `swift build -c release`
  - Output: `Build complete! (16.61 secs.)` with 0 errors and 0 warnings.

### O2. Test Suite Execution
- Command: `swift test --filter AnimationStyleTests --filter WindowRuleV2Tests --filter SpecialWorkspaceManagerTests --filter OmniConfigM3Tests --filter Milestone3ChallengerStressTests`
  - Result: 38 passed, 0 failures, 0 regressions in 0.083s.
    - `AnimationStyleTests`: 11 passed (0.001s)
    - `WindowRuleV2Tests`: 11 passed (0.003s)
    - `SpecialWorkspaceManagerTests`: 7 passed (0.001s)
    - `OmniConfigM3Tests`: 5 passed (0.004s)
    - `Milestone3ChallengerStressTests`: 4 passed (0.079s)
- Command: `swift test --no-parallel`
  - Result: 731 passed, 5 failed (exit code 1):
    - `RestrictedSPIParityTests.swift:389:9`: `Expectation failed: userResult == .success || userResult == .cannotComplete || userResult == .notImplemented`
    - `RestrictedSPIParityTests.swift:393:9`: `Expectation failed: allResult == .success || allResult == .cannotComplete || allResult == .notImplemented`
    - `RestrictedSPIParityTests.swift:397:9`: `Expectation failed: noWinResult == .success || noWinResult == .cannotComplete || noWinResult == .notImplemented`
    - `Milestone1NegativeBoundaryChallengerTests.swift:162:13`: `Expectation failed: res1 == .success || res1 == .cannotComplete || res1 == .notImplemented`
    - `Milestone1NegativeBoundaryChallengerTests.swift:166:13`: `Expectation failed: res2 == .success || res2 == .cannotComplete || res2 == .notImplemented || res2 == .illegalArgument || res2 == .failure`

### O3. SpecialWorkspaceManager & Backdrop Dimming Implementation
- In `Sources/OmniCore/SpecialWorkspaceManager.swift`:
  - Lines 36–60 declare:
    ```swift
    #if canImport(AppKit)
    /// Level 2 backdrop dimming panel for special workspaces.
    @MainActor
    public final class SpecialWorkspaceBackdropPanel: NSPanel {
        public init(frame: NSRect, dimAlpha: CGFloat = 0.4) { ... }
    }
    #endif
    ```
  - Line 89 declares: `public static let backdropWindowLevel: Int32 = 2`.
  - Lines 214–263 implement `toggleSpecialWorkspace(name:on:currentlyFocused:) -> SpecialWorkspaceTransition`.
- In `Sources/OmniCore/LiveWindowManager.swift`:
  - Lines 2237–2354 implement `toggleSpecialWorkspace(name:on:)`.
  - For `case .open`: lines 2249–2280 set level 3 on window IDs (`SpecialWorkspaceManager.floatingWindowLevel`), orders them `.above`, animates entrance, and focuses the target window.
  - For `case .close`: lines 2281–2318 order windows out and restore focus.
  - There is zero mention, instantiation, or presentation of `SpecialWorkspaceBackdropPanel` anywhere in `LiveWindowManager.swift`, `SpecialWorkspaceManager.swift`, or `omniblackd`.

### O4. WindowRuleV2Engine & Layout Engine Hooks
- In `Sources/OmniCore/WindowRuleV2Engine.swift`:
  - Lines 426–456 implement thread-safe regex caching using `regexCache: [String: NSRegularExpression]` guarded by `NSLock`.
  - Lines 350–424 evaluate criteria across 8 properties (`appID`, `appName`, `title`, `initialTitle`, `isFloating`, `isFullscreen`, `workspace`, `tag`).
  - Lines 323–346 sequentially aggregate non-nil property overrides.
- In `Sources/OmniCore/LiveWindowManager.swift`:
  - Lines 838–966 evaluate `ruleV2Engine.evaluate(...)` on `handleWindowCreated`.
  - Effects correctly apply: `ignore` (line 850), `floating` (line 853), `workspace` / special (line 859), `splitRatio` in `DwindleTree` (line 889), `columnWidth` in `NiriRibbon` (line 895), `animationStyle` and `targetAlpha` in entrance physics (lines 915–928), `size` / `position` / `center` for floating windows (lines 937–948), and `noInitialFocus` (line 955).

### O5. OmniConfig TOML Serialization & Roundtrip
- In `Sources/OmniCore/OmniConfig.swift`:
  - Line 2407: `if let parsed = WindowRuleV2Parser.parse(ruleString: s) { rules.rulesV2.append(parsed) }` appends parsed string rules into `rules.rulesV2`.
  - Lines 2419–2532: parses `[[rules.v2]]` table arrays and appends them into `rules.rulesV2`.
  - Lines 2078–2082: serializes `windowrulev2 = [...]` from `rules.windowRuleV2Strings`.
  - Lines 2084–2111: serializes `[[rules.v2]]` from `rules.rulesV2`.
  - Lines 2107–2108: `effects.borderWidth` and `effects.noBorder` are serialized, but `effects.borderColor` is omitted.
  - Lines 2043–2048: `[niri]` serializes `gap`, `default_column_width`, `center_focused_column`, and `window_inset`, but omits `preset_column_widths`.

---

## 2. Logic Chain

1. **Backdrop Dimming Facade (Referencing O3)**:
   - User Request R3 and PROJECT.md Feature 14 require: "SpecialWorkspaceManager supporting named scratchpads (special:<name>), WindowServer level stacking at floating level above tiled windows, slide/popin toggle transitions, backdrop dimming, display migration, and focus restoration."
   - The worker handoff report claimed: "`SpecialWorkspaceBackdropPanel` provides level 2 backdrop dimming, sitting directly below scratchpads."
   - However, O3 demonstrates that `SpecialWorkspaceBackdropPanel` is only declared as a standalone class. In `LiveWindowManager.toggleSpecialWorkspace` (lines 2248–2354), only window level 3 (`floatingWindowLevel`) is assigned to scratchpad windows. Neither `SpecialWorkspaceManager` nor `LiveWindowManager` ever initializes, orders in, or dismisses `SpecialWorkspaceBackdropPanel`.
   - Therefore, backdrop dimming at level 2 is an unwired facade and does not function in runtime execution.

2. **TOML Roundtrip Duplication Defect (Referencing O5)**:
   - When a configuration specifies `windowrulev2 = ["float, class:^term$"]`, `OmniConfig.parseThrowing` populates `rules.windowRuleV2Strings` and appends the parsed rule into `rules.rulesV2`.
   - When `OmniConfig.generateTOML()` is invoked, lines 2078–2082 write `windowrulev2 = [...]`, and then lines 2084–2111 write a `[[rules.v2]]` table for each entry in `rules.rulesV2`.
   - Consequently, the rules originally defined as string rules are now written twice: once in the string array and once as a `[[rules.v2]]` table.
   - On each subsequent roundtrip (`parse -> serialize -> parse`), the number of rules in `rules.rulesV2` multiplies, corrupting rule lists on repeated config saves.

3. **Incomplete Serialization of `borderColor` and `preset_column_widths` (Referencing O5)**:
   - In `OmniConfig.swift:2519`, `border_color` is parsed into `effects.borderColor`. In `generateTOML()` (lines 2084–2111), `borderColor` is never emitted.
   - In `OmniConfig.swift:2751`, `preset_column_widths` is parsed into `niri.presetColumnWidths`. In `generateTOML()` (lines 2043–2048), `preset_column_widths` is never emitted.
   - Roundtrip serialization silently drops user-configured border colors and Niri column width presets.

4. **Stale Focus Restoration on Destroyed Window (Referencing O3)**:
   - `SpecialWorkspaceManager.previousFocusedNormalWindow` records the window focused before a scratchpad was opened.
   - When a normal window is closed while a scratchpad is visible, `removeWindow(wid)` removes `wid` from `specialWindows`, but does not purge it from `previousFocusedNormalWindow`.
   - On `.close`, `SpecialWorkspaceTransition.windowToFocus` receives the stale, deallocated window ID. While `LiveWindowManager.handleWindowFocused` contains a defensive `guard let managed = trackedWindows[wid]` check preventing crashes, focus is dropped rather than falling back to the active workspace's top window.

5. **Full Test Suite Failure (Referencing O2)**:
   - While all 38 M3-specific tests pass cleanly, running the standard project test command `swift test` fails with 5 issues in `RestrictedSPIParityTests` and `Milestone1NegativeBoundaryChallengerTests`.
   - `OmniBridge_SetFrontProcessWithOptions(&psn, 0, mode)` returns an OSStatus error code (`procNotFound` / `-600`) when executed in a non-GUI or background subagent environment, causing test assertion failures.

---

## 3. Detailed Findings

### [Major] Finding 1: Unwired Facade — Backdrop Dimming at Level 2 is Not Implemented in Window Transitions
- **What**: `SpecialWorkspaceBackdropPanel` is an orphaned declaration with zero call sites in runtime window management.
- **Where**: `Sources/OmniCore/SpecialWorkspaceManager.swift:36–60`, `Sources/OmniCore/LiveWindowManager.swift:2248–2354`.
- **Why**: Feature 14 and prompt Task 1 require backdrop dimming at level 2. The worker report attested to this feature as operational, but no backdrop panel is ever created or displayed.
- **Suggestion**:
  1. Add a backdrop panel tracking map `[CGDirectDisplayID: SpecialWorkspaceBackdropPanel]` in `LiveWindowManager` (or a dedicated backdrop manager).
  2. On `transition.action == .open`, instantiate/order in `SpecialWorkspaceBackdropPanel` for `displayID` at level 2, below scratchpads (level 3) and above tiled windows (level 0).
  3. On `transition.action == .close`, order out and dismiss the backdrop panel.

### [Major] Finding 2: Config Serialization Duplication — `windowrulev2` and `rules.v2` Multiply on Roundtrip
- **What**: Serializing an `OmniConfig` that contains `windowRuleV2Strings` duplicates them into `[[rules.v2]]` tables.
- **Where**: `Sources/OmniCore/OmniConfig.swift:2078–2085`, `2407`.
- **Why**: Parsing `windowrulev2 = [...]` appends parsed rules to `rules.rulesV2`. Serializing outputs both `windowrulev2` and `rules.rulesV2`, causing duplicate rule accumulation on repeated round-trips.
- **Suggestion**:
  - Filter `rules.rulesV2` during serialization to exclude rules synthesized from `windowRuleV2Strings` (e.g., check `rawRule != "[[rules.v2]]"` or separate synthesized rules from explicit table rules).

### [Major] Finding 3: Test Suite Failures During Unfiltered `swift test`
- **What**: `swift test` fails with 5 issues in M1 parity suites.
- **Where**: `Tests/OmniCoreTests/RestrictedSPIParityTests.swift:389–397`, `Tests/OmniCoreTests/Milestone1NegativeBoundaryChallengerTests.swift:162–166`.
- **Why**: `OmniBridge_SetFrontProcessWithOptions` returns a negative OSStatus / CGError code when called in headless/background execution environments, which does not match `.success || .cannotComplete || .notImplemented`.
- **Suggestion**: Update the M1 assertion predicates to recognize the negative OSStatus error codes returned when fronting cannot complete in non-interactive test sessions.

### [Minor] Finding 4: Incomplete Serialization of `effects.borderColor` and `niri.preset_column_widths`
- **What**: `borderColor` and `preset_column_widths` are parsed correctly, but omitted during `generateTOML()`.
- **Where**: `Sources/OmniCore/OmniConfig.swift:2043–2048`, `2107–2108`.
- **Why**: User configuration values are lost upon serializing to TOML.
- **Suggestion**: Add serialization for `border_color` in `[[rules.v2]]` and `preset_column_widths` in `[niri]`.

### [Minor] Finding 5: Stale Focus Restoration When Pre-Toggle Window is Destroyed
- **What**: `SpecialWorkspaceManager.removeWindow` does not clean up `previousFocusedNormalWindow`.
- **Where**: `Sources/OmniCore/SpecialWorkspaceManager.swift:178–199`.
- **Why**: If a window is destroyed while a scratchpad is active, closing the scratchpad leaves focus unassigned instead of falling back to another window on the active workspace.
- **Suggestion**: Add `SpecialWorkspaceManager.handleWindowDestroyed(wid:)` to clean up `previousFocusedNormalWindow`.

---

## 4. Adversarial Challenge & Stress Test Results

| Challenge | Attack Scenario | Actual Behavior | Result |
|-----------|-----------------|-----------------|--------|
| **Backdrop Panel Lifecycle** | Special workspace opened and closed across displays | No backdrop panel is ever created, rendered, or ordered | **FAIL (Finding 1)** |
| **TOML Roundtrip Idempotency** | Save -> load -> save cycle on `windowrulev2` | Rule count doubles on each roundtrip cycle | **FAIL (Finding 2)** |
| **Config Field Completeness** | Roundtrip config with custom `border_color` and `preset_column_widths` | Properties dropped on serialization | **FAIL (Finding 4)** |
| **Focus Restoration on Window Destroy** | Destroy normal focused window while scratchpad is open, then close scratchpad | Defensively ignored via guard, but focus is lost rather than falling back | **PASS (with Minor Finding 5)** |
| **Regex Caching & Concurrent Access** | 100 concurrent tasks evaluating rules against `WindowRuleV2Engine` | Mutex synchronization preserves map integrity without races | **PASS** |
| **Invalid Regex Fallback** | Unclosed brackets `[` and invalid regex patterns in rules | Gracefully falls back to substring search without throwing or crashing | **PASS** |
| **Empty Scratchpad Toggle** | Toggle non-existent / empty scratchpad name | State machine returns empty window list without mutating tiling trees | **PASS** |
| **Manhattan Distance Edge Detection** | Evaluate `.auto` slide direction near 4 screen edges | Correctly selects closest edge with bottom -> left -> right -> top priority | **PASS** |
| **Sanitization under NaN/Infinity** | Pass NaN dimensions and infinite coordinates to `WindowAnimationGeometry` | Safely clamped to valid positive dimensions and finite bounds | **PASS** |

---

## 5. Verified Claims Matrix

| Claim | Method | Verified Status |
|-------|--------|-----------------|
| Swift 6 Strict Concurrency Clean Build | `swift build` & `swift build -c release` | **PASS (0 warnings, 0 errors)** |
| M3 Unit & Challenger Tests Pass | `swift test --filter ...` (38 tests) | **PASS (38/38 passed)** |
| Directional Manhattan Edge Resolution | `AnimationStyleTests.testClosestMonitorEdgeDetection` | **PASS** |
| Dynamic Popin, Slide, SlideFade, Gnomed | `AnimationStyleTests.testMakeEntrance`, `testMakeExit` | **PASS** |
| Level 3 Stacking on Scratchpad Windows | Source inspection `LiveWindowManager.swift:2253` | **PASS** |
| Multi-Monitor Scratchpad Migration Math | `SpecialWorkspaceManagerTests.testMigrateRect` | **PASS** |
| WindowRuleV2 Regex Caching & Overrides | `WindowRuleV2Tests.testEngineSequentialOverrides` | **PASS** |
| WindowRuleV2 Layout Hooks | Source inspection `LiveWindowManager.swift:839–965` | **PASS** |
| Backdrop Dimming at Level 2 | Project grep & callgraph inspection | **FAIL (Unwired Facade)** |
| Config Roundtrip Idempotency | Code inspection `OmniConfig.swift:2078–2085, 2407` | **FAIL (Duplication)** |

---

## 6. Caveats
- No live display hardware / WindowServer SIP session was manipulated directly; tests and verification were conducted through unit tests, source inspection, and matrix mathematics.
- No other caveats.

---

## 7. Conclusion

**Verdict: `REQUEST_CHANGES`**

While Milestone M3 demonstrates excellent engineering across Swift 6 strict concurrency, Manhattan distance geometry calculation, regex caching, and layout engine hooks, it cannot be approved in its current state due to:
1. **Backdrop Dimming at Level 2 is an unwired facade**: `SpecialWorkspaceBackdropPanel` is declared but never instantiated or presented in `LiveWindowManager`.
2. **Config Roundtrip Duplication Defect**: Rules declared in `windowrulev2 = [...]` are duplicated into `[[rules.v2]]` tables on every serialization cycle.
3. **Full Project Test Suite Failures**: Running bare `swift test` fails with 5 assertion failures in `RestrictedSPIParityTests` and `Milestone1NegativeBoundaryChallengerTests`.

Once these items are remediated, Milestone M3 will be ready for re-review and certification.

---

## 8. Verification Method

To independently reproduce this review and verify findings:

1. **Verify Compilation**:
   ```bash
   swift build
   swift build -c release
   ```

2. **Verify M3 Test Suite**:
   ```bash
   swift test --filter AnimationStyleTests --filter WindowRuleV2Tests --filter SpecialWorkspaceManagerTests --filter OmniConfigM3Tests --filter Milestone3ChallengerStressTests
   ```

3. **Verify Full Test Suite Failure (Finding 3)**:
   ```bash
   swift test --no-parallel
   ```

4. **Verify Backdrop Panel Absence (Finding 1)**:
   ```bash
   grep -rn "SpecialWorkspaceBackdropPanel" Sources/
   ```
   Confirm that `SpecialWorkspaceBackdropPanel` only occurs in its declaration in `Sources/OmniCore/SpecialWorkspaceManager.swift:36` and has zero call sites across `Sources/OmniCore/LiveWindowManager.swift` and `Sources/omniblackd/`.

5. **Verify TOML Roundtrip Duplication (Finding 2)**:
   Inspect `Sources/OmniCore/OmniConfig.swift` lines 2078–2085 and line 2407.

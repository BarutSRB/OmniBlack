# Handoff Report: Milestone M3 Explorer 2 (Special Workspaces, Window Rules V2 & OmniConfig Integration)

- **Agent**: `teamwork_preview_explorer_m3_gen9_2`
- **Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_2`
- **Handoff Type**: Hard (Investigation complete, actionable architecture and implementation designs finalized)
- **Target Features**: Milestone M3 (Features 14, 15, 16)
- **Target Files**:
  - `Sources/OmniCore/SpecialWorkspaceManager.swift` (Feature 14)
  - `Sources/OmniCore/WindowRuleV2.swift` & `WindowRuleV2Engine.swift` (Feature 15)
  - `Sources/OmniCore/OmniConfig.swift` (Feature 16)
  - `Sources/OmniCore/LiveWindowManager.swift` (Integration)

---

## 1. Observation

1. **`OmniConfig.swift` Lexer, Parser & AST Architecture**:
   - `Sources/OmniCore/OmniConfig.swift:109-150`: Defines `TOMLValue` AST (`.string`, `.integer`, `.float`, `.boolean`, `.array`, `.table`, `.arrayTable`).
   - `Sources/OmniCore/OmniConfig.swift:758-772`: `TOMLParser.parse()` detects `[[path]]` as array tables and `[path]` as standard tables.
   - `Sources/OmniCore/OmniConfig.swift:835-877`: `parseArrayTablePath()` parses dotted keys such as `["rules", "v2"]` for `[[rules.v2]]`.
   - `Sources/OmniCore/OmniConfig.swift:1055-1090`: `appendArrayTableElement(at:in:)` recursively navigates nested tables and appends new tables to array tables.
   - `Sources/OmniCore/OmniConfig.swift:1431-1470`: `RuleConfig` currently only supports v1 rules (`float: [String]`, `ignore: [String]`, and `rules: [WindowRuleConfig]`). It has no support for `[[rules.v2]]` or `windowrulev2 = [...]`.
   - `Sources/OmniCore/OmniConfig.swift:1853-1955`: `OmniConfig.serialize()` serializes `[borders]`, `[animations]`, `[dwindle]`, `[rules]`, and `[[hotkeys]]`. It currently omits `[niri]`.
   - `Sources/OmniCore/OmniConfig.swift:2020-2222`: `OmniConfig.decode(from:)` deserializes `borders`, `dwindle`, `rules`, `hotkeys`, and `animations`. It currently lacks decoding for `[niri]` and `rules.v2`.

2. **WindowServer Stacking & Window Level SPIs**:
   - `Sources/OmniBridge/include/OmniBridge.h:308`: `CGError OmniBridge_TransactionSetWindowSystemLevel(void *txn, uint32_t wid, int32_t level);`.
   - `Sources/OmniBridge/OmniBridge.c:511-519`: Implements `OmniBridge_TransactionSetWindowSystemLevel` invoking private SkyLight SPI `s_fn_SLSTransactionSetWindowSystemLevel(txn, wid, level)`.
   - `Sources/OmniCore/WindowTransaction.swift:78-87`: Exposes `WindowTransactionContext.setSystemLevel(wid: UInt32, level: Int32)` directly within `WindowServerConnection.withTransaction`.
   - `Sources/OmniCore/WindowTransaction.swift:49-62`: Exposes `WindowTransactionContext.order(wid: UInt32, mode: WindowOrderMode, relativeTo: UInt32 = 0)`.
   - `Sources/OmniCore/Models.swift:262`: `WindowInfo.level: Int32` stores the window layer/level (normal tiled windows reside at `level = 0`, whereas floating scratchpads must reside at `kCGFloatingWindowLevel = 3`).

3. **Window Creation & Filtering in `LiveWindowManager.swift`**:
   - `Sources/OmniCore/LiveWindowManager.swift:743-833`: `handleWindowCreated(window:target:workspaceID:animated:)` runs `filterMatrix.evaluate(metadata: raw, bundleID: bundleID)` followed by `classifyWindowViaWindowServer(wid: window.id, fallback: decision)`.
   - If `.tile`, it inserts the window into `engine.insert(...)` and `niriEngine.addWindow(...)`.
   - If `.float`, it marks the window as floating in both engines.
   - It activates and focuses windows via `activateProcessAndWindow(pid:managed.info.owningPID, wid: window.id, spaceID: ws)`.
   - Currently, there is no `WindowRuleV2Engine` evaluation step to override workspace, floating, size, split ratio, column width, or focus stealing.

4. **Niri Layout Configuration & Centering**:
   - `Sources/OmniCore/NiriLayoutEngine.swift:26-57`: `NiriSettings` defines `gap: CGFloat`, `defaultWidth: ColumnWidth`, `centerMode: CenterFocusedColumn`, and `windowInset: CGFloat`.
   - `Sources/OmniCore/NiriColumn.swift:9-26`: `ColumnWidth` defines `.proportion(CGFloat)` and `.fixed(CGFloat)` with presets 1/3, 1/2, 2/3, 1/1.
   - `Sources/OmniCore/NiriRibbon.swift:9-16`: `CenterFocusedColumn` defines `.always`, `.onOverflow`, and `.never`.

5. **Hyprland Upstream Reference**:
   - `/Users/barut/OmniWM/Refrences/Hyprland/src/output/Monitor.cpp:1446-1452`: Evaluates `pWorkspace->m_isSpecialWorkspace` and calls `setSpecialWorkspace(pWorkspace, noFocus)`.
   - `/Users/barut/OmniWM/Refrences/Hyprland/src/output/Monitor.cpp:1542-1555`: `setSpecialWorkspaceVisualState(bool active)` controls `m_specialFade` and `m_specialDim` (`decoration:dim_special`).
   - `/Users/barut/OmniWM/Refrences/Hyprland/src/output/Monitor.cpp:1588-1594`: Restores focus to `m_activeWorkspace->getLastFocusedWindow()` when closing special workspace.
   - `/Users/barut/OmniWM/Refrences/Hyprland/src/output/Monitor.cpp:1613-1640`: Implements monitor stealing: when opening a special workspace on monitor B that was open on monitor A, it resets visual state on monitor A and recalculates monitor B.
   - `/Users/barut/OmniWM/Refrences/Hyprland/src/desktop/rule/Rule.hpp:13-37`: `eRuleProperty` enumerates `RULE_PROP_CLASS`, `RULE_PROP_TITLE`, `RULE_PROP_INITIAL_CLASS`, `RULE_PROP_INITIAL_TITLE`, `RULE_PROP_FLOATING`, `RULE_PROP_TAG`, `RULE_PROP_FULLSCREEN`, `RULE_PROP_ON_WORKSPACE`.

---

## 2. Logic Chain

1. **WindowServer Level Hierarchy for Scratchpads**:
   - In macOS WindowServer, tiled windows share `level = 0`. If scratchpads remain at `level = 0`, any click or focus event in a tiled window can surface that tiled window above the scratchpad, breaking the scratchpad paradigm.
   - Because `OmniBridge_TransactionSetWindowSystemLevel` binds to `SLSTransactionSetWindowSystemLevel`, OmniBlack can set `level = 3` (`kCGFloatingWindowLevel`) for scratchpad windows inside an atomic `SLSTransaction`.
   - This ensures scratchpad windows stay strictly above all tiled windows on that display until explicitly closed.

2. **Seamless Multi-Monitor Scratchpad Stealing**:
   - Hyprland's `Monitor.cpp` explicitly handles cross-monitor special workspace migration by withdrawing from the source monitor and showing on the target monitor.
   - For OmniBlack, `SpecialWorkspaceManager` tracks `workspace.displayID`. When `toggleSpecialWorkspace` is requested on Display B while currently visible on Display A, it withdraws the backdrop and windows on Display A, updates geometry to center on Display B, and presents the scratchpad on Display B.

3. **Backdrop Dimming Without AppKit Focus Stealing**:
   - An `NSPanel` with `styleMask = [.borderless, .nonactivatingPanel]`, `canBecomeKey = false`, and `level = NSWindow.Level(2)` sits right between tiled windows (level 0) and scratchpad windows (level 3).
   - This prevents window server focus stealing while rendering an obsidian dim layer (alpha 0.0 to 0.40) and providing click-to-dismiss behavior.

4. **Regex Caching & Performance**:
   - Evaluating regexes on every window creation or 120Hz compositor event introduces string parsing overhead if compiled ad-hoc.
   - A thread-safe `RegexCache` using `NSRegularExpression` with literal string fast-paths eliminates recompilation bottlenecks.

5. **OmniConfig Dual-Mode Parsing**:
   - Hyprland users frequently use both structured TOML and flat string arrays (`windowrulev2 = ["float, class:(...), title:(...)"]`).
   - Supporting both `[[rules.v2]]` table arrays and `windowrulev2 = [...]` string arrays in `OmniConfig.swift` provides complete syntax parity and flexible configuration authoring.

---

## 3. Caveats

1. **Window Exit Physics Hand-off**: Parameterized animation styles (`AnimationStyle.popin`, `.slide`) and exit physics (`dyingWindows`) are co-designed with Explorer M3-1 (`teamwork_preview_explorer_m3_gen9_1`). `SpecialWorkspaceManager` interfaces with these types cleanly.
2. **Backdrop Multi-Display Coordination**: Each physical display should have its own reusable `SpecialWorkspaceBackdropPanel` instance to prevent cross-display visual glitches in multi-monitor setups.
3. **Regex Syntax Flavors**: Swift's `NSRegularExpression` adheres to ICU regex syntax. Hyprland uses PCRE2/C++ std::regex. For standard patterns (`^...$`, `.*`, character classes), ICU and PCRE2 are identical.

---

## 4. Conclusion

- **Feature 14 (`SpecialWorkspaceManager`)**: Complete architecture designed with named scratchpads (`special:<name>`), WindowServer level stacking at floating level 3, backdrop dimming panel at level 2, display migration, and focus restoration to pre-toggle window.
- **Feature 15 (`WindowRuleV2Engine`)**: Complete architecture designed with `WindowRuleCriteria`, `WindowRuleEffects`, `WindowRuleV2`, thread-safe `RegexCache`, Hyprland string rule parser, and override hooks into `LiveWindowManager`, `DwindleLayoutEngine`, and `NiriLayoutEngine`.
- **Feature 16 (`OmniConfig Integration`)**: Complete TOML schema designed with `NiriConfig`, `[[rules.v2]]` table arrays, and `windowrulev2 = [...]` string arrays, fully backward compatible with existing config parsing and serialization.
- Comprehensive analysis, code designs, and verification strategies have been written to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_2/analysis.md`.

---

## 5. Verification Method

1. **Compile Verification**:
   ```bash
   swift build -c release -Xswiftc -strict-concurrency=complete
   ```
   *Expected outcome*: 0 errors, 0 warnings under Swift 6 strict concurrency mode.

2. **OmniConfig TOML Parsing & Round-trip Test**:
   ```bash
   swift test --filter OmniConfigTests
   ```
   *Verify*:
   - Parse TOML containing `[niri]`, `[[rules.v2]]`, and `windowrulev2 = [...]`.
   - Verify all fields deserialize into `OmniConfig`.
   - Verify `config.serialize()` round-trips identically.

3. **SpecialWorkspaceManager Test**:
   ```bash
   swift test --filter SpecialWorkspaceManagerTests
   ```
   *Verify*:
   - Window level is elevated to `3` on open, demoted to `0` on close.
   - `onFocusRestore` receives original focused window ID.
   - Multi-monitor toggle migrates scratchpad from display A to display B.

4. **WindowRuleV2Engine Test**:
   ```bash
   swift test --filter WindowRuleV2Tests
   ```
   *Verify*:
   - Regex matching against bundle ID, app name, and title.
   - Rule merging precedence (later rules override earlier ones).
   - Hyprland string rule parsing (`"float, class:(^kitty$), title:(^term$)"`).

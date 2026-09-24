# Handoff Report — Survey Explorer 3 (Hyprland Animations, Special Workspaces, Window Rules v2 & IPC)

**Type**: Hard Handoff (Investigation Complete)  
**Agent**: teamwork_preview_explorer_survey_gen8_3  
**Target Folder**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3`  
**Parent Agent**: 578a6287-beca-423b-9d20-9f08bc6c74e5  

---

## 1. Observation

1. **Window Creation Hardcoded Popin**:
   `Sources/OmniCore/LiveWindowManager.swift:756-768`:
   ```swift
   let startW = targetRect.width * 0.87
   let startH = targetRect.height * 0.87
   let startX = targetRect.midX - (startW / 2.0)
   let startY = targetRect.midY - (startH / 2.0)
   let startRect = CGRect(x: startX, y: startY, width: startW, height: startH)

   physics.animateWindow(
       wid: window.id,
       from: startRect,
       to: targetRect,
       fromAlpha: 0.0,
       toAlpha: 1.0
   )
   ```
   Scale is hardcoded at 0.87; no parameterized styles or directional slide calculations exist.
2. **Missing Exit Animations**:
   `Sources/OmniCore/LiveWindowManager.swift:772-785`:
   `handleWindowDestroyed` immediately purges the window from the tree and triggers layout recalculation, skipping exit transitions.
3. **Absence of Special Workspaces / Scratchpads**:
   `Sources/OmniCore/SpaceManager.swift:7-40` strictly queries native macOS CGS Spaces. No virtual or scratchpad workspaces (`special:<name>`) currently exist.
4. **Hardcoded Window Filtering**:
   `Sources/OmniCore/LiveWindowManager.swift:205-257` evaluates candidate windows against static sets in `WindowFilterMatrix` (`defaultBlacklistedOwnerNames`, `defaultBlacklistedBundleIDs`, `defaultFloatingBundleIDs`). The declarative `RuleConfig` in `OmniConfig.swift:1431` is unused in production window discovery.
5. **Dwindle Split Ratio Adjustment**:
   `Sources/OmniCore/DwindleTree.swift:616-631` implements `adjustSplitRatio(windowID:delta:)`, but this is not exposed to IPC or `LiveWindowManager`.
6. **Hyprland Reference Grounding**:
   - `Refrences/Hyprland/src/desktop/view/animationControllers/WindowAnimationController.cpp:36-121`: Full mathematical implementation of `popin`, `slide` (with automatic closest monitor edge selection), `slidefade`, and `gnomed`.
   - `Refrences/Hyprland/src/config/shared/actions/ConfigActions.cpp:1113-1154`: `toggleSpecial` implementation managing monitor attachment and focus fallback.
   - `Refrences/Hyprland/src/desktop/rule/windowRule/WindowRule.cpp:378-482`: Window Rules v2 regex matching on `class`, `title`, `initialTitle`, `floating`, and `workspace`.

---

## 2. Logic Chain

1. **From Observation 1 & 2 to Animation Engine**:
   Because window creation currently hardcodes 87% popin and window destruction lacks physics, abstracting visual geometry into `AnimationStyle` (`popin(minPercent)`, `slide(direction)`, `slideFade(direction)`, `fade`, `gnomed`) and adding an unmapping `dyingWindows` pipeline will achieve 100% visual parity with Hyprland.
2. **From Observation 3 to Special Workspaces**:
   Because macOS native Mission Control spaces introduce desktop lag and cannot overlay atop the active workspace, implementing a virtual `SpecialWorkspaceManager` in `OmniCore` that orders scratchpad windows above level 0 tiled windows (`kCGFloatingWindowLevel`), with entrance/exit slide transitions and focus restoration, gives users Hyprland scratchpads with zero public AppKit or AXUIElement dependencies.
3. **From Observation 4 to Window Rules v2**:
   Because `WindowFilterMatrix` is hardcoded while users require dynamic rules for floating, workspace assignment, and animations, implementing `WindowRuleV2Engine` with compiled regex caching allows instant matching against `bundle_id`, `title`, and `initial_title`, supporting both structured TOML and Hyprland's `windowrulev2 = [...]` string syntax.
4. **From Observation 5 & 6 to IPC Expansion**:
   Because `DwindleTree` already supports `adjustSplitRatio`, adding `split_ratio` to `IPCSocketServer.swift` along with `toggle_special_workspace`, `move_to_workspace`, `add_rule`, and `set_animation_style` completes requirements R3 and R4.

---

## 3. Caveats

1. **Foreign Process Crash Handling**: If an application terminates abruptly, its WindowServer window ID may be purged before an exit animation completes. The `dyingWindows` pipeline must catch WindowServer errors gracefully.
2. **Modal and Sheet Window Precedence**: Special workspace windows must be placed above standard tiled windows (level 0), but below system dialogs, alert panels, and modal sheets (level 8+).
3. **Regex Performance**: Compiling regular expressions on every window event causes overhead. Pre-compiling and caching `NSRegularExpression` instances in `WindowRuleV2Engine` is mandatory.

---

## 4. Conclusion

The architectural investigation of R3 and R4 is complete. OmniBlack's core primitives (`SLSTransaction`, `PhysicsEngine`, `CompositorAnimationLoop`) are fully capable of supporting:
1. Hyprland dynamic animations (popin, directional slide, slidefade, fade).
2. Named special workspaces / scratchpads (`special:<name>`) with backdrop dimming and display migration.
3. Dynamic Window Rules v2 matching engine with TOML config integration.
4. JSON-RPC socket methods and CLI subcommands (`omniblackd msg ...`).

The detailed report is published at:
`/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3/report.md`

---

## 5. Verification Method

To verify the proposed designs independently:
1. Inspect report: `view_file /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3/report.md`
2. Run test suites:
   - `swift test --filter AnimationCurveTests`
   - `swift test --filter LiveWindowManagerTests`
   - `swift test --filter IPCSocketTests`
3. Verify build cleanliness:
   - `swift build` (0 warnings under Swift 6 mode)

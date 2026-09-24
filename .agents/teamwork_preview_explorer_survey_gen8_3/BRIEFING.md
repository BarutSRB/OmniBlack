# BRIEFING — 2026-09-21T06:37:35Z

## Mission
Investigate R3 and R4: Hyprland dynamic animations, special workspaces / scratchpads, dynamic window rules v2 matching engine, and CLI / IPC socket commands for OmniBlack.

## 🔒 My Identity
- Archetype: teamwork_preview_explorer
- Roles: Explorer, Investigator, Synthesizer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3
- Original parent: 578a6287-beca-423b-9d20-9f08bc6c74e5
- Milestone: Survey Gen8 R3 & R4

## 🔒 Key Constraints
- Read-only investigation — do NOT implement / modify source code in Sources/ or Tests/
- Strict adherence to API Selection Hierarchy: Restricted (1st) > Private (2nd) > Public (3rd, fully avoid)
- Swift 6 strict concurrency compliance (.swiftLanguageMode(.v6) / -strict-concurrency=complete)
- Zero stub policy in design proposals
- Atomic operations via SLSTransaction
- Communicate back to parent agent via send_message with caller id 578a6287-beca-423b-9d20-9f08bc6c74e5

## Current Parent
- Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `/Users/barut/OmniWM/Refrences/Hyprland/src/animation/` (`AnimationManager.cpp`, `WorkspaceAnimationController.cpp`)
  - `/Users/barut/OmniWM/Refrences/Hyprland/src/desktop/view/animationControllers/WindowAnimationController.cpp`
  - `/Users/barut/OmniWM/Refrences/Hyprland/src/output/Monitor.cpp` (`setSpecialWorkspace`, `setSpecialWorkspaceVisualState`)
  - `/Users/barut/OmniWM/Refrences/Hyprland/src/config/shared/actions/ConfigActions.cpp` (`toggleSpecial`)
  - `/Users/barut/OmniWM/Refrences/Hyprland/src/desktop/rule/windowRule/` (`WindowRule.hpp/cpp`, `WindowRuleEffectContainer.hpp`, `WindowRuleApplicator.cpp`)
  - `/Users/barut/OmniWM/Refrences/niri/niri-ipc/src/lib.rs` (column operations, ribbon actions)
  - `Sources/OmniCore/` (`AnimationCurve.swift`, `PhysicsEngine.swift`, `CompositorAnimationLoop.swift`, `WindowVisualTransform.swift`, `OmniConfig.swift`, `IPCSocketServer.swift`, `LiveWindowManager.swift`, `DwindleTree.swift`)
  - `Sources/omniblackd/main.swift`
- **Key findings**:
  - Animations: Current OmniBlack has 5D spring physics and bezier solvers, but lacks formal `AnimationStyle` enum (`popin(minPercent)`, `slide(direction)`, `slidefade(direction)`, `fade`, `gnomed`). Currently only hardcodes 87% scale popin for window creation; unmapping has no exit animations.
  - Special Workspaces: Does not exist in OmniBlack. Needs a `SpecialWorkspaceManager` in `OmniCore` supporting named scratchpads (`special:<name>`), stacking over active space with optional dim layer, `toggleSpecialWorkspace`, and `moveToSpecialWorkspace`.
  - Window Rules v2: Currently only hardcoded `WindowFilterMatrix` and basic unused `RuleConfig`. Needs a full `WindowRuleV2Engine` supporting regex criteria (`app_id`, `title`, `initial_title`, `floating`, `workspace`, etc.) and static/dynamic effects (`floating`, `workspace`, `size`, `position`, `center`, `animation`, `opacity`, `border_color`, etc.).
  - IPC: `IPCSocketServer` handles 15 commands, but needs expansion for special workspaces (`toggle_special_workspace`, `move_to_workspace`), split ratio (`split_ratio`), window rules (`add_rule`, `get_rules`), animations (`set_animation_style`), and Niri ribbon actions.
- **Unexplored areas**: None for this survey scope.

## Key Decisions Made
- Structuring `report.md` with deep mathematical, architectural, and code-level designs for all 4 subsystems.
- Ensuring proposed designs adhere strictly to Restricted > Private > Public SPI hierarchy, Swift 6 concurrency, and atomic `SLSTransaction` batching.

## Artifact Index
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3/DISPATCH.md — Task assignment and context
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3/progress.md — Liveness heartbeat
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3/BRIEFING.md — Situational awareness
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3/report.md — Comprehensive investigation report

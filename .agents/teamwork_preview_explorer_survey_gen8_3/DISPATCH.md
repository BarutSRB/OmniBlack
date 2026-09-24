# DISPATCH — Survey Explorer 3 (Hyprland Animations, Special Workspaces & Window Rules v2 & IPC)

## Identity
- Role: Hyprland Subsystems & IPC Explorer
- Archetype: teamwork_preview_explorer
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3
- Parent Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5

## Mission & Scope
Investigate requirements R3 and R4 of ORIGINAL_REQUEST.md (§2026-09-21T06:31:06Z):
1. Study `/Users/barut/OmniWM/Refrences/Hyprland` for:
   - Dynamic animations: popin (scale/alpha), slide (from direction / edge / ribbon), fade, bezier and spring curves.
   - Special workspaces / scratchpads: toggleable scratchpads, animation transitions, stacking.
   - Window rules v2: matching syntax (app_id / class, title, initialTitle, floating, etc.), property overrides (floating, size, workspace, animation, etc.).
2. Inspect current OmniBlack implementations:
   - `Sources/OmniCore/AnimationCurve.swift`, `PhysicsEngine.swift`, `CompositorAnimationLoop.swift`, `WindowVisualTransform.swift`.
   - `Sources/OmniCore/OmniConfig.swift` (TOML parser), `IPCSocketServer.swift` (JSON-RPC), `main.swift`.
3. Produce a structured report at `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3/report.md` with:
   - Animation engine extensions needed for slide, popin, and scratchpad transitions.
   - Design of Window Rules v2 matching engine and config integration in `OmniConfig.swift`.
   - Design of Scratchpad / Special Workspace manager in `OmniCore`.
   - Extended JSON-RPC socket commands and CLI subcommands (`omniblackd msg ...`).

## 2026-09-21T06:33:16Z
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (§2026-09-21T06:31:06Z) and /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3/DISPATCH.md.
Investigate requirements R3 and R4:
1. Study /Users/barut/OmniWM/Refrences/Hyprland (animations, popin/slide/fade curves, special workspaces / scratchpads, window rules v2).
2. Inspect current OmniBlack implementations in Sources/OmniCore (AnimationCurve, PhysicsEngine, CompositorAnimationLoop, OmniConfig, IPCSocketServer) and Sources/omniblackd.
3. Design Hyprland-grade dynamic animations (popin, slide), special workspaces / scratchpads, dynamic window rules v2 matching engine, and CLI / IPC socket commands.
4. Write a thorough investigation report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_3/report.md and send a completion message with summary.

# Dispatch: Explorer M3-2 (SpecialWorkspaces, WindowRuleV2 & Config Integration)

- Milestone: Milestone M3 (Features 14, 15, 16)
- Target:
  - `SpecialWorkspaceManager`: named scratchpads, level stacking at floating level above tiled windows, show/hide toggle transitions, backdrop dimming, display migration, focus restoration.
  - `WindowRuleV2Engine` & `WindowRuleV2`: regex caching, criteria evaluation, property override resolution.
  - `OmniConfig.swift`: TOML parser/serializer extensions for `[[rules.v2]]`, `windowrulev2 = [...]`, and `[niri]` settings.
- User Request: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T03:40:31Z)
- Project Roadmap: /Users/barut/OmniBlack/PROJECT.md
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_2

## 2026-09-22T04:01:28Z
You are teamwork_preview_explorer_m3_gen9_2.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_2
Authoritative user request: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T03:40:31Z)
Authoritative feature roadmap: /Users/barut/OmniBlack/PROJECT.md
Priority Reference: /Users/barut/OmniBlack/docs/macosspacesrev/

Task:
Design Special Workspace Manager, Window Rule V2 Engine, and OmniConfig integration for Milestone M3 (Features 14, 15, 16).

Specific Objectives:
1. Inspect Sources/OmniCore/OmniConfig.swift to see how TOML is parsed and serialized, and how to extend it for `[[rules.v2]]`, `windowrulev2 = [...]`, and `[niri]` settings.
2. Design `SpecialWorkspaceManager`:
   - Manage named scratchpads (`special:<name>`).
   - WindowServer level stacking at floating level (e.g. `kCGFloatingWindowLevel = 3`) above tiled windows (`level = 0`).
   - Slide/popin toggle transitions, backdrop dimming panel, display migration, and focus restoration to the previously focused window.
3. Design `WindowRuleV2Engine`:
   - Regex-backed compilation and evaluation cache.
   - Matching against window properties upon window creation and state updates.
   - Override application to layout engines (Dwindle and Niri).
4. Formulate implementation plan and write your findings to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_2/analysis.md` and handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_2/handoff.md`.
5. Send a brief message back when complete.

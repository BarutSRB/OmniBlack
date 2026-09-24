# BRIEFING — 2026-09-22T04:05:40Z

## Mission
Design Special Workspace Manager, Window Rule V2 Engine, and OmniConfig integration for Milestone M3 (Features 14, 15, 16).

## 🔒 My Identity
- Archetype: explorer
- Roles: investigation, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_2
- Original parent: 9200cf59-708f-4c5d-b05b-8e2687eddf63
- Milestone: Milestone M3 (Features 14, 15, 16)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement production code
- Swift 6 strict concurrency checks (.swiftLanguageMode(.v6) / -strict-concurrency=complete)
- Zero Stub Policy: designs must be complete, functional, and rigorously detailed
- API Selection Hierarchy: Restricted API -> Private API (SkyLight/CGS/SLS) -> Public API (avoid)
- Atomic operations via SLSTransaction

## Current Parent
- Conversation ID: 9200cf59-708f-4c5d-b05b-8e2687eddf63
- Updated: 2026-09-22T04:01:28Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniCore/OmniConfig.swift` (TOML parser, serializer, AST, decode)
  - `Sources/OmniCore/LiveWindowManager.swift` (window creation, filtering, focus SPIs)
  - `Sources/OmniCore/WindowTransaction.swift` & `Sources/OmniBridge/` (level stacking, transforms, ordering)
  - `Sources/OmniCore/NiriLayoutEngine.swift`, `NiriColumn.swift`, `NiriRibbon.swift`
  - `Sources/OmniCore/DwindleLayoutEngine.swift`, `DwindleNode.swift`, `DwindleTree.swift`
  - `Sources/OmniCore/PhysicsEngine.swift` (5D window physics frame, spring states)
  - `Sources/OmniUI/HardwareBorderWindow.swift`, `DesktopShellWindow.swift`
  - `/Users/barut/OmniWM/Refrences/Hyprland/` (special workspaces, window rules v2)
  - `docs/macosspacesrev/` (WindowServer level stacking, spaces transitions)
- **Key findings**:
  - `SLSTransactionSetWindowSystemLevel` dynamically available in `OmniBridge_TransactionSetWindowSystemLevel` to elevate scratchpads to level 3.
  - Backdrop dimming panel can be implemented as borderless, non-activating `NSPanel` at level 2 without AppKit focus disruption.
  - Hyprland's `Monitor.cpp` multi-monitor stealing pattern enables display migration for scratchpads.
  - Regex-backed `WindowRuleV2Engine` with thread-safe `RegexCache` handles both table `[[rules.v2]]` and string `windowrulev2 = [...]` syntax.
  - `OmniConfig.swift` can cleanly incorporate `NiriConfig`, `[[rules.v2]]`, and `windowrulev2 = [...]`.
- **Unexplored areas**: None for M3-2 scope.

## Key Decisions Made
- Designed `SpecialWorkspaceManager` with named scratchpads, level 3 stacking, backdrop dimming at level 2, display migration, and focus restoration.
- Designed `WindowRuleV2Engine` with regex caching, criteria evaluation, effect merging, and layout engine overrides.
- Extended `OmniConfig` with `NiriConfig`, `RuleConfig.rulesV2`, and `RuleConfig.windowRuleV2Strings`.
- Produced comprehensive `analysis.md` and 5-component `handoff.md`.

## Artifact Index
- `DISPATCH.md` — Dispatch instructions
- `BRIEFING.md` — Persistent working memory
- `progress.md` — Liveness heartbeat
- `analysis.md` — Architectural specification and detailed design
- `handoff.md` — 5-component handoff report

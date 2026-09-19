# BRIEFING — 2026-09-19T02:08:30Z

## Mission
Investigate legacy multi-border tracking dictionaries, unfocused border creation paths, and recommend complete removal to ensure zero background surfaces (M2).

## 🔒 My Identity
- Archetype: explorer
- Roles: Codebase Explorer (Multi-Border Paths & Dictionaries Audit)
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_2
- Original parent: 6616cef2-7460-4c15-b7ab-c3558ea04b5d
- Milestone: M2 (Strict Single-Border Enforcement)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Swift 6 strict concurrency checks (.swiftLanguageMode(.v6) / -strict-concurrency=complete)
- Zero stub policy in production paths
- Adhere strictly to API Selection Hierarchy (Restricted > Private > Public)
- Exact source citations (file path, line numbers, function/type names)

## Current Parent
- Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d
- Updated: not yet

## Investigation State
- **Explored paths**: `Sources/OmniUI/HardwareBorderManager.swift`, `Sources/OmniUI/HardwareBorderView.swift`, `Sources/omniblackd/main.swift`, `Sources/OmniCore/LiveWindowManager.swift`, `Sources/OmniCore/CompositorAnimationLoop.swift`, `Tests/OmniCoreTests/Phase4Tests.swift`, git log & diffs.
- **Key findings**:
  1. `managedBorders: [UInt32: HardwareBorderWindow]` was removed from `HardwareBorderManager.swift`, leaving zero multi-border tracking dictionaries in `Sources/`.
  2. Vestigial method `setPersistentBorder(for:frame:isFocused:)` remains in `HardwareBorderManager.swift:186-190` with zero callers; should be removed.
  3. Vestigial `--multi-border` CLI flag and `CLIConfig.singleBorderOnly = false` remain in `omniblackd/main.swift` (lines 27, 87-88, 159, 475, 481); should be removed.
  4. In `main.swift:694-699`, `wm.onFocusChanged` calls `refreshFocusedWindowFrame()` instead of transferring focus to `wid` or calling `unfocusActiveWindow()` on `wid == 0`.
  5. In `HardwareBorderManager.swift:315-316`, `handleAppActivated` exits early when `pid <= 0` without ordering out the border on focus loss.
  6. In `LiveWindowManager.swift:765-767`, destroying the focused window sets `focusedWindowID = nil` without notifying `onFocusChanged?(0, nil, nil)`.
- **Unexplored areas**: None; full audit complete.

## Key Decisions Made
- Confirmed strict single border invariant architecture: exactly one `HardwareBorderWindow` instance in `activeBorderWindow`, reused across focus shifts via movement group detachment/re-attachment, and ordered out when focus is lost.
- Formulated concrete remediation steps and code proposals for `HardwareBorderManager.swift`, `omniblackd/main.swift`, and `LiveWindowManager.swift`.

## Artifact Index
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_2/BRIEFING.md — Persistent working memory
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_2/progress.md — Liveness heartbeat and progress
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_2/handoff.md — 5-component handoff report

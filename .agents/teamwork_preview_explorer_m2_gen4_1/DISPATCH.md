# DISPATCH — Explorer 1 for Milestone M2

## Identity
- Role: Codebase Explorer (HardwareBorderManager Single Border Enforcement)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_1
- Parent Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d

## Task
You are an Explorer. You are READ-ONLY. DO NOT modify any code files.
Investigate the codebase for Milestone M2: Strict Single-Border Enforcement (Zero Background Surfaces - R2).
Read:
- /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (entry timestamp 2026-09-19T01:19:40Z)
- /Users/barut/OmniBlack/AGENTS.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_4/PROJECT.md

Specifically explore:
1. `Sources/OmniUI/HardwareBorderManager.swift` and `Sources/OmniUI/HardwareBorderWindow.swift`.
2. How `singleBorderOnly` is configured and used.
3. How `HardwareBorderWindow` instances are allocated and managed.
4. Verify that exactly one `HardwareBorderWindow` exists in WindowServer, tracking the currently focused window.
5. Check what happens when focus is lost (e.g. `focusedWindowID == nil` or focus moves to an untracked/nil window): verify it orders out the single border window.

Write your analysis and recommendations to:
`/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_1/handoff.md`.
Report back via send_message.

## 2026-09-19T02:06:13Z
You are teamwork_preview_explorer_m2_gen4_1. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_1.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_1/DISPATCH.md and /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md.
Investigate HardwareBorderManager.swift and HardwareBorderWindow.swift, singleBorderOnly enforcement, single border window lifecycle, and ordering out when focus is lost.
Write handoff.md and report back via send_message.

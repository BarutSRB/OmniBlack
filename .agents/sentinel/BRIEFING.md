# BRIEFING — 2026-09-23T17:37:55Z

## Mission
Implement OmniBlack's missing components and critical path to achieve True Hyprland/niri compositor parity on macOS 27.2 (26B5091g, arm64e) as a privileged client leveraging Universal Ownership (`com.apple.private.skylight.universal-owner`), utilizing Ghidra analysis of private frameworks, docs, and strict API hierarchy constraints with a very large team of agents.

## 🔒 My Identity
- Archetype: sentinel
- Working directory: /Users/barut/OmniBlack/.agents/sentinel
- Orchestrator: 58d22b54-4539-42cc-8774-3e7afe862f57 (teamwork_preview_orchestrator_12)
- Victory Auditor: 4ae7cbc0-6e3f-44f0-9183-8960099b5aed (teamwork_preview_victory_auditor_8)
- Active Orchestrator: 5bcbb18d-01b7-448a-aa02-9b8957255059 (teamwork_preview_orchestrator_13)
- Victory Auditor: c55f1b01-a170-468c-abf3-db95343cfe0c (teamwork_preview_victory_auditor_9)
- Active Orchestrator: 565f5b08-a2b9-4eba-b97b-1ee30c3d883a (teamwork_preview_orchestrator_14)
- Victory Auditor: 63034966-f256-45c9-8866-43301972b165 (teamwork_preview_victory_auditor_10)
- Active Orchestrator: f674c174-2d29-4a10-bbff-c21e2aec6079 (teamwork_preview_orchestrator_15)

## 🔒 Key Constraints
- No technical decisions — relay only
- Victory Audit is MANDATORY before reporting completion
- Must not write code, analyze problems, or make technical decisions
- Strict adherence to API Selection Hierarchy (Restricted > Private > Public SPIs)
- Swift 6 strict concurrency compliance and zero-stub policy
- Zero public Accessibility API calls (`kAXSizeAttribute`, `AXUIElementSetAttributeValue`, and `OmniBridge_SetWindowSize` strictly banned)
- Atomic/grouped multi-window resizes without blocking main compositor thread
- Leave sizing (#3) untouched per explicit user instructions
- Eliminate snap-and-reverse layout transitions and lock deadlocks for 120Hz animations
- Implement push event stream & IPC architecture (R1)
- Window-specific raise & target activation (R2)
- Symbolic-hotkey & native compositor disarm (R3)
- Event tap extension & chord engine (R4)
- Multi-monitor display persistence & arrangement (R5)
- Hardware window snapshotting & visual ghosting (R6)
- Shell surfaces, exclusive struts & layer abstraction (R7)
- Server-side focus-follows-mouse & pointer warp (R8)
- Power, idle, and session management (R9)
- Effect parity & server-side shading (R10)
- Architecture, strict concurrency & zero stub policy (R11)
- External compositor boundary (no in-process code injection)
- Resolve pre-existing failures (26 issues in M3 challenger exit physics / reentrancy) to ensure green suite status

## User Context
- **Last user request**: Server restart received. Resumed teamwork execution: inspected orchestrator 15, revived orchestrator with resume directive, rescheduled sentinel crons (task-258, task-260).
- **Pending clarifications**: none
- **Delivered results**: [In progress under orchestrator_15: Phase 1 complete, M1 complete, M2 in flight]

## Project Status
- **Phase**: in progress
- **Route**: General (teamwork_preview_orchestrator)
- **Active Tasks**: task-258 (Progress reporting cron `*/8 * * * *`), task-260 (Liveness check cron `*/10 * * * *`)
- **Active Subagents**: f674c174-2d29-4a10-bbff-c21e2aec6079 (teamwork_preview_orchestrator_15)

## Victory Audit Status
- **Triggered**: no
- **Verdict**: pending
- **Retry count**: 0

## Artifact Index
- /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md — Authoritative User Request
- /Users/barut/OmniBlack/.agents/sentinel/BRIEFING.md — Sentinel persistent memory
- /Users/barut/OmniBlack/.agents/sentinel/handoff.md — Sentinel handoff log
- /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_15/plan.md — Orchestrator plan
- /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_15/progress.md — Orchestrator progress

## 2026-09-19T07:54:51Z
You are teamwork_preview_explorer_m3_3.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_3
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z, requirement R3), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Inspect Sources/OmniCore/IPCSocketServer.swift and CLI commands in Sources/omniblackd/main.swift.

OBJECTIVE:
Design the complete specification for IPC Animation Control & Query (Feature 22):
1. `get_state` command extension:
   - Include animation status in JSON response:
     - `animations_enabled: Bool`
     - `motion_policy_state: { reduce_motion, is_universal_owner, no_animations_flag, effective_enabled }`
     - `compositor: { is_running, is_idle, idle_duration_ms, active_springs_count }`
     - `border: { active, target_wid, order, rim_color, width }`
2. `set_animations` IPC command:
   - Parameters: `enabled: Bool?`, `window_move: String?`, `overview: String?`, etc.
   - Dynamic mutation of live runtime animation settings without restarting daemon.
3. CLI `omniblackd msg` integration:
   - Document CLI usage: `omniblackd msg get_state`, `omniblackd msg set_animations enabled false`.
4. IPC Integration test design:
   - Test `get_state` schema and response parsing.
   - Test `set_animations` command execution, mutation of state, and response confirmation.

SCOPE BOUNDARIES:
Read-only exploration and design. Do NOT modify source files. Write ONLY to your working directory.

OUTPUT REQUIREMENTS:
Write your full design specification to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_3/spec.md and provide a summary in handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e.

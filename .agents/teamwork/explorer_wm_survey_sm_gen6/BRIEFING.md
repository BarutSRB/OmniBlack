# BRIEFING — 2026-09-27T18:35:00Z

## Mission
Comprehensive Stage Manager reverse engineering survey across Dock, WindowManager, WindowManagement, and docs/05_windowmanager/.

## 🔒 My Identity
- Archetype: explorer
- Roles: reverse engineering, system introspection, architecture analysis, gap audit
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_sm_gen6
- Original parent: fb22fb65-2d16-482b-aeda-25c559016aa8
- Milestone: Stage Manager Reverse Engineering Survey

## 🔒 Key Constraints
- Read-only investigation — do NOT implement or modify production code
- Adhere strictly to OmniBlack API Selection Hierarchy (Restricted SPI > Private API > Public API)
- External Compositor Boundary principles
- .agents/teamwork/ holds only metadata (plans, progress, handoffs, reports)

## Current Parent
- Conversation ID: fb22fb65-2d16-482b-aeda-25c559016aa8
- Updated: 2026-09-27T18:27:02Z

## Investigation State
- **Explored paths**:
  - `/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager`
  - `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`
  - `/System/Library/PrivateFrameworks/WindowManagement.framework`
  - `/System/Library/PrivateFrameworks/WindowManager.framework`
  - `/System/Library/PrivateFrameworks/SkyLight.framework`
  - `docs/05_windowmanager/` (all 10 documentation files)
- **Key findings**:
  - WindowManagerAgent ECS architecture: 30+ Stage Manager components and modifiers.
  - Fluid spring empirical parameters: Position response = 0.380s, Alpha response = 0.300s, Damping ratio = 1.000 (critically damped), epsilons = 1.0pt, 0.001, 0.01.
  - SkyLight gesture event decoding: `_SLSEventRecordGetStagePressure` (+0xa8) and `_SLSEventRecordGetTransitionProgress` (+0xa4) on Type 29, Subtype 32.
  - `_WMWindowShadowProperties`: 20-field multi-tier inner/outer rim shadow model.
  - Audited `docs/05_windowmanager/`: identified necessary updates for shadow properties, ECS topology, and exact spring responses.
- **Unexplored areas**: None within the scope of this survey.

## Key Decisions Made
- Disassembled SkyLight machine code directly to verify low-level event record offsets.
- Interrogated WindowManager exported getters to obtain true empirical spring parameters.
- Formulated clean-room compositor implementation blueprint for OmniBlack.
- Authored comprehensive survey report (`survey_report.md`) and 5-component handoff (`handoff.md`).

## Artifact Index
- `DISPATCH.md` — record of dispatch messages
- `progress.md` — liveness heartbeat and progress tracking
- `survey_report.md` — comprehensive reverse engineering survey report
- `handoff.md` — 5-component handoff report

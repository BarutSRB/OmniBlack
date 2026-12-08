# BRIEFING — 2026-09-26T03:29:00Z

## Mission
Analyze target macOS binaries (WindowManager.framework, SkyLight.framework, Dock.app, WindowServer) via binary inspection tools, recover SPIs (CGS/SLS/WM*), Objective-C/Swift class hierarchies, Stage Manager internals, and required entitlements, and design the complete specification and outline for docs/05_windowmanager/.

## 🔒 My Identity
- Archetype: explorer
- Roles: binary disassembly, symbol recovery, interface extraction, architecture synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_binaries_1
- Original parent: 4217235b-c413-49fe-898b-edc142c80e14
- Milestone: WindowManager Reverse Engineering Survey

## 🔒 Key Constraints
- Read-only investigation — do NOT implement production code
- External Compositor Boundary — stay outside application address space
- API Priority: Restricted > Private > Public
- Write only to working directory (/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_binaries_1/)

## Current Parent
- Conversation ID: 4217235b-c413-49fe-898b-edc142c80e14
- Updated: 2026-09-26T03:29:00Z

## Investigation State
- **Explored paths**:
  - `/System/Library/CoreServices/WindowManager.app` (active daemon PID 636, `com.apple.WindowManager.agent`)
  - `/System/Library/CoreServices/Dock.app` (`com.apple.Dock.agent`, `com.apple.dock.server`, `com.apple.dock.spaces`)
  - `/System/Library/PrivateFrameworks/WindowManagement.framework` (core Objective-C wire and model layer)
  - `/System/Library/PrivateFrameworks/WindowManager.framework` (Swift 6 client framework, 4587 exports)
  - `/System/Library/PrivateFrameworks/SkyLight.framework` (`SLSSpaceWindowManager`, `SLSTransaction*`, magic 0x776d)
  - `/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer`
- **Key findings**:
  - Discovered dedicated 13.4MB daemon `WindowManager.app` running as `com.apple.WindowManager.agent`.
  - Recovered exact BoardServices domain `com.apple.windowmanager`, endpoint `com.apple.windowmanager.app-service`.
  - Recovered all 31 `WMWindowTransactionAction` types and verified them via runtime factory execution.
  - Recovered all 21 bitmask flags of `WMWindowPropertySnapshot._validProperties` via assembly disassembly.
  - Recovered all 20 `WMWindowTilingPosition` enums and contents gravities.
  - Recovered SkyLight `SLSSpaceWindowManager` bridge, `SLSDisconnectWindowManager` (magic 0x776d), and `SLSEventRecordGetStagePressure` (event 29, subtype 32, offset 0xa8).
  - Designed complete 8-module specification for `docs/05_windowmanager/`.
- **Unexplored areas**: None for survey scope. Implementation of C headers and docs delegated to downstream agents.

## Key Decisions Made
- Deployed native Objective-C/C runtime introspection probes to extract verified types and bitmasks rather than static guessing.
- Structured `docs/05_windowmanager/` into 8 modular topics aligning with OmniBlack's API hierarchy and compositor boundary.

## Artifact Index
- survey_binaries_report.md — Comprehensive binary reverse-engineering survey and specification report
- handoff.md — Self-contained 5-component handoff report
- introspect_wm — Compiled Objective-C runtime inspection tool
- dump_action_types — Compiled runtime action-type probe
- all_protocols.txt — Complete protocol dump from live runtime

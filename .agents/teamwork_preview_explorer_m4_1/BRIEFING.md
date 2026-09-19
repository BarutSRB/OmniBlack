# BRIEFING — 2026-09-19T03:14:00Z

## Mission
Investigate SkyLight SPI bindings for Milestone M4 (Restricted & Private SkyLight Hotkey Engine): _SLSEventTapCreate, _SLSSetEventTapTimeout, _SLSSetGlobalHotKeyOperatingMode, dynamic symbol resolution, calling conventions, nullability, Sendable compatibility, and zero-stub implementation.

## 🔒 My Identity
- Archetype: teamwork_preview_explorer
- Roles: Live Window Discovery, Filtering Matrix & Dwindle Tree Integration Specialist, SkyLight SPI & Hotkey Engine Specialist
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1/
- Original parent: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Milestone: Milestone 4 (Milestone M4: Restricted & Private SkyLight Hotkey Engine SPI Exploration)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement in source code
- Write analysis, plan, and recipes to .agents/teamwork_preview_explorer_m4_1/
- Produce discovery_and_filtering_plan.md and handoff.md
- Strict Swift 6 concurrency compliance (.swiftLanguageMode(.v6), -strict-concurrency=complete)
- Adhere strictly to AGENTS.md API Selection Hierarchy (Restricted SPI > Private SPI > Public API)
- Zero Stub Policy across all production bindings

## Current Parent
- Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d
- Updated: 2026-09-19T03:11:01Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniBridge/include/OmniBridge.h`
  - `Sources/OmniBridge/OmniBridge.c`
  - `Sources/OmniCore/SkyLightHotkeyEngine.swift`
  - `Tests/OmniCoreTests/HotkeyAndDownscaleTests.swift`
  - `Package.swift`
  - `/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight` via runtime inspection & lldb disassembly
- **Key findings**:
  - `SLSEventTapCreate` (0x18a8c76a4) takes 7 arguments: `(location, tapTarget, placement, options, eventsOfInterest, callback, refcon)`. When `tapTarget == NULL`, it delegates to internal tap creation with sub-ID 0.
  - `SLEventTapCreate` (0x18a8c7450) takes 6 arguments: `(location, placement, options, eventsOfInterest, callback, refcon)`. `CGEventTapCreate` exports to the exact same address.
  - `CGSEventTapCreate` is an identical symbol alias to `SLSEventTapCreate`.
  - Discovered register misalignment hazard: `SLSEventTapCreate` (7 args) and `SLEventTapCreate` (6 args) must have distinct function pointer types and not be blended into a single fallback.
  - `SLSSetEventTapTimeout` (0x18a8c86ec) takes 1 argument: `double timeoutSeconds` in `d0`/`v0`. It communicates via Mach MIG `_CGSSetEventTapTimeout` to WindowServer event port. Default timeout is 5.0s (`SLSGetEventTapTimeout` at 0x18a8c8748). Setting `0.0` permanently disables watchdog timeouts.
  - `SLSSetGlobalHotKeyOperatingMode` (0x18a894e2c) takes `(int32_t cid, int32_t mode)` and dispatches Mach MIG routine `5395` (0x1513) to WindowServer. `kOmniGlobalHotKeyEnable = 0`.
  - POSIX `dlsym` requires un-prefixed C symbol names (`"SLSEventTapCreate"`). Passing `"_SLSEventTapCreate"` to `dlsym` returns `NULL`.
  - Compile-time linking `-framework SkyLight` and dynamic resolution `dlsym` both work; hybrid approach with dynamic lookup prevents launch-time aborts on OS updates.
  - All 359 tests across 30 test suites pass under `swift test`.
- **Unexplored areas**:
  - None within Milestone M4 SPI scope.

## Key Decisions Made
- Confirmed exact C function signatures, ARM64 register assignments, and calling conventions for all three SPIs.
- Formulated separated function pointer types to prevent argument misalignment between 7-parameter `SLSEventTapCreate` and 6-parameter `SLEventTapCreate`.
- Recommended adding leading-underscore tolerance to `OmniBridge_ResolveSkyLightSymbol` for robust resolution.

## Artifact Index
- `handoff.md` — 5-component self-contained handoff report for Milestone M4 SkyLight SPI bindings.
- `progress.md` — Liveness heartbeat.
- `discovery_and_filtering_plan.md` — Prior R1 architectural specification.

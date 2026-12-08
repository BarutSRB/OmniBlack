# Orchestration Plan: macOS WindowServer Clean-Room Standalone Compositor & Server Reverse Engineering

## Objective
Reverse engineer macOS WindowServer, SkyLight (`_SLXServer`), CARenderServer, and related display/input subsystems using Ghidra, runtime probes, and binary inspection on macOS 26B5091g (ARM64e) to produce an exhaustive, clean-room architectural specification and C interface catalog enabling a 100% standalone compositor and display server replacement in OmniBlack.

## Swarm Structure & Methodology
- Pattern: Project Pattern with Dual Track (Implementation & Documentation Track + E2E Empirical Testing Track).
- Agent Team: Massive swarm of parallel specialists (Explorers, Spec Miners, Workers, Reviewers, Challengers, Forensic Auditors).
- Strict API Selection Hierarchy: Restricted > Private > Public API.
- External Compositor Boundary: Zero resident client agent injection, zero method swizzling, zero app-process memory patching.
- Quality Gates: Zero stub policy, Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`), clean C compilation (`clang -fsyntax-only`), live macOS runtime empirical validation.
- Audit VETO: Binary veto by Forensic Auditor (`teamwork_preview_auditor`).

## Phases & Milestones

### Phase 0: Survey & Scope Mapping (Current Phase)
- Dispatch 3 parallel survey explorers:
  1. `explorer_survey_server_mig`: R1 (MIG Subsystems 29000–35000, connection flags, bootstrap privilege ports) + R6 (MIG .defs & C headers scope).
  2. `explorer_survey_compositor_native`: R2 (CARenderServer, surfaces, IOSurface, depth-ordering, transactions) + R4 (Native app compatibility, `_SLSNewWindow`, geometry negotiation, `_WMClientResizeWindowRequest`).
  3. `explorer_survey_input_display`: R3 (IOHIDEventSystem, hit-testing, focus, dead keys) + R5 (Display engine, HiDPI, multi-monitor, session lifecycle, lock screen).
- Merge survey findings into `PROJECT.md` Feature Inventory & verify full assignment.

### Phase 1: Architecture Decomposition & Dual-Track Orchestration
- Update `PROJECT.md` with complete architectural blueprints, milestone breakdown, and interface contracts.
- Initialize `TEST_INFRA.md` for the empirical validation / E2E test track.
- Milestone Breakdown:
  - **M1: Server Architecture & Complete MIG Subsystem Disassembly** (R1 & partial R6):
    - Subsystems 29000, 30000, 32000, 33000, 34000, 35000.
    - Routine opcodes, wire structs, audit-token flags, launchd bootstrap ports.
    - Clean C headers & MIG `.defs` in `Sources/OmniBridge/include/`.
  - **M2: CARenderServer, Surface Engine & Transaction Pipeline** (R2 & partial R6):
    - CARenderServer protocol, surface registration, buffer lifecycles, IOSurface / GPU shared memory.
    - Unassisted foreign surface clipping/depth-ordering.
    - `_XTransactionCommitAsync` opcode stream handler and VBlank display link timebase.
  - **M3: Input Pipeline, Hit-Testing & Focus Management** (R3 & partial R6):
    - `IOHIDEventSystem` / `backboard.hid-services` intake.
    - Server-side hit-testing, pointer warping, cursor shapes, mouse-focus-thief mechanics.
    - Keyboard focus targeting, dead keys, secure event input.
  - **M4: Native Application Compatibility & Geometry Contract** (R4):
    - AppKit/SwiftUI/WebKit client lifecycle without injection.
    - `_SLSNewWindow`, property configuration, surface attachment.
    - Geometry negotiation and `_WMClientResizeWindowRequest` callback protocol.
  - **M5: Display Engine, Session Lifecycle & Security Shielding** (R5):
    - Display mode enumeration, HiDPI scaling, refresh rates, multi-monitor persistence.
    - Session startup, loginwindow coordination, `SLSSessionIDSetScreenLockWindowID`, logout/switching.
  - **M6: Empirical Probes, Header Compilation & Master Synthesis** (R6 & Acceptance Criteria):
    - Compilable C headers (`clang -fsyntax-only`), Swift 6 validation (`swift build`, `swift test`).
    - Standalone live empirical probes in `scripts/probes/`.
    - Comprehensive architectural specification in `docs/`.
    - E2E Validation and Forensic Audit across all 11 core compositor responsibilities.

### Phase 2: Iteration Loop Execution per Milestone
- For each milestone:
  1. Explorers (3) map code, binaries, Ghidra disassembly, and implementation strategy.
  2. Worker (1) implements artifacts, headers, specifications, and test scripts with Mandatory Integrity Warning.
  3. Reviewers (2) review correctness, completeness, API hierarchy, and Swift 6 concurrency.
  4. Challengers (2) stress test and empirically execute probes against live macOS subsystems.
  5. Forensic Auditor (1) executes binary integrity audit (zero stubs, clean-room authenticity, no dummy returns).
  6. Gate evaluation: ALL must pass for milestone completion.

### Phase 3: Final E2E Validation & Adversarial Hardening
- Run live probes in `scripts/probes/`.
- Validate full test suite with `swift test` and `clang -fsyntax-only`.
- Run final Forensic Audit.
- Synthesize comprehensive results and report to user.

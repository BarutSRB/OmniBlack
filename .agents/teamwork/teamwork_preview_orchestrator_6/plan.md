# Execution Plan: macOS Stage Manager & Mission Control Reverse Engineering

## Objective
Reverse engineer macOS Stage Manager and Mission Control subsystems across Dock.app, WindowManager.framework, WindowManagement.framework, and SkyLight.framework using Ghidra and binary analysis tools, producing comprehensive technical documentation, SPI signatures, Mach IPC protocols, and internal state machine specifications reconciled directly into `docs/03_mission_control/` and `docs/05_windowmanager/`.

---

## Phase 0: Ground-Truth Survey & Binary Analysis (3 Parallel Explorers)
- **Explorer 1 (`explorer_wm_survey_binaries_1`)**: Stage Manager internals, WindowManager.framework, WindowManagement.framework, Dock.app spatial layout model, inactive strip management, window grouping state machines, thumbnail pile generation/projection, auto-hide thresholds, safe area strut negotiation.
- **Explorer 2 (`explorer_wm_survey_docs_1`)**: Mission Control, Spaces, Expose subsystems in Dock.app (`WVExpose`, `FluidGestureController`), `WindowManager.framework` (`ExposeCoordinator`), `SkyLight.framework`, gesture ingestion pipeline, damped harmonic oscillator physics, boundary rubber-banding, velocity handoff ($C^0/C^1$ continuity), Spaces bar transition mechanics.
- **Explorer 3 (`explorer_wm_survey_ipc_1`)**: Mach IPC, `com.apple.dock.server` MIG routines, notification center bindings, CGS/SLS window ordering transactions, display transitions, audit of existing `docs/03_mission_control/` and `docs/05_windowmanager/` against binary symbols.

---

## Phase 1: Documentation Reconciliation & Header Reconstruction (Specialist Workers)
- **Worker 1 (`worker_wm_module_05_1`)**: Authoritative reconciliation of `docs/05_windowmanager/` (specifically `04_STAGE_MANAGER_INTERNALS.md`, `01_SUBSYSTEM_ARCHITECTURE.md`, `02_WINDOWMANAGEMENT_FRAMEWORK.md`, `03_WINDOWMANAGER_FRAMEWORK.md`, `09_DESKTOP_SHELL_STRUTS_SPEC.md`, `README.md`). Ground-truth state machines, ASCII/mermaid diagrams, exact selectors, offsets, strut negotiation algorithms.
- **Worker 2 (`worker_wm_delta_docs_1`)**: Authoritative reconciliation of `docs/03_mission_control/` (specifically `SPECIFICATION.md`, `MissionControlCurve.swift`). Verified gesture ingestion pipelines, spring constants, damping ratios, progression formulas, display transition transactions, Mach message dispatch IDs.
- **Worker 3 (`worker_wm_headers_code_1`)**: Clean-room C header and Swift SPI reconstruction in `Sources/OmniBridge/include/` (`OmniBridge_WindowManager.h`, `OmniBridge_WindowManagement.h`, etc.) and `Sources/OmniBridge/` ensuring exact prototypes, calling conventions, Swift 6 strict concurrency, and zero stubs.

---

## Phase 2: Independent Review & Empirical Challenge
- **Reviewer 1 (`reviewer_wm_docs_1`)**: Systematic review of Stage Manager and Mission Control documentation completeness, accuracy, and adherence to OmniBlack API Selection Hierarchy (Restricted > Private > Public) and External Compositor Boundary.
- **Reviewer 2 (`reviewer_wm_headers_code_1`)**: Rigorous verification of header compilability (`clang -fsyntax-only -Werror -Wall -Wextra -pedantic`), Swift 6 strict concurrency (`swift build`), and zero stub policy.
- **Challenger 1 (`challenger_wm_compiler_syntax_1`)**: Binary symbol cross-reference verification against macOS binaries (`Dock.app`, `WindowManager.framework`, `SkyLight.framework`) via `nm`, `otool`, `jtool2`, or Ghidra.
- **Challenger 2 (`challenger_wm_mig_demux_empirics_1`)**: Empirical live system verification probe testing discovered SPIs and Mach message IDs.

---

## Phase 3: Forensic Integrity Audit
- **Auditor (`auditor_wm_integrity_1`)**: Independent forensic audit for zero stubs, genuine logic, zero hardcoded/facade implementations, binary symbol truthfulness, and strict guideline compliance.

---

## Phase 4: Gate Synthesis & Final Delivery
- Evaluate `GATE_STATUS.md`.
- Update `PROJECT.md` feature inventory and milestones.
- Generate `handoff.md` and report completion back to parent.

# BRIEFING — 2026-09-23T14:38:30Z

## Mission
Investigate Mach port descriptor leak (Delta: 9) in ClientResizeBenchmarkAndStressTests.swift testStress_ConcurrentMultiWindowBatchResize and formulate a step-by-step remediation plan for the Worker.

## 🔒 My Identity
- Archetype: explorer
- Roles: investigation, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_2
- Original parent: f674c174-2d29-4a10-bbff-c21e2aec6079
- Milestone: milestone 15 remedy

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Do NOT modify source code or tests

## Current Parent
- Conversation ID: f674c174-2d29-4a10-bbff-c21e2aec6079
- Updated: 2026-09-23T14:29:30Z

## Investigation State
- **Explored paths**:
  - `Tests/OmniCoreTests/ClientResizeBenchmarkAndStressTests.swift` (lines 1-100, 290-570)
  - `Sources/OmniBridge/OmniBridge_ClientResize.c` (lines 1-227)
  - `Sources/OmniBridge/include/OmniBridge_ClientResize.h` (lines 1-54)
  - `Sources/OmniBridge/ClientResizeBridge.swift` (lines 1-128)
  - `Sources/OmniCore/ClientResizePipeline.swift` (lines 1-244)
  - `Tests/OmniCoreTests/MachPortDeadNameStressTests.swift` (reference implementation)
  - `Tests/OmniCoreTests/Milestone6Milestone7EmpiricalChallengerTests.swift` (reference implementation)
  - `teamwork_preview_auditor_15_1/handoff.md` (Forensic Audit report)
  - Full test run logs (`task-38.log`)
- **Key findings**:
  1. `OmniBridge_SendClientResizeMachMsg` in `OmniBridge_ClientResize.c:182` calls `mig_get_reply_port()` for synchronous RPCs (`timeout_ms > 0`) but NEVER calls `mig_dealloc_reply_port(reply_port)`.
  2. Each thread in the Swift Concurrency cooperative thread pool executing a resize task lazily allocates a Mach receive right in `mach_task_self()` via `mig_get_reply_port()`. Because `mig_dealloc_reply_port` is never called, these receive rights persist indefinitely in the thread pool. When 9 worker threads in the pool execute tasks for the first time, exactly 9 Mach ports are retained in the task's port table.
  3. When `mach_msg` times out or fails on receive, not deallocating `reply_port` also exposes subsequent MIG RPCs on that thread to stale message delivery from delayed replies.
  4. In `ClientResizeBenchmarkAndStressTests.swift:380` and `450`, the assertions test `abs(secondBatchPorts - postBatchPorts) <= 2` and `finalPorts <= initialPorts + 2` using `Self.getActivePortCount()`, which measures `mach_port_names(mach_task_self_)` for the entire process.
  5. In `swift test`, all 101 test suites run in parallel within the same process. Sibling test suites allocate and deallocate hundreds to thousands of Mach ports concurrently (e.g. `Milestone6Milestone7` 200 dead name ports, `MachPortDeadNameStressTests` 100 ports, etc.), causing process-wide port count to fluctuate dramatically between consecutive sample points.
  6. In isolated execution (`swift test --filter ClientResizeBenchmarkAndStressTests`), the test passes 100% with Delta: 0.
- **Unexplored areas**: None. Both C-level Mach port lifecycle and test assertion harness mechanics have been fully analyzed and verified.

## Key Decisions Made
- Confirmed two-pronged root cause: (1) missing `mig_dealloc_reply_port` in `OmniBridge_ClientResize.c`, and (2) unisolated process-wide Mach port counting in `ClientResizeBenchmarkAndStressTests.swift` under Swift Testing parallel execution.
- Formulated clear step-by-step remediation plan for the Worker covering both files.

## Artifact Index
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_2/DISPATCH.md — Incoming task instructions
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_2/BRIEFING.md — Situational awareness
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_2/progress.md — Execution heartbeat
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_2/remediation_report.md — Remediation plan for Worker
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_2/handoff.md — 5-component handoff report

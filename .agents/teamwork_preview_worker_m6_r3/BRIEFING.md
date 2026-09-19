# BRIEFING — 2026-09-18T13:57:00Z

## Mission
Eliminate the Darwin XNU kernel EXC_GUARD AST (kGUARD_EXC_INVALID_NAME = 512, exit code 1 / 137 SIGKILL) race condition in Sources/OmniBridge/OmniBridge.c and Sources/OmniCore/WatchdogSupervisor.swift, and verify 100% test determinism across 20 dual-suite stress runs, 10 parallel test runs, and ASan.

## 🔒 My Identity
- Archetype: worker
- Roles: implementer, qa, specialist
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/
- Original parent: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Milestone: M6 Iteration 3 - Parallel Test Determinism & Kernel EXC_GUARD Elimination

## 🔒 Key Constraints
- Swift 6 Strict Concurrency: All Swift code must comply with Swift 6 strict concurrency checks (.swiftLanguageMode(.v6) / -strict-concurrency=complete) with zero warnings and zero errors.
- Zero Stub Policy: Production paths (Sources/) must contain real, functional implementations. Avoid empty placeholders or dummy returns.
- API Selection Hierarchy: Restricted > Private > Public.
- Minimal Change Principle: Only modify what is strictly necessary. No unrelated refactoring.
- Atomic Operations: WindowServer and layout transactions must be batched atomically; Mach port manipulation must be safe, idempotent, and non-destructive to process-wide rights.

## Current Parent
- Conversation ID: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Updated: 2026-09-18T13:57:00Z

## Task Summary
- **What to build**: C kernel guard hardening in `Sources/OmniBridge/OmniBridge.c` and Mach port lifecycle coordination in `Sources/OmniCore/WatchdogSupervisor.swift`.
- **Success criteria**:
  - `swift build` (0 warnings, 0 errors) — [VERIFIED]
  - `swift build -c release -Xswiftc -warnings-as-errors` (0 warnings, 0 errors) — [VERIFIED]
  - 20 iterations dual-suite stress passes (0 crashes, exit code 0) — [VERIFIED 20/20]
  - Darwin log check confirms 0 EXC_GUARD AST type=0x1 events for swiftpm-testing-helper — [VERIFIED]
  - 10 iterations `swift test --parallel` pass 245/245 tests (100% determinism) — [VERIFIED 10/10]
  - `swift test --sanitize=address` passes 245/245 tests (0 violations, 0 leaks) — [VERIFIED 5/5]
- **Interface contracts**: `Sources/OmniBridge/include/OmniBridge.h`, `Sources/OmniCore/WatchdogSupervisor.swift`
- **Code layout**: Source in `Sources/`, tests in `Tests/`

## Key Decisions Made
- Used `mach_port_deallocate` for `MACH_PORT_TYPE_SEND` in `OmniBridge_RecoverMachPort` instead of wiping process-wide rights with `mod_refs -srefs`.
- Exhausted dead-name urefs (`-drefs`) in `OmniBridge_RecoverMachPort` to prevent kernel dead-name leaks.
- Pre-validated `mach_port_type` in `OmniBridge_DeallocateReceivePort` and `OmniBridge_RecoverMachPort` before every right manipulation.
- Atomically reset `deadNameNotifyPort` and `monitoredServicePort` to 0 at entry of `disarmMachPortMonitoring()`, drained dead-name notifications first, and deduplicated recovery between `drainedDeadPort` and `servicePort`.
- Honored `dryRun` in `armMachPortMonitoring()` and `handleTermination()` to prevent tests running dummy shell processes from colliding on the system `com.apple.dock.server` Mach service.

## Artifact Index
- `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/DISPATCH.md` — Assignment and instructions
- `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/BRIEFING.md` — Persistent situational awareness
- `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/progress.md` — Liveness and step tracking
- `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/handoff.md` — Final 5-component report

## Change Tracker
- **Files modified**:
  - `Sources/OmniBridge/OmniBridge.c`: Pre-validate `mach_port_type` in `OmniBridge_DeallocateReceivePort`, safe step-by-step re-validation in `OmniBridge_RecoverMachPort` using `mach_port_deallocate` for SEND rights and `-drefs` for DEAD_NAME rights, safe recovery in `StartDockMachServer` and `StopDockMachServer`, and removed redundant deallocate in `OmniBridge_ProbeMachService`.
  - `Sources/OmniCore/WatchdogSupervisor.swift`: Atomic reset and notification draining in `disarmMachPortMonitoring()`, deduplication of `drainedDeadPort` vs `servicePort`, `dryRun` bypass and rollback in `armMachPortMonitoring()`, delegation of Step 0 to `disarmMachPortMonitoring()` and `dryRun` guard in `handleTermination()`.
- **Build status**: Debug & Release PASSED (0 warnings, 0 errors).
- **Pending issues**: None.

## Quality Status
- **Build/test result**: All 245 tests pass across all suites.
  - Dual-suite stress: 20/20 passed.
  - Full parallel suite: 10/10 consecutive passed (245/245 tests, 100% determinism).
  - ASan suite: 5/5 consecutive passed (245/245 tests, 0 leaks, 0 violations).
  - Kernel log telemetry: 0 `EXC_GUARD AST` `type=0x1` events observed.
- **Lint status**: 0 warnings, 0 errors under Swift 6 strict concurrency (`-strict-concurrency=complete`).
- **Tests added/modified**: Verified against all existing and stress suites.

## Loaded Skills
- None explicitly requested

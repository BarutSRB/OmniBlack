# DISPATCH — 2026-09-18T11:52:00Z

## Target
`teamwork_preview_worker_m3`

## Objective
Implement Milestone 3: Watchdog Exponential Backoff & Dead-Name Deallocation (Requirement R5):
1. In `Sources/OmniCore/WatchdogSupervisor.swift`:
   - Add backoff parameters to `WatchdogConfig`:
     `public var initialBackoffSeconds: Double = 1.0`
     `public var backoffMultiplier: Double = 2.0`
     `public var maxBackoffSeconds: Double = 8.0`
   - In `WatchdogSupervisor` actor:
     - Implement exponential backoff delay calculation in `handleProcessTermination`:
       `let delay = min(config.maxBackoffSeconds, config.initialBackoffSeconds * pow(config.backoffMultiplier, Double(attempt - 1)))`
     - Execute interruptible sleep via `Task.sleep(nanoseconds:)` with cancellation support (`activeSleepTask?.cancel()` in `requestCleanShutdown()`).
     - Check `isShuttingDown` before proceeding to `spawnDaemon`.
     - Wire `FailSafeRecovery.recoverMachPort` on abnormal termination and shutdown.
2. In `Sources/OmniBridge/OmniBridge.c` & `Sources/OmniBridge/include/OmniBridge.h`:
   - Apply the fixes from `explorer_m3_2`:
     - Fix the 4-byte offset displacement in `DeadNameNotificationMsg` (`OmniBridge.c:1095`).
     - Handle kernel dead-name urefs=2 reference counting with complete dead-name dereferencing and port deallocation.
     - Safely drain dead-name notifications.
3. In `Tests/OmniCoreTests/`:
   - Author `WatchdogSupervisorBackoffTests.swift` per `explorer_m3_3` test plan:
     - Pure arithmetic backoff calculation tests.
     - Fast scaled async timing tests ($0.05\text{s} \to 0.10\text{s} \to 0.20\text{s}$, max $1.0\text{s}$).
     - Immediate budget exhaustion tests.
     - Dead-name Mach port deallocation tests (verifying 0 port leaks).
     - Clean interruption on shutdown signal.
4. Run verification commands:
   - `swift build` (0 warnings under Swift 6 strict concurrency)
   - `swift build -c release` (0 warnings)
   - `swift test` (100% pass)
   - `swift test --sanitize=address` (100% pass)

## Authoritative Documentation
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1/backoff_plan.md`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/dead_name_plan.md`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_3/test_plan.md`

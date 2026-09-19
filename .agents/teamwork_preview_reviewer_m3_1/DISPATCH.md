# DISPATCH — 2026-09-18T11:58:00Z

## Target
`teamwork_preview_reviewer_m3_1`

## Objective
Objectively and adversarially review Milestone 3 (Requirement R5: Watchdog Exponential Backoff & Dead-Name Deallocation):
1. Review `Sources/OmniCore/WatchdogSupervisor.swift`:
   - Inspect exponential backoff calculation and capping (`maxBackoffSeconds`).
   - Inspect cooperative interruptible sleep (`Task.sleep`) and cancellation mechanics (`activeSleepTask?.cancel()`).
   - Check sliding restart window interaction and `maxRestarts` budget exhaustion.
2. Review `Sources/OmniBridge/OmniBridge.c` & `Sources/OmniBridge/include/OmniBridge.h`:
   - Inspect `DeadNameNotificationMsg` alignment (NDR at offset 24, not_port at offset 32, max trailer).
   - Inspect Mach port deallocation handling kernel urefs=2 semantics.
3. Run verification commands:
   - `swift build` (0 warnings under Swift 6 strict concurrency)
   - `swift build -c release` (0 warnings)
   - `swift test` (100% pass)
   - `swift test --sanitize=address` (100% pass)
Deliver verdict (APPROVE / REQUEST_CHANGES) in `handoff.md`.

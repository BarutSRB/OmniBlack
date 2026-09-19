# DISPATCH — 2026-09-18T11:58:00Z

## Target
`teamwork_preview_challenger_m3_1`

## Objective
Empirically challenge the backoff timing curves, cancellation latency, and capping under AddressSanitizer:
1. Run `swift test --sanitize=address --filter WatchdogSupervisorBackoffTests`.
2. Empirically measure backoff timing progression across consecutive simulated crashes.
3. Empirically measure cancellation latency when `requestCleanShutdown()` is invoked during backoff sleep.
4. Verify `swift test --sanitize=address` across the entire project suite.
Deliver empirical confirmation in `handoff.md`.

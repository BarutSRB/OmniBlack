# DISPATCH — 2026-09-18T11:40:00Z

## Target
`teamwork_preview_challenger_m2_1`

## Objective
Empirically stress-test the hardware touch ingestion pipeline under AddressSanitizer:
1. Run `swift test --sanitize=address --filter HardwareTouchListenerTests` (all 17 tests).
2. Stress test rapid start/stop cycles (idempotency, no double-free, no leaked device references).
3. Test extreme inputs: 0 contacts, 1 contact, 32 contacts, invalid contact states, NaN/infinity coordinates.
4. Execute `swift test --sanitize=address` across the entire project suite.
Deliver empirical findings in `handoff.md`.

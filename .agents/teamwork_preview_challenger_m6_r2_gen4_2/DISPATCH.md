# Task Assignment: teamwork_preview_challenger_m6_r2_gen4_2

## Identity
- Archetype: teamwork_preview_challenger
- Role: Challenger (M6 R2 Concurrency & Broken Pipe Stress)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r2_gen4_2/
- Project Root: /Users/barut/OmniBlack

## Authoritative Instructions & Context
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically Milestone R6: Runtime IPC Control Socket & CLI msg subcommand)
- `/Users/barut/OmniBlack/AGENTS.md` (API Hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
- Worker Handoff: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r2_gen4/handoff.md`

## Mission: Concurrency, Slow Clients, Churn & Broken Pipe Verification
Adversarially probe and stress-test the remediated socket concurrency:
1. Inspect `Sources/OmniCore/IPCSocketServer.swift` and `Tests/OmniCoreTests/IPCSocketConcurrencyAndChurnStressTests.swift`.
2. Adversarially verify:
   - Delayed client writes (`testDelayedClientWriteWithinTimeoutWindow`): client connecting and sleeping 50ms before writing data; verify `read()` blocks properly and zero `Broken pipe` (`EPIPE` 32) errors occur.
   - 120-cycle rapid connect/write/disconnect churn: verify 100% success rate without connection drops.
   - High-concurrency client bursts (20+ simultaneous clients across background tasks).
   - Slow clients and timeout enforcement.
3. Run verification commands:
   - `swift test --filter IPCSocketConcurrencyAndChurnStressTests`
   - `swift test --filter IPCSocket`
   - `swift build --build-tests -Xswiftc -warnings-as-errors`
   - `swift build -c release`
4. Deliver an explicit verdict: **APPROVE** or **REQUEST_CHANGES** with full evidence in:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r2_gen4_2/handoff.md`
   and report back via send_message.

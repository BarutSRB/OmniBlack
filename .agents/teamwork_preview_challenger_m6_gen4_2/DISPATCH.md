# Task Assignment: teamwork_preview_challenger_m6_gen4_2

## Identity
- Archetype: teamwork_preview_challenger
- Role: Challenger (M6 Concurrency & Socket Churn Stress)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_2/
- Project Root: /Users/barut/OmniBlack

## Authoritative Instructions & Context
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically Milestone R6: Runtime IPC Control Socket & CLI msg subcommand)
- `/Users/barut/OmniBlack/AGENTS.md` (API Hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
- Worker Handoff: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_gen4/handoff.md`

## Mission: Concurrency, Slow Clients & Socket Lifecycle Stress
Adversarially challenge and stress-test socket concurrency, slow clients, and lifecycle robustness:
1. Inspect `Sources/OmniCore/IPCSocketServer.swift` and `Tests/OmniCoreTests/IPCSocketIntegrationAndStressTests.swift`.
2. Adversarially probe:
   - High-concurrency client bursts: 20+ simultaneous clients issuing commands in parallel via Swift 6 TaskGroup. Verify zero race conditions or deadlocks.
   - Slow-client / DoS resilience: clients connecting and hanging without sending data; verify server handles timeout cleanly and other clients remain unblocked.
   - Rapid connect / write / disconnect churn cycles (100+ rapid cycles).
   - Stale socket detection: verify non-blocking probe `connect()` accurately distinguishes between an active live daemon (refusing to overwrite socket) vs a dead process (cleaning up and binding successfully).
   - Crash recovery & signal handling: verify `SO_NOSIGPIPE` prevents broken-pipe process termination when clients disconnect abruptly mid-response.
3. Run verification commands:
   - `swift test --filter IPCSocket`
   - `swift test`
   - `swift build --build-tests -Xswiftc -warnings-as-errors`
   - `swift build -c release`
4. Deliver a clear verdict (APPROVE or REQUEST_CHANGES) with full evidence in:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_2/handoff.md`
   and report back via send_message.

# Task Assignment: teamwork_preview_challenger_m6_r2_gen4_1

## Identity
- Archetype: teamwork_preview_challenger
- Role: Challenger (M6 R2 Protocol & Parameter Edge Cases)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r2_gen4_1/
- Project Root: /Users/barut/OmniBlack

## Authoritative Instructions & Context
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically Milestone R6: Runtime IPC Control Socket & CLI msg subcommand)
- `/Users/barut/OmniBlack/AGENTS.md` (API Hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
- Worker Handoff: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r2_gen4/handoff.md`

## Mission: Adversarial Stress on Conversions, Error Codes & JSON-RPC Protocol
Adversarially probe and stress-test the remediated protocol and conversion logic:
1. Inspect `Sources/OmniCore/IPCSocketServer.swift` and `Tests/OmniCoreTests/IPCSocketProtocolAdversarialTests.swift`.
2. Adversarially verify:
   - Negative integer `targetID`s (`-1`, `-999999`) across all commands: verify zero process traps (`SIGTRAP`), zero crashes, and clean `-32602 Invalid params` return.
   - Float edge cases (`NaN`, `Infinity`, `-Infinity`, extreme values): verify clean non-crashing handling.
   - Unknown methods: verify standard `"Method not found"` message in `error.message` with `-32601`.
   - Out-of-range tab indices, non-existent window IDs: verify `-32602 Invalid params`.
   - Malformed JSON, unicode strings, oversized payloads (100KB+): verify robust handling.
3. Run verification commands:
   - `swift test --filter IPCSocketProtocolAdversarialTests`
   - `swift test --filter IPCSocket`
   - `swift build --build-tests -Xswiftc -warnings-as-errors`
4. Deliver an explicit verdict: **APPROVE** or **REQUEST_CHANGES** with full evidence in:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r2_gen4_1/handoff.md`
   and report back via send_message.

## 2026-09-19T04:21:09Z
You are teamwork_preview_challenger_m6_r2_gen4_1. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r2_gen4_1.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r2_gen4_1/DISPATCH.md, /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically Milestone R6), AGENTS.md, and the Worker's handoff report at /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r2_gen4/handoff.md.

Adversarially probe and stress-test the remediated protocol and conversion logic:
1. Negative integer targetIDs (-1, -999999) across all commands: verify zero process traps (SIGTRAP), zero crashes, and clean -32602 Invalid params return.
2. Float edge cases (NaN, Infinity, -Infinity, extreme values): verify clean non-crashing handling.
3. Unknown methods: verify standard "Method not found" message in error.message with -32601.
4. Out-of-range tab indices, non-existent window IDs: verify -32602 Invalid params.
5. Malformed JSON, unicode strings, oversized payloads (100KB+): verify robust handling.
6. Run verification commands:
   - swift test --filter IPCSocketProtocolAdversarialTests
   - swift test --filter IPCSocket
   - swift build --build-tests -Xswiftc -warnings-as-errors
7. Deliver an explicit verdict: APPROVE or REQUEST_CHANGES with full evidence in:
   /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r2_gen4_1/handoff.md
   and report back via send_message.

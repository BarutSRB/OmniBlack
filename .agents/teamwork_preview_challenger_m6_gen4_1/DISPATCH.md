# Task Assignment: teamwork_preview_challenger_m6_gen4_1

## Identity
- Archetype: teamwork_preview_challenger
- Role: Challenger (M6 Protocol & Error Codes Stress)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_1/
- Project Root: /Users/barut/OmniBlack

## Authoritative Instructions & Context
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically Milestone R6: Runtime IPC Control Socket & CLI msg subcommand)
- `/Users/barut/OmniBlack/AGENTS.md` (API Hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
- Worker Handoff: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_gen4/handoff.md`

## Mission: Protocol Robustness, Edge Cases & Error Codes Stress
Adversarially challenge and stress-test the JSON-RPC 2.0 protocol implementation, error handling, and parameter parsing:
1. Inspect `Sources/OmniCore/IPCSocketServer.swift` and `Tests/OmniCoreTests/IPCSocketIntegrationAndStressTests.swift`.
2. Adversarially probe:
   - Malformed JSON strings (unclosed braces, trailing commas, null bytes, unicode garbage).
   - Incomplete JSON-RPC payloads (missing `jsonrpc`, missing `method`, missing `id`, null `id`, string `id`, integer `id`).
   - Unknown methods and verify `-32601` Method not found is returned.
   - Invalid parameters for all commands (e.g. invalid direction strings, out-of-range tab indices, negative window IDs, non-existent window IDs) and verify `-32602` Invalid params is returned.
   - Dual-mode raw token commands: verify parsing of empty strings, excess whitespace, unknown raw commands, and boundary arguments.
   - Oversized payloads (100KB+ JSON string) and ensure server handles or rejects cleanly without crashing or buffer overflow.
3. Run verification commands:
   - `swift test --filter IPCSocket`
   - `swift build --build-tests -Xswiftc -warnings-as-errors`
4. Deliver a clear verdict (APPROVE or REQUEST_CHANGES) with full evidence in:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_1/handoff.md`
   and report back via send_message.

## 2026-09-19T04:05:49Z
You are teamwork_preview_challenger_m6_gen4_1. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_1.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_1/DISPATCH.md, /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically Milestone R6), AGENTS.md, and the Worker's handoff report at /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_gen4/handoff.md.

Adversarially challenge and stress-test the JSON-RPC 2.0 protocol implementation, error handling, and parameter parsing:
1. Inspect Sources/OmniCore/IPCSocketServer.swift and Tests/OmniCoreTests/IPCSocketIntegrationAndStressTests.swift.
2. Adversarially probe:
   - Malformed JSON strings (unclosed braces, trailing commas, null bytes, unicode garbage).
   - Incomplete JSON-RPC payloads (missing jsonrpc, missing method, missing id, null id, string id, integer id).
   - Unknown methods and verify -32601 Method not found is returned.
   - Invalid parameters for all commands (e.g. invalid direction strings, out-of-range tab indices, negative window IDs, non-existent window IDs) and verify -32602 Invalid params is returned.
   - Dual-mode raw token commands: verify parsing of empty strings, excess whitespace, unknown raw commands, and boundary arguments.
   - Oversized payloads (100KB+ JSON string) and ensure server handles or rejects cleanly without crashing or buffer overflow.
3. Run verification commands:
   - swift test --filter IPCSocket
   - swift build --build-tests -Xswiftc -warnings-as-errors
4. Write your handoff report to /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_gen4_1/handoff.md with an explicit verdict: APPROVE or REQUEST_CHANGES, and report back via send_message.


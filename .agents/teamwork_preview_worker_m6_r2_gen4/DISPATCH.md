# Task Assignment: teamwork_preview_worker_m6_r2_gen4

## Identity
- Archetype: teamwork_preview_worker
- Role: Worker (Milestone M6 R2 Audit Remediation Implementation)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r2_gen4/
- Project Root: /Users/barut/OmniBlack

## MANDATORY INTEGRITY WARNING
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Authoritative Instructions & Context
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically Milestone R6: Runtime IPC Control Socket & CLI msg subcommand)
- `/Users/barut/OmniBlack/AGENTS.md` (API Hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
- Forensic Auditor Report: `/Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m6_gen4_1/handoff.md`
- Explorer Remediation Report: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_gen4/handoff.md`
- Machine-Applicable Diff Patch: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_gen4/remediation.patch`
- Proposed Replacement File: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_gen4/proposed_IPCSocketServer.swift`
- Proposed Adversarial Tests: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_gen4/proposed_adversarial_tests.swift`

## Implementation Mission: Milestone M6 Iteration 2 Remediation
Implement and verify the full remediation of all defects identified during Iteration 1:

1. **File Ownership**:
   - `Sources/OmniCore/IPCSocketServer.swift`
   - `Tests/OmniCoreTests/IPCSocketIntegrationAndStressTests.swift`
   - `Tests/OmniCoreTests/IPCSocketProtocolAdversarialTests.swift` (and any related test files)

2. **Remediate `Sources/OmniCore/IPCSocketServer.swift`**:
   - **Safe Conversions in `AnyCodableValue`**:
     Add safe bounds guards in `uint32Value`, `intValue`, and `doubleValue` checking for negative values, NaN, Infinity, and overflow (preventing `Fatal error: Negative value is not representable` and all runtime traps).
   - **Clear `O_NONBLOCK` on Accepted `clientFD`**:
     Immediately after `accept()` in `acceptConnections()`, clear `O_NONBLOCK` on `clientFD` via `fcntl(clientFD, F_SETFL, clientFlags & ~O_NONBLOCK)`. This enables `SO_RCVTIMEO` (2.0s) to work correctly and prevents premature socket closure (`Broken pipe` / `EPIPE`).
   - **Looped Socket Writes**:
     In `handleClient()` and `IPCSocketClient.send()`, loop `write()` to guarantee complete transmission of large payloads without truncation.
   - **Standard JSON-RPC 2.0 Error Formatting**:
     In `formatError`, strictly preserve standard error messages (e.g. `"Method not found"` for `-32601`, `"Invalid params"` for `-32602`) in `error.message`, and place custom diagnostic text in `error.data`.
   - **Strict Parameter Validation & Result Enveloping**:
     - Wrap `get_state` response in `"result": stateDict` when `id != nil`.
     - In `SystemStateResponse`, support dual-mode decoding for both wrapped `"result"` and legacy top-level dicts.
     - Return `-32602 Invalid params` when `select_tab` index is out of range, when `swap` targets a non-existent window, or when parameters are invalid.

3. **In `Tests/OmniCoreTests/`**:
   - Ensure all tests in `IPCSocketIntegrationAndStressTests.swift`, `IPCSocketProtocolAdversarialTests.swift`, and `IPCSocketConcurrencyAndChurnStressTests.swift` pass 100%.

4. **Verification & Standards**:
   - Run:
     - `swift test --filter IPCSocket`
     - `swift test` (100% of all tests in repo must pass with 0 failures, 0 broken pipes, 0 crashes)
     - `swift build --build-tests -Xswiftc -warnings-as-errors` (0 warnings, 0 errors under Swift 6 strict concurrency)
     - `swift build -c release` (clean production build)
   - Write full handoff report to:
     `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r2_gen4/handoff.md`.
   - Report back via send_message.

## 2026-09-19T04:16:40Z
Remediation dispatch received for Milestone M6 R2.
</content>

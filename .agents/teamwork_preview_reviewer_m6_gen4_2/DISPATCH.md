# Task Assignment: teamwork_preview_reviewer_m6_gen4_2

## Identity
- Archetype: teamwork_preview_reviewer
- Role: Reviewer (M6 LiveWM Dispatch & CLI msg Review)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_gen4_2/
- Project Root: /Users/barut/OmniBlack

## Authoritative Instructions & Context
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically Milestone R6: Runtime IPC Control Socket & CLI msg subcommand)
- `/Users/barut/OmniBlack/AGENTS.md` (API Hierarchy, Swift 6 strict concurrency, Zero Stub Policy)
- Worker Handoff: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_gen4/handoff.md`

## Review Mission: LiveWM Dispatch, CLI msg Subcommand & Tests
Objectively review and adversarially analyze the LiveWindowManager dispatch, CLI subcommand, and test suites:
1. Inspect `Sources/OmniCore/LiveWindowManager.swift`:
   - Verify all 13 commands are cleanly handled and mapped to real actions.
   - Verify `handleSwap(targetID:animated:)` routing window-to-window swaps through `DwindleTree.swap`.
   - Verify thread safety of snapshot accessors (`currentFocusedWindowID`, `getAllDisplayTilingAreas()`, `getAllActiveWorkspaces()`, `getAllFloatingWindowIDs()`).
2. Inspect `Sources/omniblackd/main.swift`:
   - Verify `CommandLine.arguments[1] == "msg"` intercepts early, bypassing WindowServer/Cocoa initialization.
   - Verify options parsing: `--socket`, `--timeout`, `--json`, `--help`.
   - Verify pretty-printed output for `get_state` and strict exit codes (0 for success, 1 for errors).
   - Verify `onFullBorderUpdate` dispatch to `HardwareBorderManager` on `@MainActor`.
3. Inspect `Tests/OmniCoreTests/IPCSocketIntegrationAndStressTests.swift`:
   - Verify the 13 tests cover all required scenarios: server lifecycle, all 13 commands, state schema, error codes, 10 concurrent clients, and stale socket recovery.
4. Run verification commands:
   - `swift test --filter IPCSocket`
   - `swift test`
   - `swift build --build-tests -Xswiftc -warnings-as-errors`
   - `swift build -c release`
5. Write your handoff report to:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_gen4_2/handoff.md`
   with an explicit verdict: **APPROVE** or **REQUEST_CHANGES**, and report back via send_message.

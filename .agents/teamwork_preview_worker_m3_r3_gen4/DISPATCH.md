# Task Assignment: Milestone M3 Worker Iteration 3 (Hex Underscore & Lexer Error Propagation Remediation)

## Context
You are the implementation Worker subagent for Milestone M3 Iteration 3.
Working directory: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_r3_gen4`.
Project root: `/Users/barut/OmniBlack`.
Authoritative requirements: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically R3 section).
Coding guidelines: `/Users/barut/OmniBlack/AGENTS.md`.

Refer to the complete line-by-line blueprint in:
`/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r3_gen4/handoff.md`

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Tasks
1. **In `Sources/OmniCore/OmniConfig.swift`**:
   - In `TOMLLexer.tokenize()` line 365: change `if let numToken = try? lexNumberIfPossible()` to `if let numToken = try lexNumberIfPossible()` so syntax errors (`invalidNumber`) are propagated directly rather than swallowed into empty ghost `.bareKey("")` tokens.
   - In `TOMLLexer.lexNumberIfPossible()` lines 594–605: scope the underscore validation so that hex literals (`0x...` / `0X...`) only check for leading/trailing underscores, consecutive `__`, and radix adjacency (`x_`, `X_`), and do NOT check `e_`, `_e`, `E_`, `_E`, `b_`, `B_` which are valid hex digits (`0xCAFE_BABE`, `0x1E_2F`). Non-hex numbers continue to enforce the full set of float/decimal/exponent underscore restrictions.
2. **In `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift`**:
   - Update Challenger Oracles 6 and 7 (lines 656–694) to assert that hex literals with digits adjacent to separators parse correctly and that invalid numbers throw `TOMLError.invalidNumber`.
3. **Verify**:
   - Run `swift test --filter TOMLParserStressAndFuzzTests` (verify 26/26 tests pass).
   - Run `swift test` (all 353+ tests across 30 suites must pass).
   - Run `swift build --build-tests -Xswiftc -warnings-as-errors` (0 warnings, 0 errors).
   - Run `swift build -c release` (clean build).

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_r3_gen4/handoff.md` and report back via send_message.

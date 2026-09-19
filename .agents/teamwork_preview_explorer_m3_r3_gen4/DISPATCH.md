# Task Assignment: Milestone M3 Iteration 3 Explorer (Hex Underscore & Lexer Error Propagation)

## Context
You are the Explorer subagent for Milestone M3 Iteration 3.
Working directory: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r3_gen4`.
Project root: `/Users/barut/OmniBlack`.
Authoritative requirements: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically R3 section).
Coding guidelines: `/Users/barut/OmniBlack/AGENTS.md`.

## Failure Evidence from Iteration 2:
Reviewer 1 handoff: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_r2_gen4_1/handoff.md`
Challenger 1 handoff: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_r2_gen4_1/handoff.md`

1. `OmniConfig.swift:598-605`: Underscore validation checks `e_`, `_e`, `E_`, `_E`, `b_`, `B_` globally before inspecting radix. In hex numbers (`0x...`), `E` and `B` are valid digits (`0xCAFE_BABE`, `0x1E_2F`). They should only be checked on base-10 floats / non-hex numbers.
2. `OmniConfig.swift:365`: `try? lexNumberIfPossible()` swallows `TOMLError.invalidNumber` and desynchronizes cursor state, emitting ghost `.bareKey("")` tokens instead of propagating `TOMLError.invalidNumber`.
3. In `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift`: Challenger Oracles 6 and 7 verify these two behaviors.

## Mission
Investigate the exact lines in `Sources/OmniCore/OmniConfig.swift` and `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift` to provide the implementation blueprint for Worker Iteration 3.
## 2026-09-18T23:00:15Z
You are teamwork_preview_explorer_m3_r3_gen4. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r3_gen4.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r3_gen4/DISPATCH.md, /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md, and AGENTS.md.
Also read Reviewer 1 and Challenger 1 handoffs:
- /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_r2_gen4_1/handoff.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_r2_gen4_1/handoff.md

Investigate the exact line-by-line changes in:
1. Sources/OmniCore/OmniConfig.swift:
   - Make underscore checks for e_/E_/b_/B_ conditional on non-hex numbers, so hex numbers with digits e/b (e.g. 0xCAFE_BABE, 0x1E_2F) parse cleanly.
   - In tokenize(), change try? lexNumberIfPossible() to try lexNumberIfPossible() so syntax errors like invalidNumber are propagated directly rather than swallowed into misleading unexpectedToken errors.
2. Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift:
   - Check Challenger Oracles 6 and 7 and provide exact updates so they assert the fixed behavior.
Write your report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r3_gen4/handoff.md and report back via send_message.

# BRIEFING — 2026-09-18T23:03:00Z

## Mission
Investigate hex underscore handling and lexer error propagation in OmniConfig.swift and TOMLParserStressAndFuzzTests.swift to blueprint Worker Iteration 3.

## 🔒 My Identity
- Archetype: explorer
- Roles: Teamwork explorer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r3_gen4
- Original parent: 6616cef2-7460-4c15-b7ab-c3558ea04b5d
- Milestone: M3 Iteration 3

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Swift 6 strict concurrency compliance
- Zero stub policy in production paths
- Strictly follow API selection hierarchy (Restricted > Private > Public)
- No code modification outside agent folder

## Current Parent
- Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d
- Updated: 2026-09-18T23:00:15Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniCore/OmniConfig.swift:364-369` (`tokenize()`)
  - `Sources/OmniCore/OmniConfig.swift:594-632` (`lexNumberIfPossible()`)
  - `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift:656-694` (Oracles 6 & 7)
  - `Tests/OmniCoreTests/OmniConfigTests.swift`
  - `Tests/OmniCoreTests/OmniConfigAdversarialTests.swift`
- **Key findings**:
  1. `OmniConfig.swift:598-605`: Global underscore checks for `e_`, `_e`, `E_`, `_E`, `b_`, `B_` falsely reject valid hexadecimal literals like `0xCAFE_BABE` and `0x1E_2F`. Differentiating by radix prefix (`raw.hasPrefix("0x") || raw.hasPrefix("0X")`) allows hex numbers to contain underscores adjacent to hex digits `E`, `e`, `B`, `b` while retaining strict float/decimal rules.
  2. `OmniConfig.swift:365`: `try? lexNumberIfPossible()` swallows `TOMLError.invalidNumber` without rolling back the lexer cursor, causing `tokenize()` to fall through to `isBareKeyStart` and emit ghost bare keys `""`, resulting in misleading `unexpected token '', expected 'value'` errors at EOF. Replacing `try?` with `try` directly propagates `invalidNumber`.
  3. `TOMLParserStressAndFuzzTests.swift`: Oracles 6 and 7 verify both behaviors. Once `OmniConfig.swift` is fixed, Oracle 6 and 7 pass cleanly, and can be augmented with uppercase `0XCAFE_BABE` and multiple invalid number cases.
- **Unexplored areas**: None. Scope is completely identified and verified.

## Key Decisions Made
- Confirmed exact line replacements for `OmniConfig.swift:365` and `OmniConfig.swift:596-605`.
- Verified Oracles 6 & 7 behavior and prepared exact test updates.

## Artifact Index
- DISPATCH.md — Task assignment and context
- BRIEFING.md — Working memory
- progress.md — Liveness heartbeat
- handoff.md — Final investigation blueprint report

## 2026-09-19T03:06:06Z
# Task Assignment: Milestone M3 Iteration 3 Challenger 1 (TOML Parser Oracles & Adversarial Fuzzing)

## Context
You are Challenger 1 for Milestone M3 Iteration 3.
Working directory: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_r3_gen4_1`.
Project root: `/Users/barut/OmniBlack`.
Authoritative requirements: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically R3 section).
Coding guidelines: `/Users/barut/OmniBlack/AGENTS.md`.
Worker handoff report: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_r3_gen4/handoff.md`.

## Mission
Adversarially challenge and verify the fixed TOML parser:
1. Verify that all 7 Challenger Oracles in `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift` pass 100%.
2. Verify that hex literals with valid underscores (`0xCAFE_BABE`, `0x1E_2F`, `0XCAFE_BABE`, `0xAB_CD`) parse cleanly.
3. Verify that invalid numbers (`1.2.3`, `1._0`, `0x_DEAD`, `1e_2`) throw `TOMLError.invalidNumber` with exact raw string reporting and zero ghost tokens.
4. Run verification commands:
   - `swift test --filter TOMLParserStressAndFuzzTests`
   - `swift test`
   - `swift build --build-tests -Xswiftc -warnings-as-errors`
   - `swift build -c release`
5. Write handoff.md with explicit verdict `APPROVE` or `REQUEST_CHANGES` to `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_r3_gen4_1/handoff.md` and report back via `send_message`.

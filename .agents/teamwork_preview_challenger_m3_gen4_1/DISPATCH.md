# Task Assignment: Milestone M3 Challenger 1 (TOML Parser Stress & Fuzzing)

## Context
You are Challenger 1 for OmniBlack Milestone M3 (Declarative TOML Configuration Engine & Live Hot-Reloading - R3).
Project root: `/Users/barut/OmniBlack`.
Authoritative requirements: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically R3 section).
Coding guidelines: `/Users/barut/OmniBlack/AGENTS.md`.
Worker handoff report: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_gen4/handoff.md`.

## Mission
Adversarially stress-test and empirically challenge the TOML parser and serializer:
1. Challenge the parser with:
   - Deeply nested structures, mixed quotes, multi-line strings with escapes.
   - Malformed numbers, invalid dates, unclosed arrays/tables.
   - Duplicate keys and table collisions.
   - Large configurations (1,000+ lines).
   - Round-trip fuzzing (parse -> serialize -> parse -> verify equality).
2. Author new stress tests if needed or run empirical harnesses.
3. Run verification commands:
   - `swift test`
   - `swift build --build-tests -Xswiftc -warnings-as-errors`
   - `swift build -c release`

## 2026-09-19T02:35:32Z
You are teamwork_preview_challenger_m3_gen4_1. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_gen4_1.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_gen4_1/DISPATCH.md, /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md, and /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_gen4/handoff.md.
Adversarially stress-test and fuzz the TOML parser and serializer (deeply nested tables, multiline strings, escapes, round-trip equality, invalid syntax). Run swift test, swift build --build-tests -Xswiftc -warnings-as-errors, and swift build -c release.
Write handoff.md with explicit verdict APPROVE or REQUEST_CHANGES and report back via send_message.

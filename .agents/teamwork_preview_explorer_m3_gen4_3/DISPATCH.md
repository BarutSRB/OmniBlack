# Task Assignment: Milestone M3 Explorer 3 (TOML & Hot-Reload Test Strategy)

## Context
You are an Explorer subagent for OmniBlack Milestone M3 (Declarative TOML Configuration Engine & Live Hot-Reloading - R3).
Project root: `/Users/barut/OmniBlack`.
Authoritative requirements: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (R3 section).
Coding guidelines: `/Users/barut/OmniBlack/AGENTS.md`.

## Mission
Investigate test suites and design comprehensive test coverage for Milestone M3:
1. Examine existing tests in `Tests/OmniCoreTests/`.
2. Design test cases for TOML parser:
   - Valid full config with `[borders]`, `[dwindle]`, `[rules]`, `[[hotkeys]]`.
   - Edge cases: comments, inline tables, hex colors (`#RRGGBB`, `#RRGGBBAA`), floating point vs integer numbers, multiline strings/arrays, booleans, escape characters.
   - Syntax error reporting: invalid keys, unclosed quotes, malformed tables, type mismatches.
   - Round-trip serialization: `OmniConfig -> TOML string -> OmniConfig` preserving equality.
   - Default configuration fallback when fields are omitted.
3. Design test cases for `ConfigWatcher`:
   - Rapid file modifications and debounce verification (verifying callback fires once after burst).
   - Atomic replacement / rename simulation (creating temp file and atomic rename over target).
   - Invalid file write does not crash or corrupt active configuration.
4. Document the planned test files, test class names, and test case inventory.

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_3/handoff.md` and send a message when done.

## 2026-09-19T02:22:27Z
You are teamwork_preview_explorer_m3_gen4_3. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_3.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_3/DISPATCH.md, the master requirements at /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically Milestone R3), and AGENTS.md.
Investigate test suites and design comprehensive test coverage for Milestone M3: TOML parser valid/invalid cases, round-trip serialization, syntax error line/column reporting, ConfigWatcher debounce timing, atomic replace simulation, and error resilience tests.
Write your findings to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_3/handoff.md and report back via send_message.

# Progress: Milestone M3 Challenger 1 (TOML Parser Stress & Fuzzing)

Last visited: 2026-09-19T02:42:50Z

- [x] Initialized DISPATCH.md, BRIEFING.md, and progress.md
- [x] Read worker handoff and ORIGINAL_REQUEST.md
- [x] Inspect TOML parser and serializer implementation in Sources/OmniCore/OmniConfig.swift and ConfigWatcher.swift
- [x] Run baseline verification: `swift test`, `swift build --build-tests -Xswiftc -warnings-as-errors`, `swift build -c release`
- [x] Design and author adversarial stress tests & fuzz harness in `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift` (20 tests):
  - Deeply nested tables (20 levels) & arrays (12 levels)
  - Mixed quotes, multiline strings, escape sequences (\u, \U, \t, \n, \\, \", etc.)
  - Malformed numbers, floats, inf/nan, invalid dates/times, unclosed delimiters
  - Duplicate keys and table collisions
  - Large configurations (1,500+ lines, parsed in 12ms < 250ms)
  - Round-trip fuzzing (100 pseudo-random variations)
  - Corrupt grammar property-based fuzzing (500 mutated inputs)
- [x] Discovered 5 empirical bugs & spec violations in `OmniConfig.swift` + 1 descriptor double-close bug in `ConfigWatcher.swift`:
  1. Hexadecimal literals containing alpha digits `c`, `C`, `d`, `D`, `A`, `F` (e.g. `0xDEAD_BEEF`) fail parsing.
  2. Nested inline arrays without whitespace (`matrix = [[1, 2], [3, 4]]`) fail parsing due to greedy `[[` and `]]` tokenization.
  3. Underscore validation in float literals accepts invalid `1._0` as valid `1.0`.
  4. Serializer does not escape double quotes `\"` or backslashes `\\` in string values, causing regular expressions (`^com\.apple\..*`) to produce invalid TOML escape sequences.
  5. Special float constants `inf` and `nan` without leading sign are rejected as bare keys.
  6. Double-close of file descriptors in `ConfigWatcher.stopFileWatcherLocked()` / `stopDirectoryWatcherLocked()` vs asynchronous GCD cancel handler.
- [x] Authored empirical challenger oracles confirming failure modes in `TOMLParserStressAndFuzzTests.swift`
- [ ] Author handoff.md with explicit verdict REQUEST_CHANGES
- [ ] Update BRIEFING.md
- [ ] Report back via send_message to parent

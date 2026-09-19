# Task Assignment: Milestone M3 Worker (Declarative TOML Configuration Engine & Live Hot-Reloading)

## Context
You are the implementation Worker subagent for OmniBlack Milestone M3 (Declarative TOML Configuration Engine & Live Hot-Reloading - R3).
Project root: `/Users/barut/OmniBlack`.
Authoritative requirements: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically R3 section).
Coding guidelines: `/Users/barut/OmniBlack/AGENTS.md`.

Refer to the comprehensive handoff reports from the 3 Explorers:
- Explorer 1 (TOML Parser & Data Models): `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_1/handoff.md`
- Explorer 2 (ConfigWatcher & Hot-Reloading Architecture): `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_2/handoff.md`
- Explorer 3 (Test Suite Design & Inventory): `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_3/handoff.md`

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Tasks
1. **Implement Native TOML Engine in `Sources/OmniCore/OmniConfig.swift`**:
   - Clean, zero-dependency, native Swift 6 TOML parser and serializer with `Sendable` AST.
   - Exact line and column syntax error diagnostics (`TOMLError.syntaxError(line:column:message:)`, etc.).
   - Support basic strings (`"..."`), literal strings (`'...'`), multi-line strings (`"""..."""`, `'''...'''`), escape sequences, integers (dec, hex, oct, bin), floats, booleans (`true`/`false`), bare/dotted keys, tables (`[...]`), arrays of tables (`[[...]]`), inline arrays, inline tables, comments (`#...`).
   - Data models:
     - `BorderConfig`: `width`, `rim_width`, `focused_color`, `active_color`, `unfocused_color`, `inactive_color`, `corner_radius`, `radius`, `enabled`, `followSystemAXBorders`.
     - `DwindleConfig`: `default_split_ratio`, `defaultSplitRatio`, `min_aspect_ratio`, `splitWidthMultiplier`, `smartSplit`, `inner_gaps`, `innerGap`, `outer_gaps`, `outerGap`, `singleWindowMode`, `minWindowSize`.
     - `RuleConfig`: `float: [String]`, `ignore: [String]`, `rules: [WindowRuleConfig]`.
     - `WindowRuleConfig`: `bundle_id: String?`, `title_regex: String?`, `floating: Bool?`, `workspace: Int?`, `ignore: Bool?`.
     - `HotkeyBinding`: `key: String?`, `modifiers: [String]`, `binding: String`, `action: String`, `args: [String]`.
   - Maintain 100% backward compatibility for all existing call sites (`HardwareBorderManager`, `LiveWindowManager`, `SkyLightHotkeyEngine`, `IPCSocketServer`, `omniblackd`).
   - Implement `OmniConfig.parse(toml: String) throws -> OmniConfig` and backward-compatible non-throwing `OmniConfig.parse(toml: String) -> OmniConfig`.
   - Implement round-trip serialization: `func serializeToTOML() -> String`.

2. **Implement Dual-Layer Event-Driven `ConfigWatcher.swift` in `Sources/OmniCore/ConfigWatcher.swift`**:
   - Location: `~/.config/omniblack/config.toml` (expand tilde, ensure parent directory creation or graceful handling).
   - Dual-layer GCD `DispatchSourceFileSystemObject` monitoring:
     - Target file vnode (`[.write, .extend, .attrib, .rename, .delete, .revoke]`).
     - Parent directory vnode (`[.write, .extend, .attrib]`) to reliably catch atomic editor replacements (Vim, VSCode, Emacs).
   - Inode tracking with `stat()` vs `fstat()` to detect unlinked inodes and re-arm file descriptors without leaking descriptors.
   - 100ms debouncing using `DispatchWorkItem` to coalesce burst edits.
   - Asynchronous background reload pipeline preserving Last-Known-Good configuration on syntax errors or empty files without crashing.
   - Thread-safe callback `onConfigReloaded: (@Sendable (OmniConfig) -> Void)?`.
   - Synchronous `reloadNow() -> OmniConfig?` method.

3. **Expand and Author Test Suites in `Tests/OmniCoreTests/`**:
   - `Tests/OmniCoreTests/OmniConfigTests.swift`: Comprehensive unit tests for TOML parsing, edge cases, hex colors, comments, multiline arrays, round-trip serialization, and default fallbacks.
   - `Tests/OmniCoreTests/ConfigWatcherTests.swift`: Unit tests for watcher lifecycle, auto-creation, manual reload, 20-write burst debouncing, atomic rename re-arming, and debounce timing.
   - `Tests/OmniCoreTests/OmniConfigAdversarialTests.swift`: Adversarial tests for line/column error diagnostics, corrupted file resilience, and 50-task concurrent reload stress under Swift 6 strict concurrency.

4. **Verify & Validate**:
   - `swift test`: verify all tests pass across all test suites with 0 failures and 0 flakiness.
   - `swift build --build-tests -Xswiftc -warnings-as-errors`: 0 warnings, 0 errors.
   - `swift build -c release`: clean release build.

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_gen4/handoff.md` and send a message when done.

## 2026-09-19T02:26:37Z
You are teamwork_preview_worker_m3_gen4. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_gen4.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_gen4/DISPATCH.md and the authoritative master requirements at /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically Milestone R3), along with AGENTS.md.
Also read the detailed architecture blueprints in the Explorer handoff reports:
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_1/handoff.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_2/handoff.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen4_3/handoff.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Implement:
1. Native Swift 6 zero-dependency TOML parser and serializer with Sendable AST and line/column syntax error diagnostics (TOMLError) in Sources/OmniCore/OmniConfig.swift supporting [borders], [dwindle], [rules], [[rules]], [[hotkeys]], maintaining 100% backward compatibility for all existing call sites.
2. Dual-layer event-driven ConfigWatcher in Sources/OmniCore/ConfigWatcher.swift monitoring ~/.config/omniblack/config.toml (target file vnode + parent dir vnode for atomic vim/vscode rename/replace), inode comparison (stat vs fstat) to re-arm on new inodes, 100ms debouncing, and safe background reload pipeline preserving Last-Known-Good configuration without crashing.
3. Test suites in Tests/OmniCoreTests/ (expand OmniConfigTests.swift, add ConfigWatcherTests.swift, add OmniConfigAdversarialTests.swift).
4. Verify by running swift test, swift build --build-tests -Xswiftc -warnings-as-errors, and swift build -c release.

Write your report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_gen4/handoff.md and report back via send_message.

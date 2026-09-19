# Task Assignment: Milestone M3 Explorer Iteration 2 (Remediation Strategy for Audit Failure & Review Feedback)

## Context
You are the Explorer subagent for Milestone M3 Iteration 2.
Working directory: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r2_gen4`.
Project root: `/Users/barut/OmniBlack`.
Authoritative requirements: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically R3 section).
Coding guidelines: `/Users/barut/OmniBlack/AGENTS.md`.

## FORENSIC AUDIT & REVIEW FAILURE EVIDENCE
The Forensic Auditor reported INTEGRITY VIOLATION, and all reviewers/challengers reported REQUEST_CHANGES.
Auditor handoff path: `/Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m3_gen4_1/handoff.md`
Reviewer 1 handoff path: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_gen4_1/handoff.md`
Reviewer 2 handoff path: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_gen4_2/handoff.md`
Challenger 1 handoff path: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_gen4_1/handoff.md`
Challenger 2 handoff path: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_gen4_2/handoff.md`

### Full Auditor Evidence Summary:
1. Critical File Descriptor Double-Close / Race Condition in `ConfigWatcher.swift`:
   - `ConfigWatcher.swift` calls `close(fileDescriptor)` synchronously in `stopFileWatcherLocked()` / `stopDirectoryWatcherLocked()`, while simultaneously having `close(fd)` inside `src.setCancelHandler`.
   - When the descriptor is closed synchronously, Darwin recycles that lowest available descriptor integer for other threads. When GCD subsequently runs the cancel handler asynchronously, it executes `close(fd)` on the *recycled* descriptor owned by another thread, destroying active file descriptors across the process (`errno: 9 (EBADF)`).
   - Empirically proven by `ConfigWatcherAdversarialStressTests.swift:327:17`:
     `✘ Test "Adversarial Invariant: Watcher cancel handler does NOT close recycled file descriptor" failed: CRITICAL: ConfigWatcher double-closed and destroyed recycled descriptor 3! errno: 9`.
2. Build Failure with Warnings as Errors (`swift build --build-tests -Xswiftc -warnings-as-errors`):
   - `Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift:303:13: error: variable 'initial' was never mutated; consider changing to 'let' constant`.
3. Reviewer 1 & Challenger 1 Lexer/Parser Findings in `OmniConfig.swift`:
   - `TOMLLexer.isNumberPart` omits hex characters `c`, `d`, `A`, `C`, `D`, `F` (`0xDEAD_BEEF`, `0xCAFE` fail to parse).
   - Unconditional `[[` and `]]` tokenization in `TOMLLexer` emits `doubleLeftBracket`, causing nested inline arrays without whitespace like `matrix = [[1, 2]]` or `[[123]]` to throw syntax errors in `parseValue()`.
   - Serializer does not escape `\"` or `\\` in string fields, corrupting regex strings (`titleRegex = "^com\\.apple\\..*"`) upon reload.
   - Float underscore validation accepts invalid `1._0` as `1.0`.
   - Bare `inf` and `nan` special float constants without leading signs are rejected.
4. Reviewer 2 Finding in `Sources/omniblackd/main.swift`:
   - Rules hot-reload uses `.formUnion(...)` instead of full set replacement `Set(...)` for `floatingBundleIDs` and `blacklistedOwnerNames`.
   - Synchronize `debounceWorkItem` under `lock` in `ConfigWatcher.swift`.

## Mission
1. Investigate the exact line-by-line remediation for `Sources/OmniCore/ConfigWatcher.swift` to ensure file descriptors are never double-closed and cancellation handlers cleanly manage fd closure.
2. Investigate the exact line-by-line remediation for `Sources/OmniCore/OmniConfig.swift` to resolve all 5 lexer/parser/serializer bugs.
3. Investigate the warning fix in `Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift`.
4. Investigate the rule replacement fix in `Sources/omniblackd/main.swift`.
5. Formulate a precise, unified implementation plan for the Worker.

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r2_gen4/handoff.md` and report back via `send_message`.

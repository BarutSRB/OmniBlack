# BRIEFING — 2026-09-25T20:45:00Z

## Mission
Thoroughly review, compile, verify, and stress-test the Status Bar reverse engineering code deliverables (SkyLight_StatusBar_SPI.h, StatusBarSPI.swift, StatusBarTestHarness.swift) in `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/` for Swift 6 strict concurrency compliance, zero warnings, zero stubs, type safety, Sendable conformance, and memory management.

## 🔒 My Identity
- Archetype: reviewer_and_adversarial_critic
- Roles: reviewer, critic
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/reviewer_statusbar_code_concurrency
- Original parent: 10b3b78d-dc89-4634-b068-3411e74386a9
- Milestone: StatusBar Reverse Engineering Code Review & Adversarial Stress Testing
- Instance: 2 of 2

## 🔒 Key Constraints
- Review-only — do NOT modify implementation code directly; report any failures as findings
- Zero Stub Policy: Production paths must contain genuine logic, zero dummy returns
- Swift 6 Strict Concurrency: Must pass `swiftc -swift-version 6 -strict-concurrency=complete -parse-as-library` with 0 warnings and 0 errors
- API Selection Hierarchy: Restricted > Private > Public
- External Compositor Boundary: Clean external management, no in-process swizzling or code injection
- Integrity Violations: Hardcoded test results, facade implementations, dummy returns, shortcuts require REQUEST_CHANGES with Critical finding

## Current Parent
- Conversation ID: 10b3b78d-dc89-4634-b068-3411e74386a9
- Updated: 2026-09-25T20:45:00Z

## Review Scope
- **Files to review**:
  - `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/SkyLight_StatusBar_SPI.h`
  - `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift`
  - `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarTestHarness.swift`
- **Interface contracts**:
  - `/Users/barut/OmniBlack/AGENTS.md`
  - `/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md`
- **Review criteria**:
  - Swift 6 strict concurrency verification
  - Zero stub policy verification
  - Thread safety, Sendable conformance, safe pointer & transaction lifecycle
  - Adversarial stress testing (edge cases, race conditions, memory leaks, port leaks)

## Key Decisions Made
- Confirmed Swift 6 strict concurrency compiles with 0 errors and 0 warnings (`-warnings-as-errors`).
- Confirmed Zero Stub policy is satisfied by actor and struct implementations (genuine logic).
- Issued verdict `REQUEST_CHANGES` due to 2 Critical and 4 Major ABI/signature defects uncovered via machine code disassembly of `SkyLight.framework` (arm64e) on macOS 27.2:
  1. `SLSSystemStatusBarGetCurrentNavigationWindow` returns `CGSWindowID` by value in `w0`, does not take `outWid`.
  2. `SLSSystemStatusBarGetWindowPreferredPosition` takes `float *outPreferredPosition` (writes 4 bytes), not `CGPoint *outPos` (16 bytes).
  3. `CGSSetWindowOrigin` does not exist in macOS binaries (causes link failure; real symbols are `CGSMoveWindow` / `SLSMoveWindow`).
  4. `SLSTransactionSystemStatusBarSetDropPriority` takes `float` in `s0`, not `int32_t` in `w2`.
  5. `SLSSystemStatusBarWindowGetDragState` and `SLSSystemStatusBarWindowIsDraggedOutOfBar` return scalars directly by value, not out-pointers.
  6. `OmniSlotArbiterEngineActor.computeLayout` sorting logic inverts system item priority by placing third-party items (`-1`) ahead of system items (`>=0`).

## Artifact Index
- `/Users/barut/OmniBlack/.agents/teamwork/reviewer_statusbar_code_concurrency/BRIEFING.md` — Agent briefing & working memory
- `/Users/barut/OmniBlack/.agents/teamwork/reviewer_statusbar_code_concurrency/progress.md` — Liveness heartbeat & task progress
- `/Users/barut/OmniBlack/.agents/teamwork/reviewer_statusbar_code_concurrency/handoff.md` — Final review and challenge report

## Review Checklist
- **Items reviewed**:
  - `SkyLight_StatusBar_SPI.h` (304 lines)
  - `StatusBarSPI.swift` (554 lines)
  - `StatusBarTestHarness.swift` (238 lines)
- **Verdict**: REQUEST_CHANGES
- **Unverified claims**:
  - Upstream claimed `CGSSetWindowOrigin` is a valid SPI (INVALIDATED: symbol does not exist).
  - Upstream claimed `SLSSystemStatusBarGetCurrentNavigationWindow` takes `(cid, outWid)` (INVALIDATED: takes `cid`, returns `wid`).
  - Upstream claimed `SLSSystemStatusBarGetWindowPreferredPosition` writes `CGPoint` (INVALIDATED: writes `float`).

## Attack Surface
- **Hypotheses tested**:
  - Symbol presence in dynamic linker: Discovered `CGSSetWindowOrigin` missing.
  - ARM64 calling convention & register allocation: Discovered `SLSTransactionSystemStatusBarSetDropPriority` uses `s0` (`float`) rather than `w2` (`Int32`).
  - Out-pointer memory layout: Discovered `SLSSystemStatusBarGetWindowPreferredPosition` writes 4 bytes into 16-byte `CGPoint`.
  - Comparator strict weak ordering and system item placement: Discovered `-1` sort order inversion.
- **Vulnerabilities found**:
  - 2 Critical ABI/Memory safety flaws
  - 4 Major ABI/Linkage flaws
  - 1 Minor public API violation in test harness
- **Untested angles**:
  - Multi-display layout under dynamic display hotplugging.

# BRIEFING — 2026-09-19T07:14:45Z

## Mission
Empirically challenge HardwareBorderWindow, reorder(), and WindowServerEventObserver implemented by Worker M1; run stress tests, verify concurrency/leaks, and issue empirical verdict.

## 🔒 My Identity
- Archetype: challenger
- Roles: critic, specialist
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m1_gen6_2
- Original parent: 8653fecb-0ead-471b-a436-434589bc065e
- Milestone: preview_m1_gen6_2
- Instance: 1 of 1

## 🔒 Key Constraints
- Review-only — do NOT modify production implementation code in Sources/
- Empirical verification required: execute real tests, benchmarks, stress tests
- Adhere to OmniBlack AGENTS.md API Selection Hierarchy (Restricted > Private > Public)
- Zero warnings/errors under Swift 6 strict concurrency
- Layout compliance: .agents/ holds only metadata

## Current Parent
- Conversation ID: 8653fecb-0ead-471b-a436-434589bc065e
- Updated: not yet

## Review Scope
- Files reviewed:
  - Sources/OmniUI/HardwareBorderWindow.swift
  - Sources/OmniUI/HardwareBorderView.swift
  - Sources/OmniUI/HardwareBorderManager.swift
  - Sources/OmniCore/WindowServerEventObserver.swift
  - Sources/OmniCore/BorderGeometry.swift
  - Sources/OmniCore/WindowTransaction.swift
  - Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift
  - Tests/OmniCoreTests/Phase4Tests.swift
  - Tests/OmniCoreTests/HardwareBorderEmpiricalChallengerTests.swift
  - Worker M1 handoff: .agents/teamwork_preview_worker_m1/handoff.md
- Interface contracts: PROJECT.md, AGENTS.md, ORIGINAL_REQUEST.md (§## 2026-09-19T06:25:36Z)

## Attack Surface
- **Hypotheses tested**:
  1. `HardwareBorderWindow` panel properties: non-activating style mask, floating level, mouse event transparency, and zero keyboard focus stealing from active application windows. (CONFIRMED ROBUST)
  2. `reorder(mode:targetWindowID:)` below and above target window IDs: dynamically mirrors target window's system level via `OmniBridge_GetWindowLevel` and orders atomically in WindowServer without deadlock or crash under 1,000 rapid churn cycles. (CONFIRMED ROBUST)
  3. `reorder(mode: .out, targetWindowID: targetWID)` behavior: When target > 0, WindowServer transaction orders out via `kCGSOrderOut`, while AppKit's client-side `isVisible` cache is only cleared when target == 0 or `detach()` / `orderOut(nil)` is called. (OBSERVED & DOCUMENTED)
  4. `WindowServerEventObserver` mailbox coalescing: 10,000 rapid event notifications for 1 window collapse to exactly 1 event; 10,000 notifications across 100 windows collapse to 100 events in first-seen order; concurrent bursts across 10 tasks execute race-free; raw packet parsing safely drops corrupt buffers. (CONFIRMED ROBUST)
  5. Border clearance and pixel snapping: `ceil(w * s) / s` eliminates straight-edge clipping on 1x, 2x, 3x displays, and `surfaceFrame` preserves half-point physical boundaries that AppKit's `NSWindow.frame` integer-rounds. (CONFIRMED ROBUST)
- **Vulnerabilities found**:
  - No critical or high-risk vulnerabilities. Zero data races, zero deadlocks, zero crashes, zero memory leaks.
- **Untested angles**:
  - Headless environment does not render to physical GPU displays; tested against live SkyLight WindowServer connection and AppKit mock hierarchies.

## Loaded Skills
- None

## Key Decisions Made
- Authored comprehensive test harness in `Tests/OmniCoreTests/HardwareBorderEmpiricalChallengerTests.swift` covering all 12 empirical challenge dimensions.
- Verified release build (`swift build -c release`) and full sequential test run (`swift test --no-parallel` - 534 tests in 50 suites passed).
- State empirical verdict: **APPROVE**.

## Artifact Index
- DISPATCH.md — Initial dispatch instructions
- progress.md — Progress log and liveness heartbeat
- handoff.md — Empirical challenge final evaluation report

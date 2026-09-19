# DISPATCH — Worker for Milestone M1 Iteration 3

## Identity
- Role: Implementation Worker (Milestone M1 Iteration 3 Final Fixes)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r3_gen4
- Parent Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d

## Authoritative Documentation & Guidelines
- /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (entry timestamp 2026-09-19T01:19:40Z)
- /Users/barut/OmniBlack/AGENTS.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_4/PROJECT.md

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Assigned Scope & Ownership
You exclusively own:
- `Sources/OmniCore/LiveWindowManager.swift`
- `Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift`

## Tasks:
1. In `Sources/OmniCore/LiveWindowManager.swift`:
   In `handleWindowCreated(window:)`:
   Currently:
   ```swift
   focusedWindowID = window.id
   onFocusChanged?(window.id, managed.ownerName, window.title)
   ```
   Fix: Guard focus reassignment so updates to inactive tabs in tabbed containers do not steal `focusedWindowID` or fire `onFocusChanged`:
   ```swift
   let tree = engine.tree(for: managed.workspaceID)
   if let leaf = tree.root?.findNode(for: window.id), leaf.isTabbed, leaf.windowID != window.id {
       // Inactive tab update — do not steal focus or fire onFocusChanged
   } else {
       focusedWindowID = window.id
       onFocusChanged?(window.id, managed.ownerName, window.title)
   }
   ```
2. In `Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift`:
   Add `@Suite(.serialized)` (or `.serialized` trait) to the suite to prevent multi-suite thread pool contention from causing timing jitter on sleep thresholds.
3. Verification:
   - Run `swift test` and ensure all test suites pass with 0 failures.
   - Run `swift build --build-tests -Xswiftc -warnings-as-errors` to ensure 0 warnings.
   - Run `swift build -c release` to ensure clean release build.

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r3_gen4/handoff.md`.
Report back via send_message.

## 2026-09-19T01:48:17Z
You are teamwork_preview_worker_m1_r3_gen4. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r3_gen4.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r3_gen4/DISPATCH.md and /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Apply the required fixes:
1. Sources/OmniCore/LiveWindowManager.swift: guard focus reassignment in handleWindowCreated for inactive tabs in tabbed containers.
2. Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift: add @Suite(.serialized) trait to avoid parallel thread pool timing jitter.
3. Run swift test, swift build --build-tests -Xswiftc -warnings-as-errors, and swift build -c release.
Write your handoff report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r3_gen4/handoff.md and report back via send_message.


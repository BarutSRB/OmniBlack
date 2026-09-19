# DISPATCH — Worker for Milestone M1 Iteration 2

## Identity
- Role: Implementation Worker (Milestone M1 Iteration 2 Fix)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r2_gen4
- Parent Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d

## Authoritative Documentation & Guidelines
- /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (entry timestamp 2026-09-19T01:19:40Z)
- /Users/barut/OmniBlack/AGENTS.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_4/PROJECT.md

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Assigned Scope & Ownership
You exclusively own:
- `Sources/OmniCore/DwindleNode.swift`
- `Sources/OmniCore/DwindleTree.swift`
- `Sources/OmniCore/LiveWindowManager.swift`

## Explorer Recommendations & Tasks:
1. In `Sources/OmniCore/DwindleNode.swift`:
   Update `windowInfo.set`:
   ```swift
   set {
       if let val = newValue {
           if tabbedWindows.isEmpty {
               tabbedWindows = [val]
               activeTabIndex = 0
               _primaryWindowInfo = val
               _primaryWindowID = val.id
           } else if let existingIndex = tabbedWindows.firstIndex(where: { $0.id == val.id }) {
               tabbedWindows[existingIndex] = val
               if existingIndex == activeTabIndex {
                   _primaryWindowInfo = val
                   _primaryWindowID = val.id
               }
           } else {
               let idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)
               tabbedWindows[idx] = val
               _primaryWindowInfo = val
               _primaryWindowID = val.id
           }
       } else {
           _primaryWindowInfo = nil
           _primaryWindowID = nil
       }
   }
   ```
2. In `Sources/OmniCore/DwindleTree.swift`:
   In `insertInternal(window:target:)`:
   ```swift
   if let existing = root?.findNode(for: window.id) {
       existing.windowInfo = window
       if !existing.isTabbed || existing.windowID == window.id {
           focusedWindowID = window.id
       }
       return existing
   }
   ```
3. In `Sources/OmniCore/LiveWindowManager.swift`:
   Add `@discardableResult` to the 11 action methods:
   `handleDirectionalMove`, `handleSwap`, `handleMoveWindow`, `handleGroupInDirection`, `handleGroupIntoTab`, `handleUngroup`, `handleCycleTab`, `handleSelectTab(index:)`, `handleSelectTab(windowID:targetWindowID:)`, `toggleFullscreen`, `toggleFloating`.
4. Verification:
   Run `swift test` — verify all tests pass (289/289 tests across 23 suites including TabStressAndInvariantTests and TabContainerAdversarialTests).
   Run `swift build --build-tests -Xswiftc -warnings-as-errors` — verify 0 warnings.
   Run `swift build -c release` — verify clean release build.

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r2_gen4/handoff.md`.
Report back via send_message.

## 2026-09-19T01:39:22Z
You are teamwork_preview_worker_m1_r2_gen4. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r2_gen4.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r2_gen4/DISPATCH.md and /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Apply the required fixes:
1. Sources/OmniCore/DwindleNode.swift: update windowInfo setter to find existing tab by ID and update in-place without clobbering activeTabIndex.
2. Sources/OmniCore/DwindleTree.swift: in insertInternal, guard focusedWindowID update so updating inactive tabs does not steal focus.
3. Sources/OmniCore/LiveWindowManager.swift: add @discardableResult to the 11 action methods.
4. Run swift test, swift build --build-tests -Xswiftc -warnings-as-errors, and swift build -c release.
Write your handoff report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r2_gen4/handoff.md and report back via send_message.

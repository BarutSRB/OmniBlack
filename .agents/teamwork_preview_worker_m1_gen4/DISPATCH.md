# DISPATCH — Worker for Milestone M1 (Tabbed / Grouped Containers)

## Identity
- Role: Implementation Worker (Milestone M1)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_gen4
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
- `Sources/OmniCore/DwindleLayoutEngine.swift`
- `Tests/OmniCoreTests/LiveWindowManagerTests.swift`
- `Tests/OmniCoreTests/TabContainerTests.swift`

## Explorer Findings & Tasks to Implement:
1. In `Sources/OmniCore/DwindleNode.swift`:
   - In `removeTab(windowID:)`: If `index < activeTabIndex`, decrement `activeTabIndex = max(0, activeTabIndex - 1)`.
   - In `addTab(window:makeActive:)`: If `window` is already contained in `tabbedWindows`, find its existing index and assign `activeTabIndex` to that index rather than unconditionally `tabbedWindows.count - 1`.
2. In `Sources/OmniCore/DwindleTree.swift`:
   - In `findNeighbor`: Change `leaf.windowID != windowID` to `leaf !== current` so searching from an inactive tab does not consider its own container.
   - On `focusedWindowID`: Add `didSet` so that if `focusedWindowID` is set to an inactive tab in a tabbed container, it automatically calls `node.selectTab(windowID: wid)`.
3. In `Sources/OmniCore/LiveWindowManager.swift`:
   - Add `handleGroupIntoTab(windowID: WindowID, targetID: WindowID, animated: Bool = true) -> Bool`.
   - Add `handleSelectTab(windowID: WindowID, targetWindowID: WindowID, animated: Bool = true) -> Bool`.
   - In `applyLayoutToDisplay`: When `connection.isActive`, ensure `engine.applyLayout` is invoked passing `transaction: &mutTxn, physicsEngine: self.physicsEngine, animated: animated`, and ensure the subsequent transaction batch commits active tabs `.above` (alpha 1.0) and inactive tabs `.below` (alpha 0.0).
4. In `Tests/OmniCoreTests/LiveWindowManagerTests.swift` and `Tests/OmniCoreTests/TabContainerTests.swift`:
   - Add comprehensive tests for `handleGroupIntoTab`, `handleSelectTab`, active index shift on tab removal, focus sync, and atomic Z-ordering.
5. Verification:
   - Run `swift test` and ensure all tests pass with zero warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
   - Run `swift build -c release` to verify clean release compilation.

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_gen4/handoff.md`.
Report completion back to parent via send_message.

## 2026-09-19T01:25:31Z
You are teamwork_preview_worker_m1_gen4. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_gen4.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_gen4/DISPATCH.md and /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Implement the tasks assigned in DISPATCH.md:
1. DwindleNode.swift tab index fixes (removeTab shift & addTab duplicate index).
2. DwindleTree.swift focusedWindowID tab synchronization and findNeighbor candidate check.
3. LiveWindowManager.swift handleGroupIntoTab and handleSelectTab by targetWindowID, plus Z-order transaction guarantee in applyLayoutToDisplay.
4. Add comprehensive unit tests in LiveWindowManagerTests.swift and TabContainerTests.swift.
5. Run swift test and swift build -c release to verify all tests pass with 0 warnings.
Write your complete report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_gen4/handoff.md and report back via send_message.


# DISPATCH — Worker for Milestone M2 (Strict Single-Border Enforcement)

## Identity
- Role: Implementation Worker (Milestone M2)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m2_gen4
- Parent Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d

## Authoritative Documentation & Guidelines
- /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (entry timestamp 2026-09-19T01:19:40Z)
- /Users/barut/OmniBlack/AGENTS.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_4/PROJECT.md

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Assigned Scope & Ownership
You exclusively own:
- `Sources/OmniUI/HardwareBorderManager.swift`
- `Sources/OmniUI/HardwareBorderView.swift`
- `Sources/omniblackd/main.swift`
- `Tests/OmniCoreTests/SingleBorderEnforcementTests.swift`

## Tasks:
1. In `Sources/OmniUI/HardwareBorderManager.swift`:
   - Handle focus loss: When `focusWindow(id: 0)` or `focusWindow(id: nil)` is called, or if bounds cannot be retrieved, or in `unfocusActiveWindow()`: call `detach()` on `activeBorderWindow` and `activeBorderWindow?.orderOut(nil)`. Set `currentlyFocusedWindowID = nil`.
   - In `handleAppActivated`: when `pid <= 0`, call `unfocusActiveWindow()`.
   - Remove dead vestigial method `setPersistentBorder(for:frame:isFocused:)`.
   - Add `didSet` observers on `borderWidth`, `activeColor`, and `cornerRadius` to immediately update `activeBorderWindow` if present.
2. In `Sources/omniblackd/main.swift`:
   - Remove dead `--multi-border` CLI flag and `CLIConfig.singleBorderOnly` (as single border is strictly immutable).
   - In `wm.onFocusChanged`: if `wid != 0`, update border to `wid`; if `wid == 0`, call `bm.unfocusActiveWindow()`.
   - In `compositorLoop.onFrameCommitted`: if `let wid = bm.currentlyFocusedWindowID, let frame = frames[wid]`, update border frame directly instead of looping over all windows.
3. In `Tests/OmniCoreTests/SingleBorderEnforcementTests.swift`:
   - Implement the designed test suite testing:
     - Singleton instance reuse (`===` identity preserved across rapid focus churn).
     - Order out on focus loss (`focusWindow(id: 0)` and `unfocusActiveWindow()` causes `orderOut(nil)`).
     - Zero background surfaces (only 1 window created in WindowServer).
     - LiveWindowManager focus changed integration.
4. Verification:
   - Run `swift test` (ensure all tests pass with 0 failures).
   - Run `swift build --build-tests -Xswiftc -warnings-as-errors` (0 warnings).
   - Run `swift build -c release` (clean release compilation).

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m2_gen4/handoff.md`.
Report back via send_message.

## 2026-09-19T02:09:16Z
Implement Milestone M2:
1. Sources/OmniUI/HardwareBorderManager.swift: handle focusWindow(id: 0) and unfocusActiveWindow() with orderOut(nil), remove setPersistentBorder, add property observers.
2. Sources/omniblackd/main.swift: clean up dead --multi-border CLI flags, connect wm.onFocusChanged to bm.focusWindow/unfocusActiveWindow, optimize frame committed listener.
3. Tests/OmniCoreTests/SingleBorderEnforcementTests.swift: add comprehensive single-border tests.
4. Verify with swift test, swift build --build-tests -Xswiftc -warnings-as-errors, and swift build -c release.
Write handoff.md and report back via send_message.


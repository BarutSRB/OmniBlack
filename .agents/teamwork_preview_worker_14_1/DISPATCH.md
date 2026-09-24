## 2026-09-23T07:48:42Z
You are Worker 1 (teamwork_preview_worker_14_1).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_14_1

Read the authoritative user request at:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md
Also read the scope document at:
/Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_14/SCOPE.md

Also read the three comprehensive survey reports prepared by our Explorers:
- Survey 14.1 (R1 & R2): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_14_1/report.md and handoff.md
- Survey 14.2 (R3 Concurrency): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_14_2/report.md and handoff.md
- Survey 14.3 (R4 Border & Gesture): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_14_3/report.md and handoff.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

SCOPE BOUNDARY:
Do NOT modify sizing / Zero-AX (#3) files: `Sources/OmniBridge/OmniBridge_ClientResize.*`, `Sources/OmniBridge/ClientResizeBridge.swift`, or `Sources/OmniCore/ClientResizePipeline.swift`. Leave them untouched.

YOUR IMPLEMENTATION TASKS:
1. R1: WindowVisualTransform Semantics & Test Realignment:
   - In `Sources/OmniCore/WindowVisualTransform.swift`: Set default semantics to `.relativeToFrame`. Ensure nominal resting transform for windows at rest is strictly `CGAffineTransform.identity`.
   - In `Sources/OmniCore/WindowTransaction.swift`: Ensure `setVisualFrame` and `setRestingFrame` default to `.relativeToFrame`.
   - In `Tests/OmniCoreTests/WindowVisualTransformTests.swift`, `Tests/OmniCoreTests/WindowVisualTransformChallengerTests.swift`, `Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift`, and `Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift`: Update and realign all assertions that previously tested for `.absolute` inverted coordinates ($tx = -500$, $resting != .identity$) to verify `.relativeToFrame` and $resting == .identity$.

2. R2: Layout Transition Pipeline Refactoring (Zero Snap-and-Reverse):
   - In `Sources/OmniCore/LiveWindowManager.swift:applyLayoutToDisplayWithSolved`: Eliminate the 4-stage snap-and-reverse pipeline (delete Stages 1 & 2 that prematurely moved physical window frames via `OmniBridge_MoveWindowWithGroup` before animation). Keep physical window frame steady at its current position during animation, starting physics springs smoothly from current visual position to target rect.
   - In `CompositorAnimationLoop.swift`: Drive visual frame purely via `SLSTransactionSetWindowTransform` using `.relativeToFrame`. Resolve `realRect` properly using `realFrameProvider` (current physical frame) rather than targetRect.
   - In `LiveWindowManager.swift:handleWindowSettled`: Upon spring settle, atomically commit final physical bounds (`setLockedBounds` / `OmniBridge_MoveWindowWithGroup`) and restore window transform to `.identity` in a single atomic transaction.

3. R3: DisplayLink Concurrency & Deadlock Elimination:
   - Implement `WindowGeometryCache` in `LiveWindowManager.swift`: A thread-safe, lockless double-buffered / atomic snapshot updated whenever window geometry changes, allowing `physicalBounds(for:)`, `physicalSize(for:)`, and `activeTiledWindowFrames()` to be queried microsecond-fast without acquiring `LiveWindowManager.lock`.
   - In `Sources/OmniCore/CompositorAnimationLoop.swift`: Refactor locking so that the coarse mutex `lock` is NOT held across external sub-engines (`overviewEngine.step`, `workspaceCoordinator.step`, `ribbonCoordinator.step`, `physicsEngine.step`), provider closures (`frameProvider`, `sizeProvider`, `activeWindowsProvider`), or WindowServer transactions.
   - Make `requestAnimation()` check an atomic running flag so that animation wakeups do not contend or block on locks if the loop is already running.
   - Ensure settle handlers execute safely off the DisplayLink lock (dispatch to `@MainActor` or execute without holding loop lock).

4. R4: Focus Border Anchoring & Natural Gesture Motion:
   - In `Sources/OmniCore/CompositorAnimationLoop.swift`: Fix focus border visual transform computation to use `.relativeToFrame` with relative deltas ($dx, dy$) so it continuously follows the target window without flying away to `(0, 0)`.
   - In `Sources/omniblackd/main.swift`: In border tracking setup, ensure `abw.surfaceFrame` is converted to CoreGraphics space (`HardwareBorderManager.cocoaToCG(cocoaBounds: abw.surfaceFrame)`) before being stored as `borderRealFrame` in `ActiveBorderTrackInfo`.
   - In `Sources/OmniCore/WorkspaceSwipeCoordinator.swift`: Add `public var onSettled: (@Sendable (Int) -> Void)?` and invoke it upon gesture completion. In `main.swift`, hook `onSettled` to switch the active workspace in `LiveWindowManager` to prevent snap-back.
   - Verify horizontal gesture deltas in `CompositorAnimationLoop` displace ribbons and workspaces forward in 1:1 natural sync with user fingers.

VERIFICATION REQUIREMENTS:
- Run `swift build` and `swift build -c release`: Must compile with 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).
- Run `swift test`: 100% test pass rate across all unit and integration test suites.
- If any test fails, diagnose and fix it.
- Write your summary of changes to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_14_1/changes.md`.
- Write your self-contained handoff to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_14_1/handoff.md`.
- Send a completion message via send_message to your parent with the build and test results.

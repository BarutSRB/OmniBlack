## 2026-09-19T06:53:31Z

You are teamwork_preview_worker_m1.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Carefully review the complete design specifications prepared by the 3 M1 Explorers:
- Explorer 1 (BorderGeometry, HardwareBorderView, HardwareBorderWindow): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_1/spec.md
- Explorer 2 (HardwareBorderManager, DwindleSettings, DwindleTree, DwindleLayoutEngine): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_2/spec.md
- Explorer 3 (OmniBridge corner radii, WindowServerEventObserver, Test Suites & Migration): /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_3/spec.md

WRITE OWNERSHIP (Exclusively owned by you):
1. Sources/OmniCore/BorderGeometry.swift (create new file)
2. Sources/OmniBridge/include/OmniBridge.h and Sources/OmniBridge/OmniBridge.c
3. Sources/OmniUI/HardwareBorderView.swift
4. Sources/OmniUI/HardwareBorderWindow.swift
5. Sources/OmniUI/HardwareBorderManager.swift
6. Sources/OmniCore/DwindleSettings.swift, DwindleTree.swift, DwindleLayoutEngine.swift
7. Sources/OmniCore/WindowServerEventObserver.swift (create new file)
8. Tests/OmniCoreTests/BorderGeometryTests.swift (create new test file)
9. Tests/OmniCoreTests/WindowServerEventObserverTests.swift (create new test file)
10. Tests/OmniCoreTests/Phase4Tests.swift
11. Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift

OBJECTIVE (Milestone M1: Border Geometry, Hosting, Ordering & Tracking):
1. Implement Sources/OmniCore/BorderGeometry.swift:
   - clearance(width:scale:) = ceil(w * s) / s.
   - resolve(windowFrame:rimWidth:scale:) returning surfaceFrame, rimLayerFrame, backingScale.
   - CGRect.roundedToPhysicalPixels(scale:).
2. Refactor Sources/OmniUI/HardwareBorderView.swift:
   - Host rim on dedicated rimLayer sublayer with cornerCurve = .continuous.
   - Ensure rim draws without straight-edge clipping inside expanded surfaceFrame.
   - Smooth CABasicAnimation color transitions.
3. Update Sources/OmniUI/HardwareBorderWindow.swift:
   - Subclass NSPanel (non-activating, floating).
   - Store both windowFrame and surfaceFrame; position window with frame = surfaceFrame.
   - Remove NSAnimationContext glide.
   - Implement reorder(mode:targetWindowID:) using SLSTransactionOrderWindow to place border below or above target at target's window level.
4. Update Sources/OmniUI/HardwareBorderManager.swift:
   - Backing scale calculated from NSScreen containing window frame center.
   - Color fade via CABasicAnimation.
   - Remove CGWindowListCopyWindowInfo polling loop.
   - Drive border exclusively from LiveWindowManager.onFocusChanged.
   - Hide border on native fullscreen or fullscreen-in-layout.
5. Inset leaf rects in DwindleTree.swift / DwindleLayoutEngine.swift:
   - Add windowInset: CGFloat (default 0.0) to DwindleSettings (from BorderGeometry.clearance).
   - Inset leaf rects in solve() by windowInset, except for fullscreen toggled windows.
6. Expose OmniBridge_CopyWindowCornerRadii in OmniBridge.h and OmniBridge.c:
   - Use SLSWindowIteratorGetResolvedCornerRadii returning 4-element corner radii.
7. Create Sources/OmniCore/WindowServerEventObserver.swift:
   - Subscribe to SLS notifications 806/807/808/1508.
   - Lock-synchronized mailbox coalescing events per window and periodic display refresh timer.
8. Create tests and update existing test suites:
   - Tests/OmniCoreTests/BorderGeometryTests.swift
   - Tests/OmniCoreTests/WindowServerEventObserverTests.swift
   - Update Phase4Tests.swift and SingleBorderConcurrencyAndLeakStressTests.swift for windowFrame vs surfaceFrame and rimLayer sublayer.

VERIFICATION REQUIRED:
- Run `swift build` and verify 0 warnings under Swift 6 strict concurrency checks (.swiftLanguageMode(.v6)).
- Run `swift test --filter BorderGeometryTests` and `swift test --filter WindowServerEventObserverTests`.
- Run full `swift test --no-parallel` to ensure zero regressions across all suites.
- Document build & test outputs in your handoff report.

OUTPUT:
Write your implementation report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1/handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e.
